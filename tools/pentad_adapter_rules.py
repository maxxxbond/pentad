#!/usr/bin/env python3
"""The rules half of Pentad's game adapters (packages/game-adapters/v1/README.md).

A game adapter is a manifest.json without code: where a game's data comes from (`sources`), what a
round or a match is (`scopes`), which moments are worth a clip (`rules`) and which numbers the game
card shows (`stats` and `card`). This module checks a
manifest, works out the permissions it needs from its sources, and runs its rules over the data the
game sends. tools/pentad_game_adapters.py does everything that touches the system: installing,
writing the game's config, listening and reading files.

Conditions are written in a small language that is a subset of CEL: field paths, numbers, strings,
true/false/null, == != < <= > >=, && || !, + - * / %, parentheses, has(x), int(x), size(x), string(x),
rises(x) (a number went up since the last payload), changed(x), and the string methods contains(),
startsWith() and endsWith(). It has no loops and no calls into anything else, and every evaluation is
bounded.
"""

from __future__ import annotations

import hashlib
import json
import math
import re

try:  # Python 3.11 moved the regular expression parser
    import re._parser as sre_parse  # type: ignore[import-not-found]
    import re._constants as sre_constants  # type: ignore[import-not-found]
except ImportError:  # pragma: no cover - older Python
    import sre_constants  # type: ignore[no-redef]
    import sre_parse  # type: ignore[no-redef]

ADAPTER_API = 1
ID_PATTERN = re.compile(r"^[a-z0-9][a-z0-9-]{0,38}\.[a-z0-9][a-z0-9-]{0,63}$")
VERSION_PATTERN = re.compile(r"^\d{1,4}\.\d{1,4}\.\d{1,4}$")
NAME_PATTERN = re.compile(r"^[a-z][a-z0-9_]{0,31}$")
KINDS = ("multikill", "ace", "mvp", "clutch", "boss", "win", "death", "achievement", "round", "custom")
GAME_PATTERNS = (
    re.compile(r"^steam/\d{1,10}$"),
    re.compile(r"^heroic/(?:legendary|gog|nile)/[A-Za-z0-9_.-]{1,80}$"),
    re.compile(r"^window/[a-z0-9][a-z0-9 ._-]{2,63}$"),
)
GSI_DATA = ("provider", "map", "round", "player_id", "player_state", "player_weapons", "player_match_stats",
            "allplayers_id", "allplayers_state", "allplayers_match_stats", "allplayers_weapons",
            "allplayers_position", "phase_countdowns", "allgrenades", "bomb", "player_position",
            "hero", "abilities", "items", "draft", "wearables", "buildings", "events", "minimap")
PATH_ROOTS = ("${install}", "${prefix}", "${home}", "${data}", "${state}")
FILE_ENDINGS = (".log", ".txt", ".json", ".jsonl")
# Folders an adapter never reads, whatever its manifest says.
PRIVATE_PARTS = {".ssh", ".gnupg", ".password-store", ".pki", "keyrings", ".mozilla", ".thunderbird",
                 "google-chrome", "chromium", "BraveSoftware", ".aws", ".kube", ".docker", "pentad"}
MAX_EXPRESSION = 500
MAX_NODES = 120
MAX_DEPTH = 24
MAX_RULES = 60
MAX_SOURCES = 4
MAX_PATTERN = 300
MAX_LINE = 4096
MAX_LABEL = 40
MAX_VARIABLE = 200
LEAD_SECONDS = 6
DEFAULT_QUIET = 6
DEFAULT_SECONDS = 15
MAX_SECONDS = 120
MAX_STATS = 6
MAX_CARD = 3
MAX_STAT_LABEL = 24
MAX_LABEL_LANGUAGES = 20
STAT_KEEPS = ("last", "max", "min", "sum", "count")
LANGUAGE_PATTERN = re.compile(r"^[a-z]{2,3}(?:_[A-Z]{2})?$")
# A number the card shows: big enough for any score, small enough to stay one short word.
MAX_STAT_VALUE = 10 ** 9


class ManifestError(ValueError):
    pass


# --- The condition language ----------------------------------------------------------------------

TOKEN = re.compile(r"""
    (?P<space>\s+)
  | (?P<number>\d+(?:\.\d+)?)
  | (?P<string>"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*')
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<op>==|!=|<=|>=|&&|\|\||[<>!+\-*/%().,\[\]])
""", re.VERBOSE)
FUNCTIONS = {"has": 1, "int": 1, "size": 1, "rises": 1, "changed": 1, "string": 1}
MEMORY = ("rises", "changed")
METHODS = {"contains", "startsWith", "endsWith"}
BINARY = [("||",), ("&&",), ("==", "!="), ("<", "<=", ">", ">="), ("+", "-"), ("*", "/", "%")]


def tokens(text: str) -> list[tuple[str, str]]:
    found, at = [], 0
    while at < len(text):
        match = TOKEN.match(text, at)
        if not match:
            raise ManifestError(f"unexpected character at {at + 1}: {text[at]!r}")
        at = match.end()
        kind = match.lastgroup
        if kind != "space":
            found.append((kind, match.group(kind)))
    return found


