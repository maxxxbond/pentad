# Quickshell development


Pentad's Quickshell runtime targets Quickshell 0.3.2 or newer and a compatible Qt package cohort. Node.js is used only for build, environment checks, and fixtures; it is not part of the installed shell runtime. The runtime tree is assembled at `dist/quickshell` and contains the QML source, assets, translation catalogs, and defaults needed after installation.

Reusable controls, interaction bindings, attached popovers and declarative menu placements are documented in [controls.md](controls.md).

Pages by area:

- Shared UI: [controls](controls.md), [widget and menu interaction](popups.md), [widget visual rules](widgets.md), [drag and drop](drag-and-drop.md), [menu pointer behavior](menu-pointer-verification.md), [menu motion profiling](menu-motion-profiling.md)
- Features: [settings window](settings.md), [Spotlight](spotlight.md), [notifications](notifications.md), [displays](displays.md), [keyboard, mouse and touchpad](input.md), [calendars and reminders](calendars.md), [light and dark appearance](appearance.md), [screenshot editor](screenshots.md), [keybind cheatsheet](cheatsheet.md), [submap hint](submap-hint.md), [text snippets](snippets.md), [session actions and lock](session.md), [switching to Pentad](setup.md), [welcome tour](welcome.md), [setup check](self-check.md), [game mode](game-mode.md)
- Models and helpers: [models, providers and keys](models.md), [the resident worker](worker.md)

## Developing the Pentad ecosystem

Run these commands in the shell checkout. Each also works as `node scripts/ecosystem.mjs <action>`
except `dev:on`, which starts `node scripts/dev-quickshell.mjs --ecosystem`.

- `pnpm dev:fetch` lists public `maxxxbond/pentad-*` repositories on GitHub. It reuses matching
  sibling checkouts first, then clones missing repositories into the ignored `.pentad-dev/` directory.
  Existing branches and changes stay in place. Run it again to discover new projects.
- `pnpm dev:status` shows checkout paths, revisions and the ecosystem watcher PID. It works offline.
- `pnpm dev:check` runs fast checks for each configured package. Add a short name (for example
  `pnpm dev:check calendar`) to check one package. Missing projects, missing dependencies, unknown
  check recipes and failed checks return a nonzero exit code. Checkouts must be trusted, as their
  tests and site build run with your user permissions.
- `pnpm dev:on` runs in the foreground. It builds the shell, switches from the installed Pentad on
  this display and watches saves. Changes in a package run that package's checks. Changes in the
  shell rebuild it. Restart the watcher after adding a checkout.
- `pnpm dev:off` in another terminal or Ctrl+C restores the previous installed shell. A shell that
  exits in the first five seconds after launch also ends ecosystem mode and triggers restoration.
  The previous installation must have its launcher at `PREFIX/bin/pentad`. Use the same user and
  graphical session throughout. The local shell uses the current desktop settings.

Fast checks cover Node tests for Calendar, Core, Downloader and Ring, Python tests for Calendar,
Capture, Core, Downloader, Greeter and Tools, and a temporary Astro build for Site. Install the
site's dependencies in its checkout first. Python checks use the active Python environment and
the checkout's source directories. Capture needs pycairo and PyGObject. GUI, real portal and
desktop integration tests run separately. New repositories appear in status after fetching.
Review their test entry points and add a recipe in `scripts/ecosystem.mjs` to enable checks.

## Live development

From this repository, run `pnpm dev:qs` (or `scripts/pentad dev`). It selects the local Quickshell 0.3.2 binary when available, builds the current source, and starts Pentad. Each successful build prints the version from the staged package and the checkout path. Saving `package.json`, `LICENSE`, `scripts/build-quickshell.mjs`, or files in `quickshell/`, `tools/`, `LICENSES/`, `packages/catalog/v1/`, `packages/theme/v1/`, or `native/drag-motion/` automatically builds and restarts Pentad after a 250 ms debounce. Builds run in a separate staging directory; a failed build leaves the running shell intact. Multiple saves during a build are queued for the next build. Runtime errors and shell logs appear in the same terminal; fixing the source and saving retries the launch.

