"""Authenticated desktop-side Sync Now. Image decoding only as the ordinary user."""
from __future__ import annotations

import argparse
import os
import stat
import subprocess
import sys
from pathlib import Path

from . import policy
from .appearance import MAX_WIDTH,MAX_HEIGHT,MAX_HEADER,FILL,encode_request,parse_json

HELPER="/usr/lib/pentad-greeter/pentad-greeter-appearance-helper"
PKEXEC="/usr/bin/pkexec"


def read_source(path,limit):
    # Explicit, user-authorized desktop file; never follow a FIFO, device, or symlink.
    fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
    with os.fdopen(fd,"rb") as file:
        info=os.fstat(file.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_size>limit:
            raise policy.PolicyError("Unsupported or oversized source")
        data=file.read(limit+1)
        if len(data)>limit:
            raise policy.PolicyError("Source exceeds size limit")
        return data


def decode_wallpaper(path):
    from PySide6.QtCore import QBuffer,QByteArray,QIODevice,QSize,Qt
    from PySide6.QtGui import QImage,QImageReader
    data=read_source(path,20*1024*1024)
    buffer=QBuffer()
    buffer.setData(QByteArray(data))
    if not buffer.open(QIODevice.OpenModeFlag.ReadOnly): raise policy.PolicyError("Cannot read source image")
    QImageReader.setAllocationLimit(128)
    reader=QImageReader(buffer)
    reader.setDecideFormatFromContent(True)
    reader.setAutoTransform(True)
    size=reader.size()
    if (not reader.canRead() or bytes(reader.format()).lower() not in (b"png", b"jpeg", b"jpg", b"webp")
            or not size.isValid() or size.width()>8192 or size.height()>8192 or size.width()*size.height()>32000000):
        raise policy.PolicyError("Unsupported or oversized source image")
    if reader.imageCount()>1:
        raise policy.PolicyError("Please choose a static wallpaper image")
    scaled=size.scaled(QSize(MAX_WIDTH,MAX_HEIGHT),Qt.AspectRatioMode.KeepAspectRatio)
    if scaled.width()<size.width() or scaled.height()<size.height():
        reader.setScaledSize(scaled)
    image=reader.read()
    if image.isNull(): raise policy.PolicyError("Cannot decode source image")
    if image.width()>MAX_WIDTH or image.height()>MAX_HEIGHT:
        image=image.scaled(MAX_WIDTH,MAX_HEIGHT,Qt.AspectRatioMode.KeepAspectRatio,Qt.TransformationMode.SmoothTransformation)
    image=image.convertToFormat(QImage.Format.Format_RGBA8888)
    if image.bytesPerLine()!=image.width()*4:
        raise policy.PolicyError("Unexpected image stride")
    return {"width":image.width(),"height":image.height()},bytes(image.constBits())


def send_request(args, payload, *, runner=subprocess.run):
    # No sudo fallback, no caller-selected program/path for root, no shell, and no
    # custom polkit action rule. The distro's normal admin challenge is authoritative.
    result=runner([PKEXEC,HELPER,args],input=payload,check=False)
    return result.returncode


def main():
    parser=argparse.ArgumentParser(description="Publish a manual system login appearance snapshot.")
    mode=parser.add_subparsers(dest="action",required=True)
    pub=mode.add_parser("publish")
    palette=pub.add_mutually_exclusive_group(required=True)
    palette.add_argument("--palette-json",help="Complete JSON color palette")
    palette.add_argument("--palette-file",help="Read palette from a local desktop file")
    wall=pub.add_mutually_exclusive_group(required=True)
    wall.add_argument("--wallpaper",help="Explicit static wallpaper image")
    wall.add_argument("--palette-only",action="store_true",help="Do not copy an image")
    pub.add_argument("--fill",choices=FILL)
    pub.add_argument("--tint",type=float)
    pub.add_argument("--blur",type=float)
    pub.add_argument("--clock-size",type=int)
    pub.add_argument("--card-radius",type=int)
    pub.add_argument("--clock-24h",action=argparse.BooleanOptionalAction,default=None)
    pub.add_argument("--show-date",action=argparse.BooleanOptionalAction,default=None)
    pub.add_argument("--yes",action="store_true",help="Only after an explicit user confirmation")
    rollback=mode.add_parser("rollback")
    rollback.add_argument("--yes",action="store_true")
    args=parser.parse_args()
    if os.geteuid()==0:
        print("Run the Sync Now client as your logged-in user, never as root.",file=sys.stderr)
        return 2
    try:
        # Validate trusted installed executable paths; user paths are processed only
        # unprivileged by the client above the authentication boundary.
        for path in (PKEXEC,HELPER): policy.trusted(Path(path),resolve=True)
        if not args.yes:
            text="Publish a copy of the selected appearance on the login screen for all local users?"
            if args.action=="rollback": text="Restore the previous login appearance snapshot?"
            if not sys.stdin.isatty() or input(text+" [y/N] ").strip().lower() not in ("y","yes"):
                print("Cancelled. No changes.")
                return 130
        payload=b""
        if args.action=="publish":
            source=args.palette_json.encode("utf-8") if args.palette_json is not None else read_source(args.palette_file,MAX_HEADER)
            if len(source)>MAX_HEADER: raise policy.PolicyError("Palette metadata exceeds size limit")
            palette=parse_json(source)
            policy.validate_palette(palette,required=True)
            pixels=b""
            image=None
            if args.wallpaper:
                image,pixels=decode_wallpaper(args.wallpaper)
            metadata={"version":1,"palette":palette,"wallpaper":image}
            for key in ("fill","tint","blur","clock_size","card_radius","clock_24h","show_date"):
                value=getattr(args,key)
                if value is not None:metadata[key]=value
            payload=encode_request(metadata,pixels)
        return send_request(args.action,payload)
    except (OSError,ValueError,ImportError):
        print("Could not prepare or authorize the appearance snapshot. Existing snapshot was not intentionally changed.",file=sys.stderr)
        return 1
    except (EOFError,KeyboardInterrupt):
        print("Cancelled. Inspect snapshot status if authentication already completed.",file=sys.stderr)
        return 130