class Parser:
    def __init__(self, text: str):
        if not isinstance(text, str) or not text.strip():
            raise ManifestError("empty condition")
        if len(text) > MAX_EXPRESSION:
            raise ManifestError(f"condition longer than {MAX_EXPRESSION} characters")
        self.items = tokens(text)
        self.at = 0
        self.nodes = 0

    def peek(self):
        return self.items[self.at] if self.at < len(self.items) else (None, None)

    def take(self, value=None):
        kind, text = self.peek()
        if kind is None or (value is not None and text != value):
            raise ManifestError(f"expected {value or 'more'} in condition")
        self.at += 1
        return kind, text

    def node(self, *parts):
        self.nodes += 1
        if self.nodes > MAX_NODES:
            raise ManifestError("condition is too long")
        return parts

    def parse(self):
        tree = self.binary(0, 0)
        if self.at != len(self.items):
            raise ManifestError(f"unexpected {self.peek()[1]!r} in condition")
        return tree

    def binary(self, level, depth):
        if depth > MAX_DEPTH:
            raise ManifestError("condition is nested too deeply")
        if level == len(BINARY):
            return self.unary(depth)
        left = self.binary(level + 1, depth + 1)
        while self.peek()[0] == "op" and self.peek()[1] in BINARY[level]:
            operator = self.take()[1]
            left = self.node("binary", operator, left, self.binary(level + 1, depth + 1))
        return left

    def unary(self, depth):
        kind, text = self.peek()
        if kind == "op" and text in ("!", "-"):
            self.take()
            return self.node("unary", text, self.unary(depth + 1))
        return self.member(depth)

    def member(self, depth):
        value = self.primary(depth)
        while self.peek()[0] == "op" and self.peek()[1] in (".", "["):
            if self.take()[1] == ".":
                kind, name = self.take()
                if kind != "name":
                    raise ManifestError("expected a field name after '.'")
                if self.peek()[1] == "(":
                    if name not in METHODS:
                        raise ManifestError(f"unknown method {name}()")
                    self.take("(")
                    argument = self.binary(0, depth + 1)
                    self.take(")")
                    value = self.node("method", name, value, argument)
                else:
                    value = self.node("field", value, name)
            else:
                index = self.binary(0, depth + 1)
                self.take("]")
                value = self.node("index", value, index)
        return value

    def primary(self, depth):
        kind, text = self.take()
        if kind == "number":
            return self.node("literal", float(text) if "." in text else int(text))
        if kind == "string":
            return self.node("literal", unescape(text[1:-1]))
        if kind == "name":
            if text in ("true", "false"):
                return self.node("literal", text == "true")
            if text == "null":
                return self.node("literal", None)
            if self.peek()[1] == "(":
                if text not in FUNCTIONS:
                    raise ManifestError(f"unknown function {text}()")
                self.take("(")
                argument = self.binary(0, depth + 1)
                self.take(")")
                if text in MEMORY and argument[0] not in ("name", "field", "index"):
                    raise ManifestError(f"{text}() takes a field")
                return self.node("call", text, argument)
            return self.node("name", text)
        if text == "(":
            inner = self.binary(0, depth + 1)
            self.take(")")
            return inner
        raise ManifestError(f"unexpected {text!r} in condition")


ESCAPES = {"n": "\n", "t": "\t", "\\": "\\", '"': '"', "'": "'"}


def unescape(text: str) -> str:
    def replace(found):
        if found.group(1) not in ESCAPES:
            raise ManifestError(f"unknown escape \\{found.group(1)} in a string")
        return ESCAPES[found.group(1)]
    return re.sub(r"\\(.)", replace, text)


def compile_condition(text: str):
    return Parser(text).parse()


def rises_nodes(tree, found=None):
    """Every rises(...) and changed(...) in a condition; they are worked out for every payload."""
    found = [] if found is None else found
    if isinstance(tree, tuple):
        if tree[0] == "call" and tree[1] in MEMORY:
            found.append(tree)
        for part in tree[1:]:
            rises_nodes(part, found)
    return found


def number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)


