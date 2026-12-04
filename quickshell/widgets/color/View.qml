import QtQuick
import Quickshell.Io
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools
import '../../logic/text-tools.mjs' as TextTools

// Transform tool: a colour on top, the swatch on the stage with the colour written in the chosen
// notation, the notations on the dial. It converts as you type; the action bar copies the value
// or picks a colour from the screen.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    property var controller: null
    property string mode: root.services.toolWorkspace.draftFor('pentad.color#mode') || 'oklch'
    property string message: ''
    property bool canAppendInput: false
    readonly property var modes: [
        { id: 'hex', label: 'Hex', symbol: 'tools/tag' },
        { id: 'rgb', label: 'RGB', symbol: 'tools/palette' },
        { id: 'hsl', label: 'HSL', symbol: 'tools/tune' },
        { id: 'oklch', label: 'OKLCH', symbol: 'colorize' }
    ]
    readonly property string typed: source.text.trim()
    readonly property var parsed: typed ? TextTools.parseColor(typed) : null
    readonly property var formats: parsed && parsed.ok ? TextTools.formatColor(parsed.value) : null
    readonly property string result: formats ? formats[mode] : ''
    readonly property string fromLabel: (modes.find(item => item.id === TextTools.colorFormat(typed)) || {}).label || ''
    readonly property string toLabel: (modes.find(item => item.id === mode) || {}).label || ''
    // Of the palette's two inks, the one that reads on the swatch.
    readonly property color ink: formats ? Theme.inkOn(formats.hex.substring(0, 7)) : Theme.tokens.text
    implicitWidth: 330
    implicitHeight: content.implicitHeight
    function acceptInput(items, choice) {
        if (!Array.isArray(items) || items.some(item => typeof item.value !== 'string')) return false;
        if (source.text && !choice) return false;
        const next = items.map(item => item.value).join(' ').trim();
        if (Tools.utf8Length(next) > 4096) { message = 'Input is limited to 4 KiB.'; return false; }
        source.text = next;
        return true;
    }
    function pick(id) {
        mode = id;
        root.services.toolWorkspace.setDraft('pentad.color#mode', id);
    }
    function copyResult() { clipboard.text = root.result; clipboard.selectAll(); clipboard.copy(); clipboard.deselect(); }
    TextInput { id: clipboard; visible: false; readOnly: true }
    Process {
        id: picker
        command: ['hyprpicker', '-f', 'hex']
        stdout: StdioCollector { }
        onExited: function(code) {
            const value = String(picker.stdout.text || '').trim();
            if (code === 0 && value) source.text = value;
            else if (code !== 0) root.message = root.services.text('The colour picker could not start (hyprpicker).');
        }
    }
    Column {
        id: content
        width: root.width; spacing: Metrics.space3
        PentadTextField {
            id: source; objectName: 'color-tool-source'; width: parent.width
            placeholderText: '#12abef, rgb(), hsl() or oklch()'
            Component.onCompleted: text = root.services.toolWorkspace.draftFor('pentad.color')
            error: !!root.parsed && !root.parsed.ok
            onTextChanged: { root.services.toolWorkspace.setDraft('pentad.color', text); root.message = ''; }
        }
        PentadStage {
            id: stage; objectName: 'color-tool-stage'; width: parent.width
            before: root.formats ? root.fromLabel : ''
            after: root.formats ? root.toLabel : ''
            ContinuousSurface {
                objectName: 'color-tool-swatch'
                anchors.fill: parent
                visible: root.formats !== null
                extent: Metrics.radiusCard
                fill: root.formats ? root.formats.css : 'transparent'
            }
            Column {
                visible: root.formats !== null
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Metrics.space4 }
                spacing: Metrics.space1
                PentadText {
                    width: parent.width
                    text: root.typed
                    role: 'caption'; color: Qt.alpha(root.ink, 0.62)
                    wrapMode: Text.NoWrap; elide: Text.ElideRight
                }
                TextEdit {
                    id: value; objectName: 'color-tool-result'
                    width: parent.width
                    text: root.result
                    readOnly: true; selectByMouse: true
                    wrapMode: TextEdit.WrapAnywhere
                    color: root.ink
                    selectionColor: Qt.alpha(root.ink, 0.3); selectedTextColor: root.ink
                    font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textTitle
                    font.features: ({ tnum: 1 })
                    Accessible.role: Accessible.StaticText
                    Accessible.name: text
                }
            }
            PentadText {
                objectName: 'color-tool-message'
                visible: root.formats === null
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Metrics.space4 }
                horizontalAlignment: Text.AlignHCenter
                text: root.message || (root.parsed && !root.parsed.ok ? root.services.text(root.parsed.reason)
                    : root.services.text('Type a colour or pick one from the screen.'))
                role: 'caption'
                color: root.message || (root.parsed && !root.parsed.ok) ? Theme.tokens.error : Theme.tokens.textMuted
                wrapMode: Text.Wrap
            }
        }
        PentadDial {
            objectName: 'color-tool-dial'; width: parent.width
            accessibleName: root.services.text('Notation')
            modes: root.modes
            current: root.mode
            onPicked: function(id) { root.pick(id); }
        }
        PentadActionBar {
            objectName: 'color-tool-actions'; width: parent.width
            actions: [
                { id: 'copy', symbol: 'screenshot/content-copy', name: root.services.text('Copy'), enabled: !!root.result },
                { id: 'pick', symbol: 'colorize', name: root.services.text('Pick from screen'), enabled: !picker.running }
            ]
            onActivated: function(id) {
                if (id === 'copy') root.copyResult();
                else if (id === 'pick') picker.running = true;
            }
        }
    }
}
