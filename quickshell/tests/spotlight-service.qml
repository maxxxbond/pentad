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
            property string output: ''
            function open(name, target) { surface = name; output = target; }
            function afterHostHidden(key, callback) { callback(); }
            signal changed()
            signal capturePreparing()
            function close() {}
        }
        property Native.ToolWorkspace toolWorkspace: Native.ToolWorkspace {}
        property QtObject assistant: QtObject {
            property bool active: true
            property bool loaded: true
            property bool storeReady: true
            property int started: 0
            property int sent: 0
            property string draft: ''
            function start() { started++; return 'new-chat-' + started; }
            function rememberReply(id, words, outside) { draft = words; }
            function forget(id) { return true; }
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
            } else if (root.phase === 2) {
                if (!root.settled(!spotlight.pending && spotlight.results.some(item => item.category === 'file'))) return;
                const file = spotlight.results.find(item => item.category === 'file');
                root.check('file-results-arrive', !!file && file.title === 'Sea Sunset.png' && file.subtitle === '~/Pictures', root.summary());
                // Every keystroke above went to the same persistent helper process.
                root.check('one-helper-process-serves-emoji-and-files', root.helperPid > 0
                    && spotlight.helper.worker.processId === root.helperPid, String(root.helperPid));
                const at = spotlight.results.findIndex(item => item.category === 'file');
                if (at >= 0) {
                    spotlight.selectedIndex = at;
                    spotlight.showActions();
                    root.check('native-action-snapshot', spotlight.page === 'actions' && spotlight.actions.some(row=>row.id==='copy-path'));
                    const oldReceipt = spotlight.armMenuAction(spotlight.actions.find(row=>row.id==='copy-path'));
                    spotlight.setMenuFilter('path');
                    root.check('native-action-query-only-filters-menu', spotlight.query === 'sunset'
                        && spotlight.actions.length === 1 && spotlight.actions[0].id === 'copy-path');
                    root.check('old-pointer-receipt-cannot-execute-after-query', !!oldReceipt && spotlight.invokeMenuAction(oldReceipt) === false);
                    spotlight.setMenuFilter('does-not-match');
                    spotlight.move(1);
                    root.check('empty-action-menu-never-retargets', spotlight.selectedIndex === at && spotlight.actionIndex === -1
                        && spotlight.chooseMenuAction(undefined) === false);
                    spotlight.back();
                    root.check('native-action-query-clears-on-back', spotlight.menuFilterText === '' && spotlight.page === 'results');
                }
                spotlight.query = 'kind:image name:"Sea Sunset"';
                root.phase = 3;
            } else if (root.phase === 3) {
                if (!root.settled(!spotlight.searchPending && spotlight.results.length > 0)) return;
                root.check('advanced-filter-real-helper', spotlight.results.length === 1 && spotlight.results[0].title === 'Sea Sunset.png', root.summary());
                spotlight.query = 'kind:pdf';
                root.phase = 4;
            } else if (root.phase === 4) {
                if (!root.settled(!spotlight.searchPending)) return;
                root.check('local-no-results-no-web-or-assistant', spotlight.results.length === 0, root.summary());
                spotlight.query = 'kind:';
                root.phase = 5;
            } else if (root.phase === 5) {
                if (!root.settled(!spotlight.searchPending && spotlight.results.length > 0)) return;
                root.check('filter-suggestions-exclusively-local', spotlight.results.every(item => item.category === 'filter'), root.summary());
                const item = spotlight.results.findIndex(item => item.title === 'kind:image');
                root.check('select-filter-autofills', item >= 0 && spotlight.activate(item) && spotlight.query === 'kind:image');
                root.phase = 55;
                spotlight.requestGuideFolders(folders => {
                    root.check('real-local-folder-choices', folders.includes('Pictures') && folders.every(name => !name.startsWith('.')));
                    spotlight.query = 'ask: How do I set a timer?';
                    root.phase = 6;
                });
            } else if (root.phase === 6) {
                if (!root.settled(!spotlight.searchPending && spotlight.results.length > 0)) return;
                root.check('assistant-not-invoked-on-typing', root.services.assistant.started === 0 && root.services.assistant.sent === 0);
                root.check('assistant-row-only', spotlight.results.length === 1 && spotlight.results[0].category === 'assistant', root.summary());
                if (Quickshell.screens.length > 0) {
                    const output = Quickshell.screens[0].name;
                    spotlight.outputName = output;
                    root.check('assistant-draft-explicitly-opened', spotlight.activate(0)
                        && root.services.assistant.started === 1 && root.services.assistant.sent === 0
                        && root.services.assistant.draft === 'How do I set a timer?'
                        && root.services.popups.surface === 'left'
                        && root.services.toolWorkspace.takeAssistantThread(output) === 'new-chat-1');
                }
                step.stop();
                root.finish();
            }
        }
    }
    Timer { interval: 25000; running: true; onTriggered: { root.check('fixture-timeout', false); root.finish(); } }
}
