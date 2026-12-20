import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { emptyCatalog, isLanguageCode, parseCatalog, pluralRules, translate } from '../../quickshell/logic/i18n.mjs';
import { validateManifest, validateSettings } from '../../quickshell/logic/plugin-manifest.mjs';
import { externalServices } from '../../quickshell/logic/widget-services.mjs';
import { catalogPath, localizeManifest, widgetText } from '../../quickshell/logic/widget-catalog.mjs';

const repoFile = name => readFileSync(new URL(`../../${name}`, import.meta.url), 'utf8');

// A widget's own catalog in a bracketed pseudo-language, and the interface's in braces.
const own = parseCatalog('xx', JSON.stringify({
  plural: 'east-slavic',
  messages: {
    Hello: '[Hello]', 'Hello, {name}': '[{name}, hello]', Greeting: '[Greeting]', Name: '[Name]', Empty: '',
    'tone|Warm': '[Warm tone]', '{count} wave': { one: '[{count} wave]', few: '[{count} waves, few]', many: '[{count} waves, many]' },
    'Who to greet.': '[Who to greet.]', Look: '[Look]', Loud: '[Loud]',
  },
}));
const host = {
  text: (source, args) => '{' + translate(emptyCatalog, source, args) + '}',
  plural: (count, one, other, args) => '{' + (count === 1 ? one : other).replace('{count}', count) + (args && args.place ? ' ' + args.place : '') + '}',
};
const text = (catalog, ...args) => widgetText(catalog, 'text', args, host.text);
const plural = (catalog, ...args) => widgetText(catalog, 'plural', args, host.plural);

test("a widget's catalog is found beside its manifest, for the interface language only", () => {
  assert.equal(catalogPath('file:///home/u/.config/pentad/plugins/example.greeting/', 'de'), 'file:///home/u/.config/pentad/plugins/example.greeting/catalogs/de.json');
  assert.equal(catalogPath('file:///plugins/x', 'pt-BR'), 'file:///plugins/x/catalogs/pt-BR.json');
  assert.equal(catalogPath('file:///plugins/x/', 'en'), '', 'English is the text in the code');
  for (const language of ['', '../de', 'de/../../x', undefined, 7]) assert.equal(catalogPath('file:///plugins/x/', language), '', String(language));
  assert.equal(catalogPath('', 'de'), '');
});

test("services.text asks the widget's catalog first, then the interface, and falls back to English", () => {
  assert.equal(text(own, 'Hello'), '[Hello]');
  assert.equal(text(own, 'Hello, {name}', { name: 'Ada' }), '[Ada, hello]');
  assert.equal(text(own, 'Settings'), '{Settings}', 'a message the widget lacks goes to the interface catalog');
  assert.equal(text(own, 'Empty'), '{Empty}', 'an empty translation is a missing one');
  assert.equal(text(own, 'Warm', { context: 'tone' }), '[Warm tone]');
  assert.equal(text(own, 'Warm'), '{Warm}');
  assert.equal(text(own, '{count} wave'), '{{count} wave}', 'plural forms do not answer a plain text call');
  for (const none of [null, undefined, emptyCatalog, { messages: {} }, parseCatalog('xx', 'broken')]) assert.equal(text(none, 'Hello'), '{Hello}');
});

test("services.plural uses the widget's plural rule and keeps every argument for the interface", () => {
  assert.deepEqual([1, 2, 5, 21].map(count => plural(own, count, '{count} wave', '{count} waves')),
    ['[1 wave]', '[2 waves, few]', '[5 waves, many]', '[21 wave]']);
  assert.equal(plural(own, 2, '{count} file', '{count} files'), '{2 files}');
  assert.equal(plural(own, 2, '{count} file in', '{count} files in', { place: 'Stash' }), '{2 files in Stash}', 'the fourth argument reaches the interface');
  assert.equal(plural(own, 1, 'Hello', 'Hellos'), '{Hello}', 'a plain translation does not answer a plural call');
  assert.equal(plural(null, 1, '{count} wave', '{count} waves'), '{1 wave}');
});

