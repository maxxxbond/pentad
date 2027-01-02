import QtQuick
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools
import '../../logic/text-tools.mjs' as TextTools

// Transform tool: the text on top, the encoded or decoded text on the stage, the formats on the
// dial and the direction as one segmented switch. Auto finds the format and turns the dial to it.
// It works as you type, so the action bar has no primary.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    property var controller: null
    property string mode: root.services.toolWorkspace.draftFor('pentad.codec#mode') || 'base64'
    property string direction: root.services.toolWorkspace.draftFor('pentad.codec#direction') || 'encode'
    property string message: ''
    property bool canAppendInput: true
    readonly property var modes: [
        { id: 'url', label: 'URL', symbol: 'tools/link' },
        { id: 'hex', label: 'Hex', symbol: 'tools/tag' },
        { id: 'base64', label: 'Base64', symbol: 'tools/data-array' },
        { id: 'base64url', label: 'Base64URL', symbol: 'tools/add-link' },
        { id: 'jwt', label: 'JWT', symbol: 'tools/key' },
        { id: 'html', label: 'HTML entities', symbol: 'tools/code' }
    ]
    readonly property bool tooLarge: Tools.utf8Length(source.text) > 262144
    readonly property var outcome: {
        if (!source.text || tooLarge) return null;
        if (direction === 'auto') return TextTools.autoDecode(source.text, Date.now());
        return direction === 'decode' ? TextTools.decodeText(mode, source.text, Date.now()) : TextTools.encodeText(mode, source.text);
    }
    readonly property string result: outcome && outcome.ok ? outcome.value : ''
    // Auto shows the format it found on the dial.
    readonly property string shownMode: direction === 'auto' && outcome && outcome.ok ? outcome.mode : mode
    readonly property string modeLabel: (modes.find(item => item.id === shownMode) || {}).label || ''
    readonly property var resultItem: ({ kind: 'text', mimeType: 'text/plain', value: root.result, compatibleTypes: ['text/plain'] })
    readonly property var resultTargets: root.services.toolWorkspace.resultTargets([root.resultItem], root.services.plugins.catalog, root.context.outputId, 'pentad.codec')
    implicitWidth: 330
    implicitHeight: content.implicitHeight
    function acceptInput(items, choice) {
        const merged = Tools.mergeTextInput(source.text, items, choice, 262144);
        if (!merged.ok) {
            if (merged.reason === 'too-large') root.message = root.services.text('Combined input is limited to 256 KiB.');
            return false;
        }
        source.text = merged.value;
        root.message = '';
        return true;
    }
    function setDirection(value) {
        direction = value;
        root.services.toolWorkspace.setDraft('pentad.codec#direction', value);
    }
    function pick(id) {
        mode = id;
        root.services.toolWorkspace.setDraft('pentad.codec#mode', id);
        // Choosing a format by hand ends Auto; a JWT can only be read, never made.
        if (direction === 'auto' || (id === 'jwt' && direction === 'encode')) setDirection('decode');
    }
    Column {
        id: content
        width: root.width; spacing: Metrics.space3
        PentadTextArea {
            id: source; objectName: 'codec-tool-source'; width: parent.width
            placeholderText: root.services.text('Text to encode or decode')
            Component.onCompleted: text = root.services.toolWorkspace.draftFor('pentad.codec')
            error: root.tooLarge
            onTextChanged: { root.services.toolWorkspace.setDraft('pentad.codec', text); root.message = ''; }
        }
        PentadTextStage {
            id: stage; objectName: 'codec-tool-stage'; width: parent.width
            sourceText: source.text
            resultText: root.result
            hint: root.services.text('Type or drop text to encode or decode it.')
            problem: root.tooLarge ? root.services.text('Input is limited to 256 KiB.')
                : root.message || (root.outcome && !root.outcome.ok ? root.services.text(root.outcome.reason) : '')
            before: !root.result ? '' : root.direction === 'encode' ? root.services.text('Text') : root.modeLabel
            after: !root.result ? '' : root.direction === 'encode' ? root.modeLabel : root.services.text('Text')
        }
        PentadDial {
            objectName: 'codec-tool-dial'; width: parent.width
            accessibleName: root.services.text('Format')
            modes: root.modes
            current: root.shownMode
            onPicked: function(id) { root.pick(id); }
        }
        Column {
            width: parent.width; spacing: Metrics.space2
            PentadText { text: root.services.text('Direction'); role: 'caption'; color: Theme.tokens.textMuted }
            PentadSegmented {
                objectName: 'codec-tool-direction'; width: parent.width; fill: Theme.tokens.surfaceRaised
                accessibleName: root.services.text('Direction')
                options: [
                    { value: 'auto', label: root.services.text('Auto') },
                    { value: 'encode', label: root.services.text('Encode') },
                    { value: 'decode', label: root.services.text('Decode') }
                ]
                value: root.direction
                onActivated: function(value) { root.setDirection(value); }
            }
        }
        PentadActionBar {
            objectName: 'codec-tool-actions'; width: parent.width
            actions: [
                { id: 'copy', symbol: 'screenshot/content-copy', name: root.services.text('Copy'), enabled: !!root.result },
                { id: 'handoff', symbol: 'tools/input', name: root.services.text('Use in another tool'), enabled: !!root.result && root.resultTargets.length > 0 }
            ]
            onActivated: function(id) {
                if (id === 'copy') { stage.resultEdit.selectAll(); stage.resultEdit.copy(); stage.resultEdit.deselect(); }
                else if (id === 'handoff') root.services.toolWorkspace.offerResult([root.resultItem], root.services.plugins.catalog, root.services.plugins.revision, root.context.outputId, 'pentad.codec');
            }
        }
    }
}
