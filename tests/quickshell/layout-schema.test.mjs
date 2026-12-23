import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import Ajv from 'ajv';
import { defaults, parseDocument, slots } from '../../quickshell/logic/config.mjs';
import { backgrounds, cardSizes, frameLimits, sizesByKind, zoneIds } from '../../quickshell/logic/pentads.mjs';

const schema = JSON.parse(readFileSync(new URL('../../packages/layout/v1/layout.schema.json', import.meta.url), 'utf8'));
const steps = limit => Array.from({ length: (limit.max - limit.min) / limit.step + 1 }, (_, i) => limit.min + i * limit.step);
const parse = patch => parseDocument('layout', JSON.stringify(Object.assign({}, defaults.layout, patch)));

test('the default layout passes the schema', () => {
  const validate = new Ajv({ allErrors: true }).compile(schema);
  assert.equal(validate(JSON.parse(JSON.stringify(defaults.layout))), true, JSON.stringify(validate.errors));
});

test('the schema names the same sections, slots, sizes and frame values as the shell', () => {
  const { placement, settings, zone } = schema.definitions;
  assert.deepEqual(zone.enum, [...zoneIds]);
  assert.deepEqual(placement.properties.slot.enum, [...slots, 'left', 'right'], 'old layouts may still say left or right');
  assert.deepEqual(settings.properties._bg.enum, [...backgrounds]);
  assert.deepEqual(settings.properties._margin.enum, steps(frameLimits.margin));
  assert.deepEqual(settings.properties._padding.enum, steps(frameLimits.padding));
  const order = settings.patternProperties['^_order_(left-menu|left|center|right|right-menu)$'];
  assert.deepEqual([order.minimum, order.maximum], [frameLimits.position.min, frameLimits.position.max]);
  assert.deepEqual(settings.patternProperties['^_size_(left-menu|right-menu)$'].enum, [...sizesByKind.menu]);
  assert.deepEqual(settings.patternProperties['^_size_(left|right)$'].enum, [...sizesByKind.bar]);
  assert.deepEqual(settings.patternProperties['^_size_center$'].enum, [...sizesByKind.bar, ...cardSizes]);
});

test('every choice the schema offers is one the shell reads, and a wrong one fails in both', () => {
  for (const key of ['clockLayout', 'clockFormat', 'clockDate', 'trayIcons']) {
    for (const value of schema.properties[key].enum) assert.equal(parse({ [key]: value }).ok, true, `${key}=${value}`);
    assert.equal(parse({ [key]: 'nonsense' }).ok, false, `${key} refuses nonsense`);
  }
  for (const key of ['barHeight', 'clockSize', 'workspaceCount']) {
    const { minimum, maximum } = schema.properties[key];
    assert.equal(parse({ [key]: minimum }).ok, true, `${key}=${minimum}`);
    assert.equal(parse({ [key]: maximum }).ok, true, `${key}=${maximum}`);
    assert.equal(parse({ [key]: maximum + 1 }).ok, false, `${key} above its maximum`);
  }
});