test("the manifest is shown with the widget's translations and stays untouched itself", () => {
  const manifest = {
    id: 'example.greeting', name: 'Greeting', version: '1.0.0', apiVersion: 1, entry: 'View.qml', allowedSlots: ['sidebar-left'],
    settingsFields: [
      { key: 'name', kind: 'text', label: 'Name', help: 'Who to greet.', group: 'Look' },
      { key: 'tone', kind: 'select', label: 'Tone', options: [{ value: 'loud', label: 'Loud' }, { value: 'calm', label: 'Calm' }] },
    ],
    requires: [{ command: 'figlet', package: 'figlet', optional: true, purpose: 'Look' }, { command: 'cowsay' }],
  };
  const frozen = JSON.stringify(manifest);
  const shown = localizeManifest(manifest, own);
  assert.equal(JSON.stringify(manifest), frozen);
  assert.equal(shown.name, '[Greeting]');
  assert.deepEqual(shown.settingsFields[0], { key: 'name', kind: 'text', label: '[Name]', help: '[Who to greet.]', group: '[Look]' });
  assert.deepEqual(shown.settingsFields[1], { key: 'tone', kind: 'select', label: 'Tone', options: [{ value: 'loud', label: '[Loud]' }, { value: 'calm', label: 'Calm' }] },
    'text the catalog lacks stays English for the interface catalog');
  assert.deepEqual(shown.requires, [{ command: 'figlet', package: 'figlet', optional: true, purpose: '[Look]' }, { command: 'cowsay' }],
    "a required program's purpose is translated, its names are not");
  assert.equal(shown.id, manifest.id);
  assert.equal(validateManifest(shown).ok, true);
  for (const none of [null, emptyCatalog, { messages: {} }]) assert.equal(localizeManifest(manifest, none), manifest);
  assert.equal(localizeManifest(null, own), null);
});

test('the hosts hand each external widget its own catalog', () => {
  const read = name => repoFile(`quickshell/${name}`);
  const registry = read('services/Plugins.qml');
  assert.match(registry, /Catalogs\.catalogPath\(external\.baseUrl, registry\.language\)/);
  assert.match(registry, /const own = builtin \? null : widgetCatalogs\[baseUrl\] \|\| null;/, 'built-in widgets use the interface catalogs');
  assert.match(registry, /manifest: Catalogs\.localizeManifest\(manifest, own\), source: manifest/);
  const facade = read('plugins/WidgetServices.qml');
  assert.match(facade, /Catalogs\.widgetText\(catalog \? catalog\(\) : null, name, \[first, second, third, fourth\], direct\)/);
  assert.match(read('plugins/PluginHost.qml'), /\(\) => host\.entry \? host\.entry\.catalog \|\| null : null\)/);
  assert.match(read('plugins/PlacementController.qml'), /wrapper\.services\.plugins\.catalog\[wrapper\.moduleId\]/);
});

// The example in the API package is what an author copies, so it has to stay valid and complete.
const exampleRoot = 'packages/widget-api/v1/examples/greeting/';
const manifest = JSON.parse(repoFile(exampleRoot + 'manifest.json'));
const view = repoFile(exampleRoot + 'View.qml');

