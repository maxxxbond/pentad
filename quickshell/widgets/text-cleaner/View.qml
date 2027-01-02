import QtQuick
import qs.components
import qs.theme
import "../../logic/tool-catalog.mjs" as Tools

Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    property var controller: null
    property string result: ''
    property string message: ''
    property bool canAppendInput: true
    readonly property var resultItem: ({
            kind: 'text',
            mimeType: 'text/plain',
            value: root.result,
            compatibleTypes: ['text/plain']
        })
    readonly property var resultTargets: root.services.toolWorkspace.resultTargets([root.resultItem], root.services.plugins.catalog, root.context.outputId, 'pentad.text-cleaner')
    implicitWidth: 330
    implicitHeight: content.implicitHeight
    function acceptInput(items, choice) {
        const merged = Tools.mergeTextInput(source.text, items, choice, 65536);
        if (!merged.ok) {
            if (merged.reason === 'too-large')
                root.message = root.services.text('Combined input is limited to 64 KiB.');
            return false;
        }
        source.text = merged.value;
        root.message = '';
        return true;
    }
    // The result follows the input as it is typed; there is no run button.
    function clean() {
        if (Tools.utf8Length(source.text) > 65536) {
            root.result = '';
            root.message = root.services.text('Input is limited to 64 KiB.');
            return;
        }
        root.result = source.text.trim() ? Tools.cleanText(source.text) : '';
        root.message = '';
    }
    Component.onCompleted: clean()
    function characters(text) {
        return typeof root.services.plural === 'function' ? root.services.plural(text.length, '{count} character', '{count} characters') : root.services.text(text.length === 1 ? '{count} character' : '{count} characters', {
            count: text.length
        });
    }
    TextEdit {
        id: clipboard
        visible: false
        readOnly: true
    }
    Column {
        id: content
        width: root.width
        spacing: Metrics.space3
        PentadTextArea {
            id: source
            objectName: 'text-cleaner-source'
            width: parent.width
            placeholderText: root.services.text('Paste or drop text')
            Component.onCompleted: text = root.services.toolWorkspace.draftFor('pentad.text-cleaner')
            onTextChanged: {
                root.services.toolWorkspace.setDraft('pentad.text-cleaner', text);
                root.clean();
            }
        }
        // The stage: the text already cleaned, and how much was cut.
        PentadTextStage {
            id: stage
            objectName: 'text-cleaner-stage'
            width: parent.width
            resultText: root.result
            hint: root.services.text('The clean text appears as you type.')
            before: root.result ? root.characters(source.text) : ''
            after: !root.result ? '' : root.result === source.text ? root.services.text('Already clean') : root.characters(root.result)
        }
        PentadText {
            visible: !!root.message
            width: parent.width
            text: root.message
            role: 'caption'
            color: Theme.tokens.error
            wrapMode: Text.Wrap
        }
        // Live: the text is cleaned as it is typed, so there is no primary, only what to do with it.
        PentadActionBar {
            objectName: 'text-cleaner-actions'
            width: parent.width
            actions: [
                {
                    id: 'replace',
                    symbol: 'tools/swap-horiz',
                    name: root.services.text('Replace input'),
                    enabled: !!root.result && root.result !== source.text
                },
                {
                    id: 'copy',
                    symbol: 'screenshot/content-copy',
                    name: root.services.text('Copy'),
                    enabled: !!root.result
                },
                {
                    id: 'handoff',
                    symbol: 'tools/input',
                    name: root.services.text('Use in another tool'),
                    enabled: !!root.result && root.resultTargets.length > 0
                }
            ]
            onActivated: function (id) {
                if (id === 'replace')
                    source.text = root.result;
                else if (id === 'copy') {
                    clipboard.text = root.result;
                    clipboard.selectAll();
                    clipboard.copy();
                    clipboard.deselect();
                } else if (id === 'handoff')
                    root.services.toolWorkspace.offerResult([root.resultItem], root.services.plugins.catalog, root.services.plugins.revision, root.context.outputId, 'pentad.text-cleaner');
            }
        }
    }
}
