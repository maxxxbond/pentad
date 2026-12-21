# Resource warnings

`services/ResourceWatch.qml` (`services.resourceWatch`) warns when the computer runs short for a while:
memory or video memory over 90%, or the processor or graphics card over 90 °C.

- **Sensors.** `tools/pentad_game_stats.py sensors` runs once and names the files to read: the video memory and edge
  temperature of the graphics card with the most video memory (`/sys/class/drm/card*/device`), and the processor's
  package sensor (`k10temp` Tctl, `zenpower`, `coretemp` Package id 0, `cpu_thermal`, `acpitz`). A file the computer
  lacks stays empty and that warning never fires; NVIDIA's proprietary driver exposes neither through sysfs, so only
  memory and the processor are watched there.
- **Rules.** `logic/resource-watch.mjs` reads `/proc/meminfo` and those files every 15 seconds. A value must stay over
  its limit for a minute; it ends only below 85% or 85 °C, so a value hovering at the limit does not warn twice. Each
  kind warns at most every 30 minutes.
- **Delivery.** Warnings go out through `notify-send`, so they land in Pentad's own notification server and follow its
  rules: automatic Do not disturb keeps them in the center during a game. `interface.resourceWarnings` (default on,
  Settings → System → Warnings) turns them off; preview and safe mode read nothing.
