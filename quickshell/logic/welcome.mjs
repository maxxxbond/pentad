// The welcome tour: a short sequence of cards on the first start that sets the language, the look,
// the widgets of each section, the keyboard and the clock, and shows the few shortcuts worth
// knowing, recommends how bar menus are built for this computer, and offers a shell, terminal,
// browser, file manager and media player (welcome-apps.mjs; nothing installs without a confirmation). Each card edits the same settings as the Settings window (through the settings
// controller or the layout document), so nothing here is new state except interface.welcomed,
// written when the tour ends or is skipped.

import { occupiedSlots } from './placement.mjs';
import { fixedZoneIds, openZoneIds, placeableZones, zoneSlots, zoneOf } from './pentads.mjs';
import { buildPlacement } from './settings-widget-flow.mjs';
import { barTools } from './bar-tools.mjs';

export const steps = Object.freeze([
  { id: 'welcome', title: 'Welcome to Pentad', items: ['language'] },
  { id: 'look', title: 'Pick a look', items: ['appearance', 'lightFrom', 'darkFrom', 'accent'] },
  { id: 'widgets', title: 'Choose your widgets', items: [] },
  { id: 'keyboard', title: 'Keyboard and clock', items: ['clockFormat', 'firstDayOfWeek'], panel: 'input-keyboard' },
  { id: 'performance', title: 'Speed or memory', items: ['barMenus'] },
  { id: 'apps', title: 'Your apps', items: [] },
  { id: 'keys', title: 'A few keys to know', items: [] },
  { id: 'features', title: 'What Pentad can do', items: [] },
  { id: 'done', title: 'Pentad is ready', items: [] },
]);

// The shortcuts shown on the keys card, as keycap labels. They match defaults/hyprland-quickshell.lua.
export const shortcuts = Object.freeze([
  { keys: ['Super'], label: 'Search apps, files, emoji and the web' },
  { keys: ['Super', 'Tab'], label: 'See every workspace and move windows' },
  { keys: ['Alt', 'Tab'], label: 'Switch between windows' },
  { keys: ['Super', '/'], label: 'Show all your shortcuts' },
]);


const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

// True on a fresh start: the shell's own files have all been read and none of them exists yet, and
// the tour has not been finished or skipped. An existing setup that predates the tour never sees it.
export function shouldWelcome(config) {
  if (!isObject(config) || !isObject(config.documentStates) || !isObject(config.revisions || {})) return false;
  const names = ['interface', 'theme', 'layout'];
  if (!names.every(name => config.documentStates[name] && config.documentStates[name].kind === 'ready')) return false;
  const documents = isObject(config.documents) ? config.documents : {};
  if (isObject(documents.interface) && documents.interface.welcomed === true) return false;
  const revisions = isObject(config.revisions) ? config.revisions : {};
  return names.every(name => revisions[name] === null || revisions[name] === undefined);
}

// The catalog items a card shows, in the card's order, from the settings catalog pages.
export function stepItems(step, pages) {
  const found = {};
  for (const page of Array.isArray(pages) ? pages : [])
    for (const section of page.sections || [])
      for (const item of section.items || [])
        if (step.items.includes(item.key) && !found[item.key]) found[item.key] = item;
  return step.items.map(key => found[key]).filter(Boolean);
}

export function clampStep(index) {
  return Math.max(0, Math.min(steps.length - 1, Number.isInteger(index) ? index : 0));
}

// Reserve room for a glyph, a label and its selection indicator, rather than a fixed tile count.
export function widgetGridColumns(width, spacing = 8) {
  const available = Number.isFinite(width) ? Math.max(0, width) : 0;
  const gap = Number.isFinite(spacing) ? Math.max(0, spacing) : 8;
  return Math.max(1, Math.min(3, Math.floor((available + gap) / (208 + gap))));
}

// Long key legends can need a second line even on an otherwise wide tour.
export function stackShortcutRow(width, keyWidth, gap) {
  return width < 400 || keyWidth + gap > width * 0.45;
}

