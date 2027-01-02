#!/usr/bin/env node
import { cp, mkdir, mkdtemp, readFile, readdir, rm, writeFile, stat, chmod, symlink } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { crc32, deflateSync } from 'node:zlib';
import { meetsFloor, parseVersion } from './check-quickshell.mjs';
import { undefinedQmlAssignment } from './qml-runtime-diagnostics.mjs';

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
  const known = new Set(['shell-entrypoint', 'lock-entrypoint','runtime', 'icon-tint', 'ring-placement', 'output-lifecycle', 'component-naming', 'design-system', 'filter-chip', 'control-templates', 'tool-context', 'bar-tools-ui', 'application-mixer', 'plugin-host', 'config-store', 'modes', 'organizer', 'bar', 'tray-context-menu', 'menu-pointer-native', 'bar-visual', 'workspace-capsule', 'telemetry-live', 'telemetry-motion', 'media', 'artwork', 'popups', 'menu-motion', 'control-center', 'notification-popup', 'system-controls', 'sidebar', 'sidebar-tools', 'sidebar-file-tools', 'clock-timer', 'shelf', 'shelf-files', 'stash-window', 'sidebar-stash', 'drag-and-drop', 'window-navigation', 'navigation-adapter', 'window-navigation-visual', 'spotlight', 'spotlight-service', 'screenshot-editor', 'replay-copy', 'spotlight-emoji-grid', 'settings-primitives', 'settings-field', 'settings-window', 'catalog', 'level-overlay', 'wallpaper', 'lock-screen', 'showcase', 'spotlight-host', 'spotlight-lifecycle', 'menu-prebuild', 'cheatsheet', 'submap-hint', 'overnight', 'file-drop', 'spring-dropdown', 'combo-motion', 'scrubber', 'regulator-b11', 'audio-popup', 'hold-button', 'wheel-picker', 'worker', 'capability-dispatch-race', 'app-appearance', 'chat-models', 'settings-models', 'settings-input', 'layout-edit']);

// A minimal RGB PNG so fixtures need no image tools. pixel(x, y) -> [r, g, b].
export async function writeFixturePng(file, width, height, pixel) {
  const rows = Buffer.alloc((width * 3 + 1) * height);
  for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
    const offset = y * (width * 3 + 1) + 1 + x * 3;
    const [r, g, b] = pixel(x, y);
    rows[offset] = r; rows[offset + 1] = g; rows[offset + 2] = b;
  }
  const chunk = (type, data) => {
    const length = Buffer.alloc(4); length.writeUInt32BE(data.length);
    const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
    const sum = Buffer.alloc(4); sum.writeUInt32BE(crc32(body));
    return Buffer.concat([length, body, sum]);
  };
  const header = Buffer.alloc(13);
  header.writeUInt32BE(width, 0); header.writeUInt32BE(height, 4); header[8] = 8; header[9] = 2;
  await writeFile(file, Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', header),
    chunk('IDAT', deflateSync(rows)), chunk('IEND', Buffer.alloc(0))]));
}

export function parseTestOutput(output) {
  const events = output.split(/\r?\n/).filter((line) => line.includes('PENTAD_TEST ')).map((line) => {
    const record = line.slice(line.indexOf('PENTAD_TEST ') + 'PENTAD_TEST '.length);
    try { return JSON.parse(record); }
    catch { return { status: 'fail', detail: `Malformed test output: ${line}` }; }
  });
  const checks = events.flatMap((event) => Array.isArray(event.checks)
    ? event.checks.map((check) => ({ name: check.name, status: check.passed === true ? 'pass' : 'fail', detail: check.detail }))
    : [{ name: event.name || 'fixture', status: event.status === 'pass' ? 'pass' : 'fail', detail: event.detail }]);
  return { events, checks };
}

export function qmlRuntimeErrors(output) {
  return output.split(/\r?\n/).filter(line => undefinedQmlAssignment.test(line) || /TypeError:|ReferenceError:|SyntaxError:|Binding loop detected|Failed to load configuration|Cannot load controller|Cannot assign to non-existent property|Detected function .* in Connections element[^\n]*no signal .* matches/i.test(line));
}

