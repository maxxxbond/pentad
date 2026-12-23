// What the capture overlay offers beside a chosen area. The first group keeps the picture, the
// second reads it, the third keeps the area on screen: pinned over the desktop, or recorded. `icon` is relative to assets/icons/material/.
// `command` names the desktop action that continues with the area; actions without one are
// handled by the overlay itself. `stash` saves the picture and puts the saved file into Stash;
// `pin` keeps it in a small window above the other windows, where it was taken.
export const captureActions = Object.freeze([
  Object.freeze({ id: 'copy', group: 'keep', icon: 'screenshot/content-copy-symbolic.svg', label: 'Copy' }),
  Object.freeze({ id: 'save', group: 'keep', icon: 'screenshot/save-symbolic.svg', label: 'Save' }),
  Object.freeze({ id: 'stash', group: 'keep', icon: 'screenshot/inventory-2-symbolic.svg', label: 'Add to Stash' }),
  Object.freeze({ id: 'edit', group: 'keep', icon: 'screenshot/edit-symbolic.svg', label: 'Annotate' }),
  Object.freeze({ id: 'ocr', group: 'read', command: 'ocr', icon: 'ocr-symbolic.svg', label: 'Recognize text' }),
  Object.freeze({ id: 'translate', group: 'read', command: 'translate', icon: 'translate-symbolic.svg', label: 'Translate text' }),
  Object.freeze({ id: 'image-search', group: 'read', command: 'image-search', icon: 'image-search-symbolic.svg', label: 'Search by image' }),
  Object.freeze({ id: 'qr-scan', group: 'read', command: 'qr-scan', icon: 'tools/qr-code-2-symbolic.svg', label: 'Scan QR code' }),
  Object.freeze({ id: 'pin', group: 'screen', icon: 'screenshot/keep-symbolic.svg', label: 'Pin to screen' }),
  Object.freeze({ id: 'record', group: 'screen', command: 'record', icon: 'videocam-symbolic.svg', label: 'Record area' }),
  // Handled by the overlay: it closes, and services/LongCapture.qml takes frames while the area scrolls.
  Object.freeze({ id: 'long', group: 'screen', icon: 'swap-vert-symbolic.svg', label: 'Long screenshot' }),
]);

export function captureAction(id) {
  return captureActions.find(action => action.id === id) || null;
}

// The actions in bar order, with `divided` set on the first action of every group but the first.
export function captureBar() {
  return captureActions.map((action, index) => Object.assign({}, action,
    { divided: index > 0 && captureActions[index - 1].group !== action.group }));
}

// What happens when the area is let go, chosen on the strip at the bottom of the overlay before
// anything is selected. `action` runs that capture action on the area at once; `command` leaves
// the overlay and runs a desktop action instead (the color picker works on the live screen).
// The overlay remembers the last mode, so the bar's Capture button reopens it the same way.
export const captureModes = Object.freeze([
  Object.freeze({ id: 'screenshot', icon: 'screenshot-region-symbolic.svg', label: 'Screenshot',
    hint: 'Drag an area or click what is highlighted' }),
  Object.freeze({ id: 'record', action: 'record', icon: 'videocam-symbolic.svg', label: 'Record',
    hint: 'Drag the area to record' }),
  Object.freeze({ id: 'text', action: 'ocr', icon: 'ocr-symbolic.svg', label: 'Text',
    hint: 'Drag over the text to copy it' }),
  Object.freeze({ id: 'long', action: 'long', icon: 'swap-vert-symbolic.svg', label: 'Long',
    hint: 'Drag over what scrolls, then scroll it' }),
  Object.freeze({ id: 'color', command: 'picker', icon: 'colorize-symbolic.svg', label: 'Color', hint: '' }),
]);

export function captureMode(id) {
  return captureModes.find(mode => mode.id === id) || captureModes[0];
}

const validOutput = name => typeof name === 'string' && name.trim() === name && name.length > 0
  && name.length <= 1024 && name !== 'interactive' && !/[\x00-\x1f\x7f]/.test(name);

export function recordingOutput(screenNames, focusedName, requestedName) {
  const screens = Array.isArray(screenNames)
    ? screenNames.filter(validOutput)
    : [];
  // Only an implicit choice (e.g. the shortcut) may use the focused or first output.
  if (requestedName !== undefined) return screens.includes(requestedName) ? requestedName : '';
  return screens.includes(focusedName) ? focusedName : screens[0] || '';
}

const areaFields = ['x', 'y', 'width', 'height'];

