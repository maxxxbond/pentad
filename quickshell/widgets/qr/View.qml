import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Quickshell.Io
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
    property string message: ''
    property string svg: ''
    // The last finished code, kept on the stage while the next one is made, and the text it encodes.
    property string shownSvg: ''
    property string madeFrom: ''
    property string shownFrom: ''
    property bool startedOnce: false
    property bool running: false
    property bool cancelRequested: false
    // A newer text arrived while a run was going: run again once it stops.
    property bool again: false
    property bool canAppendInput: true
    property string exportPath: ''
    property bool exporting: false
    property bool exportCancelled: false
    implicitWidth: 330
    implicitHeight: content.implicitHeight
    function acceptInput(items, choice) {
        if (!Array.isArray(items) || items.some(item => typeof item.value !== 'string'))
            return false;
        const incoming = items.map(item => item.value).join('\n');
        if (source.text && !choice)
            return false;
        const next = choice === 'append' && source.text ? source.text + incoming : incoming;
        if (Tools.utf8Length(next) > 4096) {
            message = 'Combined input is limited to 4 KiB.';
            return false;
        }
        source.text = next;
        message = '';
        return true;
    }
    function generate() {
        if (!source.text.trim()) {
            message = 'Enter text or a URL first.';
            return;
        }
        if (Tools.utf8Length(source.text) > 4096) {
            message = 'QR input is limited to 4 KiB.';
            return;
        }
        madeFrom = source.text;
        message = '';
        svg = '';
        startedOnce = false;
        cancelRequested = false;
        process.stdinEnabled = true;
        running = true;
        process.running = true;
    }
    function cancel() {
        if (process.running) {
            cancelRequested = true;
            process.signal(15);
            message = 'Cancelling…';
        }
    }
    Process {
        id: process
        command: ['qrencode', '-t', 'SVG', '-o', '-']
        stdinEnabled: true
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onStarted: {
            root.startedOnce = true;
            write(source.text);
            stdinEnabled = false;
        }
        onRunningChanged: if (!running && !root.startedOnce) {
            root.running = false;
            root.message = 'QR generation is unavailable: qrencode could not start.';
        }
        onExited: function (code, status) {
            root.running = false;
            if (root.again) {
                root.again = false;
                root.generate();
                return;
            }
            if (root.cancelRequested)
                root.message = 'Generation cancelled.';
            else if (code !== 0 || status !== 0)
                root.message = root.startedOnce ? 'QR generation failed.' : 'QR generation is unavailable: qrencode could not start.';
            else
                root.complete();
        }
    }
    Process {
        id: exportProcess
        command: ['qrencode', '-t', 'SVG', '-o', root.exportPath]
        stdinEnabled: true
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onStarted: {
            root.exporting = true;
            write(source.text);
            stdinEnabled = false;
        }
        onRunningChanged: if (!running && root.exporting) {
            root.exporting = false;
            root.message = 'Could not start QR export.';
        }
        onExited: function (code, status) {
            root.exporting = false;
            root.message = root.exportCancelled ? 'QR export cancelled.' : code === 0 && status === 0 ? 'QR SVG saved.' : 'Could not save the QR SVG.';
        }
    }
    FileDialog {
        id: saveDialog
        title: 'Save QR code as SVG'
        fileMode: FileDialog.SaveFile
        nameFilters: ['SVG image (*.svg)']
        onAccepted: {
            const uri = String(selectedFile);
            if (!uri.startsWith('file:///') || uri.indexOf('?') >= 0 || uri.indexOf('#') >= 0) {
                root.message = 'Choose a local file path.';
                return;
            }
            root.exportPath = decodeURIComponent(uri.replace(/^file:\/\//, ''));
            root.exportCancelled = false;
            root.exporting = true;
            exportProcess.stdinEnabled = true;
            exportProcess.running = true;
        }
    }
    function complete() {
        if (!startedOnce)
            return;
        const output = process.stdout.text || '';
        if (output.length > 262144 || !/<svg\b/.test(output)) {
            message = 'QR generator returned invalid or oversized SVG.';
            return;
        }
        svg = output;
        shownSvg = output;
        shownFrom = madeFrom;
        message = '';
    }
    // The code follows the text as it is typed, a moment after the last key.
    Timer {
        id: settle
        interval: 300
        onTriggered: {
            if (!source.text.trim()) {
                root.svg = '';
                root.shownSvg = '';
                root.shownFrom = '';
                root.message = '';
                return;
            }
            if (source.text === root.madeFrom && (root.svg || root.running))
                return;
            if (process.running) {
                root.again = true;
                process.signal(15);
                return;
            }
            root.generate();
        }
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
            width: parent.width
            height: 88
            wrapMode: TextEdit.Wrap
            placeholderText: root.services.text('Text or a link')
            text: root.services.toolWorkspace.draftFor('pentad.qr')
            color: Theme.tokens.text
            placeholderTextColor: Theme.tokens.textMuted
            font.family: Theme.tokens.fontFamily
            font.pixelSize: Metrics.textBody
            onTextChanged: {
                root.services.toolWorkspace.setDraft('pentad.qr', text);
                settle.restart();
            }
            background: Rectangle {
                color: Theme.tokens.surfaceRaised
                radius: Metrics.radiusSmall
            }
        }
        // The stage: the code itself, on its own white quiet zone so any camera reads it.
        PentadStage {
            id: stage
            objectName: 'qr-stage'
            width: parent.width
            before: root.shownSvg && source.text === root.shownFrom ? (Tools.classifyText(source.text).kind === 'url' ? root.services.text('Link') : root.services.text('Text')) : ''
            after: root.shownSvg && source.text === root.shownFrom && root.modules ? root.services.text('QR · {size} × {size}', {
                size: root.modules
            }) : ''
            ContinuousSurface {
                objectName: 'qr-code'
                Accessible.role: Accessible.Graphic
                Accessible.name: root.services.text('QR code')
                visible: !!root.shownSvg
                // A code that no longer matches the text stays faint until the new one is ready.
                opacity: source.text === root.shownFrom ? 1 : 0.32
                readonly property real side: Math.min(stage.width - 2 * Metrics.space4, stage.contentHeight - 2 * Metrics.space3)
                width: side
                height: side
                x: (stage.width - side) / 2
                y: (stage.contentHeight + Metrics.space2 - side) / 2
                extent: Metrics.radiusMedium
                fill: Theme.tokens.textStrong
                Image {
                    anchors.fill: parent
                    source: root.shownSvg ? 'data:image/svg+xml,' + encodeURIComponent(root.shownSvg) : ''
                    sourceSize: Qt.size(Math.ceil(parent.width * 2), Math.ceil(parent.height * 2))
                    fillMode: Image.PreserveAspectFit
                    smooth: false
                    cache: false
                }
            }
            Column {
                visible: !root.shownSvg
                anchors.centerIn: parent
                spacing: Metrics.space2
                PentadIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    source: Qt.resolvedUrl('../../assets/icons/material/tools/qr-code-2-symbolic.svg')
                    pixelSize: Metrics.menuIcon
                    color: Theme.tokens.textMuted
                }
                PentadText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.running ? root.services.text('Making the code…') : root.services.text('The code appears as you type')
                    role: 'caption'
                    color: Theme.tokens.textMuted
                }
            }
        }
        PentadText {
            objectName: 'qr-message'
            visible: !!root.message
            width: parent.width
            text: root.message
            role: 'caption'
            wrapMode: Text.Wrap
            color: root.message.indexOf('unavailable') >= 0 || root.message.indexOf('failed') >= 0 || root.message.indexOf('invalid') >= 0 || root.message.indexOf('limited') >= 0 ? Theme.tokens.error : Theme.tokens.textMuted
        }
        PentadActionBar {
            objectName: 'qr-actions'
            width: parent.width
            primaryText: root.exporting ? root.services.text('Cancel save') : root.services.text('Save SVG')
            primaryEnabled: !!root.svg
            actions: [
                {
                    id: 'copy',
                    symbol: 'screenshot/content-copy',
                    name: root.services.text('Copy SVG'),
                    enabled: !!root.svg
                },
                {
                    id: 'handoff',
                    symbol: 'tools/input',
                    name: root.services.text('Use in another tool'),
                    enabled: !!root.svg && root.resultTargets.length > 0
                }
            ]
            onPrimaryClicked: {
                if (root.exporting) {
                    root.exportCancelled = true;
                    exportProcess.signal(15);
                } else
                    saveDialog.open();
            }
            onActivated: function (id) {
                if (id === 'copy') {
                    clipboard.text = root.svg;
                    clipboard.selectAll();
                    clipboard.copy();
                    clipboard.deselect();
                    root.message = root.services.text('SVG copied.');
                } else if (id === 'handoff')
                    root.services.toolWorkspace.receive([root.resultItem], root.resultTargets, '');
            }
        }
    }
    Component.onCompleted: if (source.text.trim())
        settle.restart()
    readonly property int modules: Tools.qrModules(root.shownSvg)
    readonly property var resultItem: ({
            kind: 'image',
            mimeType: 'image/svg+xml',
            value: root.svg,
            compatibleTypes: ['image/svg+xml']
        })
    readonly property var resultTargets: Tools.compatibleTools(Tools.toolEntries(root.services.plugins.catalog), [root.resultItem]).map(entry => entry.manifest.id)
}
