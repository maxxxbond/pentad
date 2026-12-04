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

## Accessory batteries

`services/DeviceBatteries.qml` (`services.deviceBatteries`) lists the batteries of connected accessories:
gamepads, headsets, headphones, mice, keyboards. `logic/device-batteries.mjs` merges two sources: UPower's
`devices` (wired and 2.4 GHz gamepads through their kernel HID driver, Logitech receivers, Bluetooth devices
BlueZ reports) and the connected Bluetooth devices from `services.quickSettings` that UPower does not list.
The same device in both is kept once, matched by the Bluetooth address in UPower's native path, and keeps
the Bluetooth name. The laptop battery, line power and UPS are left out.

- **Bar.** `features/bar/StatusCluster.qml` shows each connected gamepad, headset, headphones or earbuds as
  its kind icon and charge, in the error ink from 20% down. `layout.showDeviceBattery` (default on) hides it.
- **Control center.** `features/system/DeviceBatteryList.qml` sits under the quick settings grid while any
  accessory is connected: one line per device with a charge capsule and the percentage.
- **Warnings.** At 20% (normal) and 10% (critical), once each per device. Accessories report coarse steps and
  often no charging state, so a device's warnings reset only when it charges or reads above 30%; a device
  that disconnects keeps its state, so reconnecting does not warn again. They follow
  `interface.batteryWarnings` like the laptop's warnings.

Headsets on a USB dongle that only report their charge through a vendor protocol (not to the kernel) do not
appear; nothing here talks to them directly.
