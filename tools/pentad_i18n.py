"""Translations for Pentad's command-line helpers.

Text is written in English; the catalogs the shell uses (quickshell/catalogs/<code>.json, see
quickshell/logic/i18n.mjs) translate it. The language comes from LANGUAGE, LC_ALL, LC_MESSAGES
or LANG. A language without a catalog and a missing translation fall back to English.
A catalog in the user's own folder ($XDG_CONFIG_HOME/pentad/catalogs/<code>.json) adds a language, or
is layered message by message over the shipped catalog for the same language.
PENTAD_CATALOG_DIR names one more directory to look in first, to try a catalog before it is installed.
"""
from __future__ import annotations

import json
import re
from pathlib import Path

_HERE = Path(__file__).resolve().parent
# Installed: <share>/quickshell/helpers next to <share>/quickshell/catalogs. In the repository:
# tools/ next to quickshell/catalogs.
CATALOG_DIRS = (_HERE.parent / "catalogs", _HERE.parent / "quickshell" / "catalogs")
_PLACEHOLDER = re.compile(r"\{([A-Za-z0-9_]+)\}")


def _plural_category(rule: str, n: int) -> str:
    ten, hundred = n % 10, n % 100
    if rule == "east-slavic":
        if ten == 1 and hundred != 11:
            return "one"
        if 2 <= ten <= 4 and not 12 <= hundred <= 14:
            return "few"
        return "many"
    if rule == "west-slavic":
        return "one" if n == 1 else "few" if 2 <= n <= 4 else "other"
    if rule == "polish":
        if n == 1:
            return "one"
        return "few" if 2 <= ten <= 4 and not 12 <= hundred <= 14 else "many"
    if rule == "zero-one-other":
        return "one" if n in (0, 1) else "other"
    if rule == "none":
        return "other"
    return "one" if n == 1 else "other"


def language_from_env(env) -> str:
    for key in ("LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"):
        value = env.get(key, "")
        if value:
            first = value.split(":")[0]
            return re.split(r"[.@]", first)[0]
    return "en"


def load_catalog(language: str, dirs=CATALOG_DIRS) -> dict:
    if not language or language in ("C", "POSIX", "en") or language.startswith("en_"):
        return {}
    candidates = [language, language.replace("_", "-"), re.split(r"[_-]", language)[0].lower()]
    for directory in dirs:
        for code in candidates:
            path = directory / f"{code}.json"
            if path.is_file():
                try:
                    value = json.loads(path.read_text(encoding="utf-8"))
                except (OSError, ValueError):
                    return {}
                return value if isinstance(value, dict) and isinstance(value.get("messages"), dict) else {}
    return {}


def user_catalog_dir(env) -> Path | None:
    base = env.get("XDG_CONFIG_HOME", "") or (str(Path(env["HOME"]) / ".config") if env.get("HOME") else "")
    return Path(base) / "pentad" / "catalogs" if base else None


def layer_catalog(shipped: dict, user: dict) -> dict:
    """The user's messages over the shipped ones; the shipped catalog keeps its plural rule."""
    if not user:
        return shipped
    if not shipped:
        return user
    return {**shipped, "messages": {**shipped["messages"], **user["messages"]}}


def _format(text: str, args: dict) -> str:
    if not args:
        return text
    return _PLACEHOLDER.sub(lambda m: str(args[m.group(1)]) if args.get(m.group(1)) is not None else m.group(0), text)


class Text:
    """text("Open {name}", name=app); text.plural(count, "{count} file", "{count} files")."""

    def __init__(self, catalog: dict | None = None):
        self.catalog = catalog or {}
        self.messages = self.catalog.get("messages", {}) if isinstance(self.catalog, dict) else {}

    @classmethod
    def from_env(cls, env) -> "Text":
        extra = env.get("PENTAD_CATALOG_DIR", "")
        dirs = ((Path(extra),) if extra else ()) + CATALOG_DIRS
        language = language_from_env(env)
        own = user_catalog_dir(env)
        return cls(layer_catalog(load_catalog(language, dirs), load_catalog(language, (own,)) if own else {}))

    @property
    def translated(self) -> bool:
        return bool(self.messages)

    def __call__(self, source: str, context: str = "", **args) -> str:
        found = self.messages.get(f"{context}|{source}") if context else None
        if not isinstance(found, str) or not found:
            found = self.messages.get(source)
        return _format(found if isinstance(found, str) and found else source, args)

    def plural(self, count: int, one: str, other: str, **args) -> str:
        values = {"count": count, **args}
        found = self.messages.get(one)
        if isinstance(found, dict):
            form = found.get(_plural_category(self.catalog.get("plural", "one-other"), int(count))) or found.get("other")
            if isinstance(form, str) and form:
                return _format(form, values)
        return _format(one if count == 1 else other, values)
