# Pentad Resources

Open **System telemetry** on the bar. Each existing gauge opens the matching page
in a single Pentad window; Tab then Enter or Space also works. This belongs to
the shell, not a separately installed application. The original gauge grid is
unchanged.

* **CPU:** Trace shows measured contributions over the last 60 seconds; choose a
  point (Left/Right when the plot is focused) and a group to inspect the processes
  behind it. Capacity map includes idle, unobserved, and observed work in the
  same 100% rectangle. Small areas have equivalent keyboard-accessible legend
  entries. Percentages use machine-wide CPU capacity, not the percentage of one
  core. Idle includes I/O wait. The first interval is a warm-up, not zero.
  An exact systemd application scope or executable identity can group processes;
  an inaccessible executable is not inferred from a similar name. The collector
  reads no process arguments. It subtracts CPU counters only for the same
  PID/start time and keeps unknown work as a residual rather than scaling
  known processes to fit a total. A new process or disappearing executable can
  therefore be missing from the first measurement.
* **RAM:** system usage is MemTotal minus MemAvailable. Process RSS is shown per
  PID, not added up: shared pages may appear for more than one process.
* **GPU:** routes use the Linux DRM card id, not its display-list position.
  Device-wide counters and per-client counters are separate. Where supported,
  the monitor checks the card's PCI/device identity and displays observed
  kernel DRM fdinfo engine time in ms/s and/or resident VRAM. Shared clients are
  deduplicated and marked. No per-process/device percentage is extrapolated.
  Kernel/driver, PCI identity or permission limitations yield *unavailable*,
  not a fabricated zero. Card ids are session-local; monitoring pins the card
  identity when a sampling stream starts, not across boots.
* **Network:** measured receive/transmit bytes per second per interface. There
  is no attribution to a process. Newly appeared or reset counters must warm up.

History exists **only in memory, in the open window**. The window and its helper
imports are loaded only after an explicit open. Only one read-only sampler runs
at a time: system or exact GPU. Pause, minimize, hiding or closing stop it;
closing discards history. Every view identifies the packet time. If the sampler
stops, reports an error, or provides no new sample within eight seconds, retained
readings are identified as stale; on resume the inspector waits for new evidence
before returning to Live. GPU device totals are the independent bar telemetry
and are frozen at pause, separately from the per-client report. The monitor never signals processes in its list,
runs privileged commands, logs their names, or calls the network. The original
bar telemetry keeps its independent lightweight collection policy. Real Unix
permissions, changing PIDs, hotplug and scheduling mean simultaneous global and
per-process snapshots are not guaranteed.

## Check

    python3 tests/tooling/test_resource_monitor.py
    python3 tests/tooling/test_resource_gpu.py
    node --test tests/quickshell/resource-{sampling,inspector-visuals}.test.mjs
    python3 tests/tooling/resource_inspector_qt.py --screenshots ./proof
    node scripts/build-quickshell.mjs --output /tmp/pentad-resources-build

The Qt fixture requires PySide6 (QtQuick + QtSvg). Its screenshots have synthetic
application data. In software rendering the fixture supplies the same SVG tint
for icons that otherwise require a shader; it does not draw the views itself.

Live acceptance requires a Pentad/Wayland session: open each gauge, switch
between both CPU views, try pause/minimize/close, hot-plug a second GPU, and
check only the selected card's client rows. A cloud test without DRM hardware
does not establish that a specific GPU driver reports these counters.
