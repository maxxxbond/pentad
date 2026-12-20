import assert from 'node:assert/strict';
import test from 'node:test';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import {
  FRAME, KINDS, LABELS, SNAP, TEMPLATES, TEXT_MAX, anyOn, applyTemplate, cleanText, fitKey, fromBrand, itemOf, marksOf, pictureBox,
  place, template, validMarks, withItem, withText,
} from '../../quickshell/logic/video-marks.mjs';
import { defaults, parseDocument } from '../../quickshell/logic/config.mjs';
import { findAction, optionShown, requestFor } from '../../quickshell/logic/file-tools.mjs';

const helper = fileURLToPath(new URL('../../tools/pentad_clip_brand.py', import.meta.url));

test('every template holds each mark once for both fits, and the helper draws from the same ones', () => {
  for (const name of TEMPLATES) {
    const marks = template(name);
    assert.ok(validMarks(marks), name);
    for (const fit of ['crop', 'whole']) assert.deepEqual(marks[fit].map(item => item.id), [...KINDS]);
  }
  for (const kind of KINDS) assert.equal(typeof LABELS[kind], 'string');
  const run = spawnSync('python3', ['-I', helper, 'templates'], { encoding: 'utf8' });
  assert.equal(run.status, 0, run.stderr);
  const theirs = JSON.parse(run.stdout);
  for (const name of TEMPLATES) assert.deepEqual(theirs[name], template(name), `${name} matches tools/pentad_clip_brand.py`);
});

test('the looks chosen before keep their marks: the stamp, the film edge, and the caption alone', () => {
  const on = (marks, fit) => marks[fit].filter(item => item.on).map(item => item.id);
  assert.deepEqual(on(fromBrand('hallmark'), 'whole'), ['logo', 'stamp', 'moment', 'caption']);
  assert.deepEqual(on(fromBrand('edge'), 'crop'), ['logo', 'caption', 'strip']);
  assert.deepEqual(on(fromBrand('off'), 'whole'), ['caption']);
  assert.deepEqual(fromBrand(undefined), template('stamp'));
  // Over a whole picture the header stands on it and the footer hangs under it.
  assert.equal(itemOf(fromBrand('hallmark'), 'blur', 'logo').stick, 'above');
  assert.equal(itemOf(fromBrand('hallmark'), 'whole', 'caption').stick, 'below');
  assert.equal(itemOf(fromBrand('hallmark'), 'crop', 'caption').stick, '');
});

test('the settings document keeps a layout, and an older one gets the layout its brand stands for', () => {
  assert.deepEqual(defaults.interface.videoMarks, template('stamp'));
  assert.deepEqual(parseDocument('interface', '{}').value.videoMarks, template('stamp'));
  assert.deepEqual(parseDocument('interface', '{"replayBrand":"edge"}').value.videoMarks, template('edge'));
  assert.deepEqual(parseDocument('interface', '{"replayBrand":"off"}').value.videoMarks, template('none'));
  const own = withText(withItem(template('stamp'), 'crop', 'date', { on: true, size: 'l' }), '@player');
  const saved = parseDocument('interface', JSON.stringify({ replayBrand: 'off', videoMarks: own }));
  assert.equal(saved.ok, true);
  assert.deepEqual(saved.value.videoMarks, own, 'a saved layout wins over the older choice');
  const broken = template('stamp');
  broken.whole[0].x = 1.5;
  assert.equal(parseDocument('interface', JSON.stringify({ videoMarks: broken })).ok, false);
  assert.equal(parseDocument('interface', JSON.stringify({ videoMarks: { version: 2 } })).ok, false);
  assert.deepEqual(marksOf({ replayBrand: 'edge', videoMarks: broken }), template('edge'));
});

test('a layout is refused when a mark is missing, doubled or out of the frame', () => {
  const marks = template('stamp');
  assert.ok(validMarks(marks));
  assert.equal(validMarks(Object.assign({}, marks, { crop: marks.crop.slice(1) })), false);
  assert.equal(validMarks(Object.assign({}, marks, { crop: marks.crop.slice(1).concat([marks.crop[1]]) })), false);
  assert.equal(validMarks(Object.assign({}, marks, { text: 'x'.repeat(TEXT_MAX + 1) })), false);
  for (const change of [{ size: 'xl' }, { align: 'middle' }, { valign: 'up' }, { stick: 'on' }, { on: 'yes' }, { y: -0.1 }])
    assert.equal(validMarks(Object.assign({}, marks, { whole: [Object.assign({}, marks.whole[0], change)].concat(marks.whole.slice(1)) })),
      false, JSON.stringify(change));
});