def evaluate(tree, scope: dict, risen: dict | None = None):
    kind = tree[0]
    if kind == "literal":
        return tree[1]
    if kind == "name":
        return scope.get(tree[1])
    if kind == "field":
        base = evaluate(tree[1], scope, risen)
        return base.get(tree[2]) if isinstance(base, dict) else None
    if kind == "index":
        base, key = evaluate(tree[1], scope, risen), evaluate(tree[2], scope, risen)
        if isinstance(base, dict) and isinstance(key, str):
            return base.get(key)
        if isinstance(base, list) and isinstance(key, int) and not isinstance(key, bool) and -len(base) <= key < len(base):
            return base[key]
        return None
    if kind == "unary":
        value = evaluate(tree[2], scope, risen)
        if tree[1] == "!":
            return not truthy(value)
        return -value if number(value) else None
    if kind == "binary":
        operator = tree[1]
        if operator == "&&":
            return truthy(evaluate(tree[2], scope, risen)) and truthy(evaluate(tree[3], scope, risen))
        if operator == "||":
            return truthy(evaluate(tree[2], scope, risen)) or truthy(evaluate(tree[3], scope, risen))
        left, right = evaluate(tree[2], scope, risen), evaluate(tree[3], scope, risen)
        return binary(operator, left, right)
    if kind == "call":
        if tree[1] in MEMORY:
            return bool((risen or {}).get(id(tree)))
        value = evaluate(tree[2], scope, risen)
        if tree[1] == "has":
            return value is not None
        if tree[1] == "int":
            if number(value):
                return int(value)
            if isinstance(value, str) and re.fullmatch(r"-?\d{1,15}", value.strip()):
                return int(value.strip())
            return None
        if tree[1] == "string":
            return value if isinstance(value, str) else None if value is None else json.dumps(value)
        if tree[1] == "size":
            return len(value) if isinstance(value, (str, list, dict)) else None
    if kind == "method":
        base, argument = evaluate(tree[2], scope, risen), evaluate(tree[3], scope, risen)
        if not isinstance(base, str) or not isinstance(argument, str):
            return False
        return {"contains": argument in base, "startsWith": base.startswith(argument),
                "endsWith": base.endswith(argument)}[tree[1]]
    return None


def truthy(value):
    return value is True or (number(value) and value != 0) or (isinstance(value, str) and value != "")


def binary(operator, left, right):
    if operator == "==":
        return left == right and type(left) is type(right) or (number(left) and number(right) and left == right)
    if operator == "!=":
        return not binary("==", left, right)
    if operator in ("<", "<=", ">", ">="):
        if not ((number(left) and number(right)) or (isinstance(left, str) and isinstance(right, str))):
            return False
        return {"<": left < right, "<=": left <= right, ">": left > right, ">=": left >= right}[operator]
    if operator == "+" and isinstance(left, str) and isinstance(right, str):
        return (left + right)[:MAX_LINE]
    if not (number(left) and number(right)):
        return None
    if operator == "+":
        return left + right
    if operator == "-":
        return left - right
    if operator == "*":
        return left * right if abs(left * right) < 1e15 else None
    if right == 0:
        return None
    return left / right if operator == "/" else left % right


# --- Regular expressions -------------------------------------------------------------------------

def compile_pattern(pattern: str):
    """A log pattern, refused when it could take long on a bad line: no back-references, no
    look-around, and no repeat inside a repeat."""
    if not isinstance(pattern, str) or not pattern or len(pattern) > MAX_PATTERN:
        raise ManifestError(f"a pattern has 1 to {MAX_PATTERN} characters")
    try:
        parsed = sre_parse.parse(pattern)
        compiled = re.compile(pattern)
    except (re.error, OverflowError, RecursionError) as error:
        raise ManifestError(f"pattern {pattern!r}: {error}") from None
    check_pattern(parsed, 0)
    return compiled


REPEATS = {sre_constants.MAX_REPEAT, sre_constants.MIN_REPEAT}
REFUSED = {sre_constants.GROUPREF, sre_constants.GROUPREF_EXISTS, sre_constants.ASSERT, sre_constants.ASSERT_NOT}
for name in ("POSSESSIVE_REPEAT", "ATOMIC_GROUP"):
    if hasattr(sre_constants, name):
        REFUSED.add(getattr(sre_constants, name))


def check_pattern(items, repeated):
    for op, value in items:
        if op in REFUSED:
            raise ManifestError("patterns may not use back-references, look-around or atomic groups")
        if op in REPEATS:
            low, high, inner = value
            if repeated and (high is sre_constants.MAXREPEAT or high > 1):
                raise ManifestError("patterns may not repeat a repeat, like (a+)+")
            check_pattern(inner, repeated or high is sre_constants.MAXREPEAT or high > 1)
        elif op == sre_constants.SUBPATTERN:
            check_pattern(value[-1], repeated)
        elif op == sre_constants.BRANCH:
            for branch in value[1]:
                check_pattern(branch, repeated)


# --- Manifest ------------------------------------------------------------------------------------

def text_field(manifest, key, limit, required=True):
    value = manifest.get(key)
    if value is None and not required:
        return ""
    if not isinstance(value, str) or not value.strip() or len(value) > limit or any(ord(c) < 32 for c in value):
        raise ManifestError(f"{key}: a line of text up to {limit} characters")
    return value.strip()


def only_keys(value, allowed, where):
    if not isinstance(value, dict):
        raise ManifestError(f"{where}: expected an object")
    unknown = sorted(set(value) - set(allowed))
    if unknown:
        raise ManifestError(f"{where}: unknown key {unknown[0]!r}")


