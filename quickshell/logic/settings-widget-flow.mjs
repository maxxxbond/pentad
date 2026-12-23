import { slots } from './config.mjs';
import { validateSettings } from './plugin-manifest.mjs';

const find = (registry, id) => (Array.isArray(registry) ? registry : []).find((entry) => entry.id === id);

// Chooser copy for bundled widgets; deliberately not an addition to the widget manifest contract.
const builtInDescriptions = Object.freeze({
  "pentad.activity": "See ongoing desktop activity",
  "pentad.archive": "List and extract archives",
  "pentad.audio-mixer": "Adjust sound per app",
  "pentad.chat": "Ask and use desktop tools",
  "pentad.checksum": "Verify file checksums",
  "pentad.clock": "See the time and date",
  "pentad.codec": "Convert Base64, URLs and hex",
  "pentad.color": "Convert color values",
  "pentad.focus": "Focus sessions and timers",
  "pentad.image-text": "Read text and codes in images",
  "pentad.images": "Convert image files",
  "pentad.json": "Format and validate JSON",
  "pentad.media": "Convert video and audio",
  "pentad.pdf": "Merge, split and compress PDFs",
  "pentad.pinned-tiles": "Pin control center tiles to the bar",
  "pentad.player": "Control the current player",
  "pentad.qr": "Create QR codes",
  "pentad.shelf": "Keep files and links at hand",
  "pentad.status": "See network, sound and battery",
  "pentad.telemetry": "See CPU and memory usage",
  "pentad.text-case": "Change text casing",
  "pentad.text-cleaner": "Clean spaces and line endings",
  "pentad.timestamp": "Convert timestamps and dates",
  "pentad.tools": "Shortcuts to desktop tools",
  "pentad.translate": "Translate text",
  "pentad.tray": "Show icons of running apps",
  "pentad.units": "Convert measurement units",
  "pentad.weather": "See the local forecast",
  "pentad.work": "Track downloads and tasks",
  "pentad.workspaces": "Switch workspaces",
  "pentad.yaml": "Convert YAML and JSON"
});

export function widgetDescription(entry) {
  const manifest = entry && entry.manifest;
  if (!manifest) return '';
  if (entry.builtin === true && Object.prototype.hasOwnProperty.call(builtInDescriptions, manifest.id))
    return builtInDescriptions[manifest.id];
  // External tools already declare this metadata. Do not invent capabilities from an id/name.
  return manifest.tool && typeof manifest.tool.category === 'string' ? manifest.tool.category : '';
}

export function registryFromCatalog(catalog) {
  if (!catalog || typeof catalog !== 'object') return [];
  return Object.values(catalog).filter((entry) => entry && entry.manifest).map(({ manifest }) => ({
    id: manifest.id,
    name: manifest.name,
    allowedSlots: manifest.allowedSlots,
    settingsFields: manifest.settingsFields ?? [],
    defaults: manifest.defaults ?? {},
  }));
}

function widgetErrors(registry, draft) {
  return find(registry, draft.moduleId) ? [] : ['Choose a widget'];
}
function placementErrors(registry, draft) {
  const widget = find(registry, draft.moduleId);
  if (!widget) return ['Choose a widget'];
  if (!slots.includes(draft.slot)) return ['Choose a slot'];
  if (!widget.allowedSlots.includes(draft.slot)) return [`Slot ${draft.slot} is not allowed for this widget`];
  return [];
}
function settingsErrors(registry, draft) {
  const widget = find(registry, draft.moduleId);
  if (!widget) return ['Choose a widget'];
  const result = validateSettings({ settingsFields: widget.settingsFields, defaults: widget.defaults }, draft.settings ?? {});
  return result.ok ? [] : result.errors;
}

export function widgetSteps(registry) {
  return [
    { id: 'widget', icon: 'material/extension-symbolic.svg', label: 'Widget',
      validate: (draft) => widgetErrors(registry, draft) },
    { id: 'placement', icon: 'tabler/device-desktop-symbolic.svg', label: 'Placement',
      validate: (draft) => placementErrors(registry, draft) },
    { id: 'settings', icon: 'material/colorize-symbolic.svg', label: 'Settings',
      validate: (draft) => settingsErrors(registry, draft) },
    { id: 'review', icon: 'material/radio-button-checked-symbolic.svg', label: 'Review',
      validate: (draft) => [].concat(widgetErrors(registry, draft), placementErrors(registry, draft), settingsErrors(registry, draft)) },
  ];
}

export function buildPlacement(draft) {
  const taken = new Set(draft.existing ?? []);
  const suffix = String(draft.moduleId).split('.').pop();
  let n = 1;
  while (taken.has(`${suffix}-${n}`)) n++;
  return { instanceId: `${suffix}-${n}`, moduleId: draft.moduleId, slot: draft.slot, enabled: true,
    settings: Object.assign({}, draft.settings ?? {}) };
}
