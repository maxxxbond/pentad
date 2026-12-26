#!/usr/bin/env python3
"""Catalog requests: bounded index refresh, pinned inspection and managed data packages.

One JSON request on stdin, one reply on stdout. No startup or background operations.
The QML caller validates widget manifests with the registry validator before consent.
"""
from __future__ import annotations

import hashlib
import fcntl
import json
import os
import re
import shutil
import signal
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parent))
import pentad_widgets as widgets
import pentad_game_adapters as adapters

URL = "https://raw.githubusercontent.com/maxxxbond/pentad/main/packages/catalog/v1/index.json"
MAX_INDEX = 512 * 1024
BUNDLE = Path(__file__).resolve().parent.parent / "packages/catalog/v1/index.json"
KINDS = ("widget", "adapter", "theme", "translation")
LOOK = ("appearance", "accent", "palette", "fontFamily", "motionStyle")
CODE = re.compile(r"[a-z]{2,3}(?:[_-][A-Za-z0-9]{2,8})*")
PLURALS = {"one-other", "zero-one-other", "east-slavic", "west-slavic", "polish", "none"}
Error = widgets.WidgetError


def clean(value, limit):
    return isinstance(value, str) and 0 < len(value) <= limit and value.strip() == value and not re.search(
        r"[\x00-\x1f\x7f-\x9f<>\u202a-\u202e\u2066-\u2069\ud800-\udfff]", value)


def valid_path(value):
    return value == "" or isinstance(value, str) and len(value) <= 240 and all(
        re.fullmatch(r"[A-Za-z0-9._-]+", part) and part not in (".", "..", ".git") for part in value.split("/"))


def valid_entry(entry, allow_placeholder=False):
    if not isinstance(entry, dict) or set(entry) - {"id", "kind", "name", "summary", "author", "url", "path", "commit", "license", "minPentad", "spotlight", "icon"}:
        return False
    return bool(clean(entry.get("id"), 100) and (CODE if entry.get("kind") == "translation" else widgets.ID_PATTERN).fullmatch(entry["id"])
                and entry.get("kind") in KINDS and clean(entry.get("name"), 64)
                and clean(entry.get("summary"), 180) and clean(entry.get("author"), 80)
                and isinstance(entry.get("url"), str) and len(entry["url"]) <= 500
                and re.fullmatch(r"https://[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?/[A-Za-z0-9._-]+(?:/[A-Za-z0-9._-]+)*", entry["url"])
                and all(part not in (".", "..") for part in entry["url"].split("/")[3:])
                and valid_path(entry.get("path")) and isinstance(entry.get("commit"), str)
                and re.fullmatch(r"[a-f0-9]{40}", entry["commit"])
                and (allow_placeholder or entry["commit"] != "0" * 40)
                and isinstance(entry.get("license"), str) and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.+-]{0,79}", entry["license"])
                and ("minPentad" not in entry or isinstance(entry["minPentad"], str) and len(entry["minPentad"]) <= 32 and re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", entry["minPentad"]))
                and isinstance(entry.get("spotlight"), bool) and (not entry["spotlight"] or entry["kind"] == "widget")
                and ("icon" not in entry or isinstance(entry["icon"], str) and re.fullmatch(r"[a-z0-9-]{1,64}", entry["icon"]))
                and (entry["kind"] != "translation" or CODE.fullmatch(entry["id"])))


def parse_index(raw):
    if len(raw) > MAX_INDEX:
        raise Error("too-large")
    try:
        value = json.loads(raw)
    except (ValueError, UnicodeError, RecursionError):
        raise Error("invalid-index") from None
    if not isinstance(value, dict) or set(value) != {"schemaVersion", "entries"} or type(value.get("schemaVersion")) is not int \
            or value["schemaVersion"] != 1 or not isinstance(value.get("entries"), list) or len(value["entries"]) > 1000:
        raise Error("unsupported-index")
    seen, entries = set(), []
    for entry in value["entries"]:
        if valid_entry(entry, allow_placeholder=True) and entry["id"] not in seen:
            entries.append(entry)
            seen.add(entry["id"])
    return {"schemaVersion": 1, "entries": entries}


def read_json(path, limit=MAX_INDEX):
    if path.is_symlink():
        raise Error("symlink")
    with path.open("rb") as handle:
        raw = handle.read(limit + 1)
    if len(raw) > limit:
        raise Error("too-large")
    return json.loads(raw)


def atomic_json(path, value):
    # Reject redirected user/cache folders, including ancestors.
    if any(part.is_symlink() for part in [path, *path.parents]):
        raise Error("symlink")
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, name = tempfile.mkstemp(prefix=".catalog-", dir=path.parent)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            json.dump(value, handle, ensure_ascii=False, indent=2)
            handle.write("\n")
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        raise Error("offline")


