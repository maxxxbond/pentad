"""Normal-mode smoke inside a disposable, offline, release-image VM, never on a host."""
import ctypes
import json
import os
import pathlib
import pwd
import re
import shutil
import signal
import subprocess
import sys
import time

R = pathlib.Path("/run/pr114")
S = R / "source"
REPORT = R / "reports"
STOCK = "/usr/share/pentad/quickshell"

def run(args, env, timeout=10):
    return subprocess.run(list(map(str, args)), env=env, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                          timeout=timeout, errors="replace")

def check(reply):
    if reply.returncode != 0:
        return False
    try:
        p = json.loads(reply.stdout)
        return isinstance(p, dict) and p.get("ok") is True and p.get("apiVersion") == "1" and p.get("preview") is False and p.get("safeMode") is False
    except (ValueError, RecursionError):
        return False

def ping(env, path):
    return run([S/"scripts/pentad", "ping", "--path", path], env, 7)

def session_env():
    # The private payload mount, live user and QEMU virtio guest channel are explicit guards.
    if not (pathlib.Path("/dev/virtio-ports/org.qemu.guest_agent.0").exists() and
            os.path.ismount("/run/pr114-media") and os.getuid() == pwd.getpwnam("liveuser").pw_uid
            and os.getuid() != 0):
        raise RuntimeError("Not the disposable Live ISO guest/user")
    xdg = pathlib.Path("/run/user") / str(os.getuid())
    # Find *the known stock shell process*, not an unrelated Wayland socket.
    for p in pathlib.Path("/proc").glob("[0-9]*"):
        try:
            if p.stat().st_uid != os.getuid() or pathlib.Path(os.readlink(p/"exe")).name not in ("qs","quickshell"):
                continue
            args = (p/"cmdline").read_bytes().split(b"\0")
            if b"--path" not in args or args[args.index(b"--path")+1] not in (os.fsencode(STOCK),os.fsencode(STOCK+"/shell.qml")):
                continue
            # Export only the private guest's display, session bus and compositor identity.
            allowed = {b"WAYLAND_DISPLAY", b"HYPRLAND_INSTANCE_SIGNATURE", b"DBUS_SESSION_BUS_ADDRESS"}
            val = {}
            for entry in (p/"environ").read_bytes().split(b"\0"):
                k, sep, v = entry.partition(b"=")
                if sep and k in allowed:
                    val[os.fsdecode(k)] = os.fsdecode(v)
            display = val["WAYLAND_DISPLAY"]
            if not (xdg/display).resolve().is_relative_to(xdg) or not (xdg/display).is_socket():
                continue
            bus = val.get("DBUS_SESSION_BUS_ADDRESS", "unix:path="+str(xdg/"bus"))
            if not bus.startswith("unix:path="+str(xdg)+"/") or not (xdg/"bus").is_socket():
                continue
            home = R/"home"
            env = dict(PATH=str(R/"assets")+":/usr/bin:/bin", HOME=str(home), USER="liveuser",
                       XDG_RUNTIME_DIR=str(xdg), LANG="C.UTF-8", LC_ALL="C.UTF-8", QT_QPA_PLATFORM="wayland",
                       XDG_SESSION_TYPE="wayland", XDG_CURRENT_DESKTOP="Hyprland", WAYLAND_DISPLAY=display,
                       DBUS_SESSION_BUS_ADDRESS=bus, PENTAD_NO_RESTART="1", QS_DISABLE_CRASH_HANDLER="1")
            if val.get("HYPRLAND_INSTANCE_SIGNATURE"):
                env["HYPRLAND_INSTANCE_SIGNATURE"] = val["HYPRLAND_INSTANCE_SIGNATURE"]
            for key,sub in (("XDG_CONFIG_HOME","config"),("XDG_CACHE_HOME","cache"),("XDG_STATE_HOME","state"),("XDG_DATA_HOME","data")):
                (home/sub).mkdir(mode=0o700,parents=True,exist_ok=True)
                env[key]=str(home/sub)
            return env
        except (OSError, KeyError, IndexError):
            continue
    raise RuntimeError("Could not identify the release shell in its private guest session")

def wayland_probe():
    lib = ctypes.CDLL("libwayland-client.so.0")
    lib.wl_display_connect.argtypes = [ctypes.c_char_p]
    lib.wl_display_connect.restype = ctypes.c_void_p
    lib.wl_display_roundtrip.argtypes = [ctypes.c_void_p]
    lib.wl_display_roundtrip.restype = ctypes.c_int
    lib.wl_display_disconnect.argtypes = [ctypes.c_void_p]
    if lib.wl_display_connect(b"/run/pr114/nonexistent-display"):
        raise RuntimeError("Missing-path control unexpectedly connected")
    handle = lib.wl_display_connect(None)
    if not handle:
        raise RuntimeError("The isolated display is not accepting clients")
    try:
        vals = [lib.wl_display_roundtrip(handle) for _ in range(2)]
        if min(vals) < 0:
            raise RuntimeError("Wayland roundtrip failed")
        print(json.dumps(vals))
    finally:
        lib.wl_display_disconnect(handle)

def receipts(name,value):
    (REPORT/name).write_text(json.dumps(value,indent=2)+"\n")

