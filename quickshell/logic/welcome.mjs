// The welcome tour: a short sequence of cards on the first start that sets the language, the look,
// the keyboard and the clock, and shows the few shortcuts worth knowing. Each card edits the same
// settings as the Settings window (through the settings controller), so nothing here is new state
// except interface.welcomed, written when the tour ends or is skipped.

export const steps = Object.freeze([
  { id: 'welcome', title: 'Welcome to Pentad', items: ['language'] },
  { id: 'look', title: 'Pick a look', items: ['appearance', 'lightFrom', 'darkFrom', 'accent'] },
  { id: 'keyboard', title: 'Keyboard and clock', items: ['clockFormat', 'firstDayOfWeek'], panel: 'input-keyboard' },
  { id: 'keys', title: 'A few keys to know', items: [] },
  { id: 'done', title: 'Pentad is ready', items: [] },
]);

// The shortcuts shown on the keys card, as keycap labels. They match defaults/hyprland-quickshell.lua.
export const shortcuts = Object.freeze([
  { keys: ['Super'], label: 'Search apps, files, emoji and the web' },
  { keys: ['Super', 'Tab'], label: 'See every workspace and move windows' },
  { keys: ['Alt', 'Tab'], label: 'Switch between windows' },
  { keys: ['Super', '/'], label: 'Show all your key bindings' },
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
