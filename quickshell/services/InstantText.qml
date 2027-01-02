pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../logic/instant-text.mjs" as Model
import "../logic/result-text.mjs" as ResultText

// Text tools on the selection, from a hotkey (logic/instant-text.mjs): reads the primary selection,
// or the clipboard when nothing is selected, puts the result on the clipboard and tells the island
// through Desktop.toolFinished('instant-text', ...). Translation runs through FileTools (it needs
// the network); the island shows it working meanwhile.
QtObject {
    id: root
    property var desktop: null
    property var fileTools: null
    property var i18n: null
    property var writeText: null
    property bool preview: false
    property bool safeMode: false
    readonly property bool enabled: !preview && !safeMode
    property string kind: ''
    property string label: ''
    property bool triedClipboard: false
    property string translateRequest: ''
    property int copySerial: 0
    property int pendingCopy: 0
    onEnabledChanged: if (!enabled) pendingCopy = 0

    function run(kind, label) {
        if (!enabled || reader.running || translateRequest || pendingCopy)
            return false;
        root.kind = kind;
        root.label = label || '';
        root.triedClipboard = false;
        reader.command = ['wl-paste', '--primary', '--no-newline'];
        reader.running = true;
        return true;
    }

    function finish(result) {
        if (desktop)
            desktop.toolFinished('instant-text', result);
    }

    function handle(text) {
        if (kind === 'translate') {
            const check = Model.transform('clean', text, Date.now());
            if (!check.ok) {
                finish({
                    ok: false,
                    reason: 'instant',
                    message: check.reason
                });
                return;
            }
            if (!fileTools) {
                finish({
                    ok: false,
                    reason: 'missing-tool'
                });
                return;
            }
            if (desktop)
                desktop.toolWorking = 'text-translate';
            const language = i18n && i18n.language ? String(i18n.language) : 'en';
            translateRequest = fileTools.run('text.translate', [], {
                target: language
            }, text, 60000);
            return;
        }
        const result = Model.transform(kind, text, Date.now());
        if (!result.ok) {
            finish({
                ok: false,
                reason: 'instant',
                message: result.reason
            });
            return;
        }
        copy(result.value, result.title);
    }

    function copy(value, title) {
        if (!enabled || pendingCopy)
            return false;
        const token = ++copySerial;
        pendingCopy = token;
        const done = reply => {
            if (root.pendingCopy !== token)
                return;
            root.pendingCopy = 0;
            if (!root.enabled)
                return;
            root.finish(reply && reply.ok === true ? {
                ok: true, title: title, detail: Model.preview(value)
            } : {
                ok: false, reason: 'instant', message: 'Could not copy. Try again.'
            });
        };
        let started = false;
        try { started = typeof writeText === 'function' && typeof value === 'string' && !!value && writeText(value, done); }
        catch (error) { }
        if (!started)
            done({ ok: false });
        return started;
    }

    property Process reader: Process {
        stdout: StdioCollector {
            id: readOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            if (!root.enabled) return;
            const text = code === 0 ? String(readOut.text || '') : '';
            if (!text.trim() && !root.triedClipboard) {
                root.triedClipboard = true;
                root.reader.command = ['wl-paste', '--no-newline'];
                root.reader.running = true;
                return;
            }
            root.handle(text);
        }
    }

    property Timer deadline: Timer {
        interval: 3000
        running: root.reader.running
        onTriggered: if (root.reader.running)
            root.reader.signal(9)
    }

    property Connections translations: Connections {
        target: root.fileTools
        function onJobFinished(requestId, result) {
            if (requestId !== root.translateRequest)
                return;
            root.translateRequest = '';
            if (root.desktop && root.desktop.toolWorking === 'text-translate')
                root.desktop.toolWorking = '';
            if (!root.enabled)
                return;
            if (result && result.ok && result.text && ResultText.completeResultText(result)) {
                root.copy(result.text, 'Translation copied');
            } else
                root.finish({
                    ok: false,
                    reason: result && result.reason === 'missing-tool' ? 'missing-tool' : 'failed'
                });
        }
    }

    Component.onDestruction: {
        if (root.reader.running)
            root.reader.signal(9);
        if (root.translateRequest && root.fileTools)
            root.fileTools.cancel(root.translateRequest);
    }
}
