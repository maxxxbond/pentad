#!/usr/bin/env python3
"""PR 114 only: boot the immutable v0.4.0 guest with an offline exact source payload."""
import argparse
import base64
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import time

REFS = {"base": ("e845011c374e32213cbce2bc3618ff8033672df5","2793b265ae96e454388f9552b933976e4885307a"),
        "candidate": ("aa1b64aad05fc3528393ecc93cdda5032ccbbe2c","e1ccb3aca915e2d05cd5a79b3aae741914f3bf74")}
ISO_SHA = "716bd3668a6d612c781e3c12cbbe11fe78445e91669b938b51275e3f6c443c86"
MAX_REPORT = 200*1024*1024

def digest(f):
    with open(f,"rb") as h:
        return hashlib.file_digest(h,"sha256").hexdigest()

def cmd(argv, **kwargs):
    return subprocess.run(list(map(str,argv)),check=True,timeout=kwargs.pop("timeout",120),**kwargs)

def prep(a, t):
    sha,tree=REFS[a.role]
    seen=cmd(["git","-C",a.repo,"rev-parse","HEAD","HEAD^{tree}"],stdout=subprocess.PIPE,text=True).stdout.splitlines()
    if seen != [sha,tree]:
        raise RuntimeError(f"Incorrect checkout for {a.role}: {seen!r}")
    if digest(a.iso)!=ISO_SHA:
        raise RuntimeError("Incorrect v0.4.0 live ISO digest")
    payload=t/"payload"; payload.mkdir()
    scriptsdir=Path(__file__).resolve().parent
    shutil.copyfile(scriptsdir/"guest-session.py",payload/"guest-session.py")
    if a.checks:
        shutil.copyfile(a.checks,payload/"native-checks.py")
    if a.assets:
        assets=payload/"assets"; assets.mkdir()
        # A locally resolved host Linux Node binary, never an ambient credential or PATH tree.
        for f in a.assets.iterdir():
            if f.name!="node" or f.is_symlink() or not f.is_file() or f.stat().st_size>200*1024*1024:
                raise RuntimeError("Only a regular Node executable is supported in --assets")
            shutil.copyfile(f,assets/"node")
    # Build from an archive of the verified object, not git-ignored/untracked local files.
    src=t/"source"; src.mkdir()
    src_archive=payload/"source.tar.gz"
    cmd(["git","-C",a.repo,"archive","--format=tar.gz","--output="+str(src_archive),sha])
    cmd(["tar","-xzf",src_archive,"-C",src])
    run=t/"stage"
    cmd(["node","scripts/build-quickshell.mjs","--output",run],cwd=src)
    if not (run/"shell.qml").is_file() or len(json.loads((run/"builtin-registry.json").read_text()))!=28:
        raise RuntimeError("Unexpected Quickshell stage/widget count")
    stage=payload/"stage.tar.gz"
    cmd(["tar","-czf",stage,"-C",run,"."])
    meta={"role":a.role,"sha":sha,"tree":tree,"stage":digest(stage),"source":digest(src_archive),"iso":ISO_SHA}
    (payload/"manifest.json").write_text(json.dumps(meta,sort_keys=True)+"\n")
    (a.out/"provenance.json").write_text(json.dumps(meta,indent=2)+"\n")
    files=sorted(p for p in payload.rglob("*") if p.is_file())
    (payload/"checksums").write_text("".join(f"{digest(p)}  {p.relative_to(payload)}\n" for p in files))
    image=t/"payload.iso"
    cmd(["xorriso","-as","mkisofs","-quiet","-R","-J","-V","P114DATA","-o",image,payload])
    return image,src/"packaging/live/smoke-test.py"

def origin(path):
    spec=importlib.util.spec_from_file_location("pentad_release_smoke",path)
    mod=importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
    return mod

# This runs as root *only in the disposable RO guest*. Verify the attached data medium and
# immutable payload before unpacking as the unprivileged user. No source or PR script runs as root.
SETUP=r"""
set -eu
test "$(id -u)" = 0
test -c /dev/virtio-ports/org.qemu.guest_agent.0
test -b /dev/disk/by-label/P114DATA
test ! -e /run/pr114
install -d -m 755 /run/pr114-media /run/pr114
mount -t iso9660 -o ro,nosuid,nodev,noexec /dev/disk/by-label/P114DATA /run/pr114-media
cd /run/pr114-media
sha256sum --quiet -c checksums
sha=$(python3 -c 'import json;print(json.load(open("manifest.json"))["sha"])')
install -m 644 manifest.json guest-session.py /run/pr114/
if test -f native-checks.py; then install -m 644 native-checks.py /run/pr114/; fi
if test -f assets/node; then
  install -d -m 755 /run/pr114/assets
  install -m 755 assets/node /run/pr114/assets/node
fi
group=$(id -gn liveuser)
install -d -m 755 -o liveuser -g "$group" /run/pr114/source "/run/pr114/stage-$sha"
install -d -m 700 -o liveuser -g "$group" /run/pr114/home /run/pr114/reports
runuser -u liveuser -- tar --no-same-owner -xzf source.tar.gz -C /run/pr114/source
runuser -u liveuser -- tar --no-same-owner -xzf stage.tar.gz -C "/run/pr114/stage-$sha"
"""

