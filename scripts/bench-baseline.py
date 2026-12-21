#!/usr/bin/env python3
"""Sample an explicitly selected Linux fixture process. Never launches or signals it."""
import argparse
import json
import math
import os
import platform
import re
import time
from pathlib import Path


PROC = Path('/proc')
PSS = re.compile(rb'^Pss:\s+([0-9]+) kB$', re.MULTILINE)
WAKEUPS = re.compile(rb'^(?:se\.statistics\.|stats\.)?nr_wakeups\s*:\s*([0-9]+)\s*$', re.MULTILINE)


def process_stat(raw):
    # The comm field is parenthesised and can contain spaces, newlines and parentheses.
    left, right = raw.find(b' ('), raw.rfind(b') ')
    if left < 1 or right <= left:
        raise ValueError('invalid process stat')
    fields = raw[right + 2:].split()
    if len(fields) < 20:
        raise ValueError('incomplete process stat')
    pid, user, system, start = map(int, (raw[:left], fields[11], fields[12], fields[19]))
    if pid <= 0 or min(user, system, start) < 0:
        raise ValueError('invalid process counters')
    return pid, fields[0], start, user + system


def counter(path, pattern):
    try:
        value = pattern.search(path.read_bytes())
        return int(value.group(1)) if value else None
    except OSError:
        return None


def thread_wakeups(proc):
    try:
        if (proc.parent / 'sys/kernel/sched_schedstats').read_bytes().strip() != b'1':
            return None
        values = {}
        for task in (proc / 'task').iterdir():
            if not task.name.isdecimal():
                continue
            stat = task / 'stat'
            tid, state, start, _ = process_stat(stat.read_bytes())
            count = counter(task / 'sched', WAKEUPS)
            end_tid, end_state, end_start, _ = process_stat(stat.read_bytes())
            if (tid != int(task.name) or (tid, start) != (end_tid, end_start) or count is None
                    or any(s in (b'Z', b'X', b'x') for s in (state, end_state))):
                return None
            values[(tid, start)] = count
        return values or None
    except (OSError, ValueError):
        return None


def snapshot(proc):
    stat = proc / 'stat'
    t1 = time.monotonic_ns()
    pid, state, start, ticks = process_stat(stat.read_bytes())
    at_ns = (t1 + time.monotonic_ns()) // 2
    pss_kib = counter(proc / 'smaps_rollup', PSS)
    wakes = thread_wakeups(proc)
    pid_after, state_after, start_after, _ = process_stat(stat.read_bytes())
    if (str(pid) != proc.name or (pid, start) != (pid_after, start_after)
            or any(s in (b'Z', b'X', b'x') for s in (state, state_after))):
        raise ValueError('fixture process exited or changed during sampling')
    return start, ticks, at_ns, pss_kib, wakes


def startup_ms(start, hz, ready_ns, now_boot_ns):
    if ready_ns is None:
        return None
    # /proc/PID/stat starttime is boottime-based and quantized to CLK_TCK.
    start_ns = start * 1_000_000_000 // hz
    if not start_ns <= ready_ns <= now_boot_ns:
        raise ValueError('first-frame stamp is not between process birth and now')
    return (ready_ns - start_ns) / 1e6


def summarize(before, after, hz, ready_ns=None, now_boot_ns=None):
    start, ticks, at_ns, pss, wakes = before
    end_start, end_ticks, end_ns, end_pss, end_wakes = after
    if end_start != start:
        raise ValueError('PID was reused between samples')
    elapsed = (end_ns - at_ns) / 1e9
    if elapsed <= 0 or hz <= 0 or end_ticks < ticks:
        raise ValueError('invalid timing or CPU counters')
    wake_delta = None
    if (wakes and end_wakes and wakes.keys() == end_wakes.keys()
            and all(end_wakes[tid] >= count for tid, count in wakes.items())):
        wake_delta = sum(end_wakes[tid] - count for tid, count in wakes.items())
    start_to_frame_ms = startup_ms(start, hz, ready_ns, now_boot_ns)
    return {
        'scope': 'one explicitly selected process; helpers excluded',
        'clock_ticks_per_second': hz,
        'interval_seconds': round(elapsed, 6),
        'startup_to_frame_queued_ms': start_to_frame_ms,
        'idle_pss_kib_before': pss,
        'idle_pss_kib_after': end_pss,
        'interval_cpu_percent_one_core': round((end_ticks - ticks) / hz / elapsed * 100, 4),
        'observed_thread_wakeups': wake_delta,
        'observed_thread_wakeups_per_minute': None if wake_delta is None else round(wake_delta * 60 / elapsed, 4),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pid', type=int, required=True, help='PID of the disposable fixture process')
    parser.add_argument('--seconds', type=float, default=60, help='idle sampling interval (0.25–300 s)')
    parser.add_argument('--frame-boottime-ns', type=int,
                        help='optional CLOCK_BOOTTIME ns stamp taken when its first usable bar frame was queued')
    args = parser.parse_args()
    if args.pid <= 0 or not math.isfinite(args.seconds) or not 0.25 <= args.seconds <= 300:
        parser.error('PID must be positive and seconds must be in [0.25, 300]')
    try:
        proc = PROC / str(args.pid)
        before = snapshot(proc)
        time.sleep(args.seconds)
        after = snapshot(proc)
        result = summarize(before, after, os.sysconf('SC_CLK_TCK'), args.frame_boottime_ns,
                           time.clock_gettime_ns(time.CLOCK_BOOTTIME) if args.frame_boottime_ns is not None else None)
    except (OSError, ValueError, AttributeError) as error:
        parser.exit(1, f'Measurement unavailable: {error}\n')
    print(json.dumps({'kernel': platform.release(), **result}, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
