#!/usr/bin/env python3
"""`pentad layout`: turns the command line into a request for the running shell and its reply into text.

    pentad_layout.py payload ARGS...   prints the IPC payload, or a usage error with status 2
    pentad_layout.py show [--json]     reads the shell's reply on stdin and prints it

The shell does the work (shell/IpcBridge.qml, logic/layout-ops.mjs); this helper only parses and prints,
so it never reads or writes the layout document itself.
"""

from __future__ import annotations

import json
import sys

ZONES = ("left", "center", "right", "right-menu")
FIXED_ZONE = "left-menu"
ZONE_NAMES = {
    "left": "Left section",
    "center": "Center",
    "right": "Right section",
    "right-menu": "Right menu",
}
USAGE = """Usage:
  pentad layout list [--json]
  pentad layout add MODULE --to SECTION [--before WIDGET]
  pentad layout move WIDGET --to SECTION [--from SECTION] [--before WIDGET]
  pentad layout remove WIDGET [--from SECTION]
  pentad layout size WIDGET SIZE [--in SECTION]
  pentad layout set WIDGET KEY=VALUE...
  pentad layout frame WIDGET [--margin 0|4|8|12|16] [--padding 0|4|8|12] [--background none|subtle|solid]
  pentad layout undo
  pentad layout export [--name NAME] [--with-settings] > pentad-layout.json
  pentad layout import FILE [--skip-missing]

SECTION is one of: left, center, right, right-menu. The left menu is fixed: the chat, the tools and Stash.
WIDGET is an instance id from `pentad layout list`, or a module id while one copy of it is on.
SIZE is icon, label or full on the bar; icon, row or tile in a menu."""

REASONS = {
    "invalid-payload": "The shell did not understand the request.",
    "unavailable": "The layout cannot be changed right now. Try again in a moment.",
    "denied": "The layout cannot be changed in safe mode or preview.",
    "nothing-to-undo": "There is nothing to undo.",
    "invalid-operation": "Unknown operation.",
    "invalid-widget": "Name a widget.",
    "unknown-widget": "No widget is installed with that id: {detail}",
    "not-placed": "That widget is not on the bar or in a menu: {detail}",
    "ambiguous-widget": "More than one copy of that widget is on. Name one: {detail}",
    "ambiguous-zone": "That widget stands in more than one section. Add --from (or --in): {detail}",
    "invalid-zone": "Unknown section: {detail}",
    "not-in-section": "That widget is not in this section: {detail}",
    "other-slot": "That widget is drawn in another group of this section, so nothing can stand before it: {detail}",
    "unsupported": "That widget cannot go into this section.",
    "full": "That section is full.",
    "already-placed": "That widget is already in this section: {detail}",
    "invalid-size": "That widget has no such size here: {detail}",
    "invalid-setting": "That widget has no such setting: {detail}",
    "invalid-value": "That value does not fit the setting: {detail}",
    "invalid-frame": "That frame value is not allowed: {detail}",
    "invalid-layout": "That is not a Pentad layout file: {detail}",
    "missing-widgets": "The layout needs widgets that are not installed. Install them from Settings, Widgets, From a link, or add --skip-missing.",
}


class UsageError(Exception):
    pass


MAX_LAYOUT_FILE = 256 * 1024
FLAGS = ("--json", "--with-settings", "--skip-missing")


def _options(args: list[str], allowed: tuple[str, ...]) -> tuple[list[str], dict[str, str]]:
    """Splits `args` into positional words and --name VALUE pairs, refusing other options."""
    words: list[str] = []
    options: dict[str, str] = {}
    index = 0
    while index < len(args):
        arg = args[index]
        if arg in FLAGS:
            index += 1
            continue
        if arg.startswith("--"):
            name = arg[2:]
            if name not in allowed:
                raise UsageError(f"Unknown option: {arg}")
            if index + 1 >= len(args):
                raise UsageError(f"{arg} needs a value")
            options[name] = args[index + 1]
            index += 2
            continue
        words.append(arg)
        index += 1
    for name in ("to", "from", "in"):
        if options.get(name) == FIXED_ZONE:
            raise UsageError("The left menu is fixed: it holds the chat, the tools and Stash, and takes no widgets")
        if name in options and options[name] not in ZONES:
            raise UsageError(f"Unknown section: {options[name]}")
    return words, options


def _expect(words: list[str], count: int, what: str) -> None:
    if len(words) != count:
        raise UsageError(f"Expected {what}")