The watcher selects instances by the exact `dist/quickshell/shell.qml` config path, stops them by instance ID, and waits for their processes to exit before replacing the runtime. Other Quickshell configs keep running. Only one development watcher can own this tree at a time.

Press Enter or type `r` followed by Enter to rebuild manually. Ctrl+C stops the watcher and its Pentad child. `pnpm dev:qs --safe-mode` disables native writes for inspection. `--qs /absolute/path/to/qs` selects another runtime >= 0.3.2.

For manual control:

```sh
scripts/pentad status --development
scripts/pentad logs --development
scripts/pentad stop --development
scripts/pentad restart --development
```

Development restart stages a fresh build and starts Pentad in the foreground without watching. While `dev:qs` is running, use Enter in its terminal instead. Installed configs support the same lifecycle commands with `--path INSTALL_ROOT` or the default installed path.

## Build and environment check

Build the self-contained QML tree with:

```sh
node scripts/build-quickshell.mjs
node scripts/check-quickshell.mjs
```

The build copies the local `quickshell/` tree, including assets, JSON catalogs, and defaults, plus the bounded filesystem helpers into `dist/quickshell`. It includes root `LICENSE` and `LICENSES/`. `builtin-registry.json` is generated deterministically from every `quickshell/widgets/**/manifest.json`; the build prints how many built-in widgets it found. Symlinks are omitted. The build needs no legacy checkout and never fetches upstream sources.

Shaders in `quickshell/assets/shaders/` ship compiled: each `<name>.frag` source sits next to the `<name>.frag.qsb` that QML loads, so neither the build nor an install needs the Qt Shader Tools. After editing a source, rebuild with `node scripts/build-shaders.mjs [name.frag ...]` (no names rebuilds every source) and commit both files. The script runs `qsb --glsl "100 es,120,150" --hlsl 50 --msl 12` from `/usr/lib/qt6/bin` or `PATH`; set `QSB` to use another binary.

The environment check reads `qs --version`, Qt metadata, and the cohort's `qmllint`, then asks Quickshell itself to load the required modules in a short offscreen probe. It rejects versions below 0.3.2 before launching that probe. Importing the Notifications module does not create a notification server or request its D-Bus name. A live IPC availability probe is opt-in with `node scripts/check-quickshell.mjs --native`; it contacts the current Quickshell IPC endpoint and does not create or modify system configuration.

The report includes the installed Quickshell revision and the visible Qt package cohort. Quickshell 0.2.1 is rejected because it is below the 0.3.2 floor. The observed package cohort is environment evidence, not a portable Qt ABI guarantee.

## Run the shell and CLI

```sh
scripts/pentad start --development
scripts/pentad start --development --safe-mode
scripts/pentad start --path "/absolute/path/to/quickshell install"
scripts/pentad ping --development
scripts/pentad panel activity toggle --development
scripts/pentad panel right toggle --development
scripts/pentad workspace-super Super_L press --development
scripts/pentad workspace-super Super_L release --development
scripts/pentad ping --path "/absolute/path/to/quickshell install"
```

Without an option, the wrapper uses the runtime installed next to it, `PREFIX/share/pentad/quickshell` for a wrapper at `PREFIX/bin/pentad` (symlinks are followed), and falls back to `/usr/share/pentad/quickshell`. `doctor` checks startup requirements and session conflicts. `doctor --features` lists optional capabilities separately. `doctor --install` only offers missing required packages. `--path` selects that exact installation root and supports spaces. Development mode selects this repository's `dist/quickshell`. `start` checks the Quickshell 0.3.2 floor without Node.js and uses `--no-duplicate`. Safe mode gates native actions and writes. `panel <left|right|activity> <open|close|toggle>` selects a transient surface on the focused output. `cheatsheet <open|close|toggle>` shows the [keybind cheatsheet](cheatsheet.md) on the focused output. Workspace modifier requests are idempotent; `workspace-slot <1..9>` follows the existing ordinal routing and is denied in preview/safe mode. Rejected IPC responses and unknown arguments exit nonzero. The optional `defaults/hyprland-quickshell.lua` fragment shows modifier bindings; no running Hyprland config is rewritten.

