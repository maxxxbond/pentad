#!/usr/bin/env python3
"""One-request JSON stdin/stdout entry point for the Pentad file helper."""
import errno
import json
import os
import argparse
import sys

from pentad_files import (
    CONFIG_NAMES, STATE_NAMES, Conflict, InvalidDocument, ReadOnly, StoreError,
    artwork_commit, artwork_copy_local, artwork_decode_data, artwork_prepare, artwork_remove, artwork_touch,
    checkpoint_document, read_document, restore_document, write_document,
)

def _failure(exc: Exception, *, writing: bool = False) -> dict:
    if isinstance(exc, Conflict):
        return {"ok": False, "reason": "conflict"}
    if isinstance(exc, ReadOnly):
        return {"ok": False, "reason": "read-only"}
    if writing and isinstance(exc, OSError) and exc.errno in (errno.EROFS, errno.EACCES, errno.EPERM):
        return {"ok": False, "reason": "read-only"}
    if isinstance(exc, (ValueError, TypeError, RecursionError)):
        return {"ok": False, "reason": "invalid"}
    return {"ok": False, "reason": exc.reason if isinstance(exc, StoreError) else "io"}

def _document_root(config_root: str, state_root: str, name: object) -> str:
    if not isinstance(name, str) or (name not in CONFIG_NAMES and name not in STATE_NAMES):
        raise InvalidDocument("unknown document")
    # Cache-only callers deliberately pass empty document roots. Never treat one as cwd.
    root = config_root if name in CONFIG_NAMES else state_root
    if not root:
        raise InvalidDocument("document root is required")
    return root

def read_many(config_root: str, state_root: str, names) -> dict:
    """Reads several documents in one process, so startup does not start an interpreter per file.

    Each document succeeds or fails on its own; the reply holds one read result per name."""
    if not isinstance(names, list) or not names or len(names) > len(CONFIG_NAMES | STATE_NAMES):
        raise InvalidDocument("names must be a non-empty list of documents")
    documents = {}
    for name in names:
        if not isinstance(name, str) or (name not in CONFIG_NAMES and name not in STATE_NAMES):
            raise InvalidDocument("unknown document")
        try:
            documents[name] = read_document(_document_root(config_root, state_root, name), name)
        except (StoreError, OSError, UnicodeError, ValueError) as exc:
            documents[name] = _failure(exc)
    return {"ok": True, "documents": documents}

def main() -> int:
    writing = False
    try:
        parser = argparse.ArgumentParser()
        parser.add_argument("--config-root", required=True)
        parser.add_argument("--state-root", required=True)
        parser.add_argument("--cache-root", default="")
        args = parser.parse_args()
        request_limit = 6 * 1024 * 1024 + 4096
        raw = sys.stdin.buffer.read(request_limit + 1)
        if len(raw) > request_limit:
            raise InvalidDocument("request exceeds transport limit")
        request = json.loads(raw.decode("utf-8"))
        if not isinstance(request, dict):
            raise InvalidDocument("request must be an object")
        operation = request.get("operation")
        if operation in {"lyrics-cache-read", "lyrics-cache-write"}:
            from pentad_lyrics_cache import read_lyrics_cache, write_lyrics_cache

            if not args.cache_root:
                raise InvalidDocument("lyrics cache root is required")
            if operation == "lyrics-cache-read":
                result = read_lyrics_cache(args.cache_root)
            else:
                result = write_lyrics_cache(args.cache_root, request.get("entries"))
            sys.stdout.write(json.dumps(result, separators=(",", ":"), ensure_ascii=False) + "\n")
            return 0
        if operation in {"artwork-prepare", "artwork-copy-local", "artwork-decode-data", "artwork-commit", "artwork-touch", "artwork-remove"}:
            if not args.cache_root:
                raise InvalidDocument("artwork cache root is required")
            request_id = request.get("requestId")
            if operation == "artwork-prepare":
                result = artwork_prepare(os.path.join(args.cache_root, "pentad", "artwork"), request_id)
            elif operation == "artwork-copy-local":
                result = artwork_copy_local(os.path.join(args.cache_root, "pentad", "artwork"), request_id, request.get("uri"))
            elif operation == "artwork-decode-data":
                result = artwork_decode_data(os.path.join(args.cache_root, "pentad", "artwork"), request_id, request.get("uri"))
            elif operation == "artwork-commit":
                result = artwork_commit(os.path.join(args.cache_root, "pentad", "artwork"), request_id)
            elif operation == "artwork-touch":
                result = artwork_touch(os.path.join(args.cache_root, "pentad", "artwork"), request_id)
            else:
                result = artwork_remove(os.path.join(args.cache_root, "pentad", "artwork"), request_id)
            sys.stdout.write(json.dumps(result, separators=(",", ":"), ensure_ascii=False) + "\n")
            return 0
        if operation == "read-many":
            result = read_many(args.config_root, args.state_root, request.get("names"))
            sys.stdout.write(json.dumps(result, separators=(",", ":"), ensure_ascii=False) + "\n")
            return 0
        name = request.get("name")
        root = _document_root(args.config_root, args.state_root, name)
        writing = operation in ("write", "checkpoint", "restore")
        if operation == "read":
            result = read_document(root, name)
        elif operation == "write":
            if "expectedRevision" not in request:
                raise InvalidDocument("expectedRevision is required")
            result = write_document(root, name, request.get("text"), request["expectedRevision"])
        elif operation == "checkpoint":
            result = checkpoint_document(root, name)
        elif operation == "restore":
            if "expectedRevision" not in request:
                raise InvalidDocument("expectedRevision is required")
            result = restore_document(root, name, request.get("checkpointId"), request["expectedRevision"])
        else:
            raise InvalidDocument("unknown operation")
    except (StoreError, OSError, ValueError, KeyError, TypeError, RecursionError) as exc:
        result = _failure(exc, writing=writing)
    sys.stdout.write(json.dumps(result, separators=(",", ":"), ensure_ascii=False) + "\n")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
