"""Compare two scratch builds inside test-quickshell-headless.mjs."""
import json
import math
import os
import platform
import re
import runpy
import secrets
import selectors
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
BASELINE = runpy.run_path(str(ROOT / 'scripts/bench-baseline.py'))
HZ = os.sysconf('SC_CLK_TCK')
PAIRS = 11
BUDGET_PERCENT = 15
REQUIRED_OVERRUNS = 9
QML_ERROR = re.compile(rb'TypeError:|ReferenceError:|SyntaxError:|Binding loop detected|Failed to load configuration')
PROBE = """
    Connections {
        target: bar.Window.window
        function onFrameSwapped() {
            if (!bar.visible || bar.width <= 0 || bar.height <= 0 || window.barHidden)
                return;
            console.log("PENTAD_FIRST_BAR_FRAME " + Quickshell.env("PENTAD_FRAME_TOKEN"));
            Qt.quit();
        }
    }
}
"""


def stage(repo, dest):
    subprocess.run(['node', str(repo / 'scripts/build-quickshell.mjs'), '--output', str(dest)],
                   check=True, timeout=60)
    bar = dest / 'shell/BarWindow.qml'
    source = bar.read_text().rstrip()
    if not source.endswith('}'):
        raise ValueError('Cannot instrument the staged bar')
    bar.write_text('import QtQuick.Window\n' + source[:-1] + PROBE)


def measure(command, env, timeout=10):
    # A QML diagnostic printing a line of probe source must never count as a frame.
    token = secrets.token_hex(12)
    marker = re.compile(rb'(?:^|\s)PENTAD_FIRST_BAR_FRAME ' + token.encode() + rb'\r?\n')
    with subprocess.Popen(command, env=dict(env, PENTAD_FRAME_TOKEN=token), stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as child:
        try:
            _, _, start, _ = BASELINE['process_stat'](Path(f'/proc/{child.pid}/stat').read_bytes())
            deadline = time.monotonic() + timeout
            ready = None
            output = b''
            with selectors.DefaultSelector() as selector:
                selector.register(child.stdout, selectors.EVENT_READ)
                while True:
                    remaining = deadline - time.monotonic()
                    if remaining <= 0 or not selector.select(remaining):
                        raise TimeoutError(f'No clean fixture exit within {timeout}s: {output[-2000:]!r}')
                    chunk = os.read(child.stdout.fileno(), 8192)
                    if not chunk:
                        break
                    output = output[-2048:] + chunk
                    if ready is None and marker.search(output):
                        ready = time.clock_gettime_ns(time.CLOCK_BOOTTIME)
                    if QML_ERROR.search(output):
                        raise ValueError(f'QML error during startup: {output[-2000:]!r}')
            if child.wait(timeout=max(0, deadline - time.monotonic())) or ready is None:
                raise ValueError(f'No successful bar frame: {output[-2000:]!r}')
            return BASELINE['startup_ms'](start, HZ, ready, time.clock_gettime_ns(time.CLOCK_BOOTTIME))
        finally:
            if child.poll() is None:
                child.kill()
                child.wait()


def compare(pairs):
    if len(pairs) != PAIRS or any(not math.isfinite(ms) or ms <= 0 for pair in pairs for ms in pair):
        raise ValueError('Incomplete startup measurements')
    changes = [100 * (candidate - base) / base for base, candidate in pairs]
    median = statistics.median(changes)
    overruns = sum(change > BUDGET_PERCENT for change in changes)
    return {
        'pairs_ms_base_candidate': pairs,
        'base_ms': statistics.median(base for base, _ in pairs),
        'candidate_ms': statistics.median(candidate for _, candidate in pairs),
        'median_change_percent': median,
        'median_absolute_deviation_percent_points': statistics.median(abs(c - median) for c in changes),
        'budget_percent': BUDGET_PERCENT,
        'pairs_over_budget': overruns,
        'regression': overruns >= REQUIRED_OVERRUNS,
    }


def main(base):
    socket = os.getenv('PENTAD_PRIVATE_DBUS_SOCKET')
    if (os.getenv('PENTAD_HEADLESS') != '1' or not socket
            or not os.getenv('DBUS_SESSION_BUS_ADDRESS', '').startswith(f'unix:path={socket},')
            or os.getenv('WAYLAND_DISPLAY') != os.getenv('XDG_RUNTIME_DIR', '') + '/pentad-test-virtual'
            or os.getenv('DBUS_SYSTEM_BUS_ADDRESS') != 'unix:path=/dev/null'
            or 'DISPLAY' in os.environ or 'HYPRLAND_INSTANCE_SIGNATURE' in os.environ):
        raise ValueError('Use the private headless harness')
    env = dict(os.environ, PENTAD_PREVIEW='1', PENTAD_SAFE_MODE='1', QSG_RENDER_LOOP='basic')
    with tempfile.TemporaryDirectory(dir=env['HOME']) as tmp:
        builds = [Path(tmp) / name for name in ('base', 'head')]
        for repo, build in zip([base, ROOT], builds):
            stage(repo, build)

        def sample(build):
            return measure(['qs', '--no-duplicate', '--path', str(build)], env)

        warmup = [sample(build) for build in builds]
        pairs = []
        for i in range(PAIRS):
            order = builds if i % 2 == 0 else builds[::-1]
            samples = {build: sample(build) for build in order}
            pairs.append([samples[build] for build in builds])
        result = compare(pairs)
        print(json.dumps({'kernel': platform.release(), 'clock_ticks_per_second': HZ,
                          'warmup_ms': warmup, **result}, indent=2))
        return int(result['regression'])


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit('Usage: node scripts/test-quickshell-headless.mjs --startup <base-checkout>')
    sys.exit(main(Path(sys.argv[1]).resolve()))
