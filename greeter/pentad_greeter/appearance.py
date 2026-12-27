"""Bounded appearance exchange. Root never decodes an input image or opens a supplied path."""
from __future__ import annotations

import fcntl
import json
import os
import re
import shutil
import stat
import struct
import tempfile
import uuid
import zlib
from pathlib import Path

from . import policy

STORE = Path("/var/lib/pentad-greeter/appearance")
MAX_WIDTH = 1920
MAX_HEIGHT = 1080
MAX_HEADER = 8192
MAGIC = b"PGAS1\0"
GENERATION = re.compile(r"gen-[0-9a-f]{32}")
FILL = ("crop", "fit", "stretch", "tile", "center")


def validate_metadata(data):
    limits = {"clock_size": (64, 144), "card_radius": (12, 36)}
    required = {"version", "palette", "wallpaper"}
    optional = {"fill", "tint", "blur", "clock_24h", "show_date", *limits}
    if not isinstance(data, dict) or set(data)-required-optional or required-set(data) or type(data["version"]) is not int or data["version"] != 1:
        raise policy.PolicyError("Invalid snapshot metadata")
    policy.validate_palette(data["palette"], required=True)
    wallpaper = data["wallpaper"]
    if wallpaper is not None:
        if not isinstance(wallpaper,dict) or set(wallpaper)!={"width","height"}:
            raise policy.PolicyError("Invalid snapshot pixel geometry")
        w,h=wallpaper["width"],wallpaper["height"]
        if type(w) is not int or type(h) is not int or not (1<=w<=MAX_WIDTH and 1<=h<=MAX_HEIGHT):
            raise policy.PolicyError("Snapshot image exceeds bounded geometry")
    if "fill" in data and data["fill"] not in FILL:
        raise policy.PolicyError("Invalid snapshot wallpaper fill")
    for key in ("tint","blur"):
        if key in data and (type(data[key]) not in (int,float) or not 0<=data[key]<=1):
            raise policy.PolicyError("Invalid snapshot effect")
    for key in ("clock_24h","show_date"):
        if key in data and type(data[key]) is not bool:
            raise policy.PolicyError("Invalid snapshot clock flag")
    for key,(low,high) in limits.items():
        if key in data and (type(data[key]) is not int or not low<=data[key]<=high):
            raise policy.PolicyError("Invalid snapshot appearance size")
    return data


def pixel_size(data):
    w=data["wallpaper"]
    return 0 if w is None else w["width"]*w["height"]*4


def read_exact(stream,size):
    data=stream.read(size)
    if len(data)!=size:
        raise policy.PolicyError("Truncated snapshot")
    return data


def unique_object(pairs):
    result={}
    for key,value in pairs:
        if key in result:
            raise policy.PolicyError("Duplicate snapshot field")
        result[key]=value
    return result


def parse_json(data):
    try:
        def invalid_constant(_): raise policy.PolicyError("Nonfinite snapshot value")
        return json.loads(data,object_pairs_hook=unique_object,parse_constant=invalid_constant)
    except (ValueError,TypeError,UnicodeError,RecursionError) as exc:
        raise policy.PolicyError("Invalid snapshot JSON") from exc


def encode_request(metadata,pixels):
    validate_metadata(metadata)
    if len(pixels)!=pixel_size(metadata):
        raise policy.PolicyError("Snapshot pixel length mismatch")
    header=json.dumps(metadata,separators=(",",":"),allow_nan=False).encode("utf-8")
    if len(header)>MAX_HEADER:
        raise policy.PolicyError("Snapshot metadata too large")
    return MAGIC+struct.pack(">I",len(header))+header+pixels


