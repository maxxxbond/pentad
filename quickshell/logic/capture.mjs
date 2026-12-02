// What the capture overlay offers beside a chosen area. The first group keeps the picture, the
// second reads it, the third records the area. `icon` is relative to assets/icons/material/.
// `command` names the desktop action that continues with the area; actions without one are
// handled by the overlay itself. `stash` saves the picture and puts the saved file into Stash.
export const captureActions = Object.freeze([
  Object.freeze({ id: 'copy', group: 'keep', icon: 'screenshot/content-copy-symbolic.svg', label: 'Copy' }),
  Object.freeze({ id: 'save', group: 'keep', icon: 'screenshot/save-symbolic.svg', label: 'Save' }),
  Object.freeze({ id: 'stash', group: 'keep', icon: 'screenshot/inventory-2-symbolic.svg', label: 'Add to Stash' }),
  Object.freeze({ id: 'edit', group: 'keep', icon: 'screenshot/edit-symbolic.svg', label: 'Annotate' }),
  Object.freeze({ id: 'ocr', group: 'read', command: 'ocr', icon: 'ocr-symbolic.svg', label: 'Recognize text' }),
  Object.freeze({ id: 'translate', group: 'read', command: 'translate', icon: 'translate-symbolic.svg', label: 'Translate text' }),
  Object.freeze({ id: 'image-search', group: 'read', command: 'image-search', icon: 'image-search-symbolic.svg', label: 'Search by image' }),
  Object.freeze({ id: 'qr-scan', group: 'read', command: 'qr-scan', icon: 'tools/qr-code-2-symbolic.svg', label: 'Scan QR code' }),
  Object.freeze({ id: 'record', group: 'record', command: 'record', icon: 'videocam-symbolic.svg', label: 'Record area' }),
]);

export function captureAction(id) {
  return captureActions.find(action => action.id === id) || null;
}

// The actions in bar order, with `divided` set on the first action of every group but the first.
export function captureBar() {
  return captureActions.map((action, index) => Object.assign({}, action,
    { divided: index > 0 && captureActions[index - 1].group !== action.group }));
}
