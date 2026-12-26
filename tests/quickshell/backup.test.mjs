import test from 'node:test';
import assert from 'node:assert/strict';
import { DOCUMENTS, failure, movedWallpaper, restorePlan, scrub, summary } from '../../quickshell/logic/backup.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';

test('the documents a backup carries are setting documents the shell knows', () => {
  // session (the lock screen) has no defaults in config.mjs; the parser takes it as it is.
  for (const name of DOCUMENTS) assert.ok(defaults[name] || name === 'session', name);
  assert.ok(!DOCUMENTS.includes('displays'));
  assert.ok(!DOCUMENTS.includes('notifications'));
});

test('restore empties secrets again, even in a file that Pentad did not write', () => {
  assert.deepEqual(scrub({ credential: 'secret://pentad/providers/x', apiKey: 'sk', nested: [{ authToken: 't' }], maxTokens: 9,
    baseUrl: 'https://me:pw@example.com/v1' }),
  { credential: '', apiKey: '', nested: [{ authToken: '' }], maxTokens: 9, baseUrl: 'https://example.com/v1' });
});

test('an old layout migrates on restore, like a document read at startup', () => {
  const oldLayout = Object.assign({}, defaults.layout, {
    widgets: [{ instanceId: 'weather-1', moduleId: 'pentad.weather', slot: 'sidebar-left', enabled: true,
      settings: { location: { name: 'Lviv', country: 'UA', latitude: 49.8, longitude: 24.0 }, units: 'celsius' } }],
  });
  const plan = restorePlan({ layout: JSON.stringify(oldLayout) }, {}, parseDocument);
  assert.deepEqual(plan.skipped, []);
  const layout = plan.save.find(entry => entry.name === 'layout').value;
  const weather = layout.widgets.find(widget => widget.moduleId === 'pentad.weather');
  assert.equal(weather.settings.city, 'Lviv');
  assert.equal(weather.settings.latitude, 49.8);
  assert.equal('location' in weather.settings, false);
  // Widgets that came after this layout was saved are added the way a startup read adds them.
  assert.ok(layout.widgets.some(widget => widget.moduleId === 'pentad.player'));
});

test('an old interface document gets the newer keys filled in', () => {
  const old = Object.assign({}, defaults.interface);
  delete old.videoMarks;
  const plan = restorePlan({ interface: JSON.stringify(old) }, {}, parseDocument);
  assert.equal(plan.skipped.length, 0);
  assert.ok(plan.save[0].value.videoMarks);
});

test('wallpaper paths follow the copied files; a broken document is skipped and named', () => {
  const wallpaper = Object.assign({}, defaults.wallpaper, { path: '/srv/art/dunes.png', outputs: { 'DP-1': '~/Pictures/Wallpapers/lake.jpg', 'HDMI-A-1': '/opt/x.png' } });
  const moved = { '/srv/art/dunes.png': '~/Pictures/Wallpapers/dunes.png', '~/Pictures/Wallpapers/lake.jpg': '~/Pictures/Wallpapers/lake (2).jpg' };
  assert.deepEqual(movedWallpaper(wallpaper, moved).outputs, { 'DP-1': '~/Pictures/Wallpapers/lake (2).jpg', 'HDMI-A-1': '/opt/x.png' });
  const plan = restorePlan({ wallpaper: JSON.stringify(wallpaper), theme: '{"schemaVersion": 7}', ring: 'not json', other: '{}' }, moved, parseDocument);
  assert.deepEqual(plan.save.map(entry => entry.name), ['wallpaper']);
  assert.equal(plan.save[0].value.path, '~/Pictures/Wallpapers/dunes.png');
  assert.deepEqual(plan.skipped.map(entry => entry.name), ['theme', 'ring']);
});

test('the confirmation summary counts what the file holds', () => {
  assert.deepEqual(summary({ ok: true, created: '2026-12-23T10:00:00Z', documents: { theme: '{}', layout: '{}', junk: '{}' },
    wallpapers: 3, apps: { repo: 40, aur: 2, flatpak: -1 } }), { created: Date.parse('2026-12-23T10:00:00Z'), documents: 2, wallpapers: 3, apps: 42 });
  assert.equal(summary({ ok: false }), null);
  assert.match(failure('too-new'), /newer Pentad/);
  assert.match(failure('?'), /Nothing was changed/);
});

test('mode pictures follow the copied backup files while active mode state stays local', () => {
  const modes = { schemaVersion: 1, items: [{ id: 'desk', name: 'Desk', wallpaper: '/pictures/desk.png' }] };
  const plan = restorePlan({ modes: JSON.stringify(modes) }, { '/pictures/desk.png': '~/Pictures/desk.png' }, parseDocument);
  assert.equal(plan.save[0].value.items[0].wallpaper, '~/Pictures/desk.png');
  assert.ok(!DOCUMENTS.includes('mode-state'));
  const broken = restorePlan({ modes: '{"schemaVersion":1,"items":[null]}' }, {}, parseDocument);
  assert.deepEqual(broken.skipped.map(item => item.name), ['modes']);
});
