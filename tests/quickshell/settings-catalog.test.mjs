import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import test from 'node:test';
import { defaults } from '../../quickshell/logic/config.mjs';
import { readValue, commitCheck } from '../../quickshell/logic/settings-bindings.mjs';
import { validateCatalog, manifestFor, groups } from '../../quickshell/logic/settings-schema.mjs';
import { pages, groupCaptions } from '../../quickshell/logic/settings-catalog.mjs';
import { flatPages, fieldTarget, linkTarget, moveSelection } from '../../quickshell/logic/settings-nav.mjs';
import { search } from '../../quickshell/logic/settings-search.mjs';
import { catalogTranslator } from './i18n-helpers.mjs';

const iconRoot = new URL('../../quickshell/assets/icons/', import.meta.url);
const documents = () => structuredClone({ theme: defaults.theme, layout: defaults.layout, interface: defaults.interface,
  spotlight: defaults.spotlight, notifications: defaults.notifications, wallpaper: defaults.wallpaper, models: defaults.models });
const items = pages.flatMap(page => page.sections.flatMap(section => section.items.map(item => [page, item])));
const dataBearing = items.filter(([, item]) => !['button', 'link', 'value', 'panel', 'lookDemo'].includes(item.control));

test('the sidebar has 26 entries and detail views keep direct routes', () => {
  assert.deepEqual(flatPages(pages).map(page => page.id), [
    'appearance', 'language', 'modes', 'network', 'bluetooth', 'displays', 'input', 'sound', 'power',
    'bar', 'widgets', 'catalog', 'spotlight', 'ring', 'models', 'windows', 'notifications', 'games',
    'screenshots', 'datetime', 'default-apps', 'shortcuts', 'system', 'backup', 'setup', 'about']);
  assert.deepEqual(pages.filter(page => page.sidebarParent).map(page => [page.id, page.sidebarParent]),
    [['focus', 'notifications'], ['snippets', 'input']]);
  // The notification apps list and the important notification rules edit their document through the settings controller, so it sits on
  // the Notifications page, the list of games and the game profiles do the same on the Games page
  // (with the state of the game launchers next to them), the connected gamepads sit under the
  // switch that reads them, and the widget, game adapter, game store and cut-out model installers sit with what they install,
  // and the layout studio edits the layout through the layout editor's session on the Widgets page;
  // every other panel shows a live device or system service.
  for (const [page, item] of items.filter(([, item]) => item.control === 'panel' && !['notification-apps', 'important-notifications', 'game-apps', 'game-launch', 'game-stores', 'game-art', 'game-profiles', 'game-adapters', 'gamepad', 'widget-sources', 'catalog', 'extensions', 'layout-studio', 'studio-cards', 'network-tray', 'ring-keys', 'ring-pieces', 'drag-motion', 'modes', 'spotlight-aliases', 'spotlight-saved-actions'].includes(item.panel)))
    assert.ok(['devices', 'system'].includes(page.group), `${page.id}.${item.key} panels live on device or system pages`);
  const result = validateCatalog(pages);
  assert.equal(result.ok, true, JSON.stringify(result.errors));
});

test('data-bearing items read a defined default', () => {
  const docs = documents();
  for (const [page, item] of dataBearing) assert.notEqual(readValue(docs, item), undefined, `${page.id}.${item.key}`);
});

test('every option value passes commitCheck', () => {
  for (const [page, item] of items.filter(([, item]) => item.options)) {
    for (const option of item.options) {
      const result = commitCheck(documents(), item, option.value);
      assert.equal(result.ok, true, `${page.id}.${item.key}=${option.value}: ${result.message}`);
    }
  }
});

test('labels are English and short, and help is English text', () => {
  const check = (node, where) => {
    assert.ok(typeof node.label === 'string' && node.label.trim(), `${where} label`);
    assert.ok(node.label.length <= 32, `${where} label too long`);
    if (node.help !== undefined) assert.ok(typeof node.help === 'string' && node.help.trim(), `${where} help`);
    for (const key of Object.keys(node)) assert.doesNotMatch(key, /(?:Uk|En)$/, `${where}.${key}`);
  };
  for (const page of pages) {
    check(page, page.id);
    for (const tab of page.tabs ?? []) check(tab, `${page.id}/${tab.id}`);
    for (const section of page.sections) {
      check(section, `${page.id}/${section.id}`);
      for (const item of section.items) {
        check(item, `${page.id}.${item.key}`);
        for (const option of item.options ?? []) check(option, `${page.id}.${item.key}.${option.value}`);
      }
    }
  }
});

