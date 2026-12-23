import test from 'node:test';
import assert from 'node:assert/strict';
import {
  privacyUsage, privacyDots, privacyHint, privacyMenu, videoSourceKind, videoAppKey, videoUsers, cameraUsers,
} from '../../quickshell/logic/privacy.mjs';

const ready = value => ({ kind: 'ready', value });
const discord = { key: 'discord', label: 'Discord' };
const firefox = { key: 'firefox', label: 'Firefox' };

test('nothing in use, or services that are not ready, give no dots', () => {
  assert.deepEqual(privacyDots(privacyUsage(null, null)), []);
  assert.deepEqual(privacyDots(privacyUsage({ kind: 'unavailable' }, { kind: 'unavailable' })), []);
  assert.deepEqual(privacyDots(privacyUsage(ready({}), ready({ microphone: { active: false, apps: [] } }))), []);
});

test('dots keep the order camera, microphone, screen, and a muted microphone is marked', () => {
  const usage = privacyUsage(
    ready({ camera: { active: true, apps: [firefox] }, screen: { active: true, apps: [] } }),
    ready({ microphone: { active: true, muted: true, apps: [{ ...discord, muted: true }] } }));
  assert.deepEqual(privacyDots(usage), [
    { kind: 'camera', muted: false }, { kind: 'microphone', muted: true }, { kind: 'screen', muted: false }]);
});

test('the hint names who uses what, and a screencast without readers still says so', () => {
  const usage = privacyUsage(ready({ camera: { apps: [firefox] }, screen: { active: true } }),
    ready({ microphone: { active: true, apps: [discord] } }));
  assert.equal(privacyHint(usage), 'Camera: Firefox\nMicrophone: Discord\nScreen is being shared');
  const t = (source, args) => '[' + source.replace('{apps}', args ? args.apps : '') + ']';
  assert.equal(privacyHint(privacyUsage(ready({ screen: { apps: [discord] } }), null), t), '[Screen shared with Discord]');
});

test('the menu lists apps per kind with the matching actions', () => {
  const usage = privacyUsage(ready({ screen: { active: true, apps: [discord] } }),
    ready({ microphone: { active: true, apps: [discord] } }));
  const rows = privacyMenu(usage);
  assert.deepEqual(rows.map(row => row.isSeparator ? '-' : row.text),
    ['Microphone', 'Discord', 'Mute microphone', '-', 'Screen sharing', 'Discord', 'Stop sharing']);
  assert.deepEqual(rows[1].action, { kind: 'focus', app: 'discord', pid: 0 });
  assert.equal(rows[1].translate, false);
  assert.deepEqual(rows[6].action, { kind: 'stop-sharing' });
  const muted = privacyMenu(privacyUsage(null, ready({ microphone: { active: true, muted: true, apps: [discord] } })));
  assert.deepEqual(muted[2].action, { kind: 'mute', muted: false });
});

test('video sources: portal screencasts are the screen, the rest are cameras', () => {
  assert.equal(videoSourceKind({ 'media.class': 'Video/Source', 'node.name': 'xdph-streaming-0' }), 'screen');
  assert.equal(videoSourceKind({ 'media.class': 'Video/Source', 'application.name': 'xdg-desktop-portal-hyprland' }), 'screen');
  assert.equal(videoSourceKind({ 'media.class': 'Video/Source', 'node.name': 'v4l2_input.pci-0000_00_14.0-usb-0_1_1.0' }), 'camera');
  assert.equal(videoSourceKind({ 'media.class': 'Audio/Source' }), '');
  assert.equal(videoAppKey({ 'application.process.binary': 'OBS', 'application.name': 'OBS Studio' }), 'obs');
  assert.equal(videoAppKey({ 'application.name': 'Chromium input' }), 'chromium input');
});

test('videoUsers counts a source only while a stream reads it', () => {
  const nodes = [
    { id: 1, props: { 'media.class': 'Video/Source', 'node.name': 'v4l2_input.cam' } },
    { id: 2, props: { 'media.class': 'Video/Source', 'node.name': 'xdph-streaming-0' } },
    { id: 3, props: { 'media.class': 'Stream/Input/Video', 'application.process.binary': 'firefox', 'application.process.id': '41' } },
    { id: 4, props: { 'media.class': 'Stream/Input/Video', 'application.process.binary': 'Discord' } },
    { id: 5, props: { 'media.class': 'Stream/Input/Video', 'application.process.binary': 'firefox' } },
    { id: 6, props: { 'media.class': 'Video/Source', 'node.name': 'v4l2_input.idle' } },
  ];
  const links = [{ sourceId: 1, targetId: 3 }, { sourceId: 1, targetId: 5 }, { sourceId: 2, targetId: 4 }, { sourceId: 3, targetId: 1 }];
  assert.deepEqual(videoUsers(nodes, links), { camera: [{ key: 'firefox', pid: 41 }], screen: [{ key: 'discord', pid: 0 }], screenSources: ['2'] });
  assert.deepEqual(videoUsers(nodes, []), { camera: [], screen: [], screenSources: [] });
  assert.deepEqual(videoUsers(null, null), { camera: [], screen: [], screenSources: [] });
});

test('cameraUsers merges direct device holders without the brokers', () => {
  assert.deepEqual(cameraUsers([{ key: 'firefox', pid: 41 }], [{ binary: 'pipewire', pid: 3 }, { binary: 'Zoom', pid: 9 }, { name: 'firefox', pid: 5 }, { binary: 'qs' }]),
    [{ key: 'firefox', pid: 41 }, { key: 'zoom', pid: 9 }]);
  assert.deepEqual(cameraUsers(null, null), []);
});

test('windows kept out of the share are named and can be shown again from the menu', () => {
  const usage = privacyUsage(ready({ screen: { active: true, apps: [discord] } }), null);
  const hidden = [{ address: '0x1a', label: 'Passwords' }, { address: '0x2b', label: '' }];
  assert.equal(privacyHint(usage, undefined, hidden), 'Screen shared with Discord\nHidden from sharing: Passwords, 0x2b');
  const rows = privacyMenu(usage, hidden);
  assert.deepEqual(rows.map(row => row.isSeparator ? '-' : row.text),
    ['Screen sharing', 'Discord', 'Stop sharing', '-', 'Hidden from sharing', 'Passwords', '0x2b']);
  assert.deepEqual(rows[5].action, { kind: 'share-show', address: '0x1a' });
  // Without a share there is nothing to hide from.
  const camera = privacyUsage(ready({ camera: { apps: [firefox] } }), null);
  assert.equal(privacyMenu(camera, hidden).some(row => row.text === 'Hidden from sharing'), false);
  assert.equal(privacyHint(camera, undefined, hidden), 'Camera: Firefox');
});
