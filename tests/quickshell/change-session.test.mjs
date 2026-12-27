import test from 'node:test';
import assert from 'node:assert/strict';
import { recordSave, sessionPlan, parseChanges, markUndone, changesDefaults } from '../../quickshell/logic/change-journal.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';

const meta = (n, session = 'visit-a') => ({ source: 'settings', session, sessionOrdinal: n, sessionLabel: 'Appearance' });
function history() {
  const before = defaults.theme;
  const first = { ...before, accent: '#123456' };
  const after = { ...first, accent: '#234567' };
  const a = recordSave(changesDefaults, 'theme', before, first, meta(1), 1000);
  const b = recordSave(a.journal, 'theme', first, after, meta(2), 1001);
  return { before, first, after, journal: b.journal, ids: [a.entry.id, b.entry.id] };
}
test('settings visits have explicit source and identity; no timing-based grouping', () => {
  const { journal, ids, after } = history();
  assert.equal(journal.entries.length, 2);
  assert.deepEqual(parseChanges(journal).entries.map(e => e.sessionOrdinal), [1,2]);
  const stored = parseDocument('changes', JSON.stringify(journal));
  assert.equal(stored.ok, true);
  assert.deepEqual(stored.value, journal);
  const c = recordSave(journal, 'theme', after, {...after, accent:'#345678'}, meta(1,'visit-b'), 1002);
  assert.notEqual(c.entry.session, journal.entries[1].session);
  const d = recordSave(c.journal, 'theme', after, {...after, accent:'#456789'}, {...meta(2), source:'assistant'}, 1003);
  assert.equal(d.entry.session, undefined);
  const e = recordSave(d.journal, 'theme', after, {...after, accent:'#56789a'}, null, 1004);
  assert.equal(e.entry.session, undefined);
  assert.equal(sessionPlan(journal, [ids[1]], 'visit-a', {theme:after}).ok, false);
});
test('session reverses exact same-key saves in journal order and preserves independent fields', () => {
  const {journal,ids,before,first,after} = history();
  const current = {...after, reducedMotion:true};
  const later = recordSave(journal,'theme',after,current,null,5000);
  const plan = sessionPlan(later.journal,ids,'visit-a',{theme:current});
  assert.equal(plan.ok,true);
  assert.deepEqual(plan.steps.map(s=>s.id),ids.slice().reverse());
  assert.deepEqual(plan.steps[0].after,{...first,reducedMotion:true});
  assert.deepEqual(plan.steps[1].after,{...before,reducedMotion:true});
});
test('an intervening unrelated session or coalesced net-zero edit to the target key blocks rollback', () => {
  const {journal,ids,after} = history();
  const changed = {...after,accent:'#345678'};
  const a = recordSave(journal,'theme',after,changed,null,2000);
  const b = recordSave(a.journal,'theme',changed,after,null,2001);
  assert.equal(b.journal.entries.length,3);
  assert.equal(sessionPlan(b.journal,ids,'visit-a',{theme:after}).reason,'conflict');
  assert.equal(sessionPlan(journal,ids,'visit-a',{theme:changed}).reason,'conflict');
});
test('unknown, partial, missing, oversized or undone entries fail closed', () => {
  const {journal,ids,after} = history();
  const docs = {theme:after};
  assert.equal(sessionPlan(journal,ids.concat('missing'),'visit-a',docs).ok,false);
  assert.equal(sessionPlan(journal,ids,'visit-a',{}).ok,false);
  assert.equal(sessionPlan(markUndone(journal,[ids[1]],2000),ids,'visit-a',docs).ok,false);
  assert.equal(sessionPlan({...journal,entries:journal.entries.slice(1)},ids.slice(1),'visit-a',docs).ok,false);
  const a=recordSave(changesDefaults,'theme',{a:'x'},{a:'x'.repeat(70000)},meta(1),1);
  assert.equal(sessionPlan(a.journal,[a.entry.id],'visit-a',{theme:{a:'x'.repeat(70000)}}).ok,false);
});