test('group captions exist for all five groups', () => {
  for (const group of groups) {
    assert.ok(typeof groupCaptions[group] === 'string' && groupCaptions[group], group);
    assert.ok(pages.some(page => page.group === group), group);
  }
});

test('icons exist and the emoji languages key is listed once', () => {
  for (const page of pages) assert.ok(existsSync(new URL(page.icon, iconRoot)), page.icon);
  // A row starts with its label on the leading line of the grid: only pages, the switches of a
  // tile section and action rows (a button or link is its own row, led by its badge) carry an
  // icon, and every icon exists. Every action row has one, so a bare button never comes back.
  for (const page of pages) for (const section of page.sections) for (const item of section.items) {
    if ((section.tiles === true && item.control === 'toggle') || ['button', 'link'].includes(item.control))
      assert.ok(item.icon && existsSync(new URL(item.icon, iconRoot)), item.key);
    else assert.equal(item.icon, undefined, item.key);
  }
  assert.equal(items.filter(([, item]) => item.document === 'spotlight' && item.path === 'emoji.languages').length, 1);
  assert.deepEqual(pages.find(page => page.id === 'spotlight').sections.flatMap(s => s.items).map(item => item.key),
    ['sourceSsh', 'sourceVscode', 'sourceTmux', 'sourceObsidian', 'sourceCaptures', 'sourceGames', 'sourceSnippets',
      'calculator', 'webSearch', 'windows', 'fileIndex', 'spotlightSnippets', 'webEngine', 'layoutFallback', 'useGameActivity',
      'spotlightProfile', 'spotlightWidth', 'spotlightDensity', 'spotlightHomeTiles', 'spotlightPreview', 'spotlightSurface', 'spotlightSelection', 'spotlightCorners',
      'spotlightSavedActions', 'spotlightAliases',
      'clipboardEnter', 'pasteShortcut', 'emojiLanguages']);
});

test('catalog defaults match the config defaults they describe', () => {
  const docs = documents();
  const at = (document, path) => path.split('.').reduce((value, key) => value == null ? undefined : value[key], docs[document]);
  for (const [page, item] of dataBearing) {
    if (item.default === undefined || !docs[item.document]) continue;
    // The wallpaper swatches share theme.accent but suggest the shipped accent as their reset value.
    if (item.key === 'wallpaperAccent') continue;
    assert.deepEqual(item.default, at(item.document, item.path), `${page.id}.${item.key}`);
  }
});

test('the Super key symbol is one row on the Shortcuts page, found by search', () => {
  const found = items.filter(([, item]) => item.document === 'interface' && item.path === 'superKeyLogo');
  assert.equal(found.length, 1);
  const [page, item] = found[0];
  assert.equal(page.id, 'shortcuts');
  assert.equal(item.default, 'pentad');
  assert.deepEqual(item.options.map(option => option.value), ['pentad', 'tux', 'text']);
  assert.equal(readValue(documents(), item), 'pentad');
  const rejected = commitCheck(documents(), item, 'arch');
  assert.equal(rejected.ok, false);
  for (const query of ['super key', 'tux', 'penguin', 'logo'])
    assert.ok(search(pages, query).some(hit => hit.pageId === 'shortcuts' && hit.key === 'superKeyLogo'), query);
  // A translation adds its own words for the row.
  const tr = catalogTranslator({}, { keywords: { 'item:superKeyLogo': 'zyxlogo, zyxkey' } });
  assert.ok(search(pages, 'zyxlogo', tr).some(hit => hit.key === 'superKeyLogo'));
  assert.ok(!search(pages, 'zyxlogo').some(hit => hit.key === 'superKeyLogo'));
});

test('manifestFor works for every page', () => {
  for (const page of pages) assert.ok(Array.isArray(manifestFor(page).settingsFields));
});