# Limit the files we take back to the reporting directory; never collect a system/session journal,
# unrelated file, symlink or device. Chunked QGA reads avoid truncated guest-exec stdout.
PACK=r"""
runuser -u liveuser -- python3 - <<'PYTHON'
import os, pathlib, tarfile, stat
d=pathlib.Path('/run/pr114/reports')
out=d/'collected.tar.gz'
total=count=0
with tarfile.open(out,'x:gz',compresslevel=3,dereference=False) as t:
    for folder, dirs, files in os.walk(d,followlinks=False):
        for name in sorted(files):
            f=pathlib.Path(folder)/name
            if f==out or (f.suffix not in ('.json','.jsonl','.log','.txt','.tsv','.png','.md','.rc','.out','.err') and not f.name.endswith('.jsonl.gz')): continue
            st=f.lstat()
            if not stat.S_ISREG(st.st_mode): continue
            total+=st.st_size; count+=1
            if total>180*1024*1024 or count>6000: raise ValueError('receipt bounds exceeded')
            t.add(f,arcname=str(f.relative_to(d)),recursive=False)
PYTHON
"""

def collect(mod, qga, out):
    rc,_,err=mod.guest_run(qga,PACK,120)
    if rc!=0: raise RuntimeError(f"Could not collect guest reports: {err[:1200]}")
    ch=mod.Channel(qga,timeout=240)
    h=None; n=0
    try:
        # Drain responses from any interrupted guest command, as the release harness does.
        token=int(time.monotonic_ns()%2000000000)
        ch.send({"execute":"guest-sync","arguments":{"id":token}})
        while ch.read().get("return")!=token: pass
        h=ch.call("guest-file-open",path="/run/pr114/reports/collected.tar.gz",mode="rb")
        archive=out/"guest-reports.tar.gz"
        with archive.open("xb") as f:
            while True:
                block=ch.call("guest-file-read",handle=h,count=64000)
                b=base64.b64decode(block.get("buf-b64",""),validate=True)
                n+=len(b)
                if n>MAX_REPORT or (not b and not block["eof"]): raise ValueError("Invalid receipt length")
                f.write(b)
                if block["eof"]: break
    finally:
        if h is not None:
            try: ch.call("guest-file-close",handle=h)
            finally: ch.close()
        else: ch.close()
    paths=[]; used=set(); total=0
    with tarfile.open(archive,mode="r:gz") as t:
        for i,m in enumerate(t):
            p=Path(m.name)
            if i>=6000 or not m.isfile() or p.is_absolute() or ".." in p.parts or p in used or not p.name:
                raise ValueError("Invalid receipt path")
            total+=m.size
            if total>MAX_REPORT: raise ValueError("Too many receipt bytes")
            used.add(p); to=out/"guest"/p
            to.parent.mkdir(exist_ok=True,parents=True)
            with to.open("xb") as dst, t.extractfile(m) as source:
                shutil.copyfileobj(source,dst)
            paths.append(str(p))
    return paths