## Fixture scenarios

```sh
node scripts/test-quickshell.mjs --scenario runtime --report /tmp/pentad-runtime.json
node scripts/test-quickshell.mjs --scenario output-lifecycle --report /tmp/pentad-output.json
node scripts/test-quickshell.mjs --scenario design-system --report /tmp/pentad-design.json
pnpm run test:qs -- --scenario bar --report /tmp/pentad-bar.json
pnpm run test:qs -- --scenario media --report /tmp/pentad-media.json
pnpm run test:qs -- --scenario popups --report /tmp/pentad-popups.json
pnpm run test:qs -- --scenario window-navigation --report /tmp/pentad-window-navigation.json
pnpm run test:qs -- --scenario spotlight --report /tmp/pentad-spotlight.json
```

The runner accepts only registered scenarios, checks the Quickshell 0.3.2 floor, rejects missing fixtures, and starts the matching `quickshell/tests/<scenario>.qml`. Each run gets private temporary XDG config, data, state, and cache directories, a sanitized child environment (preview and safe mode enabled), and a hard 30-second timeout. It finds `PENTAD_TEST <json>` anywhere in each log line and requires event status `pass` plus `checks[].passed === true`; missing checks cannot pass. It writes a JSON report with `pass`, `fail`, or `blocked` status, environment facts, checks, and any captured log path. A blocked or failed run exits nonzero. Missing fixture, display, imports, version, or process launch cannot be reported as a pass.

The active Wayland socket is required for a graphical run. The runner passes its absolute socket path while keeping `XDG_RUNTIME_DIR` inside the disposable directory, omits the session D-Bus address, sets `HOME` to the temporary directory, and does not inherit arbitrary environment variables. QML fixtures must use fake services and must not instantiate the Notifications server, change audio/network state, or access chat credentials. Live native integration checks require a separately explicit `--native` probe; the fixture runner has no native mode.

### README images

`node scripts/readme-images.mjs` renders the `showcase` fixture in the isolated headless session and writes `docs/assets/readme/rest.png`, `control-center.png`, `tools.png`, `screenshot-editor.png`, `spotlight.png` and `media.png` at 1600x1000 with ImageMagick. The fixture composes the real bar and one open surface per scene over a generated wallpaper with invented data. The media scene uses a real cover only when `artifacts/readme-shots/cover.jpg` exists locally; the cover itself is never committed, and the scene never shows lyrics. Images in the repository never come from a real desktop.

## Local Quickshell runtime

Pentad needs Quickshell 0.3.2 or newer, which many distributions do not package yet. If your system `qs` is older, build a pinned revision into the gitignored `artifacts/quickshell-runtime/` directory. `scripts/pentad ... --development` selects `artifacts/quickshell-runtime/bin/qs` automatically when it is executable, for both startup and IPC; otherwise it uses `qs` from `PATH`. Installed and explicit `--path` launches keep using `PATH`. Standalone checks and fixtures need `PATH="$PWD/artifacts/quickshell-runtime/bin:$PATH"`. This build survives temporary-directory cleanup; rebuild it after an incompatible Qt update or if the artifacts directory is removed.

Preview from the repository root:

```sh
pnpm run build:qs
PENTAD_PREVIEW=1 scripts/pentad start --development --safe-mode
```

Stop the foreground preview with Ctrl+C. To create the local runtime with CMake, Ninja, a C++ compiler and the Quickshell build dependencies:

```sh
mkdir -p artifacts/quickshell-runtime/source artifacts/quickshell-runtime/bin
curl --fail --location https://github.com/quickshell-mirror/quickshell/archive/4f508be500dea6e5732cc3d50382a0048b17e7b1.tar.gz -o artifacts/quickshell-runtime/source.tar.gz
tar -xzf artifacts/quickshell-runtime/source.tar.gz -C artifacts/quickshell-runtime/source --strip-components=1
cmake -S artifacts/quickshell-runtime/source -B artifacts/quickshell-runtime/build -G Ninja -DCMAKE_BUILD_TYPE=Release -DDISTRIBUTOR=Pentad-local-preview -DGIT_REVISION=4f508be500dea6e5732cc3d50382a0048b17e7b1
cmake --build artifacts/quickshell-runtime/build -j6
ln -sfn ../build/src/quickshell artifacts/quickshell-runtime/bin/qs
```

