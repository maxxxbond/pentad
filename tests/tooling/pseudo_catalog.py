"""A pseudo-language for the helpers' translation tests.

Every message that any catalog in quickshell/catalogs/ translates becomes "[English text]" in a
catalog named xx, so a test sees which output went through the translation function without
depending on a real language.
"""
from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOGS = ROOT / "quickshell/catalogs"


def write_pseudo_catalog(directory: Path, code: str = "xx") -> Path:
    messages: dict = {}
    for path in sorted(CATALOGS.glob("*.json")):
        if path.name == "index.json":
            continue
        for key, value in json.loads(path.read_text(encoding="utf-8")).get("messages", {}).items():
            source = key.split("|", 1)[1] if "|" in key else key
            messages[key] = {"one": f"[{source}]", "other": f"[{source}]"} if isinstance(value, dict) else f"[{source}]"
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / f"{code}.json"
    target.write_text(json.dumps({"name": "Pseudo", "locale": f"{code}_XX", "plural": "one-other", "messages": messages},
                                 ensure_ascii=False), encoding="utf-8")
    return target