def read_request(stream):
    if read_exact(stream,len(MAGIC))!=MAGIC:
        raise policy.PolicyError("Unknown snapshot format")
    size=struct.unpack(">I",read_exact(stream,4))[0]
    if not 0<size<=MAX_HEADER:
        raise policy.PolicyError("Invalid snapshot header length")
    metadata=validate_metadata(parse_json(read_exact(stream,size)))
    pixels=read_exact(stream,pixel_size(metadata))
    if stream.read(1):
        raise policy.PolicyError("Unexpected trailing snapshot data")
    return metadata,pixels


def canonical_png(w,h,pixels):
    # No PNG/JPEG/WebP parsing in the privileged process. Build a minimal PNG from
    # raw bounded RGBA bytes, with no EXIF, profiles, comments or source paths.
    def chunk(tag,body):
        return struct.pack(">I",len(body))+tag+body+struct.pack(">I",zlib.crc32(tag+body)&0xffffffff)
    rows=bytearray()
    stride=w*4
    for i in range(h):
        rows.append(0)
        rows.extend(pixels[i*stride:(i+1)*stride])
    return b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",w,h,8,6,0,0,0))+chunk(b"IDAT",zlib.compress(rows,6))+chunk(b"IEND",b"")


def fsync_dir(path):
    fd=os.open(path,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
    try: os.fsync(fd)
    finally: os.close(fd)


def write_new(path,data,mode=0o644):
    fd=os.open(path,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,mode)
    with os.fdopen(fd,"wb") as file:
        os.fchmod(file.fileno(),mode)
        file.write(data)
        file.flush()
        os.fsync(file.fileno())


class SnapshotStore:
    """Fixed root-owned store. Pointer replacement is the sole commit point."""
    def __init__(self, path=STORE, *, root=Path("/"), owner=0):
        self.path,self.root,self.owner=Path(path),Path(root),owner

    def ensure(self,create=False):
        policy.trusted(self.path.parent,self.root,self.owner,directory=True)
        if create:
            try: self.path.mkdir(mode=0o755)
            except FileExistsError: pass
        policy.trusted(self.path,self.root,self.owner,directory=True)

    def lock(self):
        self.ensure(create=True)
        fd=os.open(self.path/".lock",os.O_RDWR|os.O_CREAT|os.O_NOFOLLOW|os.O_NONBLOCK,0o600)
        try:
            st=os.fstat(fd)
            if not stat.S_ISREG(st.st_mode) or st.st_uid!=self.owner or st.st_mode&0o077 or st.st_nlink!=1:
                raise policy.PolicyError("Unsafe appearance store lock")
            fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
            return fd
        except BaseException:
            os.close(fd)
            raise

    def pointer(self):
        path=self.path/"current.json"
        if not path.exists() and not path.is_symlink():
            return {"current":None,"previous":None}
        info=parse_json(policy.read_text(path,self.root,self.owner,MAX_HEADER))
        if (not isinstance(info,dict) or set(info)!={"current","previous"}
                or any(v is not None and (not isinstance(v,str) or not GENERATION.fullmatch(v)) for v in info.values())
                or info["current"] is None and info["previous"] is not None
                or info["current"] and info["current"]==info["previous"]):
            raise policy.PolicyError("Invalid appearance generation pointer")
        return info

    def generation(self,name):
        if not isinstance(name,str) or not GENERATION.fullmatch(name):
            raise policy.PolicyError("Invalid appearance generation")
        directory=self.path/name
        policy.trusted(directory,self.root,self.owner,directory=True)
        meta=validate_metadata(parse_json(policy.read_text(directory/"snapshot.json",self.root,self.owner,MAX_HEADER)))
        wallpaper=""
        if meta["wallpaper"] is not None:
            file=policy.trusted(directory/"wallpaper.png",self.root,self.owner)
            if file.stat().st_size>MAX_WIDTH*MAX_HEIGHT*4+65536:
                raise policy.PolicyError("Snapshot wallpaper too large")
            with file.open("rb") as f: header=f.read(24)
            expected=struct.pack(">II",meta["wallpaper"]["width"],meta["wallpaper"]["height"])
            if len(header)!=24 or header[:16]!=b"\x89PNG\r\n\x1a\n\0\0\0\x0dIHDR" or header[16:24]!=expected:
                raise policy.PolicyError("Snapshot wallpaper geometry mismatch")
            wallpaper=str(file)
        return meta,wallpaper

    def read(self):
        # A corrupt optional snapshot never overwrites immutable administrator policy.
        try:
            self.ensure()
            name=self.pointer()["current"]
            return self.generation(name) if name else ({}, "")
        except (OSError,ValueError):
            return {},""

    def replace_pointer(self,current,previous):
        temp=self.path/(".pointer-"+uuid.uuid4().hex)
        try:
            write_new(temp,json.dumps({"current":current,"previous":previous},separators=(",",":")).encode("utf-8"))
            os.replace(temp,self.path/"current.json")
        finally:
            temp.unlink(missing_ok=True)
        # Replacement already happened. A durability failure is distinguished from a
        # rejected sync; callers must not automatically retry or remove the generation.
        try: fsync_dir(self.path)
        except OSError: return False
        return True

    def publish(self,metadata,pixels):
        validate_metadata(metadata)
        if len(pixels)!=pixel_size(metadata):
            raise policy.PolicyError("Snapshot pixels do not match metadata")
        fd=self.lock()
        temp=None
        generation=None
        committed=False
        try:
            old=self.pointer()["current"]
            if old: self.generation(old)  # corrupt old selection is a blocker for safe rollback
            temp=Path(tempfile.mkdtemp(prefix=".stage-",dir=self.path))
            write_new(temp/"snapshot.json",json.dumps(metadata,separators=(",",":"),allow_nan=False).encode("utf-8"))
            geometry=metadata["wallpaper"]
            if geometry is not None:
                write_new(temp/"wallpaper.png",canonical_png(geometry["width"],geometry["height"],pixels))
            temp.chmod(0o755)
            fsync_dir(temp)
            name="gen-"+uuid.uuid4().hex
            generation=self.path/name
            os.rename(temp,generation);temp=None
            fsync_dir(self.path)
            self.generation(name)
            durable=self.replace_pointer(name,old);committed=True
            # Keep current, previous, and one older generation for read-only readers
            # that already opened a pointer. Never recurse into an unknown name.
            if durable: self.prune(name,old)
            return durable
        finally:
            if temp is not None: shutil.rmtree(temp)
            if generation is not None and not committed:
                # The pointer may have changed right before interruption. Never remove
                # a referenced generation unless its absence is conclusively proven.
                try:
                    pointer=self.pointer()
                    if generation.name not in pointer.values(): shutil.rmtree(generation)
                except (OSError,ValueError): pass
            os.close(fd)

    def rollback(self):
        fd=self.lock()
        try:
            ptr=self.pointer()
            if not ptr["previous"]:
                raise policy.PolicyError("No previous appearance snapshot")
            self.generation(ptr["current"]);self.generation(ptr["previous"])
            return self.replace_pointer(ptr["previous"],ptr["current"])
        finally: os.close(fd)

    def prune(self,current,previous):
        # Root-only fixed names and known contents. Failure to prune is harmless.
        try:
            others=[]
            for item in self.path.iterdir():
                if item.name in (current,previous) or not GENERATION.fullmatch(item.name): continue
                try:
                    policy.trusted(item,self.root,self.owner,directory=True)
                    children=list(item.iterdir())
                    if not children or any(p.name not in ("snapshot.json","wallpaper.png") for p in children): continue
                    for p in children: policy.trusted(p,self.root,self.owner)
                    others.append((item.stat().st_mtime_ns,item))
                except (OSError,ValueError): continue
            for _,item in sorted(others,reverse=True)[1:]:
                # Never remove any unexpected file or follow symlinks.
                for file in item.iterdir(): file.unlink()
                item.rmdir()
        except (OSError,ValueError): pass
