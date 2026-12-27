# Pentad Greeter — standalone prototype

Pentad's LockSurface design (96px Geist Light clock, baseline date, compact borderless password capsule and session dock), independently of Pentad Shell, Quickshell,
SDDM or a running desktop session. Qt Quick/PySide6 runs as the dedicated greetd
account inside Cage. Cage owns the seat; **greetd alone owns PAM authentication
and the user session**. No authentication substitute, no privileged helper, no
user shell command, no access to the user's home before authentication.

**Status: local candidate, not ready to replace a working display manager until
a real login/rollback test succeeds.** The current evidence is an actual Qt
offscreen fixture with a synthetic Unix-domain IPC peer. No real PAM session,
Cage DRM seat, physical keyboard, fingerprint device, or CachyOS first-login
test was performed. Do not remove the working greeter yet.

## Build and stage

This component uses Python 3.11+ (stdlib TOML) and Qt 6.8+ with QML Quick,
Quick Controls, Effects, Wayland and QtDBus; tested Qt 6.12.1. Install using the
distribution's trusted system packages. The optional Sync Now client additionally uses the system's `pkexec`/polkit administrator agent; there is no package-installed authorization override. On Arch/CachyOS the relevant packages
include `greetd`, `cage`, `pyside6`, `qt6-declarative`, `qt6-wayland`,
`libxkbcommon` and `xkeyboard-config`; confirm `/usr/bin/xkbcli` is present.
Do not install PySide6 into root's Python with pip, use an arbitrary third-party
source, disable package signatures or perform a partial upgrade.

From the Pentad checkout, **without privileges**:

```sh
stage="$(mktemp -d)"
DESTDIR="$stage" ./greeter/install.sh
find "$stage" -type f
PYTHONPATH=greeter python3 -m unittest discover -s greeter/tests -p test_core.py
```

Staging bundles only standalone module, original Geist font, Pentad mark and
wallpaper, example config and their license notices. No build of QS is needed.
The checked files can later be packaged as a distinct distribution package.
This script does not change `/etc/greetd`, enable services, touch passwords or
restart the graphical login. It does not install dependencies.

### Self-contained source bundle

From the full checkout, run `./greeter/build-source.sh /absolute/path/pentad-greeter-source.tar.gz`.
The bundle contains only standalone Greeter source, its tests, exact local
Geist/Pentad/Material assets and license notices, and the standalone staging
script. It contains no Quickshell runtime, shell services or other Pentad
modules. Extract it into an isolated directory; from the extracted
`pentad-greeter` directory use `DESTDIR="$stage" ./install.sh` and
`PYTHONPATH=. python3 -m unittest discover -s tests -p "test_*.py" -v`.
The same isolated Qt fixture runs there with `PYTHONPATH=.` and
`GREETER_PROOF` pointing to an empty writable proof directory. This is a
source/preview artifact, not an installed display manager or production
package release.

## Deployment and rollback — isolated disposable machine first

Use this procedure only on an isolated VM or other disposable machine until
all acceptance gates succeed. It assumes there is an existing working greetd
installation (e.g. Noctalia Greeter). Do not use the script to take over SDDM,
GDM or an unknown manager. First verify ordinary sign-in from an alternate
virtual console with the existing account and know the correct console
keymap. Keep a second working recovery console and backup.

1. Inspect the staged files, install from a trusted checkout using the
   administrator-controlled package process, and ensure the installed files and
   parent directories are root-owned and not group/other writable.
2. Keep the existing dedicated, unprivileged greetd account. Assume its name is
   `greeter` below **only if** it matches the configured
   `[default_session].user` and its own dedicated group. Do not use your
   personal desktop account or root; do not edit the account's password or PAM.
3. Create root-owned `/etc/pentad-greeter` and `/var/lib/pentad-greeter`
   directories (0755) and a private state subdirectory owned by that dedicated
   account (0700). Do not accept symlink destinations. Copy the example to
   `/etc/pentad-greeter/greeter.toml`, root-owned and not group/other writable.
   Choose the actual physical keymap explicitly; check
   `localectl status` and the old greeter's keyboard settings, but do not assume
   console keymap, desktop keymap and graphical login necessarily match. For
   German, use `layout = "de"`; for US, use `layout = "us"`.
4. Verify `xkbcli compile-keymap --rules evdev --model pc105 --layout de --variant '' --options ''`
   succeeds (substitute the configured values). Greetd's current seat/account
   must already be authorized to launch Cage. Preserve `[terminal]`, PAM,
   environment and `default_session.user` unchanged.
