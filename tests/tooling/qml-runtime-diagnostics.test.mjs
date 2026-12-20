import assert from 'node:assert/strict';
import test from 'node:test';
import { qmlRuntimeErrors } from '../../scripts/test-quickshell.mjs';
import { assessScenarioReport } from '../../scripts/verify-quickshell.mjs';
import { classifyRuntimeErrors } from './hardware-readonly.mjs';

const assignment = 'WARN scene: QML QQuickItem at @components/AttachedPopover.qml[369:17]: Unable to assign [undefined] to "x"';
const benign = 'QML warning: optional fixture fallback was unavailable';
const qtAssignment = 'file:///fixtures/components/AttachedPopover.qml:369:17: QML QQuickItem: Unable to assign [undefined] to double';
const typedAssignment = 'Unable to assign [undefined] to int';
const diagnostics = [assignment, qtAssignment, typedAssignment];
const captured = (...lines) => ['Configuration Loaded', ...lines, benign].join('\r\n');
const passingReport = { status: 'pass', checks: [{ name: 'native assertion', passed: true }] };

test('fixture runner retains the source and property of a failed undefined assignment', () => {
  assert.deepEqual(qmlRuntimeErrors(captured(...diagnostics)), diagnostics);
});

test('scenario report cannot pass with a failed undefined assignment in its output', () => {
  for (const diagnostic of diagnostics)
    assert.equal(assessScenarioReport(passingReport, captured(diagnostic)).status, 'fail', diagnostic);
});

test('hardware probe classifies failed undefined assignments without retaining source text', () => {
  for (const diagnostic of diagnostics)
    assert.deepEqual(classifyRuntimeErrors(captured(diagnostic)), ['qml-binding-or-signal-error'], diagnostic);
});

test('ordinary optional fallback warnings remain benign for all three runners', () => {
  assert.deepEqual(qmlRuntimeErrors(benign), []);
  assert.equal(assessScenarioReport(passingReport, benign).status, 'pass');
  assert.deepEqual(classifyRuntimeErrors(benign), []);
});

const diagnosticVariants = [
  '  ' + assignment,
  'file:///fixtures/probe.qml:6:5: Unable to assign [undefined] to QObject*',
  'file:///fixtures/probe.qml:7:5: Unable to assign [undefined] to int',
  'qrc:/fixtures/probe.qml:8:5: Unable to assign [undefined] to QString',
  'qrc:/fixtures/probe.qml:9:5: Unable to assign [undefined] to QQmlListProperty<QObject>',
];
for (const diagnostic of diagnosticVariants) {
  test('all three runners recognize ' + diagnostic, () => {
    const log = captured(diagnostic);
    const actual = [qmlRuntimeErrors(log), assessScenarioReport(passingReport, log).status, classifyRuntimeErrors(log)];
    assert.deepEqual(actual, [[diagnostic], 'fail', ['qml-binding-or-signal-error']]);
  });
}

const notDiagnostics = [
  ['an informational quotation', 'INFO qml: Expected message: ' + typedAssignment],
  ['a passing fixture result', 'INFO qml: PENTAD_TEST ' + JSON.stringify({
    status: 'pass', checks: [{ name: 'expected output', passed: true, detail: assignment }],
  })],
  ['a truncated target', assignment.replace('"x"', '"')],
  ['an incomplete template type', diagnosticVariants.at(-1).slice(0, -1)],
];
for (const [label, log] of notDiagnostics) {
  test(label + ' is not a QML diagnostic', () => {
    const actual = [qmlRuntimeErrors(log), assessScenarioReport(passingReport, log).status, classifyRuntimeErrors(log)];
    assert.deepEqual(actual, [[], 'pass', []]);
  });
}