// ---- the widgets card ----
// One card for every section a person arranges: a map of the desktop picks the section, and below it the
// section's widgets switch on and off. Widgets come from the installed catalog, so a widget someone
// else wrote shows up here as soon as its manifest names the section. Bar tools and the control
// center's quick controls are smaller pieces of one widget each and show as chips under it.

export const sections = Object.freeze([
  { id: 'left', purpose: 'Where you are: workspaces, the window title and how the system is doing.' },
  { id: 'center', purpose: 'What is going on right now: music, timers, recordings and downloads.' },
  { id: 'right', purpose: 'Quick tools for what is on screen, one click away.' },
  { id: 'right-menu', purpose: 'The control center: network, sound, light and quick switches.' },
]);

// Icons and one-line purposes of the built-in widgets. A widget without an entry gets the puzzle
// icon and its manifest description, if it has one.
const builtin = Object.freeze({
  'pentad.workspaces': { icon: 'fluent/fluent-desktop-symbolic.svg', purpose: 'Windows on each desk' },
  'pentad.weather': { icon: 'material/weather/partly-cloudy-day-symbolic.svg', purpose: 'Forecast for today' },
  'pentad.chat': { icon: 'material/tools/chat-bubble-symbolic.svg', purpose: 'Ask a model you pick' },
  'pentad.activity': { icon: 'material/activity/bolt-symbolic.svg', purpose: 'Music, timers and more' },
  'pentad.player': { icon: 'material/media/music-note-symbolic.svg', purpose: 'Music, lyrics and sources' },
  'pentad.clock': { icon: 'material/tools/schedule-symbolic.svg', purpose: 'Time, date and a timer' },
  'pentad.focus': { icon: 'material/activity/target-symbolic.svg', purpose: 'Focus session and timer' },
  'pentad.work': { icon: 'material/activity/download-symbolic.svg', purpose: 'Downloads and file tasks' },
  'pentad.tools': { icon: 'material/screenshot-region-symbolic.svg', purpose: 'Screenshots and more' },
  'pentad.shelf': { icon: 'material/stash/push-pin-symbolic.svg', purpose: 'Files kept at hand' },
  'pentad.telemetry': { icon: 'tabler/gauge-symbolic.svg', purpose: 'Processor and memory' },
  'pentad.audio-mixer': { icon: 'tabler/volume-symbolic.svg', purpose: 'Volume of each app' },
  'pentad.pinned-tiles': { icon: 'material/extension-symbolic.svg', purpose: 'Control center tiles on the bar' },
  'pentad.tray': { icon: 'material/developer-board-symbolic.svg', purpose: 'Icons of running apps' },
  'pentad.status': { icon: 'material/wifi-symbolic.svg', purpose: 'Network, sound and battery' },
});
const fallbackIcon = 'tabler/puzzle-symbolic.svg';

// Icon (relative to assets/icons/) and one-line purpose of a widget, for pickers that list widgets.
// `sized` names the kinds of section ('bar', 'menu') where the widget draws the section's sizes;
// a widget someone else wrote is taken at its word in both.
const sizedBuiltin = Object.freeze({ 'pentad.weather': ['bar'], 'pentad.clock': ['menu'], 'pentad.telemetry': ['menu'] });
export function widgetMeta(manifest) {
  const known = manifest && builtin[manifest.id];
  const own = manifest && typeof manifest.id === 'string' && manifest.id.startsWith('pentad.');
  return {
    icon: known ? known.icon : fallbackIcon,
    purpose: known ? known.purpose : manifest && typeof manifest.description === 'string' ? manifest.description : '',
    sized: own ? sizedBuiltin[manifest.id] || [] : ['bar', 'menu'],
  };
}

// Bar layout switches that are not widgets but read as pieces of the left of the bar.
const barSwitches = Object.freeze([
  { key: 'showWorkspaces', label: 'Workspace dots', purpose: 'Where you are', icon: 'tabler/circle-dot-symbolic.svg' },
  { key: 'showActiveTitle', label: 'Window title', purpose: 'The focused app', icon: 'material/tools/match-case-symbolic.svg' },
]);

