#!/usr/bin/env python3
"""PR 114: fail-closed native checks inside an isolated disposable Linux guest."""
import argparse
import collections
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

# Digest of relative QML paths/content and the two unmodified fixture runners.
PINS = {
    "base": (596, "ccee56ece25ab8ccf4dd6b1b373f651b74909e9c8c32c317fb7109414ea5a8fe"),
    "candidate": (598, "1725422bedd298c548a1273d024e7946815435559b041580ae37b9491ee6dd7c"),
}
REPLAY_ASSERTIONS = {
    "a failed copy allows retry without changing the other row",
    "only the current receipt is confirmed, in place",
    "real GIF plays both frames without retaining the static source",
    "switching from GIF to a literal local PNG stops playback and clears its source",
}
FIXTURE_ASSERTIONS = {
    "runtime": {"shared-container-and-ipc","production-navigation-host-opens-through-validated-ipc","built-in-clock-contract"},
    "popups": {"left-popup-anchor-stays-onscreen-during-slide","right-popup-anchor-stays-onscreen-during-slide","input-mask-tracks-moving-content","output-disposal-closes-popup"},
    "notification-popup": {"initial-popup-window-visible","removed-output-reroutes-once","open-cards-follow-a-style-change"},
}
FMT_PATHS = (
    "components/AttachedPopover.qml", "features/gamecapture/CaptureCopyButton.qml",
    "features/gamecapture/ClipEditor.qml", "features/gamecapture/ClipExports.qml",
    "features/gamecapture/PictureViewer.qml", "features/notifications/NotificationCard.qml",
    "services/InstantReplay.qml", "tests/notification-popup.qml", "tests/replay-copy.qml",
)

def digest(src, files):
    x = hashlib.sha256()
    for p in [*files, src / "scripts/test-quickshell-headless.mjs", src / "scripts/test-quickshell.mjs"]:
        x.update(p.relative_to(src).as_posix().encode() + b"\0" + hashlib.sha256(p.read_bytes()).digest())
    return x.hexdigest()

def one(cmd, cwd, env, seconds, stdout=subprocess.PIPE):
    p = subprocess.Popen([str(x) for x in cmd], cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                         stdout=stdout, stderr=subprocess.PIPE, start_new_session=True)
    try:
        try:
            out, err = p.communicate(timeout=seconds)
            rc = p.returncode
        except subprocess.TimeoutExpired:
            os.killpg(p.pid, signal.SIGKILL)
            out, err = p.communicate(timeout=10)
            rc = 124
    finally:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    return rc, (out or b"").decode(errors="replace"), (err or b"").decode(errors="replace")

