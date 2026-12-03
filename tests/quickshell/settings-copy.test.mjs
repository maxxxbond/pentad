import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { pages, groupCaptions } from '../../quickshell/logic/settings-catalog.mjs';
import { parseCatalog, parseIndex, translate } from '../../quickshell/logic/i18n.mjs';

const MAX_LABEL = 32;
const catalogRoot = new URL('../../quickshell/catalogs/', import.meta.url);
const catalogs = parseIndex(readFileSync(new URL('index.json', catalogRoot), 'utf8'))
  .map(entry => parseCatalog(entry.code, readFileSync(new URL(`${entry.code}.json`, catalogRoot), 'utf8')));

// Every piece of Settings copy, in English as the catalog writes it.
function collect() {
  const out = [];
  const add = (where, text, kind, args) => out.push({ where, text, kind, args });
  for (const [group, caption] of Object.entries(groupCaptions)) add(`group ${group}`, caption, 'label');
  for (const page of pages) {
    add(`page ${page.id}`, page.label, 'label', page.labelArgs);
    if ('summary' in page) add(`page ${page.id} summary`, page.summary, 'help');
    for (const tab of page.tabs || []) add(`tab ${page.id}/${tab.id}`, tab.label, 'label');
    for (const section of page.sections) {
      const s = `section ${page.id}/${section.id}`;
      add(s, section.label, 'label');
      if ('help' in section) add(`${s} help`, section.help, 'help');
      for (const item of section.items) {
        const i = `item ${page.id}/${item.key}`;
        add(i, item.label, 'label', item.labelArgs);
        if ('help' in item) add(`${i} help`, item.help, 'help');
        for (const option of item.options || []) add(`${i} option ${option.value}`, option.label, 'label');
        for (const choice of item.choices || []) add(`${i} choice ${choice.value}`, choice.label, 'label');
        if ('sentinel' in item) add(`${i} sentinel`, item.sentinel, 'label');
      }
    }
  }
  return out;
}

const entries = collect();

test('the collector sees groups, pages, sections, items and options', () => {
  assert.ok(entries.length > 60, `only ${entries.length} strings collected`);
  assert.ok(entries.some((e) => e.where.startsWith('group ')));
  assert.ok(entries.some((e) => e.where.includes(' option ')));
  assert.ok(entries.some((e) => e.kind === 'help'));
});

test('every Settings string is non-empty English text', () => {
  const bad = entries.filter((e) => typeof e.text !== 'string' || e.text.trim() === '' || /[Ѐ-ӿ]/.test(e.text));
  assert.deepEqual(bad.map((e) => e.where), []);
});

test(`no label exceeds ${MAX_LABEL} characters, in English or in any translation`, () => {
  const bad = [];
  for (const e of entries.filter((entry) => entry.kind === 'label')) {
    if (e.text.length > MAX_LABEL) bad.push(`${e.where}: ${e.text}`);
    for (const catalog of catalogs) {
      const text = translate(catalog, e.text, e.args);
      if (text.length > MAX_LABEL) bad.push(`${catalog.code} ${e.where}: ${text}`);
    }
  }
  assert.deepEqual(bad, []);
});