// Keep the screen the user saw, not whatever later occupies the same coordinates.
export function recordingTargetIssue(target, screens) {
  const screen = validOutput(target && target.output) && Array.isArray(screens)
    ? screens.find(item => item && item.name === target.output) : null;
  if (!screen) return 'record-output-missing';
  const area = target.area;
  if (!area) return '';
  if (!areaFields.every(key => Number.isSafeInteger(area[key]) && Number.isFinite(screen[key]))
      || area.width <= 0 || area.height <= 0 || area.x < screen.x || area.y < screen.y
      || area.x + area.width > screen.x + screen.width || area.y + area.height > screen.y + screen.height
      || (target.bounds && !areaFields.every(key => target.bounds[key] === screen[key])))
    return 'record-area-moved';
  return '';
}

export const recordingAudioModes = Object.freeze([
  Object.freeze({ value: 'none', label: 'No audio' }),
  Object.freeze({ value: 'system', label: 'System audio' }),
  Object.freeze({ value: 'microphone', label: 'Microphone' }),
  Object.freeze({ value: 'both', label: 'System + microphone' }),
]);

export const recordingDefaults = Object.freeze({ audio: 'system', microphone: '' });

export function parseRecordingSettings(input) {
  if (input === undefined) return Object.assign({}, recordingDefaults);
  if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error('Invalid recording settings');
  const value = Object.assign({}, recordingDefaults, input);
  if (!recordingAudioModes.some(mode => mode.value === value.audio)) throw new Error('Invalid recording audio mode');
  if (typeof value.microphone !== 'string' || value.microphone.length > 1024 || /[\x00-\x1f\x7f]/.test(value.microphone))
    throw new Error('Invalid recording microphone');
  return { audio: value.audio, microphone: value.microphone };
}

export function recordingUsesMicrophone(settings) {
  return settings.audio === 'microphone' || settings.audio === 'both';
}

export function recordingMicrophoneAvailable(settings, devices) {
  if (!devices || devices.ok !== true || !Array.isArray(devices.microphones)) return false;
  const id = settings.microphone || devices.defaultMicrophone;
  return !!id && devices.microphones.some(mic => mic && mic.id === id);
}

export function recordingAudioIssue(settings, devices) {
  if (devices && devices.recorder === false) return 'record-recorder-missing';
  if (settings.audio === 'none') return '';
  if (!devices) return 'record-audio-checking';
  if (devices.ok !== true) return 'record-audio-unavailable';
  if (recordingUsesMicrophone(settings) && !recordingMicrophoneAvailable(settings, devices))
    return 'record-microphone-missing';
  if (settings.audio === 'both' && devices.mixing !== true) return 'record-mixer-missing';
  return '';
}

const recordingProblems = Object.freeze({
  'record-output-missing': 'The selected screen is unavailable. Choose a screen and try again.',
  'record-area-moved': 'The display layout changed. Choose the area again.',
  'record-audio-checking': 'Checking audio devices…',
  'record-audio-unavailable': 'Audio devices are unavailable. Check the audio service and pactl.',
  'record-microphone-missing': 'The selected microphone is unavailable. Choose a microphone or change the recording audio.',
  'record-recorder-missing': 'Screen recording needs wf-recorder.',
  'record-mixer-missing': 'Recording system audio and a microphone together needs FFmpeg.',
});
export function recordingProblemText(reason) { return recordingProblems[reason] || ''; }

export function recordingCommand(helperPath, path, target, settings) {
  if (typeof path !== 'string' || !path || !target || typeof target !== 'object') return null;
  if (!validOutput(target.output) || target.geometry !== undefined) return null;
  const area = target.area;
  if (area !== undefined && area !== null
      && (!areaFields.every(key => Number.isSafeInteger(area[key])) || area.width <= 0 || area.height <= 0))
    return null;
  const options = parseRecordingSettings(settings);
  const command = ['python3', '-I', helperPath, 'record', '--path', path, '--audio', options.audio,
    '--microphone=' + options.microphone, '--output=' + target.output];
  if (area) command.push('--geometry=' + area.x + ',' + area.y + ' ' + area.width + 'x' + area.height);
  return command;
}

export const recordingMenu = Object.freeze([
  Object.freeze({ id: 'record', command: 'record', icon: 'videocam-symbolic.svg', label: 'Record area' }),
  Object.freeze({ id: 'record-screen', command: 'record-screen', icon: 'videocam-symbolic.svg', label: 'Record full screen' }),
]);