Weather is a widget for the bar or the **right menu**. Its **Choose city / Change city** control opens location search in place. Enter at least two characters and choose a city; the existing layout-save flow stores its name, region, country, coordinates and time zone together. Temperature units and manual coordinates remain available in the generic widget settings form. Search uses a 300 ms debounce, at most five validated Open-Meteo results, and the existing bounded HTTPS transport. Changing the query or closing search cancels the lookup. Provider requests are disabled in preview/safe mode; the sidebar fixture supplies synthetic geocoding and forecasts and makes no network requests. Live provider access and localization remain separate acceptance gates.

Additional scenarios: `design-system` captures a PNG beside the JSON report and accepts `--appearance light`, `--scale 1.25`, `--accent '#56789a'`, and `--reduced-motion`; `plugin-host` checks shared media, controller lifecycle and that the `services` object a widget receives cannot reach the worker, bind instances or call capabilities as another instance; `config-store` checks real helper operations in disposable XDG roots. These checks do not establish full bar/player parity.

`window-navigation` and `spotlight` currently exercise the migrated JavaScript logic in the actual QML engine with synthetic data. They cover MRU/recycled-window identities, game recognition, overview normalization/layout, launcher providers and stale query/action guards. Their passing reports do not establish a working launcher UI, Alt-Tab keyboard delivery, clipboard integration or live window focus/movement.

Run the consolidated Q02–Q07 acceptance suite with an explicit Quickshell binary:

```sh
pnpm run test:qs:integration -- --qs /path/to/qs --report-dir /private/path/quickshell-integration
```

The runner checks the 0.3.2 version floor before starting fixtures, builds the runtime, runs the migration baseline, Node and Python helper tests, all registered runtime scenarios, and native network, NetworkManager health, power, audio, desktop, brightness, lyrics, visualizer, MPRIS, and IPC checks. Native writes use fake backends/utilities or private D-Bus players. It uses a private temporary command alias so every fixture resolves the selected `--qs` binary without changing the installed system command. Reports default to a timestamped directory under `artifacts/migration/integration-final/`; report directories and files use owner-only permissions. The optional `--actual` flag lets only the visualizer fixture use the real CAVA executable; the default uses its fake producer. Each scenario retains its JSON report, captured output, command exit status, and result checks. Missing fixtures, missing checks, runtime errors, and failed assertions prevent an overall pass.

The consolidated runner resolves the actual installed Geist before isolating HOME, stages that font into its private XDG data directory, and uses private fontconfig cache/config paths. Each visual fixture then copies it into its own temporary XDG font directory and checks `Qt.fontFamilies()` before passing; no font is bundled into the release by this workflow. Font fallback remains visible as a failed gallery check. The bar report includes both the primary capture and the native telemetry popup capture.

Read-only hardware sampling is separate from the fake acceptance suite:

```sh
node tests/tooling/hardware-readonly.mjs --qs /path/to/qs --report /private/path/hardware-readonly.json
```

This probe reads the real Network, Audio, Power, and Desktop adapters with safe mode enabled and private HOME/XDG config/data/state/cache directories. It retains only availability, counts, profile, and aggregate/per-card telemetry; it omits network names and application metadata. It performs no setters or daemon restarts. Optional battery/sensor absence is reported as absence. A passing sample does not establish real command, hotplug, reconnect, or compositor-input acceptance.

NetworkManager ownership is observed through bounded read-only `busctl` probes because Quickshell 0.3.2 has no dynamic backend-readiness signal. They run every 2.5 seconds only while a network request is pending, back off from that rate to once a minute while the daemon is missing, and run once a minute otherwise. The Wi-Fi switch follows the native `wifiEnabled` signal, and `WirelessEnabled` is read back over `busctl` after each change, every 250 ms while a toggle waits for confirmation (the native setter is optimistic), and every 30 seconds only while the read-back value is unknown or disagrees with the native one. Runtime loss/recovery is supported when the native NetworkManager backend existed at shell startup. If `Networking.backend` was `None` at startup, Quickshell 0.3.2 cannot recreate it; a shell restart is required.

