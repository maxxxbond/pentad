import QtQuick
import Quickshell.Io
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools

// Transform tool: YAML or JSON on top, the converted text on the stage, the target format on the
// dial. It converts with yq a moment after you stop typing, so the action bar has no primary.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    property var controller: null
    property string mode: root.services.toolWorkspace.draftFor('pentad.yaml#mode') || 'json'
    property string result: ''
    property string resultMime: 'application/json'
    property string pendingMime: 'application/json'
    property string pendingText: ''
    property int inputRevision: 0
    property int pendingRevision: -1
    property string message: ''
    property bool startedOnce: false
    property bool running: false
    // Input changed while yq was still busy: convert once more when it is done.
    property bool again: false
    property bool canAppendInput: true
    readonly property var modes: [
        { id: 'json', label: 'To JSON', symbol: 'tools/data-object' },
        { id: 'yaml', label: 'To YAML', symbol: 'tools/format-list-bulleted' }
    ]
    readonly property bool tooLarge: Tools.utf8Length(source.text) > 262144
    readonly property var resultItem: ({ kind: 'text', mimeType: root.resultMime, value: root.result, compatibleTypes: [root.resultMime, 'text/plain'] })
    readonly property var resultTargets: root.services.toolWorkspace.resultTargets([root.resultItem], root.services.plugins.catalog, root.context.outputId, 'pentad.yaml')
    implicitWidth: 330
    implicitHeight: content.implicitHeight
    function acceptInput(items, choice) {
        const merged = Tools.mergeTextInput(source.text, items, choice, 262144);
        if (!merged.ok) {
            if (merged.reason === 'too-large') root.message = root.services.text('Combined input is limited to 256 KiB.');
            return false;
        }
        if (source.text === merged.value) {
            if (root.message) root.inputChanged();
        } else {
            root.message = '';
            source.text = merged.value;
        }
        return true;
    }
    function pick(id) {
        if (mode === id) return;
        mode = id;
        root.services.toolWorkspace.setDraft('pentad.yaml#mode', id);
        inputChanged();
    }
    // Invalid immediately: the old output must not be copyable during the debounce.
    function inputChanged() {
        inputRevision++;
        again = false;
        result = ''; message = '';
        settle.restart();
    }
    function convert() {
        if (running) { if (pendingRevision !== inputRevision) again = true; return; }
        result = ''; message = '';
        if (!source.text.trim() || tooLarge) return;
        const toJson = mode === 'json';
        process.command = toJson ? ['yq', '-p', 'yaml', '-o', 'json', '-'] : ['yq', '-p', 'json', '-o', 'yaml', '-'];
        pendingMime = toJson ? 'application/json' : 'text/yaml';
        pendingRevision = inputRevision;
        pendingText = source.text;
        startedOnce = false; again = false;
        process.stdinEnabled = true; running = true; process.running = true;
    }
    function firstLine(text) {
        const line = String(text || '').split('\n').filter(l => l.trim())[0] || '';
        const trimmed = line.trim();
        return trimmed.length > 200 ? trimmed.substring(0, 200) : trimmed;
    }
    Timer { id: settle; interval: 250; onTriggered: root.convert() }
    Component.onCompleted: if (source.text) settle.restart()
    Process {
        id: process
        command: ['yq', '-p', 'yaml', '-o', 'json', '-']
        stdinEnabled: true
        stdout: StdioCollector { }
        stderr: StdioCollector { }
        onStarted: { root.startedOnce = true; write(root.pendingText); stdinEnabled = false; }
        onRunningChanged: if (!running && !root.startedOnce) {
            root.running = false;
            if (root.pendingRevision === root.inputRevision) root.message = 'Conversion is unavailable: yq could not start.';
            else if (root.again) settle.restart();
        }
        onExited: function(code, status) {
            root.running = false;
            if (root.again) { root.convert(); return; }
            if (root.pendingRevision !== root.inputRevision) return;
            if (code !== 0 || status !== 0) {
                root.message = root.startedOnce ? (root.firstLine(process.stderr.text) || 'Conversion failed.') : 'Conversion is unavailable: yq could not start.';
                return;
            }
            const output = process.stdout.text || '';
            if (output.length > 1048576) { root.message = 'Converted output is too large.'; return; }
            root.result = output.replace(/\n$/, '');
            root.resultMime = root.pendingMime;
            root.message = '';
        }
    }
    Column {
        id: content
        width: root.width; spacing: Metrics.space3
        PentadTextArea {
            id: source; objectName: 'yaml-tool-source'; width: parent.width
            placeholderText: root.services.text('Paste or drop YAML or JSON')
            Component.onCompleted: text = root.services.toolWorkspace.draftFor('pentad.yaml')
            error: root.tooLarge || !!root.message
            onTextChanged: { root.services.toolWorkspace.setDraft('pentad.yaml', text); root.inputChanged(); }
        }
        PentadTextStage {
            id: stage; objectName: 'yaml-tool-stage'; width: parent.width
            sourceText: source.text
            resultText: root.result
            hint: root.running ? root.services.text('Converting…') : root.services.text('Paste YAML or JSON to convert it.')
            problem: root.tooLarge ? root.services.text('Input is limited to 256 KiB.') : root.message
            before: root.result ? (root.resultMime === 'application/json' ? 'YAML' : 'JSON') : ''
            after: root.result ? (root.resultMime === 'application/json' ? 'JSON' : 'YAML') : ''
        }
        PentadDial {
            objectName: 'yaml-tool-dial'; width: parent.width
            accessibleName: root.services.text('Convert to')
            modes: root.modes
            current: root.mode
            onPicked: function(id) { root.pick(id); }
        }
        PentadActionBar {
            objectName: 'yaml-tool-actions'; width: parent.width
            actions: [
                { id: 'copy', symbol: 'screenshot/content-copy', name: root.services.text('Copy'), enabled: !!root.result },
                { id: 'handoff', symbol: 'tools/input', name: root.services.text('Use in another tool'), enabled: !!root.result && root.resultTargets.length > 0 }
            ]
            onActivated: function(id) {
                if (id === 'copy') { stage.resultEdit.selectAll(); stage.resultEdit.copy(); stage.resultEdit.deselect(); }
                else if (id === 'handoff') root.services.toolWorkspace.offerResult([root.resultItem], root.services.plugins.catalog, root.services.plugins.revision, root.context.outputId, 'pentad.yaml');
            }
        }
    }
}
