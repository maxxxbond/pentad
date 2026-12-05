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
  Object.freeze({ id: 'color', command: 'picker', icon: 'colorize-symbolic.svg', label: 'Color', hint: '' }),
]);

export function captureMode(id) {
  return captureModes.find(mode => mode.id === id) || captureModes[0];
}

export function recordingOutput(screenNames, focusedName) {
  const screens = Array.isArray(screenNames)
    ? screenNames.filter(name => typeof name === 'string' && name.trim())
    : [];
  return screens.includes(focusedName) ? focusedName : screens[0] || '';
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

export function recordingCommand(helperPath, path, target, settings) {
  if (typeof path !== 'string' || !path || !target || typeof target !== 'object') return null;
  const geometry = typeof target.geometry === 'string' ? target.geometry.trim() : '';
  const output = typeof target.output === 'string' ? target.output.trim() : '';
  if (!!geometry === !!output) return null;
  const options = parseRecordingSettings(settings);
  const command = ['python3', '-I', helperPath, 'record', '--path', path, '--audio', options.audio,
    '--microphone=' + options.microphone];
  if (geometry) command.push('--geometry=' + geometry);
  else command.push('--output=' + output);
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
]);

// Seconds counted down over the area before a recording starts.
export const RECORD_COUNTDOWN = 3;

// Where the recording frame and the countdown go on one screen. `target` is Desktop's recordTarget
// ({ area } in logical compositor pixels, or { output }), `screen` { name, x, y, width, height }.
// The frame runs `gap` pixels outside the area, so the recorder never picks it up. A whole-screen
// recording gets no frame: there is no outside to draw it in. Null when the target is elsewhere.
export function recordingPlacement(target, screen, gap) {
  if (!target || typeof target !== 'object' || !screen || !(screen.width > 0) || !(screen.height > 0)) return null;
  const space = Number.isFinite(gap) && gap > 0 ? gap : 0;
  if (target.output !== undefined && !target.area) {
    if (target.output !== screen.name) return null;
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