def check_path(path: str, where: str) -> str:
    if not isinstance(path, str) or len(path) > 300:
        raise ManifestError(f"{where}: a path up to 300 characters")
    root = next((item for item in PATH_ROOTS if path.startswith(item + "/")), None)
    if root is None:
        raise ManifestError(f"{where}: a path starts with one of {', '.join(PATH_ROOTS)}")
    parts = path[len(root) + 1:].split("/")
    for part in parts:
        if part in ("", ".", "..") or "\\" in part or "$" in part or part.count("*") > 1 or "**" in part:
            raise ManifestError(f"{where}: {part!r} is not allowed in a path")
        if part.replace("*", "") in PRIVATE_PARTS:
            raise ManifestError(f"{where}: {part!r} is a private folder")
    if not parts[-1].lower().endswith(FILE_ENDINGS):
        raise ManifestError(f"{where}: only {', '.join(FILE_ENDINGS)} files can be read")
    if root == "${install}" and "*" in parts[0]:
        raise ManifestError(f"{where}: name the game's own folder")
    return path


def check_source(source, index, games):
    where = f"sources[{index}]"
    if not isinstance(source, dict):
        raise ManifestError(f"{where}: expected an object")
    kind = source.get("type")
    if not isinstance(source.get("id"), str) or not NAME_PATTERN.match(source["id"]):
        raise ManifestError(f"{where}.id: a short name like gsi or log")
    if kind == "valve-gsi":
        only_keys(source, ("id", "type", "data", "folder"), where)
        if not any(game.startswith("steam/") for game in games):
            raise ManifestError(f"{where}: valve-gsi needs a steam/<app id> game")
        data = source.get("data")
        if not isinstance(data, list) or not data or not all(item in GSI_DATA for item in data) or len(set(data)) != len(data):
            raise ManifestError(f"{where}.data: a list of Game State Integration blocks ({', '.join(GSI_DATA[:6])}, …)")
        folder = source.get("folder")
        if not isinstance(folder, str) or not re.fullmatch(r"[A-Za-z0-9_.-]{1,40}(?:/[A-Za-z0-9_.-]{1,40}){0,5}", folder) \
                or any(part in (".", "..") for part in folder.split("/")) or "cfg" not in folder.split("/"):
            raise ManifestError(f"{where}.folder: the game's cfg folder inside its install folder, like game/csgo/cfg")
        return {"id": source["id"], "type": kind, "data": list(data), "folder": folder}
    if kind in ("log", "json-file"):
        allowed = ("id", "type", "path", "encoding") if kind == "log" else ("id", "type", "path")
        only_keys(source, allowed, where)
        given = source.get("path")
        listed = given if isinstance(given, list) else [given]
        if not 1 <= len(listed) <= 4:
            raise ManifestError(f"{where}.path: one path, or a list of up to 4 where the newest file counts")
        paths = [check_path(path, f"{where}.path") for path in listed]
        for path in paths:
            if path.startswith(("${install}/", "${prefix}/")) and not any(game.startswith("steam/") for game in games):
                raise ManifestError(f"{where}.path: ${{install}} and ${{prefix}} need a steam/<app id> game")
        result = {"id": source["id"], "type": kind, "paths": paths}
        if kind == "log":
            encoding = source.get("encoding", "utf-8")
            if encoding not in ("utf-8", "utf-16", "latin-1"):
                raise ManifestError(f"{where}.encoding: utf-8, utf-16 or latin-1")
            result["encoding"] = encoding
        return result
    raise ManifestError(f"{where}.type: valve-gsi, log or json-file")


def check_emit(emit, where, scoped):
    allowed = ("kind", "label", "weight") + (() if scoped else ("seconds",))
    only_keys(emit, allowed, where)
    if emit.get("kind") not in KINDS:
        raise ManifestError(f"{where}.kind: one of {', '.join(KINDS)}")
    label = emit.get("label")
    if not isinstance(label, str) or not label.strip() or len(label) > 80 or any(ord(c) < 32 for c in label):
        raise ManifestError(f"{where}.label: a short line of text")
    for slot in re.findall(r"\{([^{}]*)\}", label):
        if not re.fullmatch(r"(?:m|vars)\.[A-Za-z_][A-Za-z0-9_]{0,31}", slot):
            raise ManifestError(f"{where}.label: only {{m.<group>}} and {{vars.<name>}} can be filled in")
    weight = emit.get("weight")
    if not number(weight) or not 0 <= weight <= 1:
        raise ManifestError(f"{where}.weight: a number from 0 to 1")
    result = {"kind": emit["kind"], "label": label.strip(), "weight": float(weight)}
    if "seconds" in emit:
        if not isinstance(emit["seconds"], int) or isinstance(emit["seconds"], bool) or not 5 <= emit["seconds"] <= MAX_SECONDS:
            raise ManifestError(f"{where}.seconds: a whole number from 5 to {MAX_SECONDS}")
        result["seconds"] = emit["seconds"]
    return result


def source_of(entry, sources, where):
    name = entry.get("source", sources[0]["id"])
    found = next((source for source in sources if source["id"] == name), None)
    if found is None:
        raise ManifestError(f"{where}.source: no source named {name!r}")
    return found


def check_match(entry, source, where):
    if "match" not in entry:
        return None
    if source["type"] != "log":
        raise ManifestError(f"{where}.match: only log sources are matched line by line")
    return compile_pattern(entry["match"])