5. Copy existing `/etc/greetd/config.toml` to a new root-owned backup file
   (do not overwrite an existing backup). Edit only
   `[default_session].command` to `"/usr/bin/pentad-greeter-session"`.
   Keep the original greeter and its packages installed. **Never terminate a
   working desktop or restart greetd from a live desktop just to test this.**
6. From a disposable VM, reboot intentionally, confirm the login display,
   confirm the configured layout, and test a synthetic user password using
   physical input and the optional US/DE on-screen keyboard. Test wrong
   credentials, retry, cancellation, actual session launch, logout, reboot and
   subsequent login with more than one layout (including a non-US/DE layout).
   Also confirm recovery console switching (Cage `-s`; typically Ctrl+Alt+F3,
   actual VT depends on the system).
7. If anything fails, use the known working console to restore the *exact*
   original backed-up greetd config, then reboot. If console recovery failed
   in step 6, recover through the disposable VM boot environment. Do not uninstall
   Noctalia until real graphical login and rollback have succeeded.

The greeter keeps the actual lock vocabulary without importing QS: LockMetrics mirrors the lock-only design tokens, LockClock uses fixed digit cells and baseline date alignment, and packaged Pentad/Material icons are rendered in symbolic ink as a fixed local image provider. A source-size-limited backdrop remains visible even if the native blur effect does not render. The standalone launcher compiles the chosen keymap before starting Cage with
one explicit XKB group and restricted inherited environment. The Qt program
rechecks that launch environment and actual Wayland platform; it accepts
production IPC only from a root-owned peer (Linux `SO_PEERCRED`). Runtime
state must reside in the dedicated greeter-owned directory. The dedicated state and runtime directories are validated before launch; invalid
ownership, symlink or insecure parent causes fail-closed startup. A bad individual
remembered choices file is ignored.
Invalid config or keymap fails closed. Production accepts no preview flags.

## Keyboard and accessible recovery

The idle screen contains just the compact user capsule, one sign-in action and
the session dock. The action requests PAM immediately, without a keyboard test,
assumption about the user's language or restriction on physical Unicode input.
The dock displays the **configured** physical XKB layout, not a claim that the
active compositor/device layout was independently verified. Cage uses one
validated physical XKB group at launch, including non-US/DE mappings; invalid
admin-configured keymaps still fail closed before startup. Dynamic physical
layout switching is not supported by this compositor backend.

The on-screen keyboard is an optional US/DE utility, never a gate. It can be
enabled from the dock before sign-in or while PAM requests input. Its layout
switches independently of the physical compositor keymap. Physical input
remains enabled at all times while an answer is requested, even with the
on-screen keyboard open. The virtual layout supports common characters,
Shift, symbols, Space and Backspace; it is not a full Unicode/IME or compose-key
replacement. Use any supported physical XKB layout for other characters.
Caps/Num indicators are unknown until a supported native event provides their
state; layouts with unverified modifier masks remain unknown.

PAM rejection is reported generically as “Sign-in failed. Try again.” Pentad
does not infer a wrong password, layout problem, lockout, or missing factor
from a generic rejection. Recovery-console instructions are in the deployment and rollback documentation above, not on the graphical login screen.

## Authenticated Sync Now

The separately installed desktop-side `pentad-greeter-sync` client works
without Pentad. In Pentad Settings → Wallpaper & appearance → Login appearance,
the optional card appears if the standalone client is installed. Press Sync
now, review the named wallpaper and confirmation that the appearance is
system-wide, then Confirm. Administrator authentication is required through
the distribution's ordinary `pkexec` policy. A dismissed challenge does not
publish anything. The client never invokes sudo as a fallback, and this
package installs no permissive polkit rules.

Standalone command (run as the logged-in user, never root):

```sh
pentad-greeter-sync publish --palette-file /absolute/path/to/palette.json \
  --wallpaper /absolute/path/to/static-wallpaper.png --fill crop
pentad-greeter-sync rollback
```

The palette JSON is an object containing exactly `surface`, `card`, `ink`,
`muted`, `accent`, `accentInk`, and `error` as six-digit hex colors. Use
`--palette-only` instead of `--wallpaper` intentionally to publish a palette
without a copied wallpaper. Optional bounded clock/appearance switches are
listed by `pentad-greeter-sync publish --help`. The user chooses whether to
share a copy of the wallpaper on the pre-auth screen, which every local user
may see. Pentad uses its current shared wallpaper/still and adapts text
contrast to the stricter Greeter palette validation; it does not transmit
private config, credentials, per-output data, avatars, commands or home paths.
If no static wallpaper is ready, the card asks the user to retry; it never
silently copies some other file.