def main():
    meta=json.loads((R/"manifest.json").read_text())
    target=R/("stage-"+meta["sha"])
    stage=str(target)
    env=session_env()
    # Restrict the normal shell to a new disposable home but the real guest display. No host paths,
    # credentials, networking, writable disks, clipboard or device passthrough are attached.
    proto=run([sys.executable,__file__,"probe"],env,10)
    if proto.returncode:
        raise RuntimeError(f"Native Wayland handshake failed: {proto.stderr[-1200:]}")
    receipts("protocol.json",json.loads(proto.stdout))
    versions=run(["pacman","-Q","pentad","pentad-quickshell","qt6-base","qt6-declarative","hyprland"],env)
    qsver=run(["qs","--version"],env)
    qs_version=(qsver.stdout+qsver.stderr).strip()
    receipts("versions.json",{"packages":versions.stdout.splitlines(),"qs":qs_version})
    packages={row.split()[0]:row.split()[1] for row in versions.stdout.splitlines() if len(row.split())==2}
    if versions.returncode or qsver.returncode or len(packages)!=5 or not re.search(r"(?<![0-9.])0\.3\.2(?![0-9.])",qs_version):
        raise RuntimeError("Could not verify the guest's complete package set and Quickshell 0.3.2")
    if not check(ping(env, STOCK)):
        raise RuntimeError("Stock guest normal-mode control did not respond")
    if check(ping(env, stage)):
        raise RuntimeError("Exact-stage negative control returned a live shell before starting it")
    stop=run(["/usr/bin/pentad","stop","--path",STOCK],env,20)
    if stop.returncode or check(ping(env,STOCK)):
        raise RuntimeError("Bundled shell failed to stop in the VM")
    for p in (target/"shell.qml",target/"builtin-registry.json"):
        if not p.is_file():
            raise RuntimeError(f"Missing staged runtime {p.name}")
    marks=[]
    with (REPORT/"stage-shell.log").open("w") as log:
        proc=subprocess.Popen([str(S/"scripts/pentad"),"start","--path",stage],env=env,
                              stdin=subprocess.DEVNULL,stdout=log,stderr=subprocess.STDOUT,start_new_session=True)
        try:
            end=time.monotonic()+70
            while proc.poll() is None and time.monotonic()<end:
                try:
                    reply=ping(env,stage)
                    if check(reply):
                        break
                except subprocess.TimeoutExpired:
                    pass
                time.sleep(1)
            else:
                raise RuntimeError(f"Staged shell failed to become ready (rc={proc.poll()})")
            for i in range(2):
                if i: time.sleep(8)
                args=pathlib.Path(f"/proc/{proc.pid}/cmdline").read_bytes().split(b"\0")
                exe=pathlib.Path(os.readlink(f"/proc/{proc.pid}/exe")).name
                if proc.poll() is not None or exe not in ("qs","quickshell") or b"--path" not in args or args[args.index(b"--path")+1]!=os.fsencode(stage):
                    raise RuntimeError("Running process is not Quickshell with the exact staged path")
                reply=ping(env,stage)
                if not check(reply) or check(ping(env,STOCK)):
                    raise RuntimeError("Normal-mode staged IPC or packaged negative control failed")
                marks.append({"normalIpc":json.loads(reply.stdout),"pid":proc.pid,"exe":exe,"path":stage,"stockResponded":False})
            receipts("normal.json",{"sha":meta["sha"],"tree":meta["tree"],"stageArchiveSha256":meta["stage"],"samples":marks})
            # A frame is optional and is never substituted for IPC assertions.
            if shutil.which("grim",path=env["PATH"]):
                try:
                    run(["grim",str(REPORT/"normal-session.png")],env,10)
                except subprocess.TimeoutExpired:
                    pass
        finally:
            if proc.poll() is None:
                os.killpg(proc.pid,signal.SIGTERM)
                try: proc.wait(timeout=6)
                except subprocess.TimeoutExpired:
                    os.killpg(proc.pid,signal.SIGKILL)
                    proc.wait(timeout=3)
    lines=(REPORT/"stage-shell.log").read_text(errors="replace").splitlines()
    # Do not throw away baseline diagnostics simply because the IPC exchange succeeded.
    # Keep raw stderr and a stable, machine-comparable list of normalized messages.
    markers=re.compile(r"\b(?:WARN(?:ING)?|ERROR|CRITICAL|FATAL|TypeError|ReferenceError|SyntaxError)\b|Binding loop|Cannot assign|Unable to assign|Failed to load|Cannot load",re.I)
    diags=[line.replace(stage,"<stage>").replace(str(S),"<source>") for line in lines if markers.search(line)]
    receipts("runtime-diagnostics.json",{"lineCount":len(lines),"diagnosticCount":len(diags),"diagnostics":diags})
    if check(ping(env,stage)):
        raise RuntimeError("Staged shell is still running after cleanup")
    checks=R/"native-checks.py"
    if checks.exists():
        # The project's per-scenario runner creates private KWin and a separate user bus. Do not
        # hand the supplemental tests the normal shell's display/IPC or the guest's session bus.
        extra=dict(env)
        for k in ("WAYLAND_DISPLAY","HYPRLAND_INSTANCE_SIGNATURE","DBUS_SESSION_BUS_ADDRESS","QT_QPA_PLATFORM"):
            extra.pop(k,None)
        extra["DBUS_SESSION_BUS_ADDRESS"]="unix:path=/run/pr114/unused-session"
        extra["DBUS_SYSTEM_BUS_ADDRESS"]="unix:path=/run/pr114/unused-system"
        pr=REPORT/"checks"; pr.mkdir(exist_ok=True)
        code=subprocess.run([sys.executable,str(checks),meta["role"],str(S),str(pr)],env=extra,
                            stdin=subprocess.DEVNULL,timeout=2000).returncode
        return code
    return 0
if __name__=="__main__":
    if sys.argv[1:]==["probe"]:
        wayland_probe()
    else:
        sys.exit(main())
