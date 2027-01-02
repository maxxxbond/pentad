#!/usr/bin/env python3
"""A deterministic protocol test double; the SVG is not a scannable QR code."""
import json
import os
import sys
import time

if sys.argv[1:] == ["list"]:
    print(json.dumps({"protocol": 1, "qrProtocol": 1, "qrThemes": [
        {"id": "fixture", "label": "Fixture", "foreground": "000000",
         "background": "FFFFFF", "shape": "square", "frame": "none", "eye": "square"}
    ], "operations": [{"id": "image.barcode", "minimum": 1, "maximum": 20,
                        "readOnly": True, "missing": [], "optionFields": [{"id": "qrOnly", "kind": "boolean"}]}]}))
elif sys.argv[1:] == ["--version"]:
    print("0.1.0-fixture")
elif sys.argv[1:] == ["run", "--protocol", "1"]:
    data = json.load(sys.stdin)
    if data.get("operation") != "image.barcode" or len(data.get("inputs", [])) != 1:
        sys.exit(2)
    text = os.environ.get("PENTAD_QR_FIXTURE_TEXT", "pentad fixture")
    print(json.dumps({"ok": True, "outputs": [], "truncated": False, "codes": [
        {"type": "QR-Code", "inputIndex": 0, "bounds": None, "text": text}
    ] if text else []}))
elif sys.argv[1:] == ["qr", "--protocol", "1"]:
    data = json.load(sys.stdin)
    if data.get("operation") != "preview":
        sys.exit(2)
    # A short bounded delay lets the fixture exercise cancellation.
    time.sleep(0.1)
    print(json.dumps({"ok": True, "matrix": ["0" * 21] * 21,
                      "svg": '<svg viewBox="0 0 29 29"><g transform="translate(4,4)"><rect width="21" height="21"/></g></svg>',
                      "frame": "none", "eye": "square", "gradient": False,
                      "gradientEnd": "", "eyeOuter": "", "eyeCenter": ""}))
else:
    sys.exit(2)