Unprivileged Qt reads the explicit regular local image, checks dimensions and
file bounds, scales to at most 1920×1080, and sends raw RGBA plus a bounded
whitelisted JSON header **over stdin**. The privileged helper is installed in
the fixed root-owned package directory and accepts just `publish` and
`rollback`. It never loads an image decoder as root, reads a caller-selected
path, executes a caller-selected command or accepts arbitrary configuration.
It generates a metadata-free PNG using only bounded raw pixels and standard
library compression. The root-owned snapshot store is
`/var/lib/pentad-greeter/appearance`: immutable bounded generations,
trusted owner/modes and no symlinks, an exclusive lock, and atomic replacement
of the current/previous pointer. Failed preparation leaves the previous
selection intact; a durability failure after commit is reported as uncertain.
Rollback atomically swaps the current and previous generations. Current,
previous and one older generation are retained; cleanup ignores unrecognized
paths. No package or service restart occurs. A successful update is consumed
at the next greeter launch, not injected into an active login screen.

Each explicit root-admin field in `/etc/pentad-greeter/greeter.toml` always wins,
including empty wallpaper and explicit clock/theme choices. With no pin, a
published palette becomes the synced scheme. An invalid optional snapshot
falls back to the administrator configuration; invalid standalone administrator
configuration still fails closed. For rollback, retain the previous generation
and do not manually delete current.json or generation folders. A corrupt
pointer blocks new publishing until an administrator inspects and repairs it.

Administrators can optionally define `[appearance.avatars]` mapping local
eligible user IDs to trusted image paths under the Greeter administrator
directories. Qt rejects invalid or oversized avatar geometry (<=512×512)
and generates the small circular thumbnail in memory; fallback is the user's
initial. There are no pre-auth reads of user homes or automatic avatar sharing.
Each appearance value is bounded; Geist remains the fixed Pentad font.

## Feature coverage

Noctalia's public Greeter documentation is a feature reference, not copied
source. The implementation uses standard Qt/Cage/greetd interfaces and the
existing Pentad design assets. **Implemented** means local code exists; the
evidence column distinguishes fixture and actual hardware validation.

| Feature | Pentad status | Evidence / limits |
|---|---|---|
| User/session selection, local account discovery | Implemented | Trusted local passwd + root-owned simple Wayland desktop entries; no user home, no NSS/network users, no arbitrary commands. GNOME/KDE/Hyprland/Niri real session launch not yet tested. X11 needs a managed X server and is not offered. |
| PAM password, visible challenges, info/error, multi-step | Implemented | Actual Qt + synthetic AF_UNIX protocol; genuine greetd is sole production verifier. |
| Cancel/retry, auth timeout, no double start, revalidation | Implemented | Focused state machine tests; real greetd cancellation timing needs test. PAM descriptions are not logged. |
| Empty response, auto-start PAM | Administrator opt-in | Protocol tested; auto-start begins only if configured and both a user and session are available. Real fingerprint/smartcard/PAM device policy unverified. |
| Configured physical XKB layout, arbitrary Unicode input | Implemented | Direct Qt sign-in with configured UA and synthetic Unicode key events verified without US/DE assumptions. Actual Cage active-layout application unverified. |
| Dynamic physical XKB switching, multiple physical groups, per-device mappings | Deferred | Cage supports static launch map only; no false UI claim. Separate compositor capability adapter needed. |
| Optional US/DE software keyboard, Shift/symbols | Implemented | Actual virtual key click and unrestricted physical Unicode input, masked password, narrow fixture. Not a complete IME or substitute for other physical layouts. |
| Caps/Num indicators | Implemented for simple evdev layouts | Uses Qt Wayland XKB native modifier mask; real seat not tested. No boot-time NumLock toggling. |
| Clock, date, locale, 12/24h, size/date visibility | Implemented | Qt fixture including synced 12-hour clock, bounded clock size; admin locale validated; UI translations beyond fixture need test. |
| Geist and Pentad logo, dark/light/synced scheme | Implemented | Qt fixture dark; root-owned complete contrast-checked palette override; no arbitrary font from user home. |
| Wallpaper crop/fit/stretch/tile/center, tint, blur, card radius | Implemented | Qt consumed a generated metadata-free snapshot and bounded controls; alternate fill modes/GPU blur need tests. Span/per-output unsupported. |
| User avatar | Implemented admin-only | Validated local admin snapshot or initials; actual Qt circular thumbnail fixture. No pre-auth reads of personal home/photos. |
| Remembered authenticated user/session/theme and admin defaults | Implemented | Private state directory, atomic save only after start acknowledgement, exact validated keys, no credentials. |
| Power/suspend/reboot | Opt-in | logind Can* + noninteractive methods, confirmation; disabled by default; real power/authorization not tested. |
| Accessibility, keyboard focus, responsive layout | Implemented basic | Qt keyboard and pointer tests, smaller logical window; screen readers/touch/real accessibility not yet tested. |
| Multiple displays, selected EDID/connector, layout/scale/rotation/lid fallback | Deferred | Cage `-m last` conservative single-active-output; separate trusted compositor adapter for multi-output parity. Physical display/hotplug tests required. |
| Idle display blank, per-output brightness, DPMS | Deferred | Existing kiosk backend does not expose a sufficient output control contract. |
| Cursor theme/size | Configurable | Launch env; compositor-specific cursor/pointer acceleration unverified, acceleration omitted. |
| Theme sync with logged-in Pentad | Implemented manual candidate | Explicit Settings Sync Now/rollback with normal admin challenge; bounded snapshot, atomic generations and admin precedence. Python and actual Qt fixture pass; privileged polkit authentication on live system unverified. No automatic export or background copying. |
| Autologin, arbitrary pre-/post-login commands | Not offered | Deliberate security decision. Existing administrator greetd policy stays authoritative. |
| SDDM, shell or QuickShell dependency | None | This separate module does not import any QS services or require Pentad Core. |