def fetch_index():
    request = urllib.request.Request(URL, headers={"Accept": "application/json"})
    with urllib.request.build_opener(NoRedirect).open(request, timeout=15) as response:
        return response.read(MAX_INDEX + 1)


def refresh(request, env=os.environ, fetcher=fetch_index, now=time.time, bundle=BUNDLE):
    folder = widgets.cache_home(env) / "pentad/catalog"
    reject_links(folder / "refresh.lock")
    folder.mkdir(parents=True, exist_ok=True)
    with (folder / "refresh.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return refresh_locked(env, fetcher, now, bundle, allow_fetch=False)
        return refresh_locked(env, fetcher, now, bundle)


def refresh_locked(env, fetcher, now, bundle, allow_fetch=True):
    folder = widgets.cache_home(env) / "pentad/catalog"
    cached, state = folder / "index.json", folder / "refresh.json"
    best, stamp = {"schemaVersion": 1, "entries": []}, -1
    for path in (bundle, cached):
        try:
            if path.is_symlink() or path.stat().st_size > MAX_INDEX:
                continue
            parsed = parse_index(path.read_bytes())
            if path.stat().st_mtime >= stamp:
                best, stamp = parsed, path.stat().st_mtime
        except (OSError, Error):
            pass
    try:
        previous = read_json(state)
    except (OSError, ValueError, Error):
        previous = {}
    at = now()
    if not isinstance(previous, dict):
        previous = {}
    last = previous.get("checkedAt", 0)
    if not isinstance(last, (int, float)):
        last = 0
    offline = bool(previous.get("offline", False))
    if allow_fetch and (at - last >= 3600 or at < last):
        # Record failed attempts too, so reopening never hammers an unavailable server.
        atomic_json(state, {"checkedAt": at, "offline": True})
        try:
            best = parse_index(fetcher())
            atomic_json(cached, best)
            offline = False
        except (OSError, ValueError, Error):
            offline = True
        atomic_json(state, {"checkedAt": at, "offline": offline})
    return {"ok": True, "entries": best["entries"], "offline": offline}


def validate_theme(value):
    if not isinstance(value, dict) or set(value) != {"schemaVersion", "id", "name", "theme"} or type(value["schemaVersion"]) is not int or value["schemaVersion"] != 1 \
            or not clean(value["name"], 64) or not isinstance(value["id"], str) or not widgets.ID_PATTERN.fullmatch(value["id"]) \
            or not isinstance(value["theme"], dict) or not value["theme"] or set(value["theme"]) - set(LOOK):
        raise Error("invalid-theme")
    look = value["theme"]
    for key, choices in {"appearance": ("dark", "light", "auto"), "palette": ("own", "wallpaper"), "motionStyle": ("jelly", "smooth")}.items():
        if key in look and look[key] not in choices:
            raise Error("invalid-theme")
    if "accent" in look and (not isinstance(look["accent"], str) or not re.fullmatch(r"#[a-fA-F0-9]{6}", look["accent"])):
        raise Error("invalid-theme")
    if "fontFamily" in look and (not clean(look["fontFamily"], 100) or re.search(r"[;{}\"'\\():]", look["fontFamily"])):
        raise Error("invalid-theme")
    return value


def validate_translation(value):
    if not isinstance(value, dict) or not clean(value.get("name"), 80) or not clean(value.get("locale"), 40) \
            or not re.fullmatch(r"[a-z]{2,3}(?:_[A-Z]{2})?", value["locale"]) \
            or not isinstance(value.get("plural"), str) or value["plural"] not in PLURALS or not isinstance(value.get("messages"), dict) \
            or not isinstance(value.get("keywords", {}), dict):
        raise Error("invalid-translation")
    placeholders = lambda text: sorted(set(re.findall(r"\{([A-Za-z0-9_]+)\}", text)))
    categories = {"one-other": {"one", "other"}, "zero-one-other": {"one", "other"},
                  "east-slavic": {"one", "few", "many", "other"}, "west-slavic": {"one", "few", "other"},
                  "polish": {"one", "few", "many", "other"}, "none": {"other"}}[value["plural"]]
    for key, translated in value["messages"].items():
        source = key.split("|", 1)[-1]
        if not isinstance(source, str) or len(source) > 4000:
            raise Error("invalid-translation")
        forms = list(translated.values()) if isinstance(translated, dict) else [translated]
        if not source.strip() or isinstance(translated, dict) and ("count" not in placeholders(source) or set(translated) - categories):
            raise Error("invalid-translation")
        if any(not isinstance(text, str) or len(text) > 16000 or set(placeholders(text)) - set(placeholders(source))
               or isinstance(translated, dict) and not text.strip() for text in forms):
            raise Error("invalid-translation")
    if any(not re.fullmatch(r"(?:page|item):[\w.-]+", key) or not isinstance(text, str) for key, text in value.get("keywords", {}).items()):
        raise Error("invalid-translation")
    return value


def tree_hash(tree):
    widgets.check_tree(tree)
    digest = hashlib.sha256()
    for path in sorted(tree.rglob("*")):
        if ".git" in path.relative_to(tree).parts or not path.is_file():
            continue
        digest.update(path.relative_to(tree).as_posix().encode())
        digest.update(b"\0")
        digest.update(path.read_bytes())
        digest.update(b"\0")
    return digest.hexdigest()


def inspect(request, env=os.environ):
    entry = request.get("entry")
    if not valid_entry(entry):
        raise Error("invalid-entry")
    if entry.get("minPentad"):
        try:
            runtime = BUNDLE.parent / "pentad-version.json"
            version = read_json(runtime if runtime.exists() else BUNDLE.parents[3] / "package.json")["version"]
            if tuple(map(int, version.split(".")[:3])) < tuple(map(int, entry["minPentad"].split("."))):
                raise Error("needs-newer")
        except (OSError, ValueError, KeyError, TypeError):
            raise Error("needs-newer") from None
    if entry["kind"] == "adapter":
        reply = adapters.inspect(dict(entry, expectedId=entry["id"]), env)
        clone = adapters.clones_root(env) / reply["token"]
    else:
        root = widgets.clones_root(env)
        root.mkdir(parents=True, exist_ok=True)
        widgets.prune_clones(root)
        clone = Path(tempfile.mkdtemp(prefix="clone-", dir=root))
        try:
            widgets.clone_repository(entry["url"], clone / "tree", commit=entry["commit"])
            tree = clone / "tree" / entry["path"]
            widgets.check_tree(tree)
            filename = {"widget": "manifest.json", "theme": "pentad-theme.json",
                        "translation": "catalogs/" + entry["id"] + ".json"}[entry["kind"]]
            manifest = read_json(tree / filename, widgets.MAX_FILE if entry["kind"] == "translation" else widgets.MAX_MANIFEST)
            if entry["kind"] == "theme":
                validate_theme(manifest)
            elif entry["kind"] == "translation":
                validate_translation(manifest)
            if entry["kind"] != "translation" and (not isinstance(manifest, dict) or manifest.get("id") != entry["id"]):
                raise Error("wrong-id")
            atomic_json(clone / "source.json", {"url": entry["url"], "commit": entry["commit"], "path": entry["path"]})
            reply = {"ok": True, "token": clone.name, "manifest": manifest}
        except Exception:
            shutil.rmtree(clone, ignore_errors=True)
            raise
    tree = clone / "tree" / entry["path"]
    digest = tree_hash(tree)
    atomic_json(clone / "catalog.json", {"entry": entry, "hash": digest})
    return dict(reply, entry=entry, consent=digest)


def managed_root(env):
    return widgets.config_home(env) / "pentad/catalog-installed"


def record_file(entry, env):
    return managed_root(env) / (entry["kind"] + "-" + entry["id"] + ".json")


def data_file(entry, env):
    root = widgets.config_home(env) / "pentad"
    return root / ("themes/" + entry["id"] + "/pentad-theme.json" if entry["kind"] == "theme" else "catalogs/" + entry["id"] + ".json")


def reject_links(path):
    if any(part.is_symlink() for part in [path, *path.parents]):
        raise Error("symlink")


def owned(record, env):
    entry = record["entry"]
    path = data_file(entry, env)
    return not any(part.is_symlink() for part in [path, *path.parents]) and path.is_file() and path.stat().st_size <= widgets.MAX_FILE \
        and hashlib.sha256(path.read_bytes()).hexdigest() == record.get("fileHash")


def install(request, env=os.environ):
    token, kind = request.get("token", ""), request.get("kind")
    if not isinstance(token, str) or not widgets.TOKEN_PATTERN.fullmatch(token) or kind not in KINDS:
        raise Error("invalid")
    clone = (adapters.clones_root(env) if kind == "adapter" else widgets.clones_root(env)) / token
    record = read_json(clone / "catalog.json")
    entry = record["entry"]
    if not valid_entry(entry) or entry["kind"] != kind or request.get("consent") != record["hash"] \
            or tree_hash(clone / "tree" / entry["path"]) != record["hash"]:
        raise Error("consent-changed")
    if kind == "widget":
        reject_links(widgets.plugins_root(env) / entry["id"])
        return widgets.install({"token": token, "path": entry["path"], "expectedId": entry["id"],
                                "replace": True, "catalog": True}, env)
    if kind == "adapter":
        reject_links(adapters.adapters_root(env) / entry["id"])
        return adapters.install({"token": token, "hash": request.get("hash"), "replace": True}, env)
    path = data_file(entry, env)
    marker = record_file(entry, env)
    old, old_value = None, None
    if path.exists() or path.is_symlink():
        try:
            old = read_json(marker)
            if old["entry"]["id"] != entry["id"] or old["entry"]["kind"] != kind or not owned(old, env):
                raise Error("exists-local")
            old_value = read_json(path, widgets.MAX_FILE)
        except (OSError, ValueError, KeyError, TypeError):
            raise Error("exists-local") from None
    source = clone / "tree" / entry["path"] / ("pentad-theme.json" if kind == "theme" else "catalogs/" + entry["id"] + ".json")
    value = read_json(source, widgets.MAX_FILE if kind == "translation" else widgets.MAX_MANIFEST)
    (validate_theme if kind == "theme" else validate_translation)(value)
    new_hash = hashlib.sha256((json.dumps(value, ensure_ascii=False, indent=2) + "\n").encode()).hexdigest()
    try:
        atomic_json(path, value)
        atomic_json(marker, {"entry": entry, "fileHash": new_hash})
    except Exception:
        # A canceled write must not leave a formerly managed file looking hand-written.
        if path.is_file() and not path.is_symlink() and hashlib.sha256(path.read_bytes()).hexdigest() == new_hash:
            if old_value is None:
                path.unlink()
                marker.unlink(missing_ok=True)
            else:
                atomic_json(path, old_value)
                atomic_json(marker, old)
        raise
    shutil.rmtree(clone, ignore_errors=True)
    return {"ok": True, "id": entry["id"], "kind": kind}


def installed(request, env=os.environ):
    result = [dict(item, kind="widget") for item in widgets.installed(env)]
    result += [dict(item, kind="adapter") for item in adapters.installed(env)]
    for marker in sorted(managed_root(env).glob("*.json")):
        try:
            record = read_json(marker)
            entry = record["entry"]
            if valid_entry(entry) and entry["kind"] in ("theme", "translation"):
                item = dict(entry, local=not owned(record, env))
                if entry["kind"] == "theme" and not item["local"]:
                    item["document"] = validate_theme(read_json(data_file(entry, env)))
                result.append(item)
        except (OSError, ValueError, Error, KeyError, TypeError):
            pass
    return {"ok": True, "installed": result}


def remove(request, env=os.environ):
    entry = request.get("entry")
    if not valid_entry(entry):
        raise Error("invalid-entry")
    if entry["kind"] == "widget":
        reject_links(widgets.plugins_root(env) / entry["id"])
        return widgets.remove({"id": entry["id"]}, env)
    if entry["kind"] == "adapter":
        reject_links(adapters.adapters_root(env) / entry["id"])
        return adapters.remove({"id": entry["id"]}, env)
    marker = record_file(entry, env)
    record = read_json(marker)
    if record["entry"]["id"] != entry["id"] or record["entry"]["kind"] != entry["kind"] or not owned(record, env):
        raise Error("exists-local")
    path = data_file(entry, env)
    path.unlink()
    if entry["kind"] == "theme":
        try:
            path.parent.rmdir()  # Keep anything the person added beside the theme file.
        except OSError:
            pass
    marker.unlink()
    return {"ok": True}


OPERATIONS = {"refresh": refresh, "inspect": inspect, "install": install, "list": installed, "remove": remove}


def main(stdin=sys.stdin, stdout=sys.stdout, env=os.environ):
    try:
        request = json.loads(stdin.readline(MAX_INDEX + 1))
        if not isinstance(request, dict) or request.get("operation") not in OPERATIONS:
            raise Error("invalid")
        result = OPERATIONS[request["operation"]](request, env)
    except (Error, adapters.AdapterError) as error:
        result = {"ok": False, "reason": error.reason}
    except (OSError, ValueError, KeyError, TypeError, RecursionError):
        result = {"ok": False, "reason": "io"}
    print(json.dumps(result), file=stdout)
    return 0


if __name__ == "__main__":
    def canceled(signum, frame):
        raise Error("canceled")
    signal.signal(signal.SIGTERM, canceled)
    sys.exit(main())