`bar` captures wide and compact layouts and verifies physical island centering. `media` checks synchronized source selection, independent placement preferences, karaoke overhang, and producer release when hidden; its audio frames and tracks are synthetic. `popups` checks actual Wayland popup lifecycle. `node tests/tooling/media-native.mjs --qs artifacts/quickshell-runtime/bin/qs --report /tmp/pentad-media-native.json` separately runs GJS test players on a private `dbus-run-session` bus and verifies commands, capabilities, seek guards, and source disappearance/reappearance. GJS belongs to this development fixture, not the installed runtime.

Lyrics lookups use bounded `curl` requests (12-second deadline, 1 MiB body limit, 64-entry cache, and ten-minute HTTP 429 backoff). CAVA is optional and shared by visible, playing consumers; missing audio analysis is unavailable rather than simulated.

### Storage statistics

Open **Manage** in bar telemetry or **Storage and memory** in the left chat
panel. **Disks** groups mounts by source and lists visible Btrfs subvolume
entries in the usual system and home `.snapshots` directories. This is a
read-only snapshot list. **RAM** shows memory, swap and the top 15 processes
by RSS, which includes shared pages. **Refresh** takes another sample.

**Scan home folder** ranks the top 30 directories and 20 files by allocated
bytes, skipping mounts and counting hard links once. Select a directory to
drill down or a file to open its parent. Shared extents and snapshots can
reduce the space recovered. The manager offers a review before clearing
thumbnail, pip HTTP, Go build or npm download caches. It also offers moves
of regular user-owned folders to writable local volumes under `/mnt`,
`/media` or `/run/media`. Hidden paths, nested mounts, special files and
links are excluded from moves. Close apps using the folder first. Each
action requires confirmation and a fresh inventory. A move copies the
folder, checks file content, then replaces the original with a symbolic
link. Keep the manager open until it finishes. Moving a folder outside
Home can exclude its contents from Home backups. Preview and safe mode
disable the helper.

In chat, **Ask AI** sends a separate report through the selected chat
model. Remote models receive a fixed question and anonymous statistics.
Local models can also receive a typed question and candidate folder names.
The report stays out of normal chat history. A suggestion can select only
numbered actions from the scan. The same local review and confirmation
apply to manual and suggested actions.

### Live telemetry refresh regression

`node scripts/test-quickshell.mjs --scenario telemetry-live --report /tmp/pentad-telemetry-live.json`
reads actual Linux procfs/DRM in safe mode and verifies three refreshes within
three seconds without transiently missing telemetry. The shared sampler polls every
1000 ms, keeps the previous complete snapshot while reading, and publishes only
after both procfs and DRM settle. An unfinished read is never restarted by the
next poll; disabling telemetry cancels it. It performs no hardware setters. Use the local
0.3.2 runtime on PATH as above. The `bar-visual` fixture separately uses synthetic
data to check retained indicator objects, updated sectors/labels and integral
status-icon scene coordinates; it does not prove physical-seat interaction.

`node scripts/test-quickshell-headless.mjs --scenario telemetry-motion --report /tmp/pentad-telemetry-motion.json`
checks rendered frames during repeated 250 ms updates: GPU slots and bar discs
retain identity, arcs interpolate from the previous value without clearing, and
reduced motion updates directly. Both popup rings and masked bar sectors use
native Qt Quick Shapes with 240 ms transitions, rather than repainting Canvas
textures. GPU models contain a stable slot count, not the changing sample array.
The `desktop-native` fixture additionally checks five complete GPU snapshots,
including reads slower than a simulated 250 ms polling interval, and cancellation on disable.

### Application routes

The Network page stores version 1 of `app-routes.json` in the Pentad config directory. It contains a boolean `tray` and a `rules` object keyed by desktop file ID including `.desktop`. A rule has a `kind` of `proxy`, `wireguard` or `tailscale`. The corresponding `target` is a proxy URL, an absolute WireGuard profile path or the exit node's Tailscale IP. Existing proxy and WireGuard rules need no migration. Remove Tailscale rules before downgrading to a version that only accepts the original kinds. The revision-checked store writes only on explicit edits. Removing a rule restores normal launching. A missing document means no rules and no tray shortcut. An unreadable or malformed document blocks routed launch checks until repaired.