test('the Models page edits only the models document and its editors stay out of the manifest projection', () => {
  const page = pages.find(entry => entry.id === 'models');
  assert.equal(page.group, 'shell');
  assert.ok(existsSync(new URL(page.icon, iconRoot)));
  const controls = page.sections.flatMap(section => section.items.map(item => item.control));
  assert.deepEqual(controls, ['modelsHero', 'toggle', 'modelGrants', 'modelProviders', 'modelRoles', 'installedModels', 'modelWorker']);
  for (const section of page.sections) for (const item of section.items) assert.equal(item.document, 'models', item.key);
  assert.deepEqual(manifestFor(page).settingsFields.map(field => field.key), ['localOnly']);
  const localOnly = page.sections.flatMap(section => section.items).find(item => item.key === 'localOnly');
  assert.equal(localOnly.path, 'privacy.localOnly');
  assert.equal(readValue(documents(), localOnly), false);
  const checked = commitCheck(documents(), localOnly, true);
  assert.equal(checked.ok, true);
  assert.equal(checked.name, 'models');
  assert.equal(checked.document.privacy.localOnly, true);
  assert.deepEqual(page.sections.filter(section => section.untitled).map(section => section.id), ['overview', 'providers']);
  for (const query of ['ollama', 'models', 'vram', 'key']) assert.ok(search(pages, query).some(hit => hit.pageId === 'models'), query);
});

test('model editors are refused outside the models document', () => {
  const page = { id: 'x', group: 'behavior', label: 'X', keywords: [], sections: [{ id: 's', label: 'S', untitled: 'yes',
    items: [{ key: 'k', kind: 'select', control: 'modelRoles', document: 'layout', path: 'widgets', label: 'R' }] }] };
  const result = validateCatalog([page]);
  assert.equal(result.ok, false);
  assert.ok(result.errors.some(error => /requires document models/.test(error)));
  assert.ok(result.errors.some(error => /untitled must be a boolean/.test(error)));
});

test('appearance starts with wallpaper and keeps window controls available even when transparency is off', () => {
  const sections = pages.find(page => page.id === 'appearance').sections;
  assert.equal(sections[0].id, 'gallery');
  const section = sections.find(entry => entry.id === 'transparency');
  const [toggle, slider] = section.items;
  assert.equal(toggle.key, 'transparentWindows');
  assert.equal(readValue(documents(), toggle), false);
  assert.equal(slider.key, 'windowTransparency');
  assert.equal(slider.control, 'slider');
  assert.equal(slider.visibleWhen, undefined);
  assert.equal(readValue(documents(), slider), 40);
});

test('every internal action has a destination and old field links follow moved controls', () => {
  const links = items.map(([, item]) => item).filter(item => item.action?.startsWith('settings.'));
  for (const link of links) assert.ok(linkTarget(pages, link.action), link.key);
  assert.deepEqual(links.filter(link => link.action === 'settings.snippets').map(link => link.key),
    ['typingSnippets', 'spotlightSnippets']);
  assert.equal(linkTarget(pages, 'settings.sound/invalid'), null);
  assert.equal(linkTarget(pages, 'settings.missing'), null);
  assert.equal(linkTarget(pages, 'config.restore'), null);
  assert.equal(moveSelection({ pageId: 'snippets' }, pages, 1).pageId, 'sound');
  assert.deepEqual(fieldTarget(pages, 'system', 'checkpoint'), { pageId: 'backup', tabId: '' });
  assert.deepEqual(fieldTarget(pages, 'notifications', 'screenTime'), { pageId: 'focus', tabId: '' });
  assert.deepEqual(fieldTarget(pages, 'network', 'appRoutes'), { pageId: 'network', tabId: 'security' });
  assert.deepEqual(fieldTarget(pages, 'network', 'hotspotPanel'), { pageId: 'network', tabId: 'sharing' });
  assert.deepEqual(fieldTarget(pages, 'network', 'wifiPanel'), { pageId: 'network', tabId: 'connections' });
  assert.equal(fieldTarget(pages, 'network', 'missing'), null);
  assert.deepEqual(items.filter(([page]) => page.id === 'backup').map(([, item]) => item.key),
    ['checkpoint', 'restore', 'movePanel']);
});