def validate(manifest) -> dict:
    """The manifest checked and normalised, or ManifestError with the first problem."""
    only_keys(manifest, ("$schema", "adapterApi", "id", "name", "description", "version", "minPentad", "author",
                         "games", "docs", "sources", "own", "remember", "scopes", "rules", "stats", "card", "fixtures"),
              "manifest")
    if manifest.get("adapterApi") != ADAPTER_API:
        raise ManifestError(f"adapterApi: this Pentad reads version {ADAPTER_API}")
    adapter_id = manifest.get("id")
    if not isinstance(adapter_id, str) or not ID_PATTERN.match(adapter_id):
        raise ManifestError("id: <owner>.<name>, lower case, like maxxxbond.cs2")
    name = text_field(manifest, "name", 60)
    description = text_field(manifest, "description", 200, required=False)
    author = text_field(manifest, "author", 60, required=False)
    version = manifest.get("version")
    if not isinstance(version, str) or not VERSION_PATTERN.match(version):
        raise ManifestError("version: like 1.0.0")
    minimum = manifest.get("minPentad", "0.1")
    if not isinstance(minimum, str) or not re.fullmatch(r"\d{1,3}\.\d{1,3}(?:\.\d{1,3})?", minimum):
        raise ManifestError("minPentad: like 0.2")
    docs = manifest.get("docs")
    if not isinstance(docs, str) or not re.fullmatch(r"https://[^\s]{4,300}", docs):
        raise ManifestError("docs: an https:// link to the game's own description of the interface")
    games = manifest.get("games")
    if not isinstance(games, list) or not 1 <= len(games) <= 8 or not all(
            isinstance(game, str) and any(pattern.match(game) for pattern in GAME_PATTERNS) for game in games):
        raise ManifestError("games: 1 to 8 of steam/<app id>, heroic/<legendary|gog|nile>/<app>, window/<class>")
    raw_sources = manifest.get("sources")
    if not isinstance(raw_sources, list) or not 1 <= len(raw_sources) <= MAX_SOURCES:
        raise ManifestError(f"sources: 1 to {MAX_SOURCES} sources")
    sources = [check_source(source, index, games) for index, source in enumerate(raw_sources)]
    if len({source["id"] for source in sources}) != len(sources):
        raise ManifestError("sources: every source needs its own id")
    if sum(source["type"] == "valve-gsi" for source in sources) > 1:
        raise ManifestError("sources: one valve-gsi source at most")
    own = manifest.get("own")
    if own is not None:
        compile_condition(own)
    remember = manifest.get("remember", [])
    if not isinstance(remember, list) or len(remember) > 10:
        raise ManifestError("remember: up to 10 entries")
    for index, entry in enumerate(remember):
        where = f"remember[{index}]"
        only_keys(entry, ("source", "match", "when", "set"), where)
        source = source_of(entry, sources, where)
        check_match(entry, source, where)
        if "when" in entry:
            compile_condition(entry["when"])
        if not isinstance(entry.get("set"), dict) or not 1 <= len(entry["set"]) <= 4:
            raise ManifestError(f"{where}.set: up to 4 variables")
        for key, value in entry["set"].items():
            if not NAME_PATTERN.match(key):
                raise ManifestError(f"{where}.set: {key!r} is not a variable name")
            compile_condition(value)
    scopes = manifest.get("scopes", {})
    if not isinstance(scopes, dict) or len(scopes) > 4:
        raise ManifestError("scopes: up to 4 scopes")
    for key, scope in scopes.items():
        where = f"scopes.{key}"
        if not NAME_PATTERN.match(key):
            raise ManifestError(f"{where}: a short name like round")
        only_keys(scope, ("source", "key", "ends", "start", "quietSeconds"), where)
        source_of(scope, sources, where)
        compile_condition(scope.get("key", ""))
        for part in ("ends", "start"):
            if part in scope:
                compile_condition(scope[part])
        quiet = scope.get("quietSeconds", DEFAULT_QUIET)
        if not isinstance(quiet, int) or isinstance(quiet, bool) or not 1 <= quiet <= 120:
            raise ManifestError(f"{where}.quietSeconds: 1 to 120")
    rules = manifest.get("rules")
    if not isinstance(rules, list) or not 1 <= len(rules) <= MAX_RULES:
        raise ManifestError(f"rules: 1 to {MAX_RULES} rules")
    seen = set()
    for index, rule in enumerate(rules):
        where = f"rules[{index}]"
        only_keys(rule, ("id", "source", "scope", "match", "when", "emit"), where)
        if not isinstance(rule.get("id"), str) or not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,31}", rule["id"]) or rule["id"] in seen:
            raise ManifestError(f"{where}.id: a short unique name like ace")
        seen.add(rule["id"])
        source = source_of(rule, sources, where)
        if "scope" in rule:
            scope = scopes.get(rule["scope"])
            if scope is None:
                raise ManifestError(f"{where}.scope: no scope named {rule['scope']!r}")
            if scope.get("source", sources[0]["id"]) != source["id"]:
                raise ManifestError(f"{where}: the rule and its scope read different sources")
        if check_match(rule, source, where) is None and "when" not in rule:
            raise ManifestError(f"{where}: needs when, match or both")
        if "when" in rule:
            compile_condition(rule["when"])
        check_emit(rule.get("emit"), f"{where}.emit", "scope" in rule)
    stats = check_stats(manifest.get("stats", []), sources)
    card = check_card(manifest.get("card"), stats)
    fixtures = manifest.get("fixtures", "fixtures")
    if not isinstance(fixtures, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,40}/?", fixtures):
        raise ManifestError("fixtures: a folder name like fixtures")
    return {"id": adapter_id, "name": name, "description": description, "author": author, "version": version,
            "minPentad": minimum, "docs": docs, "games": list(games), "sources": sources,
            "stats": stats, "card": card, "fixtures": fixtures.rstrip("/")}


