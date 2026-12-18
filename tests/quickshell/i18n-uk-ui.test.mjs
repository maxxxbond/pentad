import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { parseCatalog, translator } from '../../quickshell/logic/i18n.mjs';
import { findAction, runLabel } from '../../quickshell/logic/file-tools.mjs';
import { shortAgo } from '../../quickshell/logic/activity-feed.mjs';
import { feedbackFor } from '../../quickshell/logic/tool-feedback.mjs';
import { privacyHint } from '../../quickshell/logic/privacy.mjs';

const uk = translator(parseCatalog('uk', readFileSync(new URL('../../quickshell/catalogs/uk.json', import.meta.url), 'utf8')));

test('the Ukrainian journal, privacy and capture states do not fall back to English', () => {
  assert.equal(uk.text('Ask Pentad or find a tool…'), 'Запитайте Pentad або знайдіть інструмент…');
  assert.equal(shortAgo(120000, uk.text), '2 хв');
  assert.equal(privacyHint({ camera: { active: true, apps: [{ label: 'OBS' }] } }, uk.text), 'Камера: OBS');
  assert.equal(feedbackFor('record', { ok: false, reason: 'no-screen' }, uk.text, uk.plural).title, 'Немає екрана для захоплення');
  const results = count => uk.plural(count, '{count} result', '{count} results');
  assert.deepEqual([1, 2, 5, 21].map(results), ['1 результат', '2 результати', '5 результатів', '21 результат']);
});

test('file tool labels keep English defaults and distinguish Ukrainian actions by role', () => {
  const extract = findAction('pentad.archive', 'archive.extract');
  assert.equal(runLabel(extract, 3), 'Extract 3 files');
  assert.equal(runLabel(extract, 3, uk.text), 'Розпакувати · файлів: 3');
  assert.equal(runLabel(findAction('pentad.pdf', 'pdf.extract'), 1, uk.text), 'Витягти сторінки');
  assert.equal(uk.text('PDF documents (*.pdf *.PDF)'), 'Документи PDF (*.pdf *.PDF)');
});
