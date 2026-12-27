"""Privileged CLI endpoint: fixed operation and fixed system store, bounded stdin."""
import os
import signal
import sys
from .appearance import SnapshotStore, read_request
from .policy import PolicyError


def main():
    if os.geteuid()!=0 or len(sys.argv)!=2 or sys.argv[1] not in ("publish","rollback"):
        print("Appearance helper requires an administrator and a fixed operation.",file=sys.stderr)
        return 2
    try:
        # Never wait forever for a malformed pipe. Interrupted before the pointer
        # replacement leaves the old appearance intact.
        def timed_out(*_): raise TimeoutError("Snapshot input timed out")
        signal.signal(signal.SIGALRM,timed_out)
        signal.alarm(45)
        store=SnapshotStore()
        if sys.argv[1]=="publish":
            metadata,pixels=read_request(sys.stdin.buffer)
            durable=store.publish(metadata,pixels)
        else:
            durable=store.rollback()
        if not durable:
            print("Appearance pointer changed but disk durability could not be confirmed. Inspect before retrying.",file=sys.stderr)
            return 3
        print("Appearance snapshot updated. Effective at the next greeter launch.")
        return 0
    except (PolicyError,OSError,ValueError):
        print("Appearance request rejected or interrupted. Inspect snapshot status before retrying.",file=sys.stderr)
        return 1
    finally:
        signal.alarm(0)
