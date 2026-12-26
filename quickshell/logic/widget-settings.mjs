// Builds the settings page of one widget from its manifest: General (manifest fields + Frame)
// and Placement (sections and per-section Size; the order is set in Edit layout). A tool of the left
// panel stands in no section, so it has neither a frame nor a placement. Output items use the shape of
// the settings catalog (see settings-schema.mjs) so every item can go through SettingsField.
// Placement values live in placement.settings of the layout document, under reserved `_` keys
// (see pentads.mjs), so pathPrefix is e.g. `widgets.3.settings`.
import { openZones, frameLimits, backgrounds, sizesForWidget, defaultSizeForWidget, defaultBackground, resolvePlacement } from './pentads.mjs';
import { settingDefault } from './plugin-manifest.mjs';

const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);

const sizeLabels = {
  icon: 'Icon', row: 'Row', tile: 'Tile', label: 'Label', full: 'Full',
  S: 'S', M: 'M', L: 'L', XL: 'XL', XXL: 'XXL',
};
const backgroundLabels = { none: 'None', subtle: 'Subtle', solid: 'Solid' };
const zeroByKind = { text: '', boolean: false, color: '#000000' };
const spinLimit = 2147483647;

function fieldItem(field, manifest, where) {
  const text = field.label ?? field.labelKey ?? field.key;
  const item = {
    key: field.key, kind: field.kind, document: where.document, path: `${where.pathPrefix}.${field.key}`,
    label: text,
  };
  const declaredDefault = settingDefault(manifest, field);
  item.default = declaredDefault !== undefined ? declaredDefault
    : field.kind === 'select' ? field.options?.[0]?.value : zeroByKind[field.kind];
  if (field.kind === 'boolean') item.control = 'toggle';
  else if (field.kind === 'select') {
    item.control = field.options.length <= 3 ? 'segmented' : 'dropdown';
    item.options = field.options.map(option => ({ value: option.value, label: option.label }));
  } else if (field.kind === 'integer' || field.kind === 'number') {
    const integer = field.kind === 'integer';
    const lower = typeof field.min === 'number' ? field.min : -Infinity;
    const upper = typeof field.max === 'number' ? field.max : Infinity;
    const min = integer ? Math.ceil(Math.max(lower, Number.MIN_SAFE_INTEGER)) : lower;
    const max = integer ? Math.floor(Math.min(upper, Number.MAX_SAFE_INTEGER)) : upper;
    // The manifest's range and the Qt SpinBox range are independent. Reset
    // follows the manifest, including valid values the SpinBox cannot show.
    if (declaredDefault === undefined && min <= max) item.default = Math.min(max, Math.max(min, 0));
    const limit = integer ? spinLimit : spinLimit / 1000;
    const spinMin = Math.max(-limit, min);
    const spinMax = Math.min(limit, max);
    if (spinMin > spinMax || item.default < spinMin || item.default > spinMax) {
      item.control = 'value';
      item.help = min > max ? 'This range contains no valid value.' : 'This value is outside the range this editor can handle.';
    } else {
      item.control = 'stepper';
      item.min = spinMin;
      item.max = spinMax;
      item.step = typeof field.step === 'number' && field.step > 0 ? field.step : integer ? 1 : 0.1;
    }
  } else item.control = field.kind === 'color' ? 'color' : 'text';
  if (field.help !== undefined && item.help === undefined) item.help = field.help;
  if (object(field.showWhen) && typeof field.showWhen.key === 'string' && own(field.showWhen, 'equals')) item.visibleWhen = { key: field.showWhen.key, equals: field.showWhen.equals };
  return item;
}

// `framePreview: false` leaves out the drawn box model, for a page that shows the widget itself
// beside it (the live stand), where the frame is seen on the real thing.
export function widgetSettingsPage(manifest, { document = 'layout', pathPrefix = 'settings', settings = {}, slot, framePreview = true } = {}) {
  const where = { document, pathPrefix };
  const resolved = resolvePlacement(manifest, settings, slot);
  const allowed = resolved.allowed;
  // A legacy placement has no _zones key. Its picker falls back to placement.slot,
  // independently of later edits to _zones.
  const defaultZones = resolvePlacement(manifest, {}, slot).zones;
  // No object spread here: the QML JavaScript engine cannot parse it.
  const pathOf = key => `${pathPrefix}.${key}`;
  const sections = [];

  const groups = new Map();
  for (const field of Array.isArray(manifest.settingsFields) ? manifest.settingsFields : []) {
    const id = typeof field.group === 'string' && field.group ? field.group : 'settings';
    if (!groups.has(id)) groups.set(id, { id, label: field.group ?? 'Settings', items: [] });
    groups.get(id).items.push(fieldItem(field, manifest, where));
  }
  for (const group of groups.values()) sections.push({ id: `group-${group.id}`, tab: 'general', label: group.label, collapsible: true, items: group.items });

  const page = {
    id: `widget-${manifest.id}`, group: 'shell', label: manifest.name, keywords: [],
    tabs: [{ id: 'general', label: 'General' }], sections,
  };
  if (!allowed.length) return page;

  const frameItems = [
    { key: '_framePreview', kind: 'integer', control: 'framePreview', document, path: pathOf('_margin'), default: frameLimits.margin.default,
      label: 'Preview' },
    { key: '_margin', kind: 'integer', control: 'slider', document, path: pathOf('_margin'), default: frameLimits.margin.default,
      min: frameLimits.margin.min, max: frameLimits.margin.max, step: frameLimits.margin.step,
      label: 'Outer margin', help: 'Space around the widget, outside its surface.' },
    { key: '_padding', kind: 'integer', control: 'slider', document, path: pathOf('_padding'), default: frameLimits.padding.default,
      min: frameLimits.padding.min, max: frameLimits.padding.max, step: frameLimits.padding.step,
      label: 'Inner padding', help: 'Space between the surface and the content. Corners follow: inner radius = card radius minus padding.' },
    { key: '_bg', kind: 'select', control: 'segmented', document, path: pathOf('_bg'), default: defaultBackground,
      label: 'Background',
      options: backgrounds.map(value => ({ value, label: backgroundLabels[value] })) },
  ];
  sections.push({ id: 'frame', tab: 'general', label: 'Frame', collapsible: true,
    items: framePreview ? frameItems : frameItems.filter(item => item.control !== 'framePreview') });

  sections.push({ id: 'placement', tab: 'placement', label: 'Where it lives', items: [
    { key: '_zones', kind: 'select', control: 'pentads', document, path: pathOf('_zones'), default: defaultZones, allowed: [...allowed],
      label: 'Sections', help: 'A widget stands in one or more sections. The left menu is fixed: it holds the chat, the tools and Stash.' },
    // The order within a section is a drag in Edit layout, where the widget is seen among its neighbours.
    { key: '_arrange', kind: 'text', control: 'link', action: 'layout.edit', label: 'Arrange on the desktop',
      icon: 'material/controls/edit-symbolic.svg', help: 'Drag it along the bar or into a menu, and change its settings there.' },
  ] });
  for (const zone of openZones) {
    if (!resolved.zones.includes(zone.id)) continue;
    sections.push({ id: `zone-${zone.id}`, tab: 'placement', label: zone.label, items: [
      { key: `_size_${zone.id}`, kind: 'select', control: 'segmented', document, path: pathOf(`_size_${zone.id}`), default: defaultSizeForWidget(manifest, zone.id),
        label: 'Size',
        options: sizesForWidget(manifest, zone.id).map(value => ({ value, label: sizeLabels[value] })) },
    ] });
  }

  page.tabs.push({ id: 'placement', label: 'Placement' });
  return page;
}
