# Control Center · Lighting

Lighting is a local, optional OpenRGB client. A fresh (or explicitly reset) Control Center has
a Lighting bulb in the last quick-toggle slot. **Screenshot stays available in Edit**, and
existing saved layouts, Capture shortcuts, bar tools, Night light, Dark theme and Overnight
mode are unchanged.

1. Start OpenRGB yourself, with only the devices you intend to expose and its SDK server
   bound to **127.0.0.1:6742**. Install the optional `openrgb-python` package for the system
   Python (tested API: 0.3.8). Pentad does not install packages, start the server, change
   permissions, or perform hardware detection.
2. Open **Lighting → Connect to OpenRGB**. Opening the panel or signing in doesn't even
   probe the server. Connection and palette follow are opt-in for this shell session.
   A short press on the bulb now turns controllable lights off, or restores muted lights.
   A hold, right-click, or the keyboard Menu key opens the page; Shift+F10 keeps the normal
   tile editing menu. “…” offers Refresh and Disconnect.
3. Pick a desktop swatch, or open a device's swatch for its own palette, exact hex color,
   and, if its current mode advertises it, brightness. Screens, DPMS, and fan speeds are
   never controlled. “Follow desktop” applies the current accent to the adjustable lights
   currently on; it doesn't adopt newly connected devices. Choosing a custom color removes
   that device from follow. There's no polling or repeated enforcement. Overnight mode
   takes precedence and disables follow; any separately observed change or disappearance
   of a followed device also pauses synchronization, until you explicitly opt in again. It won't silently resume after Overnight.

## What can be restored?

The adapter admits uniquely identified controllers in an existing direct or static color
mode whose full per-LED or mode-specific palette is reported by the SDK. It doesn't select
different modes, load/save/rename OpenRGB profiles, resize zones, start effects or guess
how to restore an animation. Read-only controllers are listed with a reason. Brightness
requires the API flag **and** a valid value/range; it isn't simulated by multiplying RGB.
The helper negotiates SDK protocol 1–4 using OpenRGB's documented packet interface and
the public codecs from openrgb-python 0.3.8. A 6.5s request deadline includes discovery;
plugin/profile enumeration is deliberately absent (headless servers need not answer those).
Malformed packets, unsupported data layouts or topology update events abort the transaction.
Controller layout is checked to its exact end before decoding: lengths and counts are bounded,
and matrix dimensions must agree with the available matrix bytes before any rows are allocated.
OpenRGB doesn't expose another client's ownership/profile name: leave follow off while another controller is managing the same lights.

Muting journals the reported colors by hardware identity, not enumeration order, in the
user's private `XDG_RUNTIME_DIR` **before** sending any changes. Restore compares the full
mode, LED ordering/count, brightness, and colors, then checks the reported result. Unknown
state, missing devices or outside changes are not written over. A timeout may leave part
of a group changed: use Refresh to see the actual state and Restore to recover eligible
devices. If another program changed a device, **Keep current → Confirm** forgets its stale
snapshot without sending any hardware command. A disconnected device can be restored after reconnection in the same login.
Runtime snapshots survive shell restarts, not logout/reboot. Topology guards include raw LED
values/order and zone/segment mapping, and readable brightness remains part of the guard
even when brightness cannot be written. Protocol 1–4 uses indexed controller IDs, so the
client aborts on topology notifications and rereads the exact controller before mutating;
the SDK cannot provide an atomic compare-and-set guarantee for simultaneous outside writes.
SDK state is **not optical
measurement** or a guarantee about a particular controller, and OpenRGB has no atomic
cross-controller transaction.

[OpenRGB SDK](https://openrgb.org/sdk.html) · [Python binding API](https://openrgb-python.readthedocs.io/en/stable/pages/api.html).

## Verification without hardware

- `python3 -m unittest discover -s tests/tools -p test_lighting.py -v`. The real SDK
  encoder test uses the optional binding with an in-memory sink; a socketpair fixture exercises fragmented controller packets and a headless-compatible
  wire negotiation (no plugin/profile requests) without listening on a TCP port or scanning
  controllers.
- `node --test tests/quickshell/control-model.test.mjs tests/quickshell/quick-settings.test.mjs`
- With PySide6: `QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software python3 tests/fixtures/lighting/verify.py /tmp/pentad-lighting-images`.
  This exercises the actual page and service with a fake transport and unrelated detail pages
  stubbed. Three illustrative devices, no physical hardware or Wayland session. The software
  screenshot backend tints the original SVGs directly as a substitute for its missing GPU shader.
