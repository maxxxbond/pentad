import QtQuick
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
    readonly property string svg: shownRevision === sourceRevision ? shownSvg : ''
    // A code is shown only while it matches the current input revision.
    property string shownSvg: ''
    property string madeFrom: ''
    property int sourceRevision: 0
    property int madeRevision: -1
    property int shownRevision: -1
    property bool startedOnce: false
    property bool running: false
    property bool cancelRequested: false
    // A newer text arrived while a run was going: run again once it stops.
    property bool again: false
    property bool canAppendInput: true
    readonly property int maxBytes: 4096
    property int saveRevision: -1
    property string exportInput: ''
    property string exportPath: ''
    property bool exporting: false
    property bool exportStartedOnce: false
    property bool exportCancelled: false
    implicitWidth: 330
    implicitHeight: content.implicitHeight
    function acceptInput(items, choice) {
        const merged = Tools.mergeTextInput(source.text, items, choice, maxBytes);
        if (!merged.ok) {
            if (merged.reason === 'too-large')
                message = services.text('Combined input is limited to 4 KiB.');
            return false;
        }
        source.text = merged.value;
        message = '';
        return true;
    }
    function sourceChanged() {
        sourceRevision++;
        again = false;
        message = '';
        shownSvg = '';
        services.toolWorkspace.setDraft('pentad.qr', source.text);
        settle.restart();
    }
    function generate() {
        if (!source.text.trim())
            return;
        if (Tools.utf8Length(source.text) > maxBytes) {
            message = services.text('QR input is limited to 4 KiB.');
            return;
        }
        if (running) {
            if (madeRevision !== sourceRevision) {
                again = true;
                if (process.running)
                    process.signal(15);
            }
            return;
        }
        madeFrom = source.text;
        madeRevision = sourceRevision;
        message = '';
        shownRevision = -1;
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
            message = services.text('Cancelling…');
        }
    }
    function finishGeneration(code, status) {
        if (!running)
            return;
        running = false;
        if (again) {
            again = false;
            generate();
            return;
        }
        if (madeRevision !== sourceRevision)
            return;
        if (cancelRequested) {
            message = services.text('Generation cancelled.');
        } else if (code !== 0 || status !== 0) {
            message = startedOnce ? services.text('QR generation failed.') : services.text('QR generation is unavailable: qrencode could not start.');
        } else if (startedOnce) {
            const output = process.stdout.text || '';
            if (output.length > 262144 || !/<svg\b/.test(output)) {
                message = services.text('QR generator returned invalid or oversized SVG.');
                return;
            }
            shownSvg = output;
            shownRevision = madeRevision;
            message = '';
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
            write(root.madeFrom);
            stdinEnabled = false;
        }
        onRunningChanged: if (!running && !root.startedOnce)
            root.finishGeneration(-1, -1)
        onExited: function (code, status) {
            root.finishGeneration(code, status);
        }
    }
    function saveOrCancel() {
        if (exporting) {
            exportCancelled = true;
            exportProcess.signal(15);
        } else if (svg) {
            saveRevision = sourceRevision;
            saveDialog.open();
        }
    }
    function beginExport(uri) {
        const revision = saveRevision;
        saveRevision = -1;
        if (exporting)
            return;
        if (revision !== sourceRevision || !svg) {
            message = services.text('The text changed. Try saving again.');
            return;
        }
        if (!uri.startsWith('file:///') || /[?#]/.test(uri)) {
            message = services.text('Choose a local file path.');
            return;
        }
        try {
            exportPath = decodeURIComponent(uri.slice(7));
        } catch (error) {
            message = services.text('Choose a local file path.');
            return;
        }
        exportInput = madeFrom;
        exportCancelled = false;
        exportStartedOnce = false;
        exporting = true;
        exportProcess.stdinEnabled = true;
        exportProcess.running = true;
    }
    function finishExport(code, status) {
        if (!exporting)
            return;
        exporting = false;
        exportInput = '';
        message = exportCancelled ? services.text('QR export cancelled.') : code === 0 && status === 0 ? services.text('QR SVG saved.') : services.text('Could not save the QR SVG.');
    }
    Process {
        id: exportProcess
        command: ['qrencode', '-t', 'SVG', '-o', root.exportPath]
        stdinEnabled: true
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onStarted: {
            root.exportStartedOnce = true;
            write(root.exportInput);
            stdinEnabled = false;
        }
        onRunningChanged: if (!running && !root.exportStartedOnce)
            root.finishExport(-1, -1)
        onExited: function (code, status) {
            root.finishExport(code, status);
        }
    }
    FileDialog {
        id: saveDialog
        title: 'Save QR code as SVG'
        fileMode: FileDialog.SaveFile
        nameFilters: ['SVG image (*.svg)']
        onAccepted: root.beginExport(String(selectedFile))
        onRejected: root.saveRevision = -1
    }
    // The code follows the text as it is typed, a moment after the last key.
    Timer {
        id: settle
        interval: 300
        onTriggered: {
            if (!root.svg)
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
        PentadTextArea {
            id: source
            objectName: 'qr-source'
            width: parent.width
            placeholderText: root.services.text('Text or a link')
            Component.onCompleted: text = root.services.toolWorkspace.draftFor('pentad.qr')
            onTextChanged: root.sourceChanged()
        }
        // The stage: the code itself, on its own white quiet zone so any camera reads it.
        PentadStage {
            id: stage
            objectName: 'qr-stage'
            width: parent.width
            before: root.svg ? (Tools.classifyText(source.text).kind === 'url' ? root.services.text('Link') : root.services.text('Text')) : ''
            after: root.svg && root.modules ? root.services.text('QR · {size} × {size}', {
                size: root.modules
            }) : ''
            ContinuousSurface {
                objectName: 'qr-code'
                Accessible.role: Accessible.Graphic
                Accessible.name: root.services.text('QR code')
                visible: !!root.svg
                readonly property real side: Math.min(stage.width - 2 * Metrics.space4, stage.contentHeight - 2 * Metrics.space3)
                width: side
                height: side
                x: (stage.width - side) / 2
                y: (stage.contentHeight + Metrics.space2 - side) / 2
                extent: Metrics.radiusMedium
                fill: Theme.tokens.textStrong
                Image {
                    anchors.fill: parent
                    source: root.svg ? 'data:image/svg+xml,' + encodeURIComponent(root.svg) : ''
                    sourceSize: Qt.size(Math.ceil(parent.width * 2), Math.ceil(parent.height * 2))
                    fillMode: Image.PreserveAspectFit
                    smooth: false
                    cache: false
                }
            }
            PentadText {
                objectName: 'qr-empty'
                visible: !root.svg
                anchors {
                    left: parent.left
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                    margins: Metrics.space4
                }
                horizontalAlignment: Text.AlignHCenter
                text: root.running ? root.services.text('Making the code…') : root.services.text('The code appears as you type.')
                role: 'caption'
                color: Theme.tokens.textMuted
                wrapMode: Text.Wrap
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
            primaryEnabled: root.exporting || !!root.svg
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
            onPrimaryClicked: root.saveOrCancel()
            onActivated: function (id) {
                if (!root.svg)
                    return;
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
    readonly property int modules: Tools.qrModules(root.shownSvg)
    readonly property var resultItem: ({
            kind: 'image',
            mimeType: 'image/svg+xml',
            value: root.svg,
            compatibleTypes: ['image/svg+xml']
        })
    readonly property var resultTargets: Tools.compatibleTools(Tools.toolEntries(root.services.plugins.catalog), [root.resultItem]).map(entry => entry.manifest.id)
}
