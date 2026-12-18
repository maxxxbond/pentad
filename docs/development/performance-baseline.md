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
