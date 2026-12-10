// The game hub keeps the Games settings beside what they change: each hub tab opens a sheet with its
// own sections of the catalog's `games` page (logic/settings-catalog.mjs). Settings itself shows a
// signpost for that page that opens the hub.

// The sections of the `games` page on each hub tab, in the order the sheet shows them.
export const HUB_SHEETS = Object.freeze({
  now: Object.freeze(['mode', 'effects', 'background', 'stay-on', 'summary']),
  games: Object.freeze(['library', 'stores', 'profiles', 'graphics', 'apps']),
  replays: Object.freeze(['replay', 'highlights']),
  stats: Object.freeze(['playtime']),
});

// The hub tab whose sheet holds a section of the `games` page, or '' when none does.
// Where a search hit leads. A setting on a page that lives elsewhere opens there (the game hub,
// on the sheet of its tab); one inside a bar tool's panel opens that panel; the rest open the page.
export function hitTarget(pages, hit) {
  const page = Array.isArray(pages) && hit ? pages.find(entry => entry.id === hit.pageId) : null;
  if (!page) return { kind: 'page' };
  if (page.opens === 'game-hub') return { kind: 'hub', tab: sheetTab(hit.sectionId) || 'now' };
  const section = (page.sections || []).find(entry => entry.id === hit.sectionId);
  if (section && typeof section.tool === 'string') return { kind: 'tool', tool: section.tool };
  return { kind: 'page' };
}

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