Spotlight application results, the notification fallback that starts an app and the Trayscale shortcut check the latest rules before launching. Unassigned entries keep their native launch path. Assigned entries use Quickshell's parsed command and working directory. Terminal entries are unsupported. Rules do not intercept file and URL handlers, commands, Steam shortcuts dispatched by Steam, D-Bus actions, active windows or other launchers. Quit existing instances first. Single-instance applications and sandbox launchers can delegate to processes outside the new environment.

HTTP and SOCKS5 rules set the lowercase and uppercase HTTP, HTTPS and ALL proxy variables for the child. These are advisory. Proxy credentials are rejected. WireGuard uses the optional vopono daemon with a trusted custom profile and its normal kill switch. Pentad checks the child user, a distinct network namespace and an IPv4 route through an up WireGuard interface before starting the command. Failure never retries with a direct launch. This checks local routing, not peer reachability or application-level delegation.

A Tailscale rule uses a separately enrolled daemon in a named Linux network namespace. The installed launcher checks the namespace, its default-deny IPv4 and IPv6 output chain, the selected exit node and an IPv4 route through `tailscale0`. It drops to the desktop user's identity and disables privilege gains before reading the desktop command or its environment. Application IP sockets can use loopback and `tailscale0`. If the tunnel disappears and the kernel looks up the underlay route, the output chain drops those packets. The separate daemon uses the underlay for Tailscale control, peer transport and bootstrap DNS. Only its namespace has this output policy. The host Tailscale exit-node setting remains independent.

Tailscale app routes are for native Wayland apps that start a fresh process. They disable the inherited D-Bus addresses, X11 display and common host resolver sockets. A network namespace covers IP sockets opened by the app and its children. The desktop and filesystem are still shared, so the app must not delegate network work to an already-running instance, a sandbox launcher or a host service over a local socket. Use a separate app profile when necessary. The output chain blocks [Tailscale's direct peer address ranges](https://tailscale.com/docs/reference/reserved-ip-addresses) for apps. The daemon profile uses `--accept-routes=false` to keep advertised subnet routes out of the app namespace.

#### Experimental one-shot launch profiles

Enable launch profiles in Settings → System → Experimental. The existing per-app rule is
still the default Open action; an explicitly chosen profile replaces it for **one** fresh
launch from Spotlight only. The optional fields on the existing version 1 document are
`experimental` (defaults to false) and `profiles` (defaults to an empty object). Each
profile has a stable ID and a `name`, `kind` and `target`; existing records require no
migration. Old versions ignore these fields but cannot execute profiles. Disabling the
experimental switch preserves profile definitions without enabling them. Launches do not write
the store or replace an app's saved Network → Applications rule. A stale selection (edited or
removed profile, changed revision) must be chosen again.

The launcher rejects terminal entries, opaque command wrappers (including Flatpak, Snap,
Steam and generic shell/launcher commands), and detected running app processes. Spotlight also
checks the current windows; the backend inspects same-user Linux processes. If this list is
unreadable, it refuses the launch. This is intentionally conservative and may refuse some
multi-instance apps. A desktop entry, shell script or app can still use its own broker or
existing host IPC; a window is not a security boundary. Do not treat this as guaranteed
per-window isolation, or an instruction to close another app automatically.

- **Proxy**: explicit HTTP/SOCKS5 environment, with inherited proxy exceptions cleared. Only
  apps that respect these variables use it; neither filesystem nor IP-level isolation is
  implied. No network request is made just to check the proxy.
- **WireGuard**: the existing vopono daemon and trusted custom profile, with namespace, user
  and route checks. For an explicit profile both IPv4 and available IPv6 routing must use the
  tunnel (an unreachable IPv6 destination is accepted). The launch environment strips the
  inherited X11, D-Bus and common service broker addresses. vopono's kill switch and configured
  resolver remain prerequisites; these route checks do not prove peer reachability, DNS
  behavior or absence of all host-service delegation.
