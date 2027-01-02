import QtQuick
import Quickshell
import qs.theme
import "../shell"

// Actual AppAppearance and Quickshell Process; helper staged by the private runner is inert.
// This does not claim that a real GTK/KDE application adopted any colors.
ShellRoot {
    id: root
    property var checks: []
    property int step: 0
    property int ticks: 0
    property QtObject fixture: QtObject {
        property bool preview: false
        property bool safeMode: false
        readonly property QtObject config: QtObject {
            property var documents: ({ theme: { appThemes: false } })
            property var documentStates: ({ theme: { kind: 'ready' } })
        }
    }
    AppAppearance { id: sync; services: root.fixture }
    function check(name, passed) { checks.push({name, passed: !!passed}); }
    function enabled(value) { fixture.config.documents = ({ theme: { appThemes: value } }); }
    function appearance(mode) { Theme.resolve({ appearance: mode, accent: '#869677', fontFamily: 'Geist', reducedMotion: true }); }
    function finish() {
        console.log('PENTAD_TEST ' + JSON.stringify({ status: checks.every(c => c.passed) ? 'pass' : 'fail', checks }));
        Qt.quit();
    }
    Component.onCompleted: appearance('dark')
    Timer {
        interval: 100; repeat: true; running: true
        onTriggered: {
            if (++root.ticks > 120) {
                root.check('app-sync-fixture-finished-in-budget-' + root.step, false);
                stop(); root.finish(); return;
            }
            if (root.step === 0) {
                root.check('disabled-start-does-not-spawn', sync.syncStatus === 'idle' && sync.syncState.serial === 0 && !sync.currentWorker);
                root.enabled(true);
            } else if (root.step === 1) {
                if (!sync.currentWorker || !sync.currentWorker.startedOnce) return;
                root.check('actual-process-start-is-not-confirmation', sync.confirmedAppearance === '' && sync.syncState.active.appearance === 'dark');
                root.appearance('light');
                root.check('newer-light-awaits-dark-process-not-another-launch', sync.syncState.serial === 1 && sync.syncState.active.appearance === 'dark'
                    && sync.syncState.desired === 'light' && sync.confirmedAppearance === '');
            } else if (root.step === 2) {
                if (sync.syncStatus !== 'confirmed') return;
                root.check('actual-latest-light-only-confirmed', sync.confirmedAppearance === 'light' && sync.syncState.serial === 2 && !sync.currentWorker);
                root.enabled(false);
                root.appearance('dark');
            } else if (root.step === 3) {
                root.check('disabled-change-no-actual-work', sync.syncStatus === 'idle' && sync.syncState.serial === 2 && !sync.currentWorker);
                root.enabled(true);
            } else if (root.step === 4) {
                if (sync.syncStatus !== 'failed') return;
                root.check('actual-missing-schema-is-not-success-or-retry', sync.syncState.reason === 'no-schema' && sync.confirmedAppearance === ''
                    && sync.syncState.serial === 3 && !sync.retryTimer.running);
                root.enabled(false); root.enabled(true);
            } else if (root.step === 5) {
                if (sync.syncStatus !== 'failed') return;
                root.check('actual-refusal-is-not-success-or-retry', sync.syncState.reason === 'refused' && sync.confirmedAppearance === ''
                    && sync.syncState.serial === 4 && !sync.retryTimer.running);
                root.enabled(false); root.enabled(true);
            } else if (root.step === 6) {
                if (!sync.currentWorker || !sync.currentWorker.startedOnce) return;
                root.check('actual-cancel-started-process', sync.syncState.active.appearance === 'dark' && sync.syncState.serial === 5);
                root.enabled(false);
                root.appearance('light');
                root.check('cancelled-epoch-cannot-confirm', sync.confirmedAppearance === '' && sync.syncStatus === 'idle');
            } else if (root.step === 7) {
                if (sync.currentWorker) return;
                root.check('cancel-reaped-no-spawn-while-off', sync.syncState.serial === 5 && sync.syncStatus === 'idle');
                root.enabled(true);
            } else if (root.step === 8) {
                if (sync.syncStatus !== 'confirmed') return;
                root.check('reenabled-process-fresh-light-readback', sync.confirmedAppearance === 'light' && sync.syncState.serial === 6);
                root.fixture.safeMode = true;
                root.appearance('dark');
            } else if (root.step === 9) {
                root.check('safe-mode-no-new-process', sync.syncStatus === 'idle' && sync.syncState.serial === 6 && !sync.currentWorker);
                stop(); root.finish(); return;
            }
            root.step++;
        }
    }
}
