#!/usr/bin/env python3
"""Make Google's 3D Noto emoji usable in Qt Quick.

Google ships the 3D emoji (Arch: noto-fonts-emoji-3d) as an sbix font named "Noto Color Emoji". Qt Quick
draws sbix glyphs blank, and fontconfig prefers that font over the flat one, so installing it leaves Pentad
and other Qt Quick programs with empty emoji. This helper rewrites the same pictures as a CBDT font, the
format of the flat Noto emoji that Qt draws, under the user's font directory, and writes a fontconfig file
that hides the other "Noto Color Emoji" files by their paths. Qt does not choose between several fonts of
one family by version, so only hiding them makes every program use the copy.

Without an sbix "Noto Color Emoji" the helper removes its copy and its fontconfig file, so the flat emoji
come back; with an unchanged one it does nothing. Only a new or updated source needs fontTools (Arch:
python-fonttools); the check itself reads a few bytes.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
from xml.sax.saxutils import escape
from pathlib import Path

FAMILY = "Noto Color Emoji"
OUTPUT_NAME = "NotoColorEmoji-3D-Qt.ttf"
STAMP_NAME = "emoji-3d.json"
CONF_NAME = "90-pentad-emoji-3d.conf"
FORMAT_VERSION = 1
# Variants that miss flags or are drawn for watches; the full set is preferred when several are installed.
PARTIAL_MARKERS = ("noflags", "flagsonly", "watch")


def output_directory(env=os.environ) -> Path:
    data = env.get("XDG_DATA_HOME") or str(Path(env.get("HOME", "~")).expanduser() / ".local/share")
    return Path(data) / "fonts" / "pentad"


def conf_path(env=os.environ) -> Path:
    config = env.get("XDG_CONFIG_HOME") or str(Path(env.get("HOME", "~")).expanduser() / ".config")
    return Path(config) / "fontconfig" / "conf.d" / CONF_NAME


def table_tags(path: Path) -> set[str]:
    """The table tags of a TrueType/OpenType file, read from its header; empty when it is not one."""
    try:
        with path.open("rb") as handle:
            header = handle.read(12)
            if len(header) < 12 or header[:4] not in (b"\x00\x01\x00\x00", b"true", b"OTTO"):
                return set()
            count = struct.unpack(">H", header[4:6])[0]
            records = handle.read(16 * count)
    except OSError:
        return set()
    return {records[i:i + 4].decode("latin-1") for i in range(0, len(records) - 15, 16)}


def emoji_files(own: Path, env=None) -> list[Path]:
    """Files fontconfig knows for the emoji family, without the helper's own copy."""
    command = shutil.which("fc-list", path=(env or os.environ).get("PATH"))
    if not command:
        return []
    try:
        listed = subprocess.run([command, "--format", "%{file}\n", FAMILY], capture_output=True, text=True,
                                timeout=20, check=False, env=env).stdout
    except (OSError, subprocess.SubprocessError):
        return []
    files = []
    for line in listed.splitlines():
        path = Path(line.strip())
        if line.strip() and path.parent != own and path not in files:
            files.append(path)
    return files


def pick_source(files: list[Path]) -> Path | None:
    """The sbix emoji file to convert: the full set before partial variants, then the smallest pictures."""
    candidates = [path for path in files if "sbix" in table_tags(path)]
    if not candidates:
        return None

    def rank(path: Path):
        partial = any(marker in path.name.lower() for marker in PARTIAL_MARKERS)
        try:
            size = path.stat().st_size
        except OSError:
            size = 0
        return (partial, size, str(path))

    return min(candidates, key=rank)


def fingerprint(source: Path) -> dict:
    info = source.stat()
    return {"format": FORMAT_VERSION, "source": str(source), "size": info.st_size, "mtime_ns": info.st_mtime_ns}