- **Tailscale**: uses the existing independently enrolled, root-installed Pentad namespace with
  the default-deny output filter. It checks that the specified exit node is the active one,
  and **never switches** that namespace's exit node: changing it would affect already running
  applications. Several saved profiles may refer to different nodes, but only the currently
  active isolated node can be used until the operator changes it independently.
- **Offline sandbox**: optional Bubblewrap (`bubblewrap` on Arch) and a native Wayland session
  with unprivileged user namespaces. New network, mount, user, PID and IPC namespaces, empty
  temporary home, read-only host system runtime, no host files or D-Bus/X11 socket, and no
  network interface except loopback. A fixed wrapper acknowledges a spawned application only
  after checking the namespace separation. The application and session data are temporary;
  hardware acceleration, clipboard or other compositor capabilities, and apps needing host
  services can behave differently or fail. The compositor socket remains shared; this is not
  a VM or a guarantee against malicious programs. Requires a direct native program from
  `/usr` or `/opt`; no automatic direct launch on refusal.
- **VM console**: optional `libvirt` and `virt-viewer`, with an explicitly named, already running
  local `qemu:///session` guest. The separate Open VM console action uses virt-viewer. It does
  not start or modify the VM, copy files or execute a host desktop command inside the guest.
  Guest application execution requires a future explicitly configured guest protocol.

For recognized native Firefox and Chromium-family desktop entries only, WireGuard and
Tailscale also offer an explicit **new browser profile** action even when the ordinary browser
is running. Pentad checks the exact desktop ID and command line against installed trusted
native package executables; unsupported launchers, custom flags, managed browser policies
and missing Wayland prerequisites hide or block the action. It launches the actual native
binary, not a wrapper which may inject ambient flags. Firefox uses `-new-instance -profile`
(the old `-no-remote` flag is no longer effective in current Firefox); Chromium uses a
distinct `--user-data-dir`. Every invocation allocates a different owner-only temporary
directory for the browser profile and HOME/XDG directories. It does not read or modify the
ordinary browser profile and starts at a blank page. The fresh browser has no existing
cookies; its local data may remain under `/tmp/pentad-browser-*` until the system's temporary
file cleanup. Pentad deliberately does not delete these directories at a presumed browser
exit, since browser descendants may still be alive. This is separate from the offline
filesystem sandbox, and does not guarantee protection from app-driven local IPC, browser
policies outside the recognized paths, or any other existing host network service. The
normal Open action and proxy profile behavior are unchanged. Each WireGuard profile is
independent; the existing single isolated Tailscale namespace still only accepts its currently
active exit node. No arbitrary application can bypass the running-app guard.

Readiness indicates the local prerequisites currently found, not a live tunnel test or
confirmation that a Wayland app will successfully render. Neither setup nor launch installs
packages or silently falls back to the host app. A failed launch leaves the existing rule and
profile settings untouched.

#### Isolated Tailscale setup

If a saved Tailscale launch profile is unavailable in Spotlight, choose **Set up isolated
Tailscale**. The Applications settings report missing local tools, an absent or untrusted
root launcher, a missing service namespace/socket, or unconfirmed non-interactive sudo
permission. When the separate daemon allows an unprivileged status query, Pentad also reports
enrollment and active exit-node mismatches without contacting the ordinary Tailscale daemon.
Use **Check again** after completing the administrator setup. An inaccessible status query is
not proof of a working exit node: the root launcher checks the actual node, isolated routes,
resolver and output guard before any app starts. All saved Tailscale profiles currently use the same isolated service; only its
one active exit node is eligible for launch. Pentad does not switch the exit node automatically.

This opt-in setup requires systemd, Tailscale, iproute2, nftables and sudo. Install the three files from a trusted Pentad release. These examples use the repository's `tools/` directory, which the built runtime ships as `helpers/`.