// The control center's quick controls, as the chips show them.
const quickControls = Object.freeze({
  network: 'Wi-Fi', bluetooth: 'Bluetooth', vpn: 'VPN', energy: 'Energy', airplane: 'Airplane mode', dnd: 'Do not disturb',
  night: 'Night light', inhibit: 'Keep awake', appearance: 'Dark theme', lighting: 'Lighting', screenshot: 'Screenshot', overnight: 'Overnight mode',
  brightness: 'Brightness', 'audio-output': 'Volume', 'audio-input': 'Microphone',
});

const manifestOf = (catalog, moduleId) => (isObject(catalog) && isObject(catalog[moduleId]) && isObject(catalog[moduleId].manifest) ? catalog[moduleId].manifest : null);
const zoneOfPlacement = (catalog, placement) => occupiedSlots(manifestOf(catalog, placement.moduleId), placement).map(item => item.zone);

// Widgets that can live in a section: every catalog widget whose manifest names it, except tools,
// which belong to the left panel.
function widgetsFor(zone, catalog) {
  const list = [];
  for (const id of Object.keys(isObject(catalog) ? catalog : {}).sort()) {
    const manifest = manifestOf(catalog, id);
    if (!manifest || manifest.tool || !placeableZones(manifest).includes(zone)) continue;
    list.push(manifest);
  }
  // Built-in widgets first, in the order of the table above, then the rest by id.
  const order = Object.keys(builtin);
  const rank = manifest => (order.includes(manifest.id) ? order.indexOf(manifest.id) : order.length);
  return list.sort((a, b) => rank(a) - rank(b) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
}

export function widgetOn(widgets, catalog, moduleId, zone) {
  return (Array.isArray(widgets) ? widgets : []).some(placement => placement && placement.enabled === true
    && placement.moduleId === moduleId && zoneOfPlacement(catalog, placement).includes(zone));
}

// The choices a section offers. kind: 'widget' (a placement), 'switch' (a layout flag).
// Each has id, kind, label, purpose, icon (relative to assets/icons/) and on.
export function sectionChoices(zone, catalog, layout) {
  const doc = isObject(layout) ? layout : {};
  const choices = [];
  if (zone === 'left')
    for (const item of barSwitches)
      choices.push({ id: item.key, kind: 'switch', label: item.label, purpose: item.purpose, icon: item.icon, on: doc[item.key] !== false });
  for (const manifest of widgetsFor(zone, catalog)) {
    const known = builtin[manifest.id];
    choices.push({
      id: manifest.id, kind: 'widget', label: manifest.name,
      purpose: known ? known.purpose : typeof manifest.description === 'string' ? manifest.description : '',
      icon: known ? known.icon : fallbackIcon,
      on: widgetOn(doc.widgets, catalog, manifest.id, zone),
    });
  }
  return choices;
}

// The chips under a section: the bar tools under Desktop tools, the quick controls under the
// control center. parent names the widget whose pieces they are ('' when they are always there).
export function sectionChips(zone, layout) {
  const doc = isObject(layout) ? layout : {};
  if (zone === 'right') {
    const show = isObject(doc.barTools) && isObject(doc.barTools.show) ? doc.barTools.show : {};
    return { parent: 'pentad.tools', label: 'Tools on the bar',
      chips: barTools.filter(tool => tool.kind === 'action').concat(barTools.filter(tool => tool.kind !== 'action')).map(tool => ({ id: tool.id, label: tool.label, on: Object.prototype.hasOwnProperty.call(show, tool.id) ? show[tool.id] === true : tool.visible })) };
  }
  if (zone === 'right-menu') {
    const items = isObject(doc.controlCenter) && Array.isArray(doc.controlCenter.items) ? doc.controlCenter.items : [];
    return { parent: '', label: 'Quick controls',
      chips: items.filter(item => quickControls[item.definitionId]).map(item => ({ id: item.instanceId, label: quickControls[item.definitionId], on: item.visible !== false })) };
  }
  return { parent: '', label: '', chips: [] };
}

// Turns a widget on or off in one section and returns the new widgets list. On reuses a switched-off
// placement of the same widget in that section, then one that stands nowhere (an older layout kept
// it in the left panel), so its settings come along, before it adds a new one; off leaves the
// widget's other sections alone.
export function setWidget(widgets, catalog, moduleId, zone, on) {
  const list = Array.isArray(widgets) ? widgets : [];
  if (widgetOn(list, catalog, moduleId, zone) === on) return list;
  if (on) {
    const index = list.findIndex(placement => placement.moduleId === moduleId && placement.enabled !== true
      && zoneOfPlacement(catalog, placement).includes(zone));
    if (index >= 0) return list.map((placement, i) => (i === index ? Object.assign({}, placement, { enabled: true }) : placement));
    const manifest = manifestOf(catalog, moduleId);
    const allowed = manifest && Array.isArray(manifest.allowedSlots) ? manifest.allowedSlots : [];
    const slot = (zoneSlots[zone] || []).find(candidate => allowed.includes(candidate));
    if (!manifest || slot === undefined || !openZoneIds.includes(zone)) return list;
    const idle = list.findIndex(placement => placement.moduleId === moduleId && !zoneOfPlacement(catalog, placement).length);
    if (idle >= 0) return list.map((placement, i) => (i === idle ? Object.assign({}, placement, { slot, enabled: true,
      settings: Object.assign({}, isObject(placement.settings) ? placement.settings : {}, { _zones: [zone] }) }) : placement));
    const added = buildPlacement({ moduleId, slot, settings: isObject(manifest.defaults) ? manifest.defaults : {}, existing: list.map(placement => placement.instanceId) });
    return list.concat([added]);
  }
  return list.map(placement => {
    if (placement.moduleId !== moduleId || placement.enabled !== true || !zoneOfPlacement(catalog, placement).includes(zone)) return placement;
    const stored = isObject(placement.settings) && Array.isArray(placement.settings._zones) ? placement.settings._zones : null;
    const rest = stored ? stored.filter(id => id !== zone && !fixedZoneIds.includes(id)) : [];
    if (rest.length)
      return Object.assign({}, placement, { settings: Object.assign({}, placement.settings, { _zones: rest }) });
    return Object.assign({}, placement, { enabled: false });
  });
}

// The new layout document after one choice or chip changed. Returns the same object when nothing changed.
export function applyChoice(layout, catalog, zone, choice, on) {
  const doc = isObject(layout) ? layout : {};
  if (choice.kind === 'switch') return doc[choice.id] === on ? doc : Object.assign({}, doc, { [choice.id]: on });
  if (choice.kind === 'widget') {
    const widgets = setWidget(doc.widgets, catalog, choice.id, zone, on);
    return widgets === doc.widgets ? doc : Object.assign({}, doc, { widgets });
  }
  if (choice.kind === 'chip' && zone === 'right') {
    const tools = isObject(doc.barTools) ? doc.barTools : {};
    const show = Object.assign({}, isObject(tools.show) ? tools.show : {}, { [choice.id]: on });
    return Object.assign({}, doc, { barTools: Object.assign({}, tools, { show }) });
  }
  if (choice.kind === 'chip' && zone === 'right-menu') {
    const menu = isObject(doc.controlCenter) ? doc.controlCenter : { items: [] };
    const items = (Array.isArray(menu.items) ? menu.items : []).map(item => (item.instanceId === choice.id ? Object.assign({}, item, { visible: on }) : item));
    return Object.assign({}, doc, { controlCenter: Object.assign({}, menu, { items }) });
  }
  return doc;
}

// Short names of what a section shows, for the map: the switched-on choices' icons.
// The control center is always in the right menu, so its icon leads there.
export function sectionIcons(zone, catalog, layout) {
  const icons = sectionChoices(zone, catalog, layout).filter(choice => choice.on).map(choice => choice.icon);
  return zone === 'right-menu' ? ['material/speed-symbolic.svg'].concat(icons) : icons;
}

// What the fixed left menu holds, for the map: the chat, the tools and the Stash.
export const fixedMenuIcons = Object.freeze(['material/tools/chat-bubble-symbolic.svg', 'material/window/grid-view-symbolic.svg', 'material/stash/push-pin-symbolic.svg']);

export const isSection = id => openZoneIds.includes(id);
export const sectionLabel = id => (zoneOf(id) ? zoneOf(id).label : '');
export const sectionPurpose = id => (sections.find(section => section.id === id) || { purpose: '' }).purpose;
