# Shell performance baseline

Use a disposable Hyprland VM or a private compositor fixture, never the active
desktop or a virtual workspace of it. Configure private Wayland, D-Bus and
HOME/XDG paths and use a bounded supervisor that owns and cleans up the fixture.
The collector itself starts no shell, reads only the selected process and one
scheduler setting, and sends no signals or IPC commands.

Once the disposable fixture is settled with no input, sample its Quickshell
process (the PID supplied by the supervisor, not a process guessed from the
desktop):

```sh
python3 scripts/bench-baseline.py --pid "$fixture_pid" --seconds 60
```

Record the Pentad commit, Quickshell and Qt versions, kernel, compositor,
hardware/VM and rendering backend, output count/scale/refresh rate, enabled
widgets and idle conditions. Run at least five times on identical setup, with
identical cache conditions, and retain every output. Compare medians and range
instead of treating one sample as a CI budget. Use a separate row for each
startup and idle scenario; report what is excluded.

- **Startup:** if the private harness records the first usable bar frame
  queued in the same Linux `CLOCK_BOOTTIME` nanosecond clock, supply that stamp
  with `--frame-boottime-ns`. The start is the process birth from
  `/proc/PID/stat`, rounded to a kernel clock tick; the result is not display
  presentation latency, compositor startup or an app-launch time. If there is
  no frame marker, it is `null`, not process age, QML load or command exit time.
- **Memory:** PSS in KiB from `smaps_rollup` at each edge of the interval. This
  is one process and excludes helpers, the compositor and GPU allocations. It
  is not RSS and is `null` if unavailable.
- **CPU:** change in process user and system ticks divided by actual elapsed
  monotonic time. 100% is one CPU core. Tick granularity can round a low value
  down, so do not equate 0% in a short measurement with no background work.
- **Wakeups:** sum of scheduler wakeup deltas from threads identified at both
  ends. The collector does not enable scheduler statistics. With unavailable
  counters, a changed endpoint thread set or backwards counts, the result is
  `null`. It doesn't count threads that were born and exited within the window,
  compositor or hardware wakeups, or substitute context switches.

No Pentad baseline is published here yet. A synthetic process sample verifies
the collector, not Pentad; the first real row needs a separately measured
fixture with the setup recorded above. [Menu motion profiling](menu-motion-profiling.md)
measures a different interval and must not be used as startup evidence.

## First bar frame in CI

The startup job compares the checkout with its first parent, the target branch
for a pull request's test merge. On a disposable Arch runner, the installer
supplies a signed Quickshell package matched to Qt. The job reports the
revisions, package versions, kernel, clock tick rate and all timings in the job log.
For a local comparison outside quiet mode, point the private harness at a
second Pentad checkout. Passing `.` compares the same code to itself.

```sh
timeout -k 10 300 node scripts/test-quickshell-headless.mjs --startup "$base_checkout"
```

The harness builds both runtime trees in scratch. Each uses the production
shell entry point with default widgets, preview and safe mode, a private
session bus, an unavailable system bus, two virtual 1280 × 1080 KWin outputs
at scale 1, software rendering and Qt's basic render loop. The staged bar
reports the first `frameSwapped` with a visible, nonempty bar on either output.
The parent stamps receipt of that marker on `CLOCK_BOOTTIME`, so the interval
from process birth includes log delivery and scheduler latency. Compositor and
build time, presentation, idle services, and live desktop integration are
outside this measurement. A missing marker, QML runtime error, timeout or
unclean exit fails the job.

Discard one warm-up per build, then alternate launch order for 11 pairs with
warm caches. The report shows the median for each build, the median paired
percentage change and its median absolute deviation in percentage points.
The initial relative budget is **15%**. The job fails when at least **9 of 11**
pairs exceed it. This tolerates occasional slow launches on shared runners.
Keep the raw pairs and check same-revision variation on the runner before
tightening this budget. A comparison against the immediate parent cannot
detect an accumulation of smaller changes.