```sh
sudo install -D -o root -g root -m 0755 tools/pentad_tailscale_launch.py /usr/local/libexec/pentad-tailscale-launch
sudo install -D -o root -g root -m 0755 tools/pentad_tailscale_network.sh /usr/local/libexec/pentad-tailscale-network
sudo install -D -o root -g root -m 0644 tools/pentad-tailscale.service /etc/systemd/system/pentad-tailscale.service
sudo install -d -o root -g root -m 0755 /etc/netns/pentad-tailscale /etc/pentad
```

Create `/etc/pentad/tailscale-route.conf` with the first three octets of an unused IPv4 `/30` ending in `.0/30` and the host uplink interface. For example, `PENTAD_TAILSCALE_PREFIX=10.204.89` and `PENTAD_TAILSCALE_UPLINK=enp1s0` use `10.204.89.0/30` on `enp1s0`. Choose values that suit the host's network. Enable IPv4 forwarding in the host's system configuration and allow forwarded traffic from `pentad-ts-host` to the chosen uplink in the host firewall. The service supplies source NAT and filters the veth link. Existing host firewall restrictions still apply. The service leaves the host's forwarding setting and default route alone.

In `/etc/netns/pentad-tailscale/resolv.conf`, set a `nameserver` reachable through the uplink for daemon bootstrap and through the exit node for apps. Use a resolver you trust with an IP outside the Tailscale address ranges. Copy `/etc/nsswitch.conf` to `/etc/netns/pentad-tailscale/nsswitch.conf` and set its `hosts:` line to `hosts: files dns`. Keep the profile files root-owned. The launcher checks both files are mounted before it starts an app.

Use `sudo visudo -f /etc/sudoers.d/pentad-tailscale` to grant the desktop user just this root-owned entry point. Replace `DESKTOP_USER` with the actual login. The `""` limits the grant to the command without arguments.

```sudoers
DESKTOP_USER ALL=(root) NOPASSWD: /usr/local/libexec/pentad-tailscale-launch ""
```

Start the separate service, enroll its device in your tailnet, then use an approved exit node. Replace `EXIT_NODE_IP` with the node's Tailscale IP. The DNS and subnet-route settings keep this profile's resolver and routing independent.

```sh
sudo systemctl daemon-reload
sudo systemctl enable --now pentad-tailscale.service
sudo ip netns exec pentad-tailscale tailscale --socket=/run/pentad-tailscale/tailscaled.sock up --accept-dns=false --accept-routes=false --exit-node=EXIT_NODE_IP
```

In **Settings → Network → Applications**, choose an app, select **Tailscale exit node**, enter the same IP, and save. Fully quit the app and launch it again from Spotlight. If the service is restarted, quit and relaunch the apps to join the new namespace. To remove the feature, remove its app rules, quit those apps and disable the service. Remove the sudoers entry and the installed profile files. The enrolled device's persistent state remains in `/var/lib/pentad-tailscale` until an administrator removes it.

The control center manages the ordinary host `tailscaled.service`, not the isolated launch-profile service. A stopped or logged-out daemon may return valid status JSON with a nonzero exit code; the panel keeps that status and its peers instead of discarding it. A failed write is shown separately from the fresh read. **Start service** starts only the host daemon (not automatic startup), and **Allow management** explicitly sets the current Linux account as the Tailscale operator, replacing any previous operator; both require a PolicyKit authorization prompt and trusted root-owned system executables. Nothing is elevated on refresh. Sign-in links are restricted to official Tailscale HTTPS authentication URLs; other login setups receive terminal guidance. The shell does not install Tailscale, reset preferences, edit sudoers, or change the isolated namespace through these controls.

In the control center, open **Tailscale** or **Syncthing** below the sliders. Switch between them or refresh from the header. Tailscale lists exit nodes separately from other devices. Choose **No exit node** on the active node to stop using it, even if it is offline. Syncthing lists shared folders with pause and resume controls above the device list.

The control center and optional tray indicator share a ten-second refresh while visible. The Tailscale CLI reports peers and changes the exit node for the entire device. Syncthing uses its HTTP REST API on loopback, without redirects or proxy inheritance. The helper reads the API key from the local GUI configuration (STCONFDIR, STHOMEDIR, XDG state or legacy XDG config). The key never enters QML or the routes document. HTTPS and remote GUI endpoints are unsupported. Preview and safe mode perform no requests.
