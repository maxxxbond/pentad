import test from 'node:test';
import assert from 'node:assert/strict';
import { parseWifiCode, wifiCodeTarget, wifiConnectProblem } from '../../quickshell/logic/wifi-code.mjs';
import { feedbackFor, workingTitle } from '../../quickshell/logic/tool-feedback.mjs';
import { islandProcesses, joinableWifi, toolResultEvent, transientMs, TRANSIENT_MS } from '../../quickshell/logic/island-activities.mjs';

test('a Wi-Fi code gives the network, its kind and its password', () => {
  assert.deepEqual(parseWifiCode('WIFI:T:WPA;S:Cafe guest;P:hunter22;H:false;;'),
    { ssid: 'Cafe guest', security: 'wpa', password: 'hunter22', hidden: false });
  assert.deepEqual(parseWifiCode('WIFI:S:Home;T:SAE;P:correct horse;H:true;;'),
    { ssid: 'Home', security: 'wpa', password: 'correct horse', hidden: true });
  assert.deepEqual(parseWifiCode('wifi:T:nopass;S:Library;;'), { ssid: 'Library', security: 'open', password: '', hidden: false });
  assert.equal(parseWifiCode('WIFI:T:WEP;S:Old;P:abcde;;').security, 'wep');
});

test('escaped separators stay part of the name and the password', () => {
  assert.deepEqual(parseWifiCode('WIFI:T:WPA;S:a\\;b\\:c;P:pa\\;ss\\\\word;;'),
    { ssid: 'a;b:c', security: 'wpa', password: 'pa;ss\\word', hidden: false });
  // A hand-made code without the closing ";;" still reads.
  assert.equal(parseWifiCode('WIFI:T:WPA;S:Net;P:12345678').password, '12345678');
});

test('anything that is not a usable Wi-Fi code is left alone', () => {
  for (const text of ['https://example.test', '', null, 'WIFI:T:WPA;P:12345678;;', 'WIFI:T:WPA;S:Net;P:short;;',
    'WIFI:T:nopass;S:Net;P:secret12;;', 'WIFI:T:WPA;S:Net;S:Other;P:12345678;;', 'WIFI:T:WPA;S:Bad\u0007;P:12345678;;',
    'WIFI:T:WPA;S:' + 'x'.repeat(33) + ';P:12345678;;', 'WIFI:T:EAP;S:Work;P:12345678;;', 'WIFI:broken;S:Net;;'])
    assert.equal(parseWifiCode(text), null, String(text));
  // 64 hex digits are a raw key and count as a password.
  assert.equal(parseWifiCode('WIFI:T:WPA;S:Net;P:' + 'a1'.repeat(32) + ';;').password, 'a1'.repeat(32));
});

test('the network to join is the one in range with the same name and kind', () => {
  const wpa = parseWifiCode('WIFI:T:WPA;S:Cafe;P:hunter22;;');
  const list = [
    { name: 'Cafe', security: 10, known: false, device: 'wlan0' },
    { name: 'Cafe', security: 3, known: false, device: 'wlan0' },
    { name: 'Other', security: 3, known: false, device: 'wlan0' },
  ];
  assert.deepEqual(wifiCodeTarget(list, wpa), { network: list[1] });
  assert.deepEqual(wifiCodeTarget(list, parseWifiCode('WIFI:T:nopass;S:Cafe;;')), { network: list[0] });
  assert.deepEqual(wifiCodeTarget(list, parseWifiCode('WIFI:T:WPA;S:Gone;P:hunter22;;')), { problem: 'not-found' });
  assert.deepEqual(wifiCodeTarget(list, parseWifiCode('WIFI:T:WEP;S:Cafe;P:abcde;;')), { problem: 'unsupported' });
  // Two radios: a saved network wins, else the first one.
  const radios = [{ name: 'Cafe', security: 3, known: false, device: 'wlan0' }, { name: 'Cafe', security: 3, known: true, device: 'wlan1' }];
  assert.equal(wifiCodeTarget(radios, wpa).network.device, 'wlan1');
  // WPA2 and WPA3 under one name cannot be told apart by the code.
  assert.deepEqual(wifiCodeTarget([{ name: 'Cafe', security: 3, device: 'wlan0' }, { name: 'Cafe', security: 1, device: 'wlan0' }], wpa),
    { problem: 'ambiguous' });
});

test('a scanned Wi-Fi code offers to connect on the island and keeps the password off its lines', () => {
  const feedback = feedbackFor('qr-scan', { ok: true, reason: 'ok', message: 'WIFI:T:WPA;S:Cafe;P:hunter22;;' });
  assert.equal(feedback.title, 'Wi-Fi Cafe');
  assert.equal(feedback.detail, 'Code copied');
  const event = toolResultEvent(feedback);
  assert.deepEqual(joinableWifi(event), { ssid: 'Cafe', security: 'wpa', password: 'hunter22', hidden: false });
  assert.ok(transientMs(event) > TRANSIENT_MS);
  assert.doesNotMatch(event.title + event.detail, /hunter22/);
  // Any other code reads as before and joins nothing.
  const plain = feedbackFor('qr-scan', { ok: true, reason: 'ok', message: 'https://example.test' });
  assert.deepEqual(plain, { tone: 'success', title: 'Code copied', detail: '' });
  assert.equal(joinableWifi(toolResultEvent(plain)), null);
});

test('joining shows as work on the island and explains a failure', () => {
  assert.equal(workingTitle('wifi-join'), 'Connecting…');
  assert.equal(islandProcesses({ tool: 'wifi-join' })[0].tool, 'wifi-join');
  assert.equal(wifiConnectProblem('not-found'), 'Network not in range');
  assert.equal(wifiConnectProblem('secrets-required'), 'The password was not accepted');
  assert.equal(wifiConnectProblem('wifi-off'), 'Wi-Fi is off');
  assert.equal(wifiConnectProblem('whatever'), 'Could not connect');
});
