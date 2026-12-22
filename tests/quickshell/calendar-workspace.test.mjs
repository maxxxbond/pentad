import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { dayKey, parseDayKey } from '../../quickshell/logic/organizer.mjs';
import { weekDates, plusDays, plusMonths, filtered, sources, agendaGroups, positioned, inputFrom, draftFrom, identity } from '../../quickshell/logic/calendar-workspace.mjs';

const day = parseDayKey('2026-12-21');
const d = (title, start, end, extra = {}) => ({title, start, end, allDay:true, sourceId:'holidays', ...extra});
const at = (hours, minutes = 0, date = 21) => new Date(2026, 11, date, hours, minutes).toISOString();
const t = (title, start, end, extra) => d(title, start, end, {allDay:false, sourceId:'team', ...extra});

test('locale week starts, month ends and years use civil dates', () => {
  assert.deepEqual(weekDates(day, 1).map(dayKey).slice(0, 2), ['2026-12-21', '2026-12-22']);
  assert.equal(dayKey(weekDates(day, 6)[6]), '2026-12-25');
  assert.equal(dayKey(plusMonths(parseDayKey('2028-01-31'), 1)), '2028-02-29');
  assert.equal(dayKey(plusMonths(parseDayKey('2026-12-31'), 1)), '2027-01-31');
});

test('hide sources by ID and search notes as well as titles, with one on-device calendar', () => {
  const events = [d('Off', '2026-12-21', '2026-12-22', {note:'Planning'}), t('Planning', at(10), at(11))];
  assert.deepEqual(filtered(events, ['holidays'], ' PLAN '), [events[1]]);
  assert.equal(filtered(events, [], 'plan').length, 2);
  assert.deepEqual(sources([{id:'team',label:'Work'}, {id:'pentad-local'}], events, 'On device').map(s=>s.id), ['pentad-local','team','holidays']);
});

test('agenda lists crossing midnight or month bounds once, never includes exclusive ends', () => {
  const events = [d('Before', '2026-12-17','2026-12-21'), d('Week off','2026-12-19','2026-12-26'),
    t('Night',at(23),at(1,0,22)),d('Next','2026-12-28','2026-12-29')];
  const groups = agendaGroups(events, weekDates(day, 1));
  assert.deepEqual(groups.map(g => [dayKey(g.date), g.rows.map(r => r.title)]), [['2026-12-21',['Week off','Night']]]);
  assert.deepEqual(agendaGroups(events,[plusDays(day,1)])[0].rows.map(e=>e.title), ['Week off','Night']);
});

test('overlap chains split into independent lanes, preserve selection and unique occurrence keys', () => {
  const a = t('A', at(9), at(11)), b = t('B', at(10), at(12)), c = t('C', at(11,30), at(12,30)), solo = t('C', at(13), at(14));
  const result = positioned([a,b,c,solo],day,30,b);
  assert.deepEqual(result.map(e => [e.column,e.columns]), [[0,2],[1,2],[0,2],[0,1]]);
  assert.deepEqual(result.map(e=>e.offset), [0,0.28,0,0]);
  assert.ok(result[1].fraction > result[0].fraction);
  assert.notEqual(identity(c),identity(solo));
});

test('night events clip to each occupied day; a minimum hit area never crosses the 24h grid', () => {
  const events = [t('Late',at(23,56),at(0,8,22)), d('Holiday','2026-12-21','2026-12-22')];
  const [first] = positioned(events,day,30), [second] = positioned(events,plusDays(day,1),30);
  assert.deepEqual([first.startMinute,first.endMinute,second.startMinute,second.endMinute],[1410,1440,0,30]);
});

test('all-day form exposes inclusive last day and round-trips the exclusive stored end', () => {
  const record = d('Break','2026-12-24','2026-12-27',{uid:'e',repeat:'weekly',note:'Hi',reminderMinutes:0});
  const f = draftFrom(day,record);
  assert.deepEqual([f.startDay,f.endDay],['2026-12-24','2026-12-26']);
  assert.deepEqual(inputFrom(f).value,{uid:'e',title:'Break',start:record.start,end:record.end,allDay:true,note:'Hi',repeat:'weekly',reminderMinutes:0});
});

test('invalid days, missing title and reversed times never get passed to Organizer', () => {
  const f = {...draftFrom(day,null),title:' Test '};
  assert.equal(inputFrom({...f,title:' '}).error,'title');
  assert.equal(inputFrom({...f,startDay:'2026-02-30'}).error,'date');
  assert.equal(inputFrom({...f,endTime:'24:00'}).error,'date');
  assert.equal(inputFrom({...f,endTime:'08:00'}).error,'order');
  assert.equal(inputFrom(f).value.title,'Test');
});

test('local editing does not move fold-hour instants, and a nonexistent DST wall time is rejected', () => {
  const moduleUrl = new URL('../../quickshell/logic/calendar-workspace.mjs', import.meta.url).href;
  const r = spawnSync(process.execPath,['--input-type=module','-e',`
    import {draftFrom,inputFrom,localTimestamp} from ${JSON.stringify(moduleUrl)};
    import assert from 'node:assert/strict';
    const record = {uid:'x',allDay:false,title:'Fold',start:'2026-10-25T02:25:00+01:00',end:'2026-10-25T02:55:00+01:00'};
    assert.equal(new Date(record.start).getTimezoneOffset(), -60);
    assert.equal(inputFrom(draftFrom(new Date(), record)).value.start, '2026-10-25T01:25:00.000Z');
    assert.equal(localTimestamp('2026-03-29','02:15'),null);
  `],{env:{...process.env,TZ:'Europe/Berlin'},encoding:'utf8'});
  assert.equal(r.status,0,r.stderr);
});
