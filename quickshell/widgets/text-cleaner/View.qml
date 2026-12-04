import QtQuick
import QtQuick.Controls.Basic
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
    readonly property var resultTargets: Tools.compatibleTools(Tools.toolEntries(root.services.plugins.catalog), [root.resultItem]).map(entry => entry.manifest.id)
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
        TextArea {
            id: source
            objectName: 'text-cleaner-source'
            width: parent.width
            height: 88
            wrapMode: TextEdit.Wrap
            placeholderText: root.services.text('Paste or drop text')
            text: root.services.toolWorkspace.draftFor('pentad.text-cleaner')
            color: Theme.tokens.text
            placeholderTextColor: Theme.tokens.textMuted
            font.family: Theme.tokens.fontFamily
            font.pixelSize: Metrics.textBody
            onTextChanged: {
                root.services.toolWorkspace.setDraft('pentad.text-cleaner', text);
                root.clean();
            }
            background: Rectangle {
                color: Theme.tokens.surfaceRaised
                radius: Metrics.radiusSmall
            }
        }
        // The stage: the text already cleaned, and how much was cut.
        PentadStage {
            id: stage
            objectName: 'text-cleaner-stage'
            width: parent.width
            before: root.result ? root.characters(source.text) : ''
            after: !root.result ? '' : root.result === source.text ? root.services.text('Already clean') : root.characters(root.result)
            Flickable {
                id: page
                visible: !!root.result
                x: Metrics.space4
                y: Metrics.space3
                width: stage.width - 2 * Metrics.space4
                height: stage.contentHeight - Metrics.space3
                contentHeight: output.height + Metrics.space2
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    id: output
                    objectName: 'text-cleaner-output'
                    width: page.width
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    text: root.result
                    color: Theme.tokens.text
                    selectionColor: Qt.alpha(Theme.tokens.accent, 0.35)
                    selectedTextColor: Theme.tokens.textStrong
                    font.family: Theme.tokens.fontFamily
                    font.pixelSize: Metrics.textBody
                }
            }
            Column {
                visible: !root.result
                anchors.centerIn: parent
                spacing: Metrics.space2
                PentadIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    source: Qt.resolvedUrl('../../assets/icons/material/media/format-align-left-symbolic.svg')
                    pixelSize: Metrics.menuIcon
                    color: Theme.tokens.textMuted
                }
                PentadText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.services.text('The clean text appears as you type')
                    role: 'caption'
                    color: Theme.tokens.textMuted
                }
            }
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
                    root.services.toolWorkspace.receive([root.resultItem], root.resultTargets, '');
            }
        }
    }
}
