// The game hub keeps the Games settings beside what they change: each hub tab opens a sheet with its
// own sections of the catalog's `games` page (logic/settings-catalog.mjs). Settings itself shows a
// signpost for that page that opens the hub.

// The sections of the `games` page on each hub tab, in the order the sheet shows them.
export const HUB_SHEETS = Object.freeze({
  now: Object.freeze(['mode', 'effects', 'background', 'stay-on', 'summary']),
  games: Object.freeze(['library', 'profiles', 'graphics', 'apps']),
  replays: Object.freeze(['replay', 'highlights']),
  stats: Object.freeze(['playtime']),
});

// The hub tab whose sheet holds a section of the `games` page, or '' when none does.
export function sheetTab(sectionId) {
  for (const tab of Object.keys(HUB_SHEETS))
    if (HUB_SHEETS[tab].includes(sectionId)) return tab;
  return '';
}

// The page the sheet of a hub tab renders: the `games` page cut down to that tab's sections.
// `page` is the catalog page; a missing page or an unknown tab gives null.
export function sheetPage(page, tab, label = '') {
  if (!page || !Array.isArray(page.sections) || !HUB_SHEETS[tab]) return null;
  const sections = HUB_SHEETS[tab]
    .map(id => page.sections.find(section => section.id === id))
    .filter(Boolean);
  return { id: page.id, group: page.group, icon: page.icon, label: label || page.label, keywords: page.keywords || [], sections };
}
