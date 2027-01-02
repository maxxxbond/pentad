const GROUP_ORDER = ['personalization', 'devices', 'shell', 'behavior', 'system'];

export function flatPages(pages) {
  const rank = (group) => {
    const index = GROUP_ORDER.indexOf(group);
    return index === -1 ? GROUP_ORDER.length : index;
  };
  // The QML engine's sort is not stable, so catalog order breaks ties explicitly.
  return pages.filter(page => !page.sidebarParent).map((page, index) => ({ page, index }))
    .sort((a, b) => rank(a.page.group) - rank(b.page.group) || a.index - b.index)
    .map(entry => entry.page);
}

// The pages the sidebar lists. A page that only opens a surface of its own module (the game hub,
// the screenshot editor) is left out: that module opens its settings itself, and search still finds
// the page.
export function navPages(pages) {
  return flatPages(pages).filter(page => page.opens === undefined);
}

function firstTabId(page) {
  return page?.tabs?.[0]?.id ?? '';
}

function pageById(pages, pageId) {
  return pages.find((page) => page.id === pageId);
}

export function initialNav(pages) {
  const first = flatPages(pages)[0];
  if (!first) return { pageId: '', tabId: '', query: '' };
  return { pageId: first.id, tabId: firstTabId(first), query: '' };
}

export function selectPage(nav, pages, pageId) {
  const page = pageById(pages, pageId);
  if (!page) return Object.assign({}, nav);
  return { pageId: page.id, tabId: firstTabId(page), query: '' };
}

export function selectTab(nav, pages, tabId) {
  const page = pageById(pages, nav.pageId);
  const belongs = page?.tabs?.some((tab) => tab.id === tabId) ?? false;
  if (!belongs) return Object.assign({}, nav);
  return Object.assign({}, nav, { tabId });
}

export function moveSelection(nav, pages, delta) {
  const flat = navPages(pages);
  if (flat.length === 0) return Object.assign({}, nav);
  const selected = pageById(pages, nav.pageId);
  const current = flat.findIndex((page) => page.id === (selected?.sidebarParent || nav.pageId));
  let next;
  if (delta === 'first') next = 0;
  else if (delta === 'last') next = flat.length - 1;
  else if (current === -1) next = 0;
  else next = Math.min(Math.max(current + delta, 0), flat.length - 1);
  if (next === current) return Object.assign({}, nav);
  return selectPage(nav, pages, flat[next].id);
}

// Resolve a field against its current section. Existing callers can still use a page
// name from before a field moved (for example a System checkpoint).
export function fieldTarget(pages, pageId, key) {
  function locate(page) {
    const section = page?.sections?.find(part => part.items.some(item => item.key === key));
    return section ? { pageId: page.id, tabId: section.tab || firstTabId(page) } : null;
  }
  const local = locate(pageById(pages, pageId));
  if (local) return local;
  for (const page of pages) {
    const target = locate(page);
    if (target) return target;
  }
  return null;
}

export function linkTarget(pages, action) {
  if (typeof action !== 'string' || !action.startsWith('settings.')) return null;
  const parts = action.slice('settings.'.length).split('/');
  const page = pageById(pages, parts[0]);
  if (!page || parts.length > 2 || (parts.length === 2 && !page.tabs?.some(tab => tab.id === parts[1]))) return null;
  return { pageId: page.id, tabId: parts[1] || firstTabId(page) };
}