def read_stamp(path: Path) -> dict | None:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def convert(source: Path, destination: Path) -> int:
    """Write the largest sbix strike of source as a CBDT font; returns the number of pictures."""
    from fontTools.ttLib import TTFont, newTable
    from fontTools.ttLib.tables import E_B_L_C_ as eblc
    from fontTools.ttLib.tables.BitmapGlyphMetrics import SmallGlyphMetrics
    from fontTools.ttLib.tables.C_B_D_T_ import cbdt_bitmap_format_17

    font = TTFont(str(source))
    order = font.getGlyphOrder()
    sizes = [max(font["sbix"].strikes)]

    def strike_glyphs(ppem: int) -> dict[int, tuple[str, object]]:
        strike = font["sbix"].strikes[ppem]

        def picture(name: str, seen: tuple = ()) -> bytes | None:
            glyph = strike.glyphs.get(name)
            if glyph is None:
                return None
            if glyph.graphicType == "dupe":  # the same picture as another glyph
                target = getattr(glyph, "referenceGlyphName", None)
                return picture(target, seen + (name,)) if target and target not in seen else None
            return glyph.imageData if glyph.graphicType == "png " else None

        scale = ppem / font["head"].unitsPerEm
        ascent = round(font["hhea"].ascent * scale)
        descent = round(font["hhea"].descent * scale)
        glyphs: dict[int, tuple[str, object]] = {}
        for index, name in enumerate(order):
            data = picture(name)
            if not data or data[:8] != b"\x89PNG\r\n\x1a\n" or len(data) < 24:
                continue
            width, height = struct.unpack(">II", data[16:24])
            advance = round(font["hmtx"][name][0] * scale)
            metrics = SmallGlyphMetrics()
            metrics.width, metrics.height = width, height
            # Centred in the advance and in the line, as the flat Noto emoji sit.
            metrics.BearingX = max(0, (advance - width) // 2)
            metrics.BearingY = ascent - round(((ascent - descent) - height) / 2)
            metrics.Advance = advance
            glyph = cbdt_bitmap_format_17(data=None, ttFont=font)
            glyph.metrics, glyph.imageData = metrics, data
            glyphs[index] = (name, glyph)
        return glyphs

    def line_metrics(ascent: int, descent: int, widest: int) -> object:
        line = eblc.SbitLineMetrics()
        for key in ("caretSlopeNumerator", "caretSlopeDenominator", "caretOffset", "minOriginSB", "minAdvanceSB",
                    "maxBeforeBL", "minAfterBL", "pad1", "pad2"):
            setattr(line, key, 0)
        line.ascender, line.descender, line.widthMax = ascent, descent, widest
        return line

    locations, data, count = [], [], 0
    for ppem in sizes:
        glyphs = strike_glyphs(ppem)
        if not glyphs:
            continue
        count = max(count, len(glyphs))
        runs: list[list[int]] = []
        for index in sorted(glyphs):
            if runs and index == runs[-1][-1] + 1:
                runs[-1].append(index)
            else:
                runs.append([index])
        scale = ppem / font["head"].unitsPerEm
        ascent, descent = round(font["hhea"].ascent * scale), round(font["hhea"].descent * scale)
        widest = max(glyph.metrics.width for _, glyph in glyphs.values())
        size = eblc.BitmapSizeTable()
        size.colorRef = 0
        size.hori, size.vert = line_metrics(ascent, descent, widest), line_metrics(ascent, descent, widest)
        size.startGlyphIndex, size.endGlyphIndex = runs[0][0], runs[-1][-1]
        size.ppemX = size.ppemY = ppem
        size.bitDepth, size.flags = 32, 1
        location = eblc.Strike()
        location.bitmapSizeTable = size
        location.indexSubTables = []
        for run in runs:
            sub = eblc.eblc_index_sub_table_1(data=None, ttFont=font)
            sub.indexFormat, sub.imageFormat = 1, 17
            sub.firstGlyphIndex, sub.lastGlyphIndex = run[0], run[-1]
            sub.names = [glyphs[index][0] for index in run]
            sub.locations = []
            location.indexSubTables.append(sub)
        locations.append(location)
        data.append({glyphs[index][0]: glyphs[index][1] for index in sorted(glyphs)})
    if not locations:
        raise ValueError("the sbix font has no PNG pictures")

    cblc = newTable("CBLC")
    cblc.version, cblc.strikes = 3.0, locations
    cbdt = newTable("CBDT")
    cbdt.version, cbdt.strikeData = 3.0, data
    for tag in ("sbix", "glyf", "loca"):
        if tag in font:
            del font[tag]
    font["maxp"].tableVersion = 0x00005000
    font["CBDT"], font["CBLC"] = cbdt, cblc
    for record in font["name"].names:
        if record.nameID == 5:
            record.string = f"{record.toUnicode()}; CBDT copy for Qt"
    font.save(str(destination))
    return count


def needs_fonttools(env=None) -> bool:
    """True when a 3D emoji font is installed and fontTools, which converts it, is not."""
    import importlib.util
    if importlib.util.find_spec("fontTools") is not None:
        return False
    # Without fontTools nothing was ever converted or hidden, so fc-list still shows the sbix file.
    return pick_source(emoji_files(output_directory(env or os.environ), env)) is not None


def refresh_cache(directory: Path) -> None:
    if shutil.which("fc-cache"):
        try:
            subprocess.run(["fc-cache", str(directory)], capture_output=True, timeout=120, check=False)
        except (OSError, subprocess.SubprocessError):
            pass


def remove_copy(directory: Path, conf: Path) -> bool:
    removed = False
    for path in (directory / OUTPUT_NAME, directory / STAMP_NAME, conf):
        try:
            path.unlink()
            removed = True
        except FileNotFoundError:
            pass
    return removed


def write_conf(conf: Path, hidden: list[Path]) -> None:
    """Hide the given font files from fontconfig, and so from every program that lists fonts through it."""
    # fontconfig globs have no escape, so a path with a glob character could hide other files.
    globs = "".join(f"<glob>{escape(str(path))}</glob>" for path in hidden if not set("*?[") & set(str(path)))
    text = ('<?xml version="1.0"?>\n<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">\n'
            "<!-- Written by Pentad (pentad_emoji.py): the 3D emoji in Qt's format replace these files. -->\n"
            f"<fontconfig><selectfont><rejectfont>{globs}</rejectfont></selectfont></fontconfig>\n")
    try:
        if conf.read_text(encoding="utf-8") == text:
            return
    except OSError:
        pass
    conf.parent.mkdir(parents=True, exist_ok=True)
    conf.write_text(text, encoding="utf-8")


def existing(paths) -> list[Path]:
    found = []
    for value in paths or []:
        path = Path(value) if isinstance(value, (str, Path)) and value else None
        if path is not None and path.is_file() and path not in found:
            found.append(path)
    return found


def run(directory: Path, conf: Path, quiet: bool = False, files: list[Path] | None = None) -> int:
    say = (lambda *_: None) if quiet else print
    stamp = read_stamp(directory / STAMP_NAME) or {}
    # The files this helper hid no longer show in fc-list, so the stamp remembers them.
    hidden_before = stamp.get("hidden") if isinstance(stamp.get("hidden"), list) else []
    remembered = existing([stamp.get("source")] + hidden_before)
    visible = emoji_files(directory) if files is None else files
    candidates = existing(visible + remembered)
    source = pick_source(candidates)
    if source is None:
        if remove_copy(directory, conf):
            refresh_cache(directory)
            say("No 3D emoji font is installed; removed Pentad's copy.")
        else:
            say("No 3D emoji font is installed; nothing to do.")
        return 0
    hidden = sorted(path for path in candidates if path.parent != directory)
    current = fingerprint(source)
    if all(stamp.get(key) == value for key, value in current.items()) and (directory / OUTPUT_NAME).is_file():
        if stamp.get("hidden") != [str(path) for path in hidden]:
            write_conf(conf, hidden)
            write_stamp(directory, current, hidden)
            refresh_cache(directory)
        say(f"3D emoji are ready ({directory / OUTPUT_NAME}).")
        return 0
    try:
        import fontTools  # noqa: F401
    except ImportError:
        print("3D emoji need fontTools (Arch: python-fonttools); until it is installed Qt shows them blank.",
              file=sys.stderr)
        return 1
    directory.mkdir(parents=True, exist_ok=True)
    handle, temporary = tempfile.mkstemp(prefix=".emoji-3d-", suffix=".ttf", dir=directory)
    os.close(handle)
    try:
        count = convert(source, Path(temporary))
        os.chmod(temporary, 0o644)
        os.replace(temporary, directory / OUTPUT_NAME)
    except Exception as error:  # a broken or unexpected font must not stop the shell from starting
        Path(temporary).unlink(missing_ok=True)
        print(f"Could not convert {source}: {error}", file=sys.stderr)
        return 1
    write_conf(conf, hidden)
    write_stamp(directory, current, hidden)
    refresh_cache(directory)
    say(f"Converted {count} 3D emoji from {source} to {directory / OUTPUT_NAME}.")
    return 0


def write_stamp(directory: Path, current: dict, hidden: list[Path]) -> None:
    data = dict(current, hidden=[str(path) for path in hidden])
    (directory / STAMP_NAME).write_text(json.dumps(data) + "\n", encoding="utf-8")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--quiet", action="store_true", help="print only errors")
    args = parser.parse_args(argv)
    return run(output_directory(), conf_path(), quiet=args.quiet)


if __name__ == "__main__":
    sys.exit(main())