def verified_normal(normal, proto, provenance, role, mod):
    sha,tree=REFS[role]
    xs=normal.get("samples",[])
    return (provenance.get("role")==role and provenance.get("iso")==ISO_SHA and
            normal.get("sha")==provenance.get("sha")==sha and normal.get("tree")==provenance.get("tree")==tree and
            len(str(provenance.get("stage","")))==64 and normal.get("stageArchiveSha256")==provenance["stage"] and
            isinstance(proto,list) and len(proto)==2 and all(type(n) is int and n>=0 for n in proto) and
            len(xs)==2 and all(type(x.get("pid")) is int and x["pid"]>1 and x.get("path")=="/run/pr114/stage-"+sha and
                              x.get("stockResponded") is False and mod.live_reply(0,json.dumps(x.get("normalIpc"))) for x in xs) and
            xs[0]["pid"]==xs[1]["pid"])

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--role",choices=list(REFS),required=True)
    for k in ("iso","repo","out"):
        parser.add_argument("--"+k,required=True,type=Path)
    parser.add_argument("--assets",type=Path)
    parser.add_argument("--checks",type=Path)
    a=parser.parse_args()
    a.repo=a.repo.resolve(); a.iso=a.iso.resolve(); a.out=a.out.resolve()
    # Restrict actual VM launches to the explicitly delegated ephemeral, repo-specific runner.
    if not (os.environ.get("GITHUB_ACTIONS")=="true" and os.environ.get("GITHUB_REPOSITORY")=="maxxxbond/pentad"):
        raise RuntimeError("Run on the dedicated GitHub Actions runner only")
    a.out.mkdir(parents=True,exist_ok=True)
    if any(a.out.iterdir()): raise RuntimeError("Nonempty result directory")
    status={"role":a.role,"sha":REFS[a.role][0],"pass":False,"scope":"normal-mode-only" if a.checks is None else "normal-mode-plus-supplied-native-checks","phase":"payload"}
    def stop_signal(sig,frame):
        raise SystemExit(128+sig)
    signal.signal(signal.SIGTERM,stop_signal)
    try:
        with tempfile.TemporaryDirectory(prefix="pr114-") as tmp:
            t=Path(tmp); payload,helper=prep(a,t); mod=origin(helper)
            qga=t/"qga.sock"; qmp=t/"qmp.sock"
            command=["qemu-system-x86_64","-m","4096","-smp","2","-boot","order=d",
                     "-drive",f"file={a.iso},media=cdrom,if=ide,index=2,readonly=on",
                     "-drive",f"file={payload},media=cdrom,if=ide,index=3,readonly=on",
                     "-device","virtio-vga","-display","none","-nic","none","-no-reboot",
                     "-qmp",f"unix:{qmp},server=on,wait=off","-chardev",f"socket,path={qga},server=on,wait=off,id=ga",
                     "-device","virtio-serial","-device","virtserialport,chardev=ga,name=org.qemu.guest_agent.0",
                     "-serial",f"file:{a.out/'guest-serial.log'}"]
            if os.access("/dev/kvm",os.R_OK|os.W_OK): command[1:1]=["-enable-kvm","-cpu","host"]; status["accelerator"]="kvm"
            else: status["accelerator"]="tcg"
            with (a.out/"qemu.log").open("xb") as log:
                vm=subprocess.Popen(command,stdin=subprocess.DEVNULL,stdout=log,stderr=subprocess.STDOUT)
                try:
                    status["phase"]="stock-release-boot"
                    state,booted,ready=mod.wait_session(vm,qga,time.monotonic()+660)
                    status["stockControl"]=state
                    if not (booted and ready and mod.guest_package_version(qga)=="0.4.0"):
                        raise RuntimeError("Unchanged release image failed to reach normal-mode control")
                    status["phase"]="payload-verification"
                    rc,out,err=mod.guest_run(qga,SETUP,150)
                    (a.out/"setup.log").write_text(out+err)
                    if rc: raise RuntimeError(f"Payload setup failed, exit {rc}")
                    status["phase"]="staged-runtime-and-checks"
                    job="runuser -u liveuser -- env -i HOME=/run/pr114/home PATH=/usr/bin:/bin LANG=C.UTF-8 /usr/bin/timeout -k 5 2180 python3 -B /run/pr114/guest-session.py >/run/pr114/reports/driver.log 2>&1"
                    rc,_,err=mod.guest_run(qga,job,2210)
                    status["checksExit"]=rc
                    status["receiptFiles"]=len(collect(mod,qga,a.out))
                    if rc:
                        raise RuntimeError(f"Guest gate exit {rc}, see guest/driver.log: {err[:240]}")
                    normal=json.loads((a.out/"guest/normal.json").read_text())
                    proto=json.loads((a.out/"guest/protocol.json").read_text())
                    provenance=json.loads((a.out/"provenance.json").read_text())
                    if not verified_normal(normal,proto,provenance,a.role,mod):
                        raise RuntimeError("Staged IPC provenance evidence mismatch")
                    if a.checks:
                        evidence=json.loads((a.out/"guest/checks/summary.json").read_text())
                        if evidence.get("role")!=a.role or evidence.get("gates")!={"lint":"pass","fixtures":"pass"}:
                            raise RuntimeError("Missing or incomplete native coverage")
                    status["pass"]=True
                    status["phase"]="complete"
                finally:
                    mod.stop_vm(vm)
    finally:
        (a.out/"vm-summary.json").write_text(json.dumps(status,indent=2)+"\n")
        print(json.dumps(status,sort_keys=True),flush=True)
    return 0
if __name__=="__main__":
    sys.exit(main())