The capability map in `pentad_greeter/session.py` explicitly declares what the
Cage backend supports. Future compositor implementations must provide verified
active-layout reports and output identity/control; a UI selector alone cannot
assert that the physical compositor keymap changed.

## Evidence and reproducible test commands

Protocol/policy tests:
```sh
PYTHONPATH=greeter python3 -m unittest discover -s greeter/tests -p "test_*.py" -v
node --test tests/quickshell/greeter-appearance.test.mjs
```

Actual Qt fixture (not production and no PAM), using an isolated temporary XDG:
```sh
tmp="$(mktemp -d)"
mkdir -m 700 "$tmp/runtime"
mkdir -p "$tmp/proof"
env -i HOME="$tmp" XDG_RUNTIME_DIR="$tmp/runtime" \
    XDG_CACHE_HOME="$tmp/cache" XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data" \
    PATH=/usr/bin:/bin LANG=C.UTF-8 QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software \
    QT_QUICK_CONTROLS_STYLE=Basic PYTHONPATH="$PWD/greeter" GREETER_PROOF="$tmp/proof" \
    /usr/bin/python3 greeter/tests/qt_fixture.py
```

The test adopts one end of a synthetic **real AF_UNIX socketpair** with
QLocalSocket; the controlled peer fragments replies and checks exact frames.
The restricted test host denies creating pathname UNIX sockets; therefore
the production pathname connection and true greetd root peer must still be
verified in the isolated VM. The native-shaped Unicode key events are synthetic too. There is no mandatory key test or layout restriction before actual PAM requests. An additional fixture runs the desktop Qt decoder, canonical snapshot store, immutable admin precedence, avatar and actual Greeter UI. `tests/tooling/greeter_sync_qt.py` exercises the real Settings card with only its native process boundary shimmed; preview confirmation starts no privileged process.
The shader-disabled reference fixture in `tests/tooling/greeter_lock_reference_qt.py` renders the actual Pentad LockSurface and its original typography/geometry with simulated clock/PAM/power; the software backend requires disabling curve masks/blur and rasterizing symbolic icons. The Greeter Qt screenshots visibly say Preview. Production rejects preview arguments and
does not use this fixture.

## Sources and license

- [greetd IPC manual](https://man.archlinux.org/man/greetd-ipc.7.en)
- [greetd worker/session implementation](https://github.com/kennylevinsen/greetd/tree/master/greetd/src)
- [Cage manual and launch options](https://github.com/cage-kiosk/cage/blob/master/cage.1.scd)
- [Qt Wayland native key handling](https://codebrowser.dev/qt6/qtbase/src/plugins/platforms/wayland/qwaylandinputdevice.cpp.html)
- [Noctalia Greeter configuration](https://docs.noctalia.dev/greeter/configuration/),
  [displays](https://docs.noctalia.dev/greeter/displays/),
  [input](https://docs.noctalia.dev/greeter/input/),
  [sync](https://docs.noctalia.dev/greeter/sync/) — public feature ideas only.

Original source is GPL-3.0-only, as Pentad; Geist is SIL OFL-1.1 and its notice
is preserved. Existing Material Symbols icons use their included Apache-2.0 notice. Existing Pentad art is reused under its existing project terms.
No Noctalia code, media or UI assets are included.