def payload(args: list[str]) -> dict:
    if not args:
        raise UsageError("Name an action")
    action, rest = args[0], args[1:]
    if action == "list":
        _expect(_options(rest, ())[0], 0, "no other words after list")
        return {"action": "list"}
    if action == "undo":
        _expect(_options(rest, ())[0], 0, "no other words after undo")
        return {"action": "undo"}
    if action == "add":
        words, options = _options(rest, ("to", "before"))
        _expect(words, 1, "one module id")
        if "to" not in options:
            raise UsageError("add needs --to SECTION")
        operation = {"op": "add", "module": words[0], "zone": options["to"]}
        if "before" in options:
            operation["before"] = options["before"]
        return {"action": "apply", "operations": [operation]}
    if action == "move":
        words, options = _options(rest, ("to", "from", "before"))
        _expect(words, 1, "one widget")
        if "to" not in options:
            raise UsageError("move needs --to SECTION")
        operation = {"op": "move", "widget": words[0], "to": options["to"]}
        for name in ("from", "before"):
            if name in options:
                operation[name] = options[name]
        return {"action": "apply", "operations": [operation]}
    if action == "remove":
        words, options = _options(rest, ("from",))
        _expect(words, 1, "one widget")
        operation = {"op": "remove", "widget": words[0]}
        if "from" in options:
            operation["zone"] = options["from"]
        return {"action": "apply", "operations": [operation]}
    if action == "size":
        words, options = _options(rest, ("in",))
        _expect(words, 2, "a widget and a size")
        operation = {"op": "size", "widget": words[0], "size": words[1]}
        if "in" in options:
            operation["zone"] = options["in"]
        return {"action": "apply", "operations": [operation]}
    if action == "set":
        words, _ = _options(rest, ())
        if len(words) < 2:
            raise UsageError("set needs a widget and at least one KEY=VALUE")
        operations = []
        for pair in words[1:]:
            key, sep, value = pair.partition("=")
            if not sep or not key:
                raise UsageError(f"Expected KEY=VALUE, got: {pair}")
            operations.append({"op": "set", "widget": words[0], "key": key, "value": value})
        return {"action": "apply", "operations": operations}
    if action == "frame":
        words, options = _options(rest, ("margin", "padding", "background"))
        _expect(words, 1, "one widget")
        if not options:
            raise UsageError("frame needs --margin, --padding or --background")
        operation = {"op": "frame", "widget": words[0]}
        operation.update(options)
        return {"action": "apply", "operations": [operation]}
    if action == "export":
        words, options = _options(rest, ("name",))
        _expect(words, 0, "no other words after export")
        request = {"action": "export", "withSettings": "--with-settings" in rest}
        if "name" in options:
            request["name"] = options["name"]
        return request
    if action == "import":
        words, _ = _options(rest, ())
        _expect(words, 1, "one layout file")
        try:
            with open(words[0], "rb") as handle:
                raw = handle.read(MAX_LAYOUT_FILE + 1)
        except OSError as error:
            raise UsageError(f"Cannot read {words[0]}: {error.strerror}") from None
        if len(raw) > MAX_LAYOUT_FILE:
            raise UsageError("That file is too large for a layout")
        try:
            layout = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, ValueError):
            raise UsageError(f"{words[0]} is not JSON") from None
        return {"action": "import", "file": layout, "skipMissing": "--skip-missing" in rest}
    raise UsageError(f"Unknown action: {action}")


def describe(layout: dict) -> str:
    lines: list[str] = []
    sections = layout.get("sections") if isinstance(layout, dict) else None
    if not isinstance(sections, dict):
        return ""
    for zone in ZONES:
        entries = sections.get(zone) if isinstance(sections.get(zone), list) else []
        lines.append(f"{ZONE_NAMES[zone]} ({zone})")
        if not entries:
            lines.append("  (empty)")
        for entry in entries:
            if not isinstance(entry, dict):
                continue
            size = entry.get("size") or ""
            sizes = entry.get("sizes") if isinstance(entry.get("sizes"), list) else []
            shown = f", size {size}" + (f" of {'/'.join(str(item) for item in sizes)}" if len(sizes) > 1 else "") if size else ""
            lines.append(f"  {entry.get('instanceId', '')}  {entry.get('name', '')} ({entry.get('moduleId', '')}{shown})")
    return "\n".join(lines)


def show(raw: str, as_json: bool) -> int:
    try:
        reply = json.loads(raw)
    except json.JSONDecodeError:
        sys.stdout.write(raw)
        return 1
    if not isinstance(reply, dict):
        sys.stdout.write(raw)
        return 1
    if as_json:
        print(json.dumps(reply, ensure_ascii=False, indent=2))
        return 0 if reply.get("ok") is True else 1
    if reply.get("ok") is not True:
        reason = str(reply.get("reason", ""))
        message = REASONS.get(reason, f"The shell refused the change ({reason}).")
        detail = str(reply.get("detail") or "")
        text = message.format(detail=detail)
        print(text if detail else text.replace(": ", "").rstrip(), file=sys.stderr)
        for item in reply.get("missing") or []:
            if isinstance(item, dict):
                source = item.get("source") if isinstance(item.get("source"), dict) else None
                where = source.get("url", "") + (f" (folder {source['path']})" if source and source.get("path") else "") if source else "no link given"
                print(f"  {item.get('moduleId', '')}: {where}", file=sys.stderr)
        return 1
    if isinstance(reply.get("file"), dict):
        print(json.dumps(reply["file"], ensure_ascii=False, indent=2))
        return 0
    skipped = [str(item) for item in reply.get("skipped") or []]
    if skipped:
        print("Not installed, left out: " + ", ".join(skipped))
    if reply.get("reason") == "unchanged":
        print("Nothing changed.")
    text = describe(reply.get("layout", {}))
    if text:
        print(text)
    return 0


def main(argv: list[str]) -> int:
    if len(argv) < 2 or argv[1] not in ("payload", "show"):
        print(USAGE, file=sys.stderr)
        return 2
    if argv[1] == "payload":
        rest = argv[2:]
        if rest and rest[0] in ("-h", "--help", "help"):
            print(USAGE)
            return 0
        try:
            print(json.dumps(payload(rest), ensure_ascii=False, separators=(",", ":")))
        except UsageError as error:
            print(f"{error}\n\n{USAGE}", file=sys.stderr)
            return 2
        return 0
    return show(sys.stdin.read(), "--json" in argv[2:])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
