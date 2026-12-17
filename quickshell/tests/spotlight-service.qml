import QtQuick
import Quickshell
import "../services" as Native
import "../logic/i18n.mjs" as I18nLogic

// The real Spotlight service with its Python helper, bundled emoji data and file search.
ShellRoot {
    id: root
    property var checks: []
    property int phase: 0
    property int waited: 0
    property var helperPid: 0
    function check(name, passed, detail) { checks.push({ name: name, passed: passed === true, detail: detail || '' }); }
    function summary() {
        const first = spotlight.results[0];
        return JSON.stringify({ error: spotlight.error, pending: spotlight.searchPending, count: spotlight.results.length,
            categories: spotlight.results.map(item => item.category).filter((item, index, all) => all.indexOf(item) === index),
            first: first ? { category: first.category, title: first.title } : null });
    }
    property QtObject services: QtObject {
        property bool preview: false
        property bool safeMode: false
        property var hyprland: ({ state: { kind: 'ready', value: { outputs: [], focusedOutputId: '' } } })
        property Native.Compositor compositor: Native.Compositor { preview: true; safeMode: true }
        property QtObject popups: QtObject {
            property string surface: ''
            signal changed()
            signal capturePreparing()
            function close() {}
        }
        property QtObject navigation: QtObject {
            property bool active: false
            function cancel() {}
        }
        property QtObject config: QtObject {
            readonly property string helperPath: Quickshell.env('XDG_CONFIG_HOME') + '/quickshell-fixture/helpers/pentad-files.py'
            readonly property string stateRoot: Quickshell.env('XDG_STATE_HOME') + '/pentad'
            property var documents: ({ interface: { language: 'auto' }, spotlight: { emoji: { languages: ['en'] } }, layout: { barHeight: 40 } })
            signal documentChanged(string name)
        }
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }
    Native.Spotlight { id: spotlight; services: root.services }
    function finish() {
        console.log('PENTAD_TEST ' + JSON.stringify({ status: checks.length > 0 && checks.every(c => c.passed) ? 'pass' : 'fail', checks: checks }));
        Qt.quit();
    }
    // Waits until a predicate holds or about six seconds pass, then runs the phase's checks.
    function settled(ready) { if (!ready && ++waited < 20) return false; waited = 0; return true; }
    Timer {
        id: step
        interval: 300; running: true; repeat: true
        onTriggered: {
            if (root.phase === 0) {
                spotlight.toggle();
                root.check('opens', spotlight.visible);
                spotlight.query = ':fire';
                root.phase = 1;
            } else if (root.phase === 1) {
                if (!root.settled(!spotlight.searchPending && spotlight.results.length > 0)) return;
                const first = spotlight.results[0];
                root.check('emoji-results-arrive', !!first && first.category === 'emoji' && first.preview.content === '🔥', root.summary());
                root.helperPid = spotlight.helper.worker.processId;
                spotlight.query = 'sunset';
                root.phase = 2;
            } else {
                if (!root.settled(spotlight.results.some(item => item.category === 'file'))) return;
                const file = spotlight.results.find(item => item.category === 'file');
                root.check('file-results-arrive', !!file && file.title === 'Sea Sunset.png' && file.subtitle === '~/Pictures', root.summary());
                // Every keystroke above went to the same persistent helper process.
                root.check('one-helper-process-serves-emoji-and-files', root.helperPid > 0
                    && spotlight.helper.worker.processId === root.helperPid, String(root.helperPid));
                step.stop();
                root.finish();
            }
        }
    }
    Timer { interval: 25000; running: true; onTriggered: { root.check('fixture-timeout', false); root.finish(); } }
}