def measure_lint(src, out, env, temp, files, summary):
    qmake = shutil.which("qmake6", path=env["PATH"])
    if not qmake:
        raise RuntimeError("qmake6 missing; cannot establish real kit")
    def query(k):
        rc, val, err = one([qmake, "-query", k], src, env, 10)
        if rc or not val.strip():
            raise RuntimeError(f"qmake6 -query {k} failed: {err[:250]}")
        return val.strip()

    qt = query("QT_VERSION")
    qtq = Path(query("QT_INSTALL_QML"))
    qtbin = Path(query("QT_INSTALL_BINS"))
    qlint = qtbin / "qmllint"
    qformat = qtbin / "qmlformat"
    summary["qt"] = qt
    modules = sorted({s for p in files for s in re.findall(r"^import\s+(Quickshell(?:\.\w+)*)\b", p.read_text(), re.M)})
    unresolved_metadata = []
    for m in modules:
        folder = qtq.joinpath(*m.split("."))
        qd = folder / "qmldir"
        if not qd.is_file():
            unresolved_metadata.append(m + ": missing qmldir")
            continue
        qtdeps = re.findall(r"^\s*typeinfo\s+(\S+)", qd.read_text(), flags=re.M)
        if not qtdeps or not all((folder / f).is_file() and (folder / f).stat().st_size for f in qtdeps):
            unresolved_metadata.append(m + ": missing declared qmltypes")
    summary["qml_metadata"] = {"path": str(qtq), "checked": modules, "missing": unresolved_metadata}
    for exe in (qlint, qformat):
        rc, o, e = one([exe, "--version"], src, env, 10)
        if rc or not re.search(r"\b" + re.escape(qt) + r"\b", o + e):
            raise RuntimeError(f"{exe.name} version does not match Qt {qt}: {(o+e)[:240]}")
    # Quickshell exposes the actual config root under qs.*; do not generate fake modules.
    imports = temp / "imports"
    imports.mkdir()
    (imports / "qs").symlink_to(src / "quickshell", target_is_directory=True)
    formats = []
    for rel in FMT_PATHS:
        f = src / "quickshell" / rel
        if not f.exists():
            continue
        rc, _, err = one([qformat, f], src, env, 25, stdout=subprocess.DEVNULL)
        if rc:
            formats.append([rel, rc, err[:250]])
    summary["qmlformat"] = {"failed": formats, "scope": "all changed QML paths present on this ref"}
    by_level = collections.Counter()
    by_id = collections.Counter()
    processed = 0
    broken_batches = []
    full = out / "lint.jsonl.gz"
    deadline = time.monotonic() + 540
    with gzip.open(full, "wt", encoding="utf-8", compresslevel=5) as stream:
        for index in range(0, len(files), 12):
            batch = files[index:index + 12]
            remaining = int(deadline - time.monotonic())
            if remaining <= 0:
                broken_batches.append([index, "total deadline exceeded"])
                break
            rc, raw, err = one([qlint, "--ignore-settings", "-I", qtq, "-I", imports,
                                "--json", "-", *batch], src, env, min(55, remaining))
            try:
                result = json.loads(raw)["files"]
                if {Path(row["filename"]).resolve() for row in result} != set(batch) or len(result) != len(batch):
                    raise ValueError("qmllint did not return every requested file exactly once")
                for row in result:
                    rel = str(Path(row["filename"]).resolve().relative_to(src))
                    warnings = row["warnings"]
                    if not isinstance(warnings, list):
                        raise ValueError("invalid Qt diagnostic list")
                    for w in warnings:
                        by_level[w["type"]] += 1
                        by_id[w.get("id","unknown")] += 1
                        stream.write(json.dumps([rel,w["type"],w.get("id","unknown"),w.get("line",0),
                                                 w.get("column",0),w["message"]], ensure_ascii=False) + "\n")
                    if row.get("success") is not True and not any(w["type"] in ("error","warning","critical","fatal") for w in warnings):
                        raise ValueError("per-file failure without primary warning/error: " + rel)
                    processed += 1
                if rc not in (0, 255, 1) or (rc and not any(w["type"] in ("warning","error","critical","fatal") for row in result for w in row["warnings"])):
                    broken_batches.append([index, f"qmllint rc={rc}", err[:300]])
            except (ValueError, KeyError, TypeError) as err2:
                broken_batches.append([index, f"qmllint rc={rc}: {err2}", err[:300]])
                if rc == 124:
                    break
    summary["lint"] = {
        "scope": "all tracked shell and shell-fixture QML; excludes non-shell installer, templates and SDK examples",
        "expected": len(files), "files_reported": processed, "diagnostics_by_severity": dict(by_level),
        "diagnostics_by_id": dict(by_id), "incomplete_batches": broken_batches,
        "new_or_existing_not_determined_per_ref": True,
    }
    return (len(files) == processed and not broken_batches and not formats and not unresolved_metadata
            and all(level in ("info","debug") or not n for level,n in by_level.items()))