test('changes touch one mark of one fit, ignore wrong values and keep the person\'s words', () => {
  const marks = template('stamp');
  const bigger = withItem(marks, 'blur', 'logo', { size: 'l', on: false, unknown: 1 });
  assert.equal(itemOf(bigger, 'whole', 'logo').size, 'l');
  assert.equal(itemOf(bigger, 'whole', 'logo').on, false);
  assert.deepEqual(bigger.crop, marks.crop, 'the cropped fit has its own places');
  assert.deepEqual(withItem(marks, 'crop', 'logo', { size: 'huge' }), marks);
  assert.equal(withText(marks, '  my\nname  ').text, 'my name');
  assert.equal(cleanText('x'.repeat(80)).length, TEXT_MAX);
  assert.equal(applyTemplate(withText(marks, 'me'), 'edge').text, 'me');
  assert.equal(anyOn(template('none'), 'crop'), true);
  assert.equal(anyOn(withItem(template('none'), 'crop', 'caption', { on: false }), 'crop'), false);
  assert.equal(fitKey('blur'), 'whole');
  assert.equal(fitKey('crop'), 'crop');
});

test('a dropped mark settles on the margins, the middle, the free area and a whole picture\'s edges', () => {
  const whole = pictureBox('blur', 1920, 1080);
  assert.deepEqual(whole, { top: 656, height: 608 });
  assert.deepEqual(pictureBox('crop', 1920, 1080), { top: 0, height: 1920 });
  assert.deepEqual(pictureBox('blur', 1080, 2340), { top: 0, height: 1920 });
  const near = (value, px) => Math.abs(value * (px === 'x' ? FRAME.width : FRAME.height));
  // Near the left margin and right above the picture: it stands on the picture.
  const header = place({ x: FRAME.margin + SNAP - 4, y: whole.top - FRAME.gap - 60 + 10, width: 200, height: 60 }, whole);
  assert.deepEqual([header.align, header.x, header.stick], ['left', Math.round(FRAME.margin / FRAME.width * 10000) / 10000, 'above']);
  // Near the right margin and just under the picture: it hangs under it.
  const footer = place({ x: FRAME.width - FRAME.margin - 300 + 20, y: whole.top + whole.height + FRAME.gap + 12, width: 300, height: 40 }, whole);
  assert.deepEqual([footer.align, footer.valign, footer.stick], ['right', 'top', 'below']);
  // Centred and at the top of the free area.
  const top = place({ x: 540 - 100 + 15, y: FRAME.safeTop + 20, width: 200, height: 30 }, whole);
  assert.deepEqual([top.align, top.x, top.valign, Math.round(near(top.y, 'y')), top.stick], ['center', 0.5, 'top', FRAME.safeTop, '']);
  // Nowhere special: kept where it was let go, anchored by its nearer edge.
  const free = place({ x: 700, y: 1450, width: 100, height: 20 }, { top: 0, height: FRAME.height });
  assert.deepEqual([free.align, free.valign, free.stick], ['right', 'bottom', '']);
  assert.equal(Math.round(near(free.x, 'x')), 800);
  // A cropped picture has no edge to stand on, and a mark dragged off the frame comes back in.
  assert.equal(place({ x: 60, y: 600, width: 100, height: 40 }, { top: 0, height: FRAME.height }).stick, '');
  const off = place({ x: -500, y: 5000, width: 100, height: 40 }, whole);
  assert.ok(off.x >= 0 && off.x <= 1 && off.y >= 0 && off.y <= 1);
});

test('the media tool asks for marks and a caption, and sends the caption only while marks are on', () => {
  const vertical = findAction('pentad.media', 'media.vertical');
  const ids = vertical.options.map(option => option.id);
  assert.deepEqual(ids, ['fit', 'marks', 'title', 'start', 'end']);
  const title = vertical.options.find(option => option.id === 'title');
  assert.equal(optionShown(title, { marks: 'on' }), true);
  assert.equal(optionShown(title, { marks: 'off' }), false);
  assert.equal(optionShown(vertical.options[0], {}), true);
  const items = [{ uri: 'file:///v/a.mp4' }];
  assert.deepEqual(requestFor(vertical, items, { fit: 'blur', marks: 'on', title: ' Ace ' }).options, { fit: 'blur', marks: 'on', title: 'Ace' });
  assert.deepEqual(requestFor(vertical, items, { fit: 'crop', marks: 'off', title: 'Ace' }).options, { fit: 'crop', marks: 'off' });
});
