import QtQuick
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools
import '../../logic/text-tools.mjs' as TextTools

// Transform tool: the text on top, the converted text on the stage, the cases on the dial.
// It converts as you type and as the dial turns, so the action bar has no primary.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    property var controller: null
    property string mode: root.services.toolWorkspace.draftFor('pentad.text-case#mode') || 'camel'
    property string message: ''
    property bool canAppendInput: true
    readonly property var modes: [
        { id: 'lower', label: 'lower', symbol: 'tools/lowercase' },
        { id: 'upper', label: 'UPPER', symbol: 'tools/uppercase' },
        { id: 'title', label: 'Title Case', symbol: 'tools/title' },
        { id: 'sentence', label: 'Sentence case', symbol: 'tools/short-text' },
        { id: 'camel', label: 'camelCase', symbol: 'tools/data-object' },
        { id: 'pascal', label: 'PascalCase', symbol: 'tools/code' },
        { id: 'snake', label: 'snake_case', symbol: 'tools/space-bar' },
        { id: 'kebab', label: 'kebab-case', symbol: 'tools/remove' },
        { id: 'constant', label: 'CONSTANT_CASE', symbol: 'tools/keyboard-capslock' },
        { id: 'slug', label: 'slug', symbol: 'tools/link' }
    ]
    readonly property bool tooLarge: Tools.utf8Length(source.text) > 262144
    readonly property var converted: !source.text || tooLarge ? null : TextTools.convertCase(mode, source.text)
    readonly property string result: converted && converted.ok ? converted.value : ''
    readonly property var stats: TextTools.textStats(source.text)
    readonly property var resultItem: ({ kind: 'text', mimeType: 'text/plain', value: root.result, compatibleTypes: ['text/plain'] })
    readonly property var resultTargets: root.services.toolWorkspace.resultTargets([root.resultItem], root.services.plugins.catalog, root.context.outputId, 'pentad.text-case')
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
    function pick(id) {
        mode = id;
        root.services.toolWorkspace.setDraft('pentad.text-case#mode', id);
    }
    function count(value, one, other) { return root.services.plural(value, one, other); }
    Column {
        id: content
        width: root.width; spacing: Metrics.space3
        PentadTextArea {
            id: source; objectName: 'text-case-tool-source'; width: parent.width
            placeholderText: root.services.text('Text to convert')
            Component.onCompleted: text = root.services.toolWorkspace.draftFor('pentad.text-case')
            error: root.tooLarge
            onTextChanged: { root.services.toolWorkspace.setDraft('pentad.text-case', text); root.message = ''; }
        }
        PentadTextStage {
            id: stage; objectName: 'text-case-tool-stage'; width: parent.width
            sourceText: source.text
            resultText: root.result
            hint: root.services.text('Type or drop text, then turn the dial.')
            problem: root.tooLarge ? root.services.text('Input is limited to 256 KiB.')
                : root.message || (root.converted && !root.converted.ok ? root.converted.reason : '')
            before: source.text ? root.count(root.stats.words, '{count} word', '{count} words') + ' · ' + root.count(root.stats.characters, '{count} character', '{count} characters') : ''
            after: root.result ? (root.modes.find(item => item.id === root.mode) || {}).label || '' : ''
        }
        PentadDial {
            objectName: 'text-case-tool-dial'; width: parent.width
            accessibleName: root.services.text('Case')
            modes: root.modes
            current: root.mode
            onPicked: function(id) { root.pick(id); }
        }
        PentadActionBar {
            objectName: 'text-case-tool-actions'; width: parent.width
            actions: [
                { id: 'copy', symbol: 'screenshot/content-copy', name: root.services.text('Copy'), enabled: !!root.result },
                { id: 'handoff', symbol: 'tools/input', name: root.services.text('Use in another tool'), enabled: !!root.result && root.resultTargets.length > 0 }
            ]
            onActivated: function(id) {
                if (id === 'copy') { stage.resultEdit.selectAll(); stage.resultEdit.copy(); stage.resultEdit.deselect(); }
                else if (id === 'handoff') root.services.toolWorkspace.offerResult([root.resultItem], root.services.plugins.catalog, root.services.plugins.revision, root.context.outputId, 'pentad.text-case');
            }
        }
    }
}