def fixtures(role, src, out, env, summary):
    needed = ["node","qs","kwin_wayland","dbus-run-session","fc-match","fc-cache"]
    absent = [x for x in needed if not shutil.which(x, path=env["PATH"])]
    if absent:
        raise RuntimeError("missing fixture dependencies: " + ", ".join(absent))
    rc, version, err = one(["qs","--version"], src, env, 8)
    if rc or not re.search(r"\b0\.3\.2\b", version + err):
        raise RuntimeError("expected packaged Quickshell 0.3.2")
    rc, abi_out, abi_err = one(["qs","--private-check-compat"], src, env, 8)
    if rc or "COMPATIBILITY WARNING" in (abi_out + abi_err):
        raise RuntimeError("Quickshell/Qt ABI preflight failed: " + (abi_out + abi_err)[-400:])
    summary["quickshell"] = {"version":(version + err).strip()[:450],"abi_check":"passed"}
    rc, _, _ = one(["node","--input-type=module","-e","import {crc32} from 'node:zlib';if (typeof crc32 !== 'function') process.exit(1)"], src, env, 8)
    if rc:
        raise RuntimeError("Node lacks node:zlib crc32 (use Node 22+)")
    items = [("runtime", [], False),("popups", [], False),("notification-popup", [], False),
             ("popups",["--appearance","light","--scale","1.25"], False)]
    if role == "candidate":
        items += [("replay-copy", [], False),("replay-copy", [], True)]
    else:
        summary["replay_copy"] = "not applicable: fixture absent on base, not credited as passing"
    table = []
    summary["fixtures"] = table
    for scenario, args, missing in items:
        label = scenario + ("-requested-light125" if args else "") + ("-missing-control" if missing else "")
        report = out / (label + ".json")
        local_env = dict(env)
        if missing:
            local_env["PENTAD_REPLAY_MISSING_CONTROL"] = "1"
        rc, output, errors = one(["node", src / "scripts/test-quickshell-headless.mjs","--scenario",scenario,
                                  "--report",report,*args], src, local_env, 85)
        try:
            data = json.loads(report.read_text())
            checks = data["checks"]
            passed = {x["name"] for x in checks if x.get("status") == "pass"}
            good = (not rc and data["scenario"] == scenario and data["status"] == "pass"
                    and data["environment"].get("displayKind") == "private-virtual"
                    and checks and all(x.get("status") == "pass" for x in checks))
            required = FIXTURE_ASSERTIONS.get(scenario,set())
            if role == "candidate" and scenario == "notification-popup":
                required = required | {"literal-local-icon-and-thumbnail","malformed-local-media-clears-the-previous-images","notification-ingress-clips-the-surrogate"}
            good = good and required.issubset(passed)
            if scenario == "replay-copy":
                good = good and REPLAY_ASSERTIONS.issubset(passed) and len(checks) >= (16 if missing else 14)
                if missing:
                    good = good and "a readable capture recovers after a missing file" in passed
            table.append({"name":label,"ok":bool(good),"rc":rc,"assertions":len(checks)})
        except (OSError,ValueError,TypeError,KeyError) as error:
            table.append({"name":label,"ok":False,"rc":rc,"diagnosis":str(error)[:250],
                          "output":(output + errors)[-900:]})
        if rc and scenario == "runtime":
            # Other fixtures share this supervisor and compositor; don't turn missing IPC into many timeouts.
            break
    return len(items) == len(table) and all(t["ok"] for t in table)