export async function main(args = process.argv.slice(2)) {
  if (args[0] === '--') args = args.slice(1);
  let scenario;
  let reportPath;
  const gallery = { appearance: 'dark', scale: '1', accent: '#869677', reducedMotion: false };
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--scenario') scenario = args[++i];
    else if (args[i] === '--report') reportPath = args[++i];
    else if (args[i] === '--appearance') gallery.appearance = args[++i];
    else if (args[i] === '--scale') gallery.scale = args[++i];
    else if (args[i] === '--accent') gallery.accent = args[++i];
    else if (args[i] === '--reduced-motion') gallery.reducedMotion = true;
    else { console.error(`Unknown argument: ${args[i]}`); return 2; }
  }
  if (!['dark', 'light'].includes(gallery.appearance) || !['1', '1.25', '1.5', '2'].includes(gallery.scale)
      || !/^#[0-9a-f]{6}$/i.test(gallery.accent)) {
    console.error('Invalid gallery appearance, scale or accent.');
    return 2;
  }
  if (!scenario || !known.has(scenario) || !reportPath) {
    console.error('Usage: node scripts/test-quickshell.mjs --scenario <' + [...known].join('|') + '> --report <path>');
    return 2;
  }
  // bar-tools-ui clicks the radio, power, night-light and capture tools for real; only the stand-ins that
  // tests/tooling/bar-tools-ui.mjs puts first in PATH keep those clicks away from the machine.
  if (scenario === 'bar-tools-ui' && !process.env.PENTAD_BT_LOG) {
    console.error('Run bar-tools-ui through node tests/tooling/bar-tools-ui.mjs: it supplies the stand-ins the fixture needs.');
    return 2;
  }

  const sourceFixture = scenario === 'shell-entrypoint'
    ? path.join(repo, 'quickshell/shell.qml')
    : scenario === 'lock-entrypoint'
      ? path.join(repo, 'quickshell/lock.qml')
      : path.join(repo, 'quickshell/tests', `${scenario}.qml`);
  const scratch = await mkdtemp(path.join(tmpdir(), 'pentad-qs-test-'));
  const roots = Object.fromEntries(['config', 'data', 'state', 'cache', 'runtime'].map((name) => [name, path.join(scratch, name)]));
  await Promise.all(Object.values(roots).map((dir) => mkdir(dir, { recursive: true, mode: 0o700 })));
  const report = {
    status: 'blocked', scenario, environment: { runtime: Boolean(process.env.XDG_RUNTIME_DIR), wayland: Boolean(process.env.WAYLAND_DISPLAY) },
    checks: [], artifacts: [],
  };
  try {
    const qsVersion = spawnSync('qs', ['--version'], { encoding: 'utf8', timeout: 5000 });
    const version = qsVersion.error ? undefined : parseVersion(`${qsVersion.stdout}\n${qsVersion.stderr}`);
    if (qsVersion.error || qsVersion.status !== 0 || !meetsFloor(version)) {
      report.checks.push({ name: 'quickshell-version', status: 'blocked', detail: qsVersion.error?.message || `Quickshell ${version?.join('.') || 'version unavailable'}; required version is at least 0.3.2.` });
    }
    try { await readFile(sourceFixture); } catch {
      if (!report.checks.length) report.checks.push({ name: 'fixture', status: 'blocked', detail: `Fixture not present: ${path.relative(repo, sourceFixture)}` });
    }
    if (report.checks.length === 0 && (!process.env.XDG_RUNTIME_DIR || !process.env.WAYLAND_DISPLAY)) {
      report.checks.push({ name: 'display', status: 'blocked', detail: 'A Wayland session and XDG_RUNTIME_DIR are required.' });
    }
    if (report.checks.length === 0) {
      const stagedConfig = path.join(roots.config, 'quickshell-fixture');
      await cp(path.join(repo, 'quickshell'), stagedConfig, { recursive: true, dereference: false });
      if (scenario === 'catalog' || scenario === 'settings-window')
        await cp(path.join(repo, 'packages/catalog/v1'), path.join(stagedConfig, 'packages/catalog/v1'), { recursive: true });
      if (scenario === 'catalog') {
        const helpers = path.join(stagedConfig, 'helpers');
        await mkdir(helpers, { recursive: true, mode: 0o700 });
        await Promise.all(['pentad_catalog.py', 'pentad_widgets.py', 'pentad_game_adapters.py', 'pentad_adapter_rules.py', 'pentad_sources.py']
          .map(name => cp(path.join(repo, 'tools', name), path.join(helpers, name))));
      }
      if (scenario === 'app-appearance') {
        const helpers = path.join(stagedConfig, 'helpers');
        await mkdir(helpers, { recursive: true, mode: 0o700 });
        await cp(path.join(repo, 'tests/tools/fake-app-appearance.py'), path.join(helpers, 'pentad_appearance.py'));
        // AppAppearance's unrelated terminal path must never write the test user's real settings.
        await writeFile(path.join(helpers, 'pentad_terminal_theme.py'), '# private inert fixture\n');
      }
      const manifests = (await readdir(path.join(stagedConfig, 'widgets'), { recursive: true }))
        .filter(name => path.basename(name) === 'manifest.json').sort();
      const registry = await Promise.all(manifests.map(async name => ({
        id: JSON.parse(await readFile(path.join(stagedConfig, 'widgets', name), 'utf8')).id,
        path: 'widgets/' + name.replaceAll(path.sep, '/'),
      })));
      await writeFile(path.join(stagedConfig, 'builtin-registry.json'), JSON.stringify(registry));
      if (scenario === 'config-store' || scenario === 'artwork' || scenario === 'sidebar-tools' || scenario === 'sidebar-file-tools' || scenario === 'shelf-files' || scenario === 'shelf' || scenario === 'stash-window' || scenario === 'bar-tools-ui' || scenario === 'wallpaper' || scenario === 'spotlight-service' || scenario === 'spotlight' || scenario === 'worker') {
        const helpers = path.join(stagedConfig, 'helpers');
        await mkdir(helpers, { recursive: true, mode: 0o700 });
        await Promise.all((scenario === 'worker' ? ['pentad_worker.py', 'pentad_read_input.py', 'pentad_worker_cache.py', 'pentad_worker_system.py', 'pentad_file_tool.py', 'pentad_tools_file_client.py', 'pentad_tool_core.py', 'pentad_tool_pdf.py', 'pentad_tool_image.py', 'pentad_tools_barcode_client.py', 'pentad_tool_heif.py', 'pentad_tool_media.py', 'pentad_tool_speech.py', 'pentad_tool_archive.py']
          : scenario === 'sidebar-tools' ? ['pentad_read_input.py'] : scenario === 'sidebar-file-tools' ? ['pentad_read_input.py', 'pentad_file_tool.py', 'pentad_tools_file_client.py', 'pentad_tool_core.py', 'pentad_tool_pdf.py', 'pentad_tool_image.py', 'pentad_tools_barcode_client.py', 'pentad_tool_heif.py', 'pentad_tool_media.py', 'pentad_tool_speech.py', 'pentad_tool_archive.py', 'pentad_shelf_preview.py'] : scenario === 'shelf-files' ? ['pentad_shelf_preview.py', 'pentad_tool_core.py']
          : scenario === 'shelf' || scenario === 'stash-window' ? ['pentad_shelf_content.py', 'pentad_shelf_preview.py', 'pentad_tool_core.py'] : scenario === 'bar-tools-ui' ? ['pentad_screenshot.py', 'pentad_screenshot_regions.py', 'pentad-files.py', 'pentad_files.py', 'pentad_file_tool.py', 'pentad_tools_file_client.py', 'pentad_tool_core.py', 'pentad_tool_pdf.py', 'pentad_tool_image.py', 'pentad_tools_barcode_client.py', 'pentad_tool_heif.py', 'pentad_tool_media.py', 'pentad_tool_speech.py', 'pentad_tool_archive.py'] : scenario === 'wallpaper' ? ['pentad_recolor_wallpaper.py'] : scenario === 'spotlight-service' || scenario === 'spotlight' ? ['pentad_spotlight.py', 'pentad_files.py'] : ['pentad-files.py', 'pentad_files.py', 'pentad_lyrics_cache.py']).map((name) =>
          cp(path.join(repo, 'tools', name), path.join(helpers, name))));
        // The shelf service talks to the clipboard through this helper; the fixture gets a recording fake.
        if (scenario === 'shelf' || scenario === 'stash-window')
          await cp(path.join(repo, 'tests', 'quickshell', 'fake-stash-clipboard.py'), path.join(helpers, 'pentad_stash_clipboard.py'));
      }
      if (['spotlight-host', 'stash-window'].includes(scenario)) {
        const helpers = path.join(stagedConfig, 'helpers');
        await mkdir(helpers, { recursive: true, mode: 0o700 });
        const previewHelpers = scenario === 'spotlight-host'
          ? ['pentad_shelf_preview.py', 'pentad_read_input.py', 'pentad_tool_core.py'] : ['pentad_read_input.py'];
        await Promise.all(previewHelpers.map(name => cp(path.join(repo, 'tools', name), path.join(helpers, name))));
      }
      if (scenario === 'telemetry-motion' || scenario === 'chat-models') {
        const helpers = path.join(stagedConfig, 'helpers');
        await mkdir(helpers, { recursive: true, mode: 0o700 });
        await writeFile(path.join(helpers, 'pentad_storage.py'), `import json, sys
data = dict(volumes=[dict(name="/", used=10, total=10, free=0)], swap=dict(total=0, free=0))
mode = json.loads(sys.argv[1]).get("mode")
if mode == "plan":
    data = dict(review=dict(source=".cache/thumbnails", action="clean", size=1024, count=1))
if mode == "scan":
    data["caches"] = [dict(name=".cache/thumbnails", size=1024)]
    data["folders"] = [dict(name="Example", size=1024, url="file:///example")]
print(json.dumps(data))
`);
      }
      let fakeBin;
      if (scenario === 'tool-context') {
        const helpers = path.join(stagedConfig, 'helpers');
        await mkdir(helpers, { recursive: true, mode: 0o700 });
        await cp(path.join(repo, 'tools/pentad_recording.py'), path.join(helpers, 'pentad_recording.py'));
        fakeBin = path.join(scratch, 'fake-bin');
        await mkdir(fakeBin, { recursive: true, mode: 0o700 });
        for (const program of ['pactl', 'wf-recorder', 'ffmpeg']) {
          const file = path.join(fakeBin, program);
          await cp(path.join(repo, 'tests/fixtures/recording-program.py'), file);
          await chmod(file, 0o700);
        }
      }
      if (scenario === 'sidebar-tools' || scenario === 'sidebar-file-tools' || scenario === 'bar-tools-ui') {
        // Exercise the real client process lifecycle without installing an unreleased owner.
        // This deterministic test double is not a QR renderer and never ships in the runtime.
        fakeBin = path.join(scratch, 'fake-bin');
        await mkdir(fakeBin, { recursive: true, mode: 0o700 });
        const fakeTools = path.join(fakeBin, 'pentad-tools');
        await cp(path.join(repo, 'tests', 'quickshell', 'fake-qr-tools.py'), fakeTools);
        await chmod(fakeTools, 0o700);
        // Presence-only marker: the protocol double never invokes a decoder.
        await writeFile(path.join(fakeBin, 'zbarimg'), '#!/bin/sh\nexit 1\n', { mode: 0o700 });
      }
      if (scenario === 'artwork') {
        fakeBin = path.join(scratch, 'fake-bin');
        await mkdir(fakeBin, { recursive: true, mode: 0o700 });
        const fakeCurl = path.join(fakeBin, 'curl');
        await cp(path.join(repo, 'tests', 'quickshell', 'fake-curl.py'), fakeCurl);
        await chmod(fakeCurl, 0o700);
      }
      if (scenario === 'worker') {
        // The resident worker without its model module (nothing can reach a network), a stand-in
        // that speaks a future protocol, and a recording tesseract. Slow inputs keep the fake busy
        // only while its parent worker lives, so a killed worker leaves no process behind.
        await writeFile(path.join(stagedConfig, 'helpers', 'fake_worker_v2.py'),
          'import json, sys\nprint(json.dumps({"type": "hello", "protocol": 2, "worker": "fake", "ops": ["worker.stats"]}), flush=True)\nsys.stdin.read()\n');
        fakeBin = path.join(scratch, 'fake-bin');
        await mkdir(fakeBin, { recursive: true, mode: 0o700 });
        await writeFile(path.join(fakeBin, 'tesseract'), '#!/bin/sh\n'
          + 'case "$1" in --version) echo "tesseract 5.0.0-fixture"; exit 0;; --list-langs) printf \'List of available languages (2):\\neng\\nukr\\n\'; exit 0;; esac\n'
          + 'printf \'%s\\n\' "$1" >> "${XDG_STATE_HOME:?}/tesseract-calls.log"\n'
          + 'if grep -q slow "$1"; then n=0; while [ "$n" -lt 100 ] && kill -0 "$PPID" 2>/dev/null; do sleep 0.2; n=$((n + 1)); done; fi\n'
          + 'printf \'Hello worker\\n\\n  \\nsecond line\\n\'\n', { mode: 0o700 });
        const inputs = path.join(scratch, 'worker-inputs');
        await mkdir(inputs, { recursive: true, mode: 0o700 });
        for (const name of ['page', 'slow', 'slow-file', 'slow-crash'])
          await writeFile(path.join(inputs, `${name}.png`), `${name} fixture image\n`);
      }
      if (scenario === 'stash-window') {
        // Qt.openUrlExternally runs xdg-open from PATH: a recording stub, so no real app opens the fixture's entries.
        fakeBin = path.join(scratch, 'fake-bin');
        await mkdir(fakeBin, { recursive: true, mode: 0o700 });
        const fakeOpen = path.join(fakeBin, 'xdg-open');
        await writeFile(fakeOpen, '#!/bin/sh\nprintf \'%s\\n\' "$1" >> "${XDG_STATE_HOME:-/tmp}/opened-urls.log"\n', { mode: 0o700 });
      }
      if (scenario === 'overnight') {
        // Every program the overnight service runs is a recording stand-in, and PATH holds nothing
        // else (see env below): no real sleep inhibitor, display, lighting or notification command runs.
        fakeBin = path.join(scratch, 'fake-bin');
        await mkdir(fakeBin, { recursive: true, mode: 0o700 });
        const record = 'log="${XDG_STATE_HOME:?}/overnight-calls.log"; { printf %s "${0##*/}"; printf \'\\t%s\' "$@"; printf \'\\n\'; } >> "$log"\n';
        const fakes = {
          // Like the real one: refuses (mode "fail"), or runs its child after the options and ignores
          // SIGINT, ending the child on SIGTERM; mode "drop" loses the block soon after granting it.
          'systemd-inhibit': record + 'mode="$(cat "$XDG_STATE_HOME/inhibit-mode" 2>/dev/null)"\n'
            + '[ "$mode" = fail ] && { echo "Failed to inhibit: Access denied" >&2; exit 1; }\n'
            + 'while [ "${1#--}" != "$1" ]; do shift; done\n'
            // The child is `sh -c <script> overnight <seconds>`; a run that fails half way must not
            // leave a long sleep behind, so the length is capped at 25 s.
            + 'n="$5"; [ "$n" = infinity ] || [ "$n" -gt 25 ] && n=25\n'
            + 'trap \'\' INT\n"$1" "$2" "$3" "$4" "$n" &\nchild=$!\n'
            + '[ "$mode" = drop ] && { sleep 0.3; kill "$child"; exit 1; }\n'
            + 'trap \'kill "$child" 2>/dev/null; exit 0\' TERM\nwait "$child"\n',
          setpriv: record + '[ "$1" = --pdeathsig ] && shift 2\nexec "$@"\n',
          // The openrazer scripts span lines, so only the read or the brightness list is recorded.
          python3: 'log="${XDG_STATE_HOME:?}/overnight-calls.log"\n'
            + 'if [ "$1" = -I ]; then printf \'python3\tprobe\n\' >> "$log"; printf \'%s\n\' \'{"openrgb":true,"vendors":["1532","046d"],"complete":true,"profiles":"pair"}\'\n'
            + 'elif [ "$#" -eq 2 ]; then printf \'python3\\tread\\n\' >> "$log"; printf \'%s\\n\' \'[{"serial": "PM1", "brightness": 42}]\'\n'
            + 'else printf \'python3\\tset\\t%s\\n\' "$3" >> "$log"; fi\n',
          // Mode "fail" stands for a session that refuses the lock.
          loginctl: record + '[ "$(cat "$XDG_STATE_HOME/lock-mode" 2>/dev/null)" = fail ] && exit 1\nexit 0\n',
          // Two monitors; only the DisplayPort one is the output the fixture reconnects.
          ddcutil: record + '[ "$1" = detect ] && printf \'Display 1\\n   I2C bus:          /dev/i2c-7\\n   DRM connector:    card1-HDMI-A-1\\n\\n'
            + 'Display 2\\n   I2C bus:          /dev/i2c-9\\n   DRM connector:    card1-DP-1\\n\'\nexit 0\n',
          openrgb: record, hyprctl: record, 'notify-send': record, timeout: record,
          // The lock (logic/session-actions.mjs) asks logind only while hypridle runs, otherwise it starts
          // `pentad lock`; these silent stand-ins report a running hypridle, so the lock is the recorded
          // loginctl call and Pentad's real lock screen never starts.
          pgrep: 'exit 0\n', id: 'echo 1000\n',
        };
        for (const [name, body] of Object.entries(fakes))
          await writeFile(path.join(fakeBin, name), '#!/bin/sh\n' + body, { mode: 0o700 });
        // The fakes need cat and sleep, the service sh and mv; qs is linked so the runner can start it.
        for (const tool of ['cat', 'mv', 'sh', 'sleep', 'qs']) {
          const found = spawnSync('sh', ['-c', 'command -v "$1"', 'sh', tool], { encoding: 'utf8', timeout: 5000 });
          const real = (found.stdout || '').trim();
          if (found.status !== 0 || !real.startsWith('/')) throw new Error(`Overnight fixture needs ${tool}`);
          await symlink(real, path.join(fakeBin, tool));
        }
      }
      if (scenario === 'replay-copy') {
        await writeFixturePng(path.join(roots.cache, 'Screenshot #?%20.png'), 96, 48, () => [16, 48, 96]);
        await writeFixturePng(path.join(roots.cache, 'Next screenshot.png'), 48, 96, () => [96, 48, 16]);
        // A 6×4 GIF made of two solid-colour frames, with a 160 ms delay on each.
        await writeFile(path.join(roots.cache, 'Saved moment.gif'), Buffer.from(
          'R0lGODlhBgAEAPAAABEiMwAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQAEAAAACwAAAAABgAEAAACBISPqVcAIfkEABAAAAAsAAAAAAYABACAZpnMAAAAAgSEj6lXADs=', 'base64'));
      }
      if (scenario === 'wallpaper') {
        // HOME is the scratch directory: a folder with a mostly blue, a gray and an orange image.
        const folder = path.join(scratch, 'Pictures', 'Wallpapers');
        await mkdir(folder, { recursive: true, mode: 0o700 });
        const dark = [30, 30, 30];
        await writeFixturePng(path.join(folder, 'blue.png'), 80, 50, (x, y) => y < 30 ? [40, 120, 200] : x < 30 ? [220, 120, 40] : dark);
        await writeFixturePng(path.join(folder, 'gray.png'), 80, 50, (x) => { const v = 20 + Math.round(x * 2.5); return [v, v, v]; });
        await writeFixturePng(path.join(folder, 'orange.png'), 80, 50, (x, y) => y < 35 ? [220, 120, 40] : dark);
      }
      if (scenario === 'stash-window') {
        // HOME is the scratch directory: photos for the strips and two small files for rows.
        const photos = path.join(scratch, 'Pictures', 'Stash');
        await mkdir(photos, { recursive: true, mode: 0o700 });
        for (let index = 1; index <= 11; index++)
          await writeFixturePng(path.join(photos, `photo-${index}.png`), 96, 72, (x, y) => [40 + index * 16, 90 + Math.round(y * 1.5), 160 - index * 8 + Math.round(x / 4)]);
        await mkdir(path.join(scratch, 'Documents'), { recursive: true, mode: 0o700 });
        await writeFile(path.join(scratch, 'Documents', 'report.pdf'), '%PDF-1.4\n'.padEnd(184320, ' '));
        await mkdir(path.join(scratch, 'Downloads'), { recursive: true, mode: 0o700 });
        await writeFile(path.join(scratch, 'Downloads', 'archive.zip'), 'PK'.padEnd(4096, '\0'));
      }
      if (scenario === 'spotlight-host' || scenario === 'spotlight-service') {
        // HOME is the scratch directory: one picture for the file preview pane.
        const folder = path.join(scratch, 'Pictures');
        await mkdir(folder, { recursive: true, mode: 0o700 });
        if (scenario === 'spotlight-host')
          await writeFile(path.join(folder, 'Sunset notes.txt'), '<b>Sunset notes</b>\n'.repeat(5000));
        await writeFixturePng(path.join(folder, 'Sea Sunset.png'), 320, 200, (x, y) => y < 120
          ? [240 - y, 120 + Math.round(x / 8) - y / 2, 90 + y / 2]
          : [20, 40 + Math.round((y - 120) / 4), 70 + Math.round(x / 10)]);
      }
      if (scenario === 'plugin-host') {
        await cp(path.join(repo, 'quickshell', 'tests', 'fixtures', 'external-widget'),
          path.join(stagedConfig, 'tests', 'external-example'), { recursive: true });
      }
      let fixtureSource = await readFile(sourceFixture, 'utf8');
      const notificationArt = path.join(roots.cache, 'preview #?%20\u{1f4f7}.png');
      if (scenario === 'notification-popup')
        await writeFixturePng(notificationArt, 4, 4, () => [76, 120, 132]);
      let dragDriver = '';
      if (scenario === 'menu-pointer-native')
        await cp(path.join(repo, 'tests/tools/fake-tray-menu.py'), path.join(stagedConfig, 'tests/fake-tray-menu.py'));
      if (['shelf-files', 'menu-pointer-native'].includes(scenario) && process.env.PENTAD_HEADLESS === '1') {
        const hyprlandInput = scenario === 'menu-pointer-native' && process.env.PENTAD_HYPRLAND_TEST_RUNTIME;
        const driverName = hyprlandInput ? 'hyprland-menu-input'
          : scenario === 'menu-pointer-native' ? 'kwin-menu-input' : 'kwin-drag-input';
        dragDriver = path.join(scratch, driverName);
        const pkg = spawnSync('pkg-config', ['--cflags', '--libs', ...(hyprlandInput ? ['wayland-client'] : ['gio-2.0', 'libei-1.0'])], { encoding: 'utf8', timeout: 5000 });
        if (pkg.error || pkg.status !== 0) throw new Error(`Native drag input dependencies unavailable: ${pkg.error?.message || pkg.stderr}`);
        const compiled = spawnSync('cc', [path.join(repo, 'tests/tools', driverName + '.c'), ...pkg.stdout.trim().split(/\s+/), '-o', dragDriver], { encoding: 'utf8', timeout: 10000 });
        if (compiled.error || compiled.status !== 0) throw new Error(`Native drag input build failed: ${compiled.error?.message || compiled.stderr}`);
      }
      if (scenario === 'shell-entrypoint') {
        fixtureSource = fixtureSource.replace(/}\s*$/, `
    Timer {
        interval: 1000; running: true; repeat: false
        onTriggered: {
            console.log('PENTAD_TEST ' + JSON.stringify({ status: 'pass', checks: [
                { name: 'production-shell-entrypoint-loads', passed: true }
            ] }));
            Qt.quit();
        }
    }
}
`);
      }
      if (scenario === 'lock-entrypoint') {
        // The real lock entry inside the private compositor. The virtual KWin offers no
        // ext-session-lock-v1, so this proves the entry loads and that, without the protocol,
        // nothing claims a lock; the entry's own timer would then exit non-zero for the fallback.
        fixtureSource = fixtureSource.replace(/}\s*$/, `
    Timer {
        interval: 1500; running: true; repeat: false
        onTriggered: {
            const checks = [
                { name: 'lock-entrypoint-loads', passed: true },
                { name: 'no-protocol-claims-no-lock', passed: !sessionLock.locked && !sessionLock.secure && !root.held },
                { name: 'still-waiting-for-a-password', passed: !root.unlocking && !lockAuth.unlockedState }
            ];
            console.log('PENTAD_TEST ' + JSON.stringify({ status: checks.every(c => c.passed) ? 'pass' : 'fail', checks: checks }));
            Qt.quit();
        }
    }
}
`);
      }
      const stagedFixture = fixtureSource
        .replaceAll('import "fixtures"', 'import "tests/fixtures"')
        .replaceAll('import "../services"', 'import "services"')
        .replaceAll('import "../shell"', 'import "shell"')
        .replaceAll('import "../features/sidebar"', 'import "features/sidebar"')
        .replaceAll('import "../features/settings"', 'import "features/settings"')
        .replaceAll('import "../features/bar"', 'import "features/bar"')
        .replaceAll('import "../features/overview"', 'import "features/overview"')
        .replaceAll('import "../features/windowswitcher"', 'import "features/windowswitcher"')
        .replaceAll('import "../widgets/clock"', 'import "widgets/clock"')
        .replaceAll("import '../logic/", "import 'logic/")
        .replaceAll('import "../logic/', 'import "logic/');
      await writeFile(path.join(stagedConfig, 'shell.qml'), stagedFixture);
      const waylandDisplay = path.isAbsolute(process.env.WAYLAND_DISPLAY)
        ? process.env.WAYLAND_DISPLAY
        : path.join(process.env.XDG_RUNTIME_DIR, process.env.WAYLAND_DISPLAY);
      const env = {
        ...(scenario === 'notification-popup' ? { PENTAD_NOTIFICATION_ART: notificationArt } : {}),
        ...(scenario === 'tool-context' ? { FAKE_RECORDING_ROOT: scratch } : {}),
        PATH: scenario === 'overnight' ? fakeBin : fakeBin
          ? `${fakeBin}:${process.env.PATH || '/usr/bin:/bin'}`
          : process.env.PATH || '/usr/bin:/bin', HOME: scratch,
        XDG_CONFIG_HOME: roots.config, XDG_DATA_HOME: roots.data,
        XDG_STATE_HOME: roots.state, XDG_CACHE_HOME: roots.cache,
        XDG_RUNTIME_DIR: roots.runtime, WAYLAND_DISPLAY: waylandDisplay,
        PENTAD_PREVIEW: '1', PENTAD_SAFE_MODE: '1',
        ...(scenario === 'replay-copy' ? {
          PENTAD_REPLAY_FIXTURE_ROOT: roots.cache,
          PENTAD_REPLAY_MISSING_CONTROL: process.env.PENTAD_REPLAY_MISSING_CONTROL === '1' ? '1' : '',
        } : {}),
        ...(scenario === 'stash-window' ? { PENTAD_FAKE_OPEN: '1' } : {}),
        ...(scenario === 'bar-tools-ui' ? { PENTAD_QR_FIXTURE_TEXT: '' } : {}),
        LANG: 'C.UTF-8',
      };
      if (process.env.PENTAD_HEADLESS === '1') {
        env.PENTAD_HEADLESS = '1';
        if (scenario === 'menu-pointer-native') env.PENTAD_MENU_CAPTURE_PATH = path.resolve(`${reportPath}.png`);
        if (dragDriver) {
          if (!process.env.DBUS_SESSION_BUS_ADDRESS || process.env.DBUS_SESSION_BUS_ADDRESS === process.env.PENTAD_PARENT_DBUS)
            throw new Error('The drag driver requires the private compositor D-Bus session.');
          env.PENTAD_DND_DRIVER = dragDriver;
          if (scenario === 'menu-pointer-native') env.PENTAD_MENU_INPUT_DRIVER = dragDriver;
          if (scenario === 'menu-pointer-native' && process.env.PENTAD_HYPRLAND_TEST_RUNTIME) {
            env.PENTAD_HYPRLAND_TEST_RUNTIME = process.env.PENTAD_HYPRLAND_TEST_RUNTIME;
            env.PENTAD_HYPRLAND_TEST_INSTANCE = process.env.PENTAD_HYPRLAND_TEST_INSTANCE;
          }
          env.DBUS_SESSION_BUS_ADDRESS = process.env.DBUS_SESSION_BUS_ADDRESS;
          env.PENTAD_PRIVATE_DBUS_SOCKET = process.env.PENTAD_PRIVATE_DBUS_SOCKET;
        }
        env.QT_SCALE_FACTOR = gallery.scale;
        report.environment.displayKind = 'private-virtual';
      }
      if (process.env.DISPLAY) env.DISPLAY = process.env.DISPLAY;
      if (scenario === 'media') {
        env.PENTAD_MEDIA_FIXTURE = ['playing', 'paused', 'no-art', 'no-player', 'missing-lyrics', 'long-title']
          .includes(process.env.PENTAD_MEDIA_FIXTURE) ? process.env.PENTAD_MEDIA_FIXTURE : 'playing';
        report.environment.mediaFixture = env.PENTAD_MEDIA_FIXTURE;
      }
      if (['design-system', 'filter-chip', 'control-templates', 'tool-context', 'bar-tools-ui', 'application-mixer', 'bar', 'bar-visual', 'workspace-capsule', 'media', 'popups', 'control-center', 'window-navigation-visual', 'shelf-files', 'shelf', 'stash-window', 'sidebar-tools', 'sidebar-file-tools', 'screenshot-editor', 'settings-window', 'catalog', 'level-overlay', 'wallpaper', 'lock-screen', 'showcase', 'spotlight-host', 'notification-popup', 'cheatsheet', 'submap-hint', 'file-drop', 'spring-dropdown', 'combo-motion', 'scrubber', 'regulator-b11', 'audio-popup', 'hold-button', 'wheel-picker', 'chat-models', 'settings-models', 'settings-input', 'layout-edit'].includes(scenario)) {
        const font = spawnSync('fc-match', ['-f', '%{family}\n%{file}', 'Geist'], { encoding: 'utf8', timeout: 5000 });
        const [family, fontPath] = (font.stdout || '').trim().split('\n');
        report.environment.font = { requested: 'Geist', resolved: family || 'unavailable' };
        if (font.status === 0 && fontPath && /\.(?:ttf|otf)$/i.test(fontPath)) {
          const fonts = path.join(roots.data, 'fonts');
          await mkdir(fonts, { recursive: true, mode: 0o700 });
          await cp(fontPath, path.join(fonts, path.basename(fontPath)));
        }
        if (scenario === 'workspace-capsule') {
          const identityFont = spawnSync('fc-match', ['-f', '%{file}', 'Google Sans Flex'], { encoding: 'utf8', timeout: 5000 });
          const identityPath = (identityFont.stdout || '').trim();
          if (identityFont.status === 0 && /\.(?:ttf|otf)$/i.test(identityPath)) {
            const fonts = path.join(roots.data, 'fonts');
            await mkdir(fonts, { recursive: true, mode: 0o700 });
            await cp(identityPath, path.join(fonts, path.basename(identityPath)));
          }
        }
        if (scenario === 'bar' || scenario === 'bar-visual' || scenario === 'media' || scenario === 'tool-context' || scenario === 'bar-tools-ui' || scenario === 'application-mixer'
            || scenario === 'control-center' || scenario === 'notification-popup' || scenario === 'sidebar-tools' || scenario === 'sidebar-file-tools'
            || scenario === 'showcase') {
          const symbols = spawnSync('fc-match', ['-f', '%{file}', 'Material Symbols Rounded'], { encoding: 'utf8', timeout: 5000 });
          const symbolsPath = (symbols.stdout || '').trim();
          if (symbols.status === 0 && /\.(?:ttf|otf)$/i.test(symbolsPath)) {
            const fonts = path.join(roots.data, 'fonts');
            await mkdir(fonts, { recursive: true, mode: 0o700 });
            await cp(symbolsPath, path.join(fonts, path.basename(symbolsPath)));
          }
        }
        if (scenario === 'showcase') {
          // The showcase draws the brand art from the repository and gives its window a real launcher entry,
          // so the bar shows an application icon instead of the fallback dot.
          const brand = path.join(repo, 'docs/assets/brand');
          env.PENTAD_SHOWCASE_BRAND = brand;
          // A real track's cover is never stored in the repository: the maintainer may drop it into the ignored
          // artifacts folder, and the media scene falls back to the brand icon without it.
          const cover = path.join(repo, 'artifacts/readme-shots/cover.jpg');
          try { if ((await stat(cover)).isFile()) env.PENTAD_SHOWCASE_COVER = cover; } catch {}
          // The palette scenes: the caller's wallpapers (colon separated) or the shipped ones.
          env.PENTAD_SHOWCASE_WALLPAPERS = process.env.PENTAD_SHOWCASE_WALLPAPERS
            || ['emerald', 'dusk', 'mist'].map((name) => path.join(repo, `quickshell/assets/wallpapers/${name}.jpg`)).join(':');
          const applications = path.join(roots.data, 'applications');
          await mkdir(applications, { recursive: true, mode: 0o700 });
          await writeFile(path.join(applications, 'org.pentad.Settings.desktop'), ['[Desktop Entry]', 'Type=Application',
            'Name=Pentad Settings', 'Exec=pentad settings', `Icon=${path.join(brand, 'app-icon.svg')}`,
            'StartupWMClass=org.pentad.Settings', ''].join('\n'));
          // The board and the switcher name invented apps; their launcher entries borrow generic theme icons.
          const apps = [['org.example.Quill', 'Quill', 'accessories-text-editor'], ['org.example.Driftwood', 'Driftwood', 'internet-web-browser'],
            ['org.example.Tide', 'Tide', 'utilities-terminal'], ['org.example.Lumen', 'Lumen', 'multimedia-audio-player'],
            ['org.example.Postbox', 'Postbox', 'internet-mail']];
          // The private session has no desktop settings, so it would see no icon theme: use an installed one.
          for (const theme of ['Papirus-Dark', 'Papirus', 'breeze-dark', 'breeze', 'Adwaita']) {
            try { if ((await stat(`/usr/share/icons/${theme}/index.theme`)).isFile()) { env.QS_ICON_THEME = theme; break; } } catch {}
          }
          for (const [id, name, icon] of apps) {
            await writeFile(path.join(applications, `${id}.desktop`), ['[Desktop Entry]', 'Type=Application', `Name=${name}`,
              `Exec=${name.toLowerCase()}`, `Icon=${icon}`, `StartupWMClass=${id}`, ''].join('\n'));
          }
        }
        const capture = path.resolve(`${reportPath}.png`);
        await mkdir(path.dirname(capture), { recursive: true });
        await rm(capture, { force: true });
        env.PENTAD_ARTIFACT_PATH = capture;
        if (scenario === 'bar-visual') {
          env.PENTAD_TOOLTIP_CAPTURE_PATH = `${capture}.tooltip.png`;
          env.PENTAD_TOOLTIP_LONG_CAPTURE_PATH = `${capture}.tooltip-long.png`;
          env.PENTAD_TOOLTIP_EDGE_CAPTURE_PATH = `${capture}.tooltip-edge.png`;
          await Promise.all([env.PENTAD_TOOLTIP_CAPTURE_PATH, env.PENTAD_TOOLTIP_LONG_CAPTURE_PATH,
            env.PENTAD_TOOLTIP_EDGE_CAPTURE_PATH]
            .map((artifact) => rm(artifact, { force: true })));
        }
        env.PENTAD_GALLERY_APPEARANCE = gallery.appearance;
        env.PENTAD_GALLERY_SCALE = gallery.scale;
        env.PENTAD_GALLERY_ACCENT = gallery.accent;
        env.PENTAD_GALLERY_REDUCED_MOTION = gallery.reducedMotion ? '1' : '0';
        report.environment.gallery = gallery;
      }
      const child = spawn('qs', ['--no-duplicate', '--path', stagedConfig], { cwd: repo, env, stdio: ['ignore', 'pipe', 'pipe'] });
      let output = '';
      child.stdout.setEncoding('utf8').on('data', (chunk) => { output += chunk; });
      child.stderr.setEncoding('utf8').on('data', (chunk) => { output += chunk; });
      let timedOut = false;
      // The showcase renders many scenes; bar-tools-ui walks every bar tool through the overlay and ends
      // itself after 170 s (its own watchdog), so the runner waits a little longer than that.
      const limitSeconds = scenario === 'showcase' ? 120 : scenario === 'bar-tools-ui' ? 180 : 30;
      const timer = setTimeout(() => {
        timedOut = true;
        child.kill('SIGTERM');
        setTimeout(() => child.kill('SIGKILL'), 1000).unref();
      }, limitSeconds * 1000);
      const closed = await new Promise((resolve) => {
        child.once('error', (error) => resolve({ error }));
        child.once('close', (code, signal) => resolve({ code, signal }));
      });
      clearTimeout(timer);
      const { events, checks } = parseTestOutput(output);
      report.checks = checks;
      const errors = output.split(/\r?\n/).filter((line) => /module .* not installed|could not connect to display|failed to create.*display/i.test(line));
      const runtimeErrors = qmlRuntimeErrors(output);
      if (closed.error) {
        report.status = 'blocked';
        report.checks.push({ status: 'blocked', detail: `Could not launch qs: ${closed.error.message}` });
      } else if (timedOut) {
        report.status = 'blocked';
        report.checks.push({ status: 'blocked', detail: `Fixture exceeded the ${limitSeconds} second timeout.` });
      } else if (errors.length) {
        report.status = 'blocked';
        report.checks.push({ status: 'blocked', detail: errors.join('\n') });
      } else if (runtimeErrors.length) {
        report.status = 'fail';
        report.checks.push({ name: 'qml-runtime-errors', status: 'fail', detail: runtimeErrors.join('\n') });
      } else if (closed.code === 0 && events.length > 0 && checks.length > 0 && checks.every((check) => check.status === 'pass') && events.every((event) => event.status === 'pass')) report.status = 'pass';
      else report.status = events.length ? 'fail' : 'blocked';
      if (['design-system', 'filter-chip', 'control-templates', 'tool-context', 'bar-tools-ui', 'application-mixer', 'bar', 'bar-visual', 'workspace-capsule', 'media', 'popups', 'control-center', 'window-navigation-visual', 'shelf-files', 'shelf', 'stash-window', 'sidebar-tools', 'sidebar-file-tools', 'screenshot-editor', 'settings-window', 'catalog', 'level-overlay', 'wallpaper', 'lock-screen', 'showcase', 'spotlight-host', 'cheatsheet', 'submap-hint', 'file-drop', 'spring-dropdown', 'combo-motion', 'scrubber', 'regulator-b11', 'audio-popup', 'hold-button', 'wheel-picker', 'chat-models', 'settings-models', 'settings-input', 'layout-edit'].includes(scenario)
          && (report.status === 'pass' || scenario === 'bar-visual')) {
        try {
          const capture = path.resolve(`${reportPath}.png`);
          if (scenario === 'popups') {
            for (const side of ['left', 'right']) {
              const drawerCapture = capture + '.' + side + '.png';
              if ((await stat(drawerCapture)).size < 8) throw new Error('Empty drawer capture');
              await chmod(drawerCapture, 0o600);
              report.artifacts.push(drawerCapture);
            }
          } else if (scenario === 'control-center') {
            for (const suffix of ['.right.png', '.tasks.png', '.short.png', '.collapsed.png', '.empty.png']) {
              const panelCapture = capture + suffix;
              if ((await stat(panelCapture)).size < 8) throw new Error('Empty control-center capture');
              await chmod(panelCapture, 0o600);
              report.artifacts.push(panelCapture);
            }
          } else {
            if ((await stat(capture)).size < 8) throw new Error('Empty capture');
            await chmod(capture, 0o600);
            report.artifacts.push(capture);
            if (scenario === 'sidebar-tools') {
              for (const suffix of ['.empty.png', '.large.png', '.chips.png']) {
                const catalogCapture = capture + suffix;
                if ((await stat(catalogCapture)).size < 8) throw new Error('Empty catalog capture');
                await chmod(catalogCapture, 0o600);
                report.artifacts.push(catalogCapture);
              }
            }
            if (scenario === 'chat-models') {
              for (const suffix of ['.setup-card.png', '.setup-unreachable.png', '.custom-cloud.png', '.chat-local.png', '.storage-advice.png', '.translate-safe-mode.png']) {
                const chatCapture = capture + suffix;
                if ((await stat(chatCapture)).size < 8) throw new Error('Empty chat capture');
                await chmod(chatCapture, 0o600);
                report.artifacts.push(chatCapture);
              }
            }
            if (scenario === 'settings-models') {
              for (const suffix of ['.empty.png', '.sheet-invalid.png', '.local.png', '.local-bottom.png', '.sheet-key.png', '.mixed.png', '.hover.png', '.focus.png',
                '.picker.png', '.privacy.png', '.remove-confirm.png', '.broken.png', '.safe-mode.png']) {
                const modelsCapture = capture + suffix;
                if ((await stat(modelsCapture)).size < 8) throw new Error('Empty models capture');
                await chmod(modelsCapture, 0o600);
                report.artifacts.push(modelsCapture);
              }
            }
            if (scenario === 'sidebar-file-tools') {
              for (const suffix of ['.images.png', '.image-text.png', '.checksum.png', '.text-tools.png', '.dragmode.png', '.catalog.png']) {
                const toolCapture = capture + suffix;
                if ((await stat(toolCapture)).size < 8) throw new Error('Empty file tool capture');
                await chmod(toolCapture, 0o600);
                report.artifacts.push(toolCapture);
              }
            }
            if (scenario === 'showcase') {
              for (const suffix of ['.rest.png', '.tools.png', '.screen-tools.png', '.spotlight.png', '.media.png', '.karaoke.png',
                '.board.png', '.switcher.png', '.settings.png', '.welcome.png', '.capture.png', '.island-music.png',
                '.island-recording.png', '.island-job.png', '.island-game.png', '.palette-1.png', '.palette-2.png', '.palette-3.png']) {
                const sceneCapture = capture + suffix;
                if ((await stat(sceneCapture)).size < 8) throw new Error('Empty showcase capture ' + suffix);
                await chmod(sceneCapture, 0o600);
                report.artifacts.push(sceneCapture);
              }
            }
            if (scenario === 'cheatsheet') {
              for (const suffix of ['.translated.png', '.unavailable.png', '.chips.png', '.keys.png', '.keys.translated.png', '.narrow.png', '.medium.png',
                '.wide.png', '.wide.keys.png', '.portrait.png']) {
                const sheetCapture = capture + suffix;
                if ((await stat(sheetCapture)).size < 8) throw new Error('Empty cheatsheet capture');
                await chmod(sheetCapture, 0o600);
                report.artifacts.push(sheetCapture);
              }
            }
            if (scenario === 'submap-hint') {
              for (const suffix of ['.translated.png', '.empty.png', '.overflow.png', '.logo.png']) {
                const hintCapture = capture + suffix;
                if ((await stat(hintCapture)).size < 8) throw new Error('Empty submap hint capture');
                await chmod(hintCapture, 0o600);
                report.artifacts.push(hintCapture);
              }
            }
            if (scenario === 'wallpaper') {
              const windowCapture = capture + '.window.png';
              if ((await stat(windowCapture)).size < 8) throw new Error('Empty wallpaper window capture');
              await chmod(windowCapture, 0o600);
              report.artifacts.push(windowCapture);
              // Mid-transition frames; a reduced-motion run has no transition to capture.
              for (const suffix of ['.transition.png', '.transition-disc.png', '.transition-pixelate.png', '.transition-iris.png']) {
                const transitionCapture = capture + suffix;
                const transitionSize = await stat(transitionCapture).then(({ size }) => size, () => 0);
                if (transitionSize < 8) continue;
                await chmod(transitionCapture, 0o600);
                report.artifacts.push(transitionCapture);
              }
            }
            if (scenario === 'level-overlay') {
              for (const suffix of ['.settled.png', '.falling.png', '.layout.png']) {
                const levelCapture = capture + suffix;
                if ((await stat(levelCapture)).size < 8) throw new Error('Empty level overlay capture');
                await chmod(levelCapture, 0o600);
                report.artifacts.push(levelCapture);
              }
            }
            if (scenario === 'screenshot-editor') {
              for (const suffix of ['.crosshair.png', '.region.png', '.selected.png', '.right.png', '.left.png', '.inspector.png']) {
                const editorCapture = capture + suffix;
                if ((await stat(editorCapture)).size < 8) throw new Error('Empty screenshot editor capture');
                await chmod(editorCapture, 0o600);
                report.artifacts.push(editorCapture);
              }
            }
            if (scenario === 'window-navigation-visual') {
              for (const suffix of ['.all.png', '.application.png']) {
                const navigationCapture = capture + suffix;
                if ((await stat(navigationCapture)).size < 8) throw new Error('Empty navigation capture');
                await chmod(navigationCapture, 0o600);
                report.artifacts.push(navigationCapture);
              }
            }
            if (scenario === 'bar-visual') {
              for (const suffix of ['.tooltip.png', '.tooltip-long.png', '.tooltip-edge.png',
                '.audio-09.png', '.audio-10.png', '.audio-99.png', '.audio-100.png',
                '.audio-long-device.png', '.audio-muted.png', '.audio-unavailable.png',
                '.audio-error.png', '.audio-reopen.png']) {
                const tooltipCapture = `${capture}${suffix}`;
                if ((await stat(tooltipCapture)).size < 8) throw new Error(`Empty tooltip capture: ${suffix}`);
                await chmod(tooltipCapture, 0o600);
                report.artifacts.push(tooltipCapture);
              }
            }
            if (scenario === 'application-mixer') {
              const popupCapture = `${capture}.mixer-popover.png`;
              if ((await stat(popupCapture)).size < 8) throw new Error('Empty mixer popup capture');
              await chmod(popupCapture, 0o600);
              report.artifacts.push(popupCapture);
            }
            if (scenario === 'tool-context') {
              const popoverCapture = `${capture}.popover.png`;
              try {
                if ((await stat(popoverCapture)).size >= 8) {
                  await chmod(popoverCapture, 0o600);
                  report.artifacts.push(popoverCapture);
                }
              } catch {}
            }
          }
          if (scenario === 'bar') {
            for (const suffix of ['.telemetry-popup.png', '.active-title.png']) {
              const barCapture = capture + suffix;
              if ((await stat(barCapture)).size < 8) throw new Error('Empty bar detail capture');
              await chmod(barCapture, 0o600);
              report.artifacts.push(barCapture);
            }
          } else if (scenario === 'media') {
            const focusCapture = capture + '.focus.png';
            if ((await stat(focusCapture)).size < 8) throw new Error('Empty karaoke focus capture');
            await chmod(focusCapture, 0o600);
            report.artifacts.push(focusCapture);
          }
        } catch (error) {
          report.status = 'fail';
          report.checks.push({ name: 'gallery-capture', status: 'fail', detail: error.message });
        }
      }
      if (output) {
        const logPath = `${reportPath}.log`;
        await mkdir(path.dirname(path.resolve(logPath)), { recursive: true });
        await writeFile(logPath, output, { mode: 0o600 });
        report.artifacts.push(logPath);
      }
      if (scenario === 'menu-pointer-native') {
        const capture = path.resolve(`${reportPath}.png`);
        try { if ((await stat(capture)).size > 8) report.artifacts.push(capture); } catch {}
      }
    }
  } finally {
    await mkdir(path.dirname(path.resolve(reportPath)), { recursive: true });
    await writeFile(reportPath, `${JSON.stringify(report, null, 2)}\n`, { mode: 0o600 });
    await rm(scratch, { recursive: true, force: true });
  }
  console.log(`${report.status}: ${scenario} (${report.checks.length} checks); report ${reportPath}`);
  return report.status === 'pass' ? 0 : 1;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) process.exitCode = await main();