def stat_label(value, where):
    if (not isinstance(value, str) or not value.strip() or len(value) > MAX_STAT_LABEL
            or any(not char.isprintable() for char in value)):
        raise ManifestError(f"{where}: plain text up to {MAX_STAT_LABEL} characters")
    return value.strip()


def check_stats(stats, sources):
    """The numbers an adapter keeps while the game runs, in the shape the island and the overlay read:
    [{id, label, labels, source, match, when, value, keep}]."""
    if not isinstance(stats, list) or len(stats) > MAX_STATS:
        raise ManifestError(f"stats: up to {MAX_STATS} numbers")
    checked, seen = [], set()
    for index, stat in enumerate(stats):
        where = f"stats[{index}]"
        only_keys(stat, ("id", "label", "labels", "source", "match", "when", "value", "keep"), where)
        if not isinstance(stat.get("id"), str) or not NAME_PATTERN.match(stat["id"]) or stat["id"] in seen:
            raise ManifestError(f"{where}.id: a short unique name like kills")
        seen.add(stat["id"])
        label = stat_label(stat.get("label"), f"{where}.label")
        labels = stat.get("labels", {})
        if not isinstance(labels, dict) or len(labels) > MAX_LABEL_LANGUAGES:
            raise ManifestError(f"{where}.labels: up to {MAX_LABEL_LANGUAGES} languages, like {{\"uk\": \"Вбивства\"}}")
        translated = {}
        for code, text in labels.items():
            if not isinstance(code, str) or not LANGUAGE_PATTERN.match(code):
                raise ManifestError(f"{where}.labels: {code!r} is not a language code like uk or pt_BR")
            translated[code] = stat_label(text, f"{where}.labels.{code}")
        source = source_of(stat, sources, where)
        check_match(stat, source, where)
        if "when" in stat:
            compile_condition(stat["when"])
        keep = stat.get("keep", "last")
        if keep not in STAT_KEEPS:
            raise ManifestError(f"{where}.keep: one of {', '.join(STAT_KEEPS)}")
        if keep == "count":
            if "value" in stat:
                raise ManifestError(f"{where}.value: count counts the payloads that match, it takes no value")
            if "when" not in stat and "match" not in stat:
                raise ManifestError(f"{where}: count needs when, match or both")
        elif "value" not in stat:
            raise ManifestError(f"{where}.value: the number to keep, like player.match_stats.kills")
        else:
            compile_condition(stat["value"])
        checked.append({"id": stat["id"], "label": label, "labels": translated, "source": source["id"],
                        "keep": keep})
    return checked


def check_card(card, stats):
    if card is None:
        return [stat["id"] for stat in stats[:MAX_CARD]]
    ids = [stat["id"] for stat in stats]
    if (not isinstance(card, list) or len(card) > MAX_CARD or len(set(map(str, card))) != len(card)
            or not all(isinstance(item, str) for item in card)):
        raise ManifestError(f"card: up to {MAX_CARD} different stat ids")
    for item in card:
        if item not in ids:
            raise ManifestError(f"card: no stat named {item!r}")
    return list(card)


def permissions(manifest: dict) -> list[dict]:
    """What the adapter may do, worked out from its sources: shown before installing, and compared
    before every update. `manifest` is the validated form."""
    found = []
    steam = [game for game in manifest["games"] if game.startswith("steam/")]
    for source in manifest["sources"]:
        if source["type"] == "valve-gsi":
            found.append({"kind": "listen-local", "game": steam[0]})
            found.append({"kind": "game-file-add", "game": steam[0],
                          "path": f"${{install}}/{source['folder']}/{gsi_file_name(manifest['id'])}",
                          "data": sorted(source["data"])})
        else:
            found += [{"kind": "read-file", "path": path} for path in source["paths"]]
    found.append({"kind": "save-clips"})
    return found


def permissions_hash(manifest: dict) -> str:
    canonical = json.dumps({"games": sorted(manifest["games"]), "permissions": permissions(manifest)}, sort_keys=True,
                           separators=(",", ":"))
    return hashlib.sha256(canonical.encode()).hexdigest()


def gsi_file_name(adapter_id: str) -> str:
    return "gamestate_integration_pentad_" + re.sub(r"[^a-z0-9]+", "_", adapter_id) + ".cfg"


# --- Running the rules ---------------------------------------------------------------------------

