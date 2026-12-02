# Battery care

`services/BatteryCare.qml` (`services.batteryCare`) adds three things on top of `services.power`'s battery reading.

- **Warnings.** `logic/battery-care.mjs` `step()` turns each reading into at most one warning: 20% (normal), 10% and 5%
  (critical), once each per discharge. Any state but discharging resets them; starting below a level warns once, at the
  deepest one. Warnings go out through `notify-send`, so they land in Pentad's own notification server and follow its
  rules. `interface.batteryWarnings` (default on) turns them off.
- **Screen off on battery.** `interface.batteryScreenOff` (`same`, `1`, `2`, `5`, `10` minutes) arms a Quickshell
  `IdleMonitor` only while discharging. When it fires, Pentad turns the displays off through Hyprland's dpms dispatch;
  the next input, or plugging in, turns them back on. Idle inhibitors are respected. hypridle's own timers are not
  touched, so on AC nothing changes.
- **Charge limit.** `tools/pentad_battery.py` reads and switches UPower's charge threshold (UPower 1.90+:
  `ChargeThresholdSupported`, `ChargeThresholdEnabled`, `ChargeStartThreshold`, `ChargeEndThreshold`,
  `EnableChargeThreshold`) over `busctl --system`. polkit allows the active session to switch it without a password.
  Settings → Power shows the toggle only when the battery supports thresholds; the range is UPower's, not Pentad's.