def contrast(base, head):
    data = {}
    groups = {}
    for name, folder in (("base",base),("candidate",head)):
        row = json.loads((folder/"summary.json").read_text())
        if row.get("role") != name:
            raise ValueError(f"{name}: wrong role")
        counts = collections.Counter()
        lint = row.get("lint",{})
        complete = (lint.get("files_reported") == lint.get("expected") == PINS[name][0]
                    and not lint.get("incomplete_batches") and not row.get("qml_metadata",{}).get("missing")
                    and not row.get("qmlformat",{}).get("failed") and row.get("qt")
                    and (folder/"lint.jsonl.gz").is_file())
        if complete:
            with gzip.open(folder/"lint.jsonl.gz","rt", encoding="utf-8") as file:
                for line in file:
                    path, sev, code, _, _, msg = json.loads(line)
                    if sev not in ("info","debug"):
                        # Both sides use /run/pr114/source; qt may name the private import symlink.
                        msg = re.sub(r"/tmp/pr114-native-[\w-]+/", "<private>/", msg)
                        counts[(path,sev,code,msg)] += 1
        data[name] = {"qt":row.get("qt"),"strict_gates":row["gates"],
                      "full_lint_with_resolved_metadata":bool(complete),
                      "diagnostics_by_severity":lint.get("diagnostics_by_severity")}
        groups[name] = counts
    ok = all(r["full_lint_with_resolved_metadata"] for r in data.values()) and data["base"]["qt"] == data["candidate"]["qt"]
    result = {"refs":data, "lint_comparable":ok,
              "signature":"same file, severity, diagnostic ID and message (not just count); ignores line shifts"}
    if ok:
        a, b = groups["base"], groups["candidate"]
        added, removed = b-a, a-b
        result.update({"same_signature_count":sum((a&b).values()),"new_count":sum(added.values()),
                       "resolved_count":sum(removed.values()),
                       "examples_new":[[*key,n] for key,n in added.most_common(15)]})
    result["both_strict_checks_pass"] = bool(ok and all(r["strict_gates"] == {"lint":"pass","fixtures":"pass"} for r in data.values()))
    print(json.dumps(result, indent=2))
    return 0 if result["both_strict_checks_pass"] else 1

def main():
    if len(sys.argv) == 4 and sys.argv[1] == "--compare":
        return contrast(Path(sys.argv[2]), Path(sys.argv[3]))
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("role",choices=PINS)
    parser.add_argument("source",type=Path)
    parser.add_argument("output",type=Path)
    args = parser.parse_args()
    src, out = args.source.resolve(), args.output.resolve()
    root = Path("/run/pr114")
    if os.geteuid() == 0 or root not in src.parents or root not in out.parents or src in out.parents or out in src.parents or src == out:
        raise SystemExit("refusing to run outside an unprivileged disposable /run/pr114 test tree")
    out.mkdir(mode=0o700,parents=True,exist_ok=True)
    if any(out.iterdir()):
        raise SystemExit("use a new empty evidence directory")
    files = sorted((src/"quickshell").rglob("*.qml"))
    if (len(files),digest(src,files)) != PINS[args.role]:
        raise SystemExit("QML source and test runner identity differ from the pinned revision")
    summary = {"role":args.role,"qml_inventory":len(files),"gates":{},"conformance":False}
    with tempfile.TemporaryDirectory(prefix="pr114-native-") as work:
        temp = Path(work)
        n = shutil.which("node")
        path = ((str(Path(n).resolve().parent) + ":") if n else "") + "/usr/bin:/bin"
        home = temp/"home"
        home.mkdir()
        state = temp/"runtime"
        state.mkdir(mode=0o700)
        env = {"HOME":str(home),"PATH":path,"TMPDIR":str(temp),"XDG_RUNTIME_DIR":str(state),
               "DBUS_SYSTEM_BUS_ADDRESS":"unix:path="+str(temp/"no-system-bus"),
               "LANG":"C.UTF-8","LC_ALL":"C.UTF-8","TZ":"UTC","QT_QPA_PLATFORM":"offscreen"}
        def persist():
            (out/"summary.json").write_text(json.dumps(summary,indent=2)+"\n")
        for name, runner in [("lint",lambda:measure_lint(src,out,env,temp,files,summary)),
                             ("fixtures",lambda:fixtures(args.role,src,out,env,summary))]:
            try:
                summary["gates"][name] = "pass" if runner() else "fail"
            except (OSError, RuntimeError, subprocess.SubprocessError) as e:
                summary["gates"][name] = "blocked"
                summary[name+"_blocker"] = str(e)[:800]
            persist()
        summary["conformance"] = all(x == "pass" for x in summary["gates"].values())
        persist()
    print(json.dumps({k:summary[k] for k in ("role","gates","conformance")}),flush=True)
    return 0 if summary["conformance"] else 1

if __name__ == "__main__":
    sys.exit(main())