class Engine:
    """The adapter's rules over a stream of payloads. `feed` takes one payload from a source and
    `tick` lets quiet scopes finish; both return the events that happened, as
    {rule, kind, label, weight, seconds}. Time is in seconds from any monotonic clock."""

    def __init__(self, manifest: dict):
        checked = validate(manifest)
        self.sources = {source["id"]: source for source in checked["sources"]}
        first = checked["sources"][0]["id"]
        self.own = compile_condition(manifest["own"]) if manifest.get("own") else None
        self.remember = []
        for entry in manifest.get("remember", []):
            source = entry.get("source", first)
            self.remember.append({
                "source": source,
                "match": compile_pattern(entry["match"]) if "match" in entry else None,
                "when": compile_condition(entry["when"]) if "when" in entry else None,
                "set": {key: compile_condition(value) for key, value in entry["set"].items()},
            })
        self.scopes = {}
        for name, scope in manifest.get("scopes", {}).items():
            self.scopes[name] = {
                "source": scope.get("source", first),
                "key": compile_condition(scope["key"]),
                "ends": compile_condition(scope["ends"]) if "ends" in scope else None,
                "start": compile_condition(scope["start"]) if "start" in scope else None,
                "quiet": scope.get("quietSeconds", DEFAULT_QUIET),
                "state": None,
            }
        self.rules = []
        for rule in manifest["rules"]:
            when = compile_condition(rule["when"]) if "when" in rule else None
            self.rules.append({
                "id": rule["id"],
                "source": rule.get("source", first),
                "scope": rule.get("scope"),
                "match": compile_pattern(rule["match"]) if "match" in rule else None,
                "when": when,
                "rises": rises_nodes(when) if when else [],
                "emit": check_emit(rule["emit"], rule["id"], "scope" in rule),
            })
        self.stat_shape = checked["stats"]
        self.card = checked["card"]
        self.stats = []
        for stat in manifest.get("stats", []):
            when = compile_condition(stat["when"]) if "when" in stat else None
            self.stats.append({
                "id": stat["id"],
                "source": stat.get("source", first),
                "match": compile_pattern(stat["match"]) if "match" in stat else None,
                "when": when,
                "rises": rises_nodes(when) if when else [],
                "value": compile_condition(stat["value"]) if "value" in stat else None,
                "keep": stat.get("keep", "last"),
            })
        self.values: dict = {}
        self.stats_dirty = False
        self.variables: dict = {}
        self.last: dict = {}

    def payload_scope(self, source_id, payload):
        if self.sources[source_id]["type"] == "log":
            return {"line": payload, "vars": self.variables}
        scope = dict(payload) if isinstance(payload, dict) else {}
        scope["vars"] = self.variables
        return scope

    def feed(self, source_id: str, payload, now: float, catch_up: bool = False) -> list[dict]:
        """`catch_up` is data from before Pentad listened: it fills in what the adapter remembers and
        where rises() starts from, but finds no moments."""
        if source_id not in self.sources:
            return []
        if self.sources[source_id]["type"] == "log":
            if not isinstance(payload, str):
                return []
            payload = payload[:MAX_LINE]
        elif not isinstance(payload, dict):
            return []
        scope = self.payload_scope(source_id, payload)
        events = []
        for entry in self.remember:
            if entry["source"] != source_id:
                continue
            local = with_match(scope, entry["match"], payload)
            if local is None or (entry["when"] is not None and not truthy(evaluate(entry["when"], local))):
                continue
            for key, tree in entry["set"].items():
                value = evaluate(tree, local)
                if isinstance(value, str):
                    value = value[:MAX_VARIABLE]
                if value is None or isinstance(value, (str, int, float, bool)):
                    self.variables[key] = value
        own = self.own is None or truthy(evaluate(self.own, scope))
        # rises() keeps its own memory per rule and field, also when the payload is someone else's.
        risen = {}
        for rule in self.rules:
            if rule["source"] != source_id:
                continue
            for tree in rule["rises"]:
                value = evaluate(tree[2], scope)
                key = (rule["id"], id(tree))
                if tree[1] == "rises":
                    previous = self.last.get(key)
                    if number(value):
                        risen[id(tree)] = own and number(previous) and value > previous
                        self.last[key] = value
                elif value is not None:
                    risen[id(tree)] = own and key in self.last and self.last[key] != value
                    self.last[key] = value
        for stat in self.stats:
            if stat["source"] != source_id:
                continue
            for tree in stat["rises"]:
                value = evaluate(tree[2], scope)
                key = ("stat:" + stat["id"], id(tree))
                if tree[1] == "rises":
                    previous = self.last.get(key)
                    if number(value):
                        risen[id(tree)] = own and number(previous) and value > previous
                        self.last[key] = value
                elif value is not None:
                    risen[id(tree)] = own and key in self.last and self.last[key] != value
                    self.last[key] = value
        if not own or catch_up:
            return events
        self.count_stats(source_id, scope, payload, risen)
        for name, scope_rule in self.scopes.items():
            if scope_rule["source"] == source_id:
                events += self.step_scope(name, scope_rule, scope, payload, risen, now)
        # Without a scope a payload is one moment: of the rules it matches, the weightiest counts.
        best = None
        for rule in self.rules:
            if rule["source"] != source_id or rule["scope"]:
                continue
            local = matches(rule, scope, payload, risen)
            if local is not None and (best is None or rule["emit"]["weight"] > best[0]["emit"]["weight"]):
                best = (rule, local)
        if best is not None:
            events.append(event(best[0], best[1], best[0]["emit"].get("seconds", DEFAULT_SECONDS)))
        return events

    def count_stats(self, source_id, scope, payload, risen):
        for stat in self.stats:
            if stat["source"] != source_id:
                continue
            local = matches(stat, scope, payload, risen)
            if local is None:
                continue
            if stat["keep"] == "count":
                value = 1
            else:
                value = evaluate(stat["value"], local)
                if not number(value) or not math.isfinite(value):
                    continue
            before = self.values.get(stat["id"])
            if stat["keep"] in ("sum", "count"):
                after = (before or 0) + value
            elif stat["keep"] == "max":
                after = value if before is None else max(before, value)
            elif stat["keep"] == "min":
                after = value if before is None else min(before, value)
            else:
                after = value
            after = max(-MAX_STAT_VALUE, min(MAX_STAT_VALUE, after))
            if after != before:
                self.values[stat["id"]] = after
                self.stats_dirty = True

    def take_stats(self):
        """The stats once they changed since the last call, else None: [{id, label, labels, value}]
        in manifest order, only those with a value yet, and `card`, the ids the island shows."""
        if not self.stats_dirty:
            return None
        self.stats_dirty = False
        items = []
        for stat in self.stat_shape:
            if stat["id"] not in self.values:
                continue
            value = self.values[stat["id"]]
            value = int(value) if float(value).is_integer() else round(float(value), 1)
            items.append({"id": stat["id"], "label": stat["label"], "labels": stat["labels"], "value": value})
        return {"items": items, "card": [item for item in self.card if item in self.values]}

    def step_scope(self, name, scope_rule, scope, payload, risen, now):
        events = []
        key = evaluate(scope_rule["key"], scope)
        state = scope_rule["state"]
        if state is None or state["key"] != key:
            if state is not None and state["best"] and not state["done"]:
                events.append(finish(state, now))
            state = scope_rule["state"] = {"key": key, "best": None, "since": 0.0, "improved": 0.0, "done": False}
        if state["done"]:
            return events
        if scope_rule["start"] is not None and not state["since"] and truthy(evaluate(scope_rule["start"], scope)):
            state["since"] = now
        for rule in self.rules:
            if rule["scope"] != name:
                continue
            local = matches(rule, scope, payload, risen)
            if local is None:
                continue
            if state["best"] is None or rule["emit"]["weight"] > state["best"]["rule"]["emit"]["weight"]:
                state["best"] = {"rule": rule, "scope": local}
                state["improved"] = now
                if not state["since"]:
                    state["since"] = now
        ended = scope_rule["ends"] is not None and truthy(evaluate(scope_rule["ends"], scope))
        if state["best"] and (ended or now - state["improved"] >= scope_rule["quiet"]):
            events.append(finish(state, now))
        return events

    def tick(self, now: float) -> list[dict]:
        events = []
        for scope_rule in self.scopes.values():
            state = scope_rule["state"]
            if state and state["best"] and not state["done"] and now - state["improved"] >= scope_rule["quiet"]:
                events.append(finish(state, now))
        return events