test('the example widget satisfies the runtime contract and uses only documented services', () => {
  assert.equal(validateManifest(manifest, { requirePentads: true }).ok, true);
  for (const slot of manifest.allowedSlots) assert.equal(validateManifest(manifest, { slot }).ok, true, slot);
  assert.deepEqual(validateSettings(manifest, {}), { ok: true, settings: manifest.defaults });
  for (const prop of ['instanceId', 'context', 'settings', 'services', 'controller'])
    assert.match(view, new RegExp(`required property (?:var|string) ${prop}\\b`), prop);
  const used = new Set([...view.matchAll(/\bservices\.([A-Za-z]\w*)/g)].map(match => match[1]));
  assert.deepEqual([...used].sort(), ['plural', 'text']);
  assert.deepEqual([...used].filter(member => !externalServices.includes(member)), []);
  assert.doesNotMatch(view, /import ["']\.\.?\//, 'an external widget imports qs.* modules, never paths into Pentad');
  assert.match(view, /^import qs\.components$/m);
});

test("the example's catalogs translate exactly the text the example shows", () => {
  const sources = new Set([manifest.name]);
  for (const field of manifest.settingsFields) for (const key of ['label', 'help', 'group']) if (field[key]) sources.add(field[key]);
  for (const match of view.matchAll(/services\.text\("([^"]+)"/g)) sources.add(match[1]);
  const plurals = [...view.matchAll(/services\.plural\([^,]+, "([^"]+)", "([^"]+)"\)/g)].map(match => match[1]);
  assert.ok(sources.size >= 6 && plurals.length === 1);
  const placeholders = value => [...String(value).matchAll(/\{([A-Za-z0-9_]+)\}/g)].map(match => match[1]).sort();
  const files = readdirSync(new URL(`../../${exampleRoot}catalogs/`, import.meta.url)).filter(name => name.endsWith('.json'));
  assert.ok(files.length >= 1);
  for (const file of files) {
    const code = file.slice(0, -5);
    assert.ok(isLanguageCode(code), file);
    const raw = JSON.parse(repoFile(`${exampleRoot}catalogs/${file}`));
    assert.ok(Object.hasOwn(pluralRules, raw.plural), `${file}: plural rule`);
    assert.notEqual(parseCatalog(code, JSON.stringify(raw)), emptyCatalog);
    assert.deepEqual(Object.keys(raw.messages).sort(), [...sources, ...plurals].sort(), `${file} has every message and nothing else`);
    for (const [source, value] of Object.entries(raw.messages)) {
      if (plurals.includes(source)) {
        assert.equal(typeof value, 'object', source);
        assert.ok(typeof value.other === 'string' && value.other, `${file}: ${source} needs "other"`);
      } else {
        assert.equal(typeof value, 'string', source);
        assert.deepEqual(placeholders(value), placeholders(source), `${file}: ${source}`);
      }
    }
  }
});

test('the guide teaches the example: same manifest, documented services only', () => {
  const guide = repoFile('docs/development/create-a-widget.md');
  const blocks = language => [...guide.matchAll(new RegExp('```' + language + '\\n([\\s\\S]*?)\\n```', 'g'))].map(match => match[1]);
  const first = JSON.parse(blocks('json')[0]);
  for (const key of Object.keys(first)) assert.deepEqual(first[key], manifest[key], key);
  assert.equal(validateManifest(first, { requirePentads: true }).ok, true);
  const settings = JSON.parse('{' + blocks('json')[1] + '}');
  assert.deepEqual(settings, { defaults: manifest.defaults, settingsFields: manifest.settingsFields });
  const qml = blocks('qml').join('\n');
  const used = new Set([...qml.matchAll(/\bservices\.([A-Za-z]\w*)/g)].map(match => match[1]));
  assert.ok(used.has('text') && used.has('plural'));
  assert.deepEqual([...used].filter(member => !externalServices.includes(member)), []);
  for (const line of blocks('qml').slice(1).join('\n').split('\n').filter(Boolean)) assert.ok(view.includes(line.replace(/^text: /, '').trim()), line);
  const catalog = JSON.parse(blocks('json')[2]);
  const [sample] = readdirSync(new URL(`../../${exampleRoot}catalogs/`, import.meta.url)).filter(name => name.endsWith('.json')).sort();
  const shipped = JSON.parse(repoFile(`${exampleRoot}catalogs/${sample}`));
  for (const [source, value] of Object.entries(catalog.messages)) assert.deepEqual(value, shipped.messages[source], source);
  assert.match(guide, /\]\(\.\.\/\.\.\/packages\/widget-api\/v1\/examples\/greeting\/\)/);
});