// The Capture button's menu: each entry starts a tool straight away.
// `command` is the desktop action the bar sends.
export const captureMenu = Object.freeze([
  ...recordingMenu,
  Object.freeze({ id: 'text', command: 'ocr', icon: 'ocr-symbolic.svg', label: 'Copy text' }),
  Object.freeze({ id: 'translate', command: 'translate', icon: 'translate-symbolic.svg', label: 'Translate text' }),
  Object.freeze({ id: 'search', command: 'image-search', icon: 'image-search-symbolic.svg', label: 'Search by image' }),
  Object.freeze({ id: 'color', command: 'color-picker', icon: 'colorize-symbolic.svg', label: 'Pick color' }),
  Object.freeze({ id: 'copy', command: 'screenshot-copy', icon: 'screenshot/content-copy-symbolic.svg', label: 'Quick copy region' }),
  Object.freeze({ id: 'long', command: 'long-screenshot', icon: 'swap-vert-symbolic.svg', label: 'Long screenshot' }),
]);

// ---- long screenshot (tools/pentad_long_capture.py) ----

// The helper's -g argument for an area in compositor coordinates, or '' when it cannot be captured.
export function longCaptureGeometry(area) {
  if (!area || !areaFields.every(key => Number.isSafeInteger(area[key])) || area.width < 16 || area.height < 16
      || area.width > 99999 || area.height > 99999 || Math.abs(area.x) > 999999 || Math.abs(area.y) > 999999) return '';
  return area.x + ',' + area.y + ' ' + area.width + 'x' + area.height;
}

export function longCaptureCommand(helperPath, area) {
  const geometry = longCaptureGeometry(area);
  return typeof helperPath === 'string' && helperPath && geometry ? ['python3', '-I', helperPath, '--geometry', geometry] : null;
}

// One line the helper printed: { kind: 'frame', frames, height, misses }, { kind: 'done', result }
// or { kind: 'failed', error }; null for anything else.
export function longCaptureLine(line) {
  let value;
  try { value = JSON.parse(String(line || '')); } catch (error) { return null; }
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  const count = key => Number.isSafeInteger(value[key]) && value[key] >= 0 ? value[key] : 0;
  if (value.event === 'frame') return { kind: 'frame', frames: count('frames'), height: count('height'), misses: count('misses') };
  if (value.ok === true && value.event === 'done' && /^[0-9a-f]{32}$/.test(String(value.session))
      && typeof value.path === 'string' && value.path.endsWith('/pentad-screenshot-' + value.session + '/source.png')
      && count('width') > 0 && count('height') > 0)
    return { kind: 'done', result: { session: value.session, path: value.path, width: value.width, height: value.height,
      frames: count('frames'), misses: count('misses') } };
  if (value.ok === false) return { kind: 'failed', error: typeof value.error === 'string' ? value.error.slice(0, 300) : '' };
  return null;
}

// Seconds counted down over the area before a recording starts.
export const RECORD_COUNTDOWN = 3;

// Where the recording frame and the countdown go on one screen. `target` is Desktop's recordTarget
// ({ area } in logical compositor pixels, or { output }), `screen` { name, x, y, width, height }.
// The frame runs `gap` pixels outside the area, so the recorder never picks it up. A whole-screen
// recording gets no frame: there is no outside to draw it in. Null when the target is elsewhere.
export function recordingPlacement(target, screen, gap) {
  if (!target || typeof target !== 'object' || !screen || !(screen.width > 0) || !(screen.height > 0)) return null;
  if (target.output !== undefined && target.output !== screen.name) return null;
  const space = Number.isFinite(gap) && gap > 0 ? gap : 0;
  if (target.output !== undefined && !target.area) {
    return { frame: null, center: { x: screen.width / 2, y: screen.height / 2 } };
  }
  const area = target.area;
  if (!area || !(area.width > 0) || !(area.height > 0)) return null;
  const x = area.x - screen.x, y = area.y - screen.y;
  const cx = x + area.width / 2, cy = y + area.height / 2;
  // The screen that holds the area's middle shows the countdown; every screen it touches shows the frame.
  const touches = x < screen.width && y < screen.height && x + area.width > 0 && y + area.height > 0;
  if (!touches) return null;
  const holdsCenter = cx >= 0 && cx < screen.width && cy >= 0 && cy < screen.height;
  return {
    frame: { x: x - space, y: y - space, width: area.width + 2 * space, height: area.height + 2 * space },
    center: holdsCenter ? { x: cx, y: cy } : null,
  };
}