def with_match(scope, pattern, payload):
    if pattern is None:
        return scope
    found = pattern.search(payload) if isinstance(payload, str) else None
    if not found:
        return None
    local = dict(scope)
    local["m"] = {key: value for key, value in found.groupdict().items() if value is not None}
    return local


def matches(rule, scope, payload, risen):
    local = with_match(scope, rule["match"], payload)
    if local is None:
        return None
    if rule["when"] is not None and not truthy(evaluate(rule["when"], local, risen)):
        return None
    return local


def finish(state, now):
    state["done"] = True
    best = state["best"]
    seconds = math.ceil(now - (state["since"] or state["improved"]) + LEAD_SECONDS)
    return event(best["rule"], best["scope"], max(5, min(MAX_SECONDS, seconds)))


def event(rule, scope, seconds):
    emit = rule["emit"]
    return {"rule": rule["id"], "kind": emit["kind"], "label": fill_label(emit["label"], scope),
            "weight": emit["weight"], "seconds": int(seconds)}


def fill_label(label, scope):
    def slot(found):
        root, name = found.group(1).split(".", 1)
        value = (scope.get("m") if root == "m" else scope.get("vars")) or {}
        value = value.get(name)
        return str(value) if isinstance(value, (str, int, float)) and not isinstance(value, bool) else ""
    text = re.sub(r"\{((?:m|vars)\.[A-Za-z_][A-Za-z0-9_]*)\}", slot, label)
    text = "".join(char for char in text if char.isprintable()).strip()
    return (text[:MAX_LABEL - 1] + "…") if len(text) > MAX_LABEL else text
