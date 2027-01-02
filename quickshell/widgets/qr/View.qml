import QtQuick
import QtQuick.Dialogs
import Quickshell.Io
import qs.components
import qs.theme
import "../../logic/tool-catalog.mjs" as Tools
import "../../logic/file-tools.mjs" as Files
import "../../logic/local-file-uri.mjs" as LocalFile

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
    property string themeId: 'manual'
    property var qrThemes: [{ id: 'manual', label: 'Manual' }]
    property string toolsState: 'idle'
    property bool discoveryStarted: false
    property string styleId: 'classic'
    property string customForeground: Tools.qrStyles[1].foreground
    property string customBackground: Tools.qrStyles[0].background
    property string madeForeground: ''
    property string madeBackground: ''
    property string shapeId: 'square'
    property string madeShape: 'square'
    property string frameId: 'none'
    property string madeFrame: 'none'
    property string eyeId: 'square'
    property string gradientColor: ''
    property string eyeOuterColor: ''
    property string eyeCenterColor: ''
    property string madeEye: 'square'
    property string madeGradient: ''
    property string madeEyeOuter: ''
    property string madeEyeCenter: ''
    property int pngScale: 8
    property int saveScaleChoice: 8
    property var cachedMatrix: null
    property string generationInput: ''
    property string saveFormat: 'PNG'
    property string saveChoice: 'PNG'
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
    property bool saveHandoff: false
    property var exportHandoff: null
    property var readHandoff: null
    property string handoffRequest: ''
    readonly property bool canHandoff: handoffAvailable() && Files.qrExportTargets(services.plugins?.catalog, saveFormat).length > 0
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
    function invalidateCode() {
        cancelHandoffRead();
        sourceRevision++;
        again = false;
        message = '';
        shownSvg = '';
        settle.restart();
    }
    function sourceChanged() {
        cachedMatrix = null;
        services.toolWorkspace.setDraft('pentad.qr', source.text);
        invalidateCode();
    }
    function pickTheme(value) {
        if (themeId === value)
            return;
        const theme = qrThemes.find(item => item.id === value);
        if (!theme)
            return;
        themeId = value;
        if (value === 'manual')
            return; // Keep the current design available for editing.
        styleId = 'custom';
        customForeground = theme.foreground;
        customBackground = theme.background;
        gradientColor = theme.gradient;
        eyeOuterColor = theme.eyeOuter;
        eyeCenterColor = theme.eyeCenter;
        shapeId = theme.shape;
        frameId = theme.frame;
        eyeId = theme.eye;
        invalidateCode();
    }
    function pickEye(value) {
        if (eyeId === value || !Tools.qrEyes.some(eye => eye.id === value))
            return;
        eyeId = value;
        invalidateCode();
    }
    function setAccentColors(gradient, outer, center) {
        if (gradientColor === gradient && eyeOuterColor === outer && eyeCenterColor === center)
            return;
        gradientColor = gradient;
        eyeOuterColor = outer;
        eyeCenterColor = center;
        invalidateCode();
    }
    function pickStyle(value) {
        if (styleId === value || !Tools.qrStyles.some(style => style.id === value))
            return;
        styleId = value;
        invalidateCode();
    }
    function pickShape(value) {
        if (shapeId === value || !Tools.qrShapes.some(shape => shape.id === value))
            return;
        shapeId = value;
        invalidateCode();
    }
    function pickFrame(value) {
        if (frameId === value || !Tools.qrFrames.some(frame => frame.id === value))
            return;
        frameId = value;
        invalidateCode();
    }
    function setCustomColors(foreground, background) {
        if (customForeground === foreground && customBackground === background)
            return;
        customForeground = foreground;
        customBackground = background;
        if (styleId === 'custom')
            invalidateCode();
    }
    function discoverTools() {
        if (toolsState === 'checking' || discovery.running)
            return;
        toolsState = 'checking';
        discoveryStarted = false;
        discoveryDeadline.restart();
        discovery.running = true;
    }
    function finishDiscovery(code, status) {
        if (toolsState !== 'checking')
            return;
        discoveryDeadline.stop();
        const themes = discoveryStarted && code === 0 && status === 0 ? Tools.qrCatalogResult(discovery.stdout.text || '') : null;
        if (!themes) {
            toolsState = 'unavailable';
            message = services.text('QR generation unavailable. Install compatible Pentad Tools and retry.');
            return;
        }
        qrThemes = themes;
        themeId = 'manual';
        toolsState = 'ready';
        message = '';
        generate();
    }
    function generate() {
        if (!source.text.trim())
            return;
        if (Tools.utf8Length(source.text) > maxBytes) {
            message = services.text('QR input is limited to 4 KiB.');
            return;
        }
        if (toolsState === 'idle') {
            discoverTools();
            return;
        }
        if (toolsState === 'checking')
            return;
        if (toolsState !== 'ready') {
            message = services.text('QR generation unavailable. Install compatible Pentad Tools and retry.');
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
        const palette = Tools.qrAppearance(styleId, customForeground, customBackground, gradientColor, eyeOuterColor, eyeCenterColor);
        if (!palette) {
            message = services.text('Choose dark QR colours and a light background with strong contrast (hex RGB).');
            return;
        }
        madeForeground = palette.foreground;
        madeBackground = palette.background;
        madeFrom = source.text;
        madeShape = shapeId;
        madeFrame = frameId;
        madeEye = eyeId;
        madeGradient = palette.gradient;
        madeEyeOuter = palette.eyeOuter;
        madeEyeCenter = palette.eyeCenter;
        generationInput = JSON.stringify({ operation: 'preview', matrix: cachedMatrix, text: cachedMatrix ? undefined : madeFrom,
                foreground: madeForeground, background: madeBackground, shape: madeShape, frame: madeFrame, eye: madeEye,
                gradient: madeGradient, eyeOuter: madeEyeOuter, eyeCenter: madeEyeCenter });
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
        generationInput = '';
        if (again) {
            again = false;
            generate();
            return;
        }
        if (madeRevision !== sourceRevision)
            return;
        if (cancelRequested) {
            message = services.text('Generation cancelled.');
        } else {
            const result = Tools.qrPreviewResult(process.stdout.text || '');
            if (!startedOnce || result && result.reason === 'unavailable') {
                toolsState = 'unavailable';
                message = services.text('QR generation unavailable: Pentad Tools or its QR encoder could not start. Retry after installing the dependencies.');
            } else if (code !== 0 || status !== 0) {
                message = services.text('QR generation failed.');
            } else if (result && result.ok && result.frame === madeFrame && result.eye === madeEye && result.gradient === !!madeGradient
                    && result.gradientEnd === madeGradient && result.eyeOuter === madeEyeOuter && result.eyeCenter === madeEyeCenter) {
                cachedMatrix = result.matrix;
                shownSvg = result.svg;
                shownRevision = madeRevision;
                message = '';
            } else {
                message = services.text('QR generator returned invalid or oversized SVG.');
            }
        }
    }
    Process {
        id: process
        command: ['pentad-tools', 'qr', '--protocol', '1']
        stdinEnabled: true
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onStarted: {
            root.startedOnce = true;
            write(root.generationInput);
            stdinEnabled = false;
        }
        onRunningChanged: if (!running && !root.startedOnce)
            root.finishGeneration(-1, -1)
        onExited: function (code, status) {
            root.finishGeneration(code, status);
        }
    }
    function handoffAvailable() {
        return visible && !services.preview && !services.safeMode && !context.preview
            && context.slot === 'sidebar-left' && !!services.fileInput
            && services.toolWorkspace?.canOfferQrExport?.(context.outputId) === true;
    }
    function handoffCurrent(receipt) {
        return receipt && handoffAvailable() && receipt.revision === sourceRevision
            && receipt.outputId === context.outputId && receipt.catalogRevision === services.plugins?.revision
            && receipt.format === saveFormat && (receipt.format !== 'PNG' || receipt.scale === pngScale);
    }
    function cancelHandoffRead() {
        const request = handoffRequest;
        handoffRequest = '';
        readHandoff = null;
        if (request) services.fileInput?.cancel(request);
    }
    function saveOrCancel(handoff = false) {
        if (handoff && (!canHandoff || exporting || handoffRequest || saveRevision >= 0)) return;
        if (handoffRequest) {
            cancelHandoffRead();
            message = services.text('QR image saved. Handoff cancelled.');
        } else if (exporting) {
            exportCancelled = true;
            exportProcess.signal(15);
        } else if (svg && saveRevision < 0) {
            saveHandoff = handoff === true;
            saveRevision = sourceRevision;
            saveChoice = saveFormat;
            saveScaleChoice = pngScale;
            saveDialog.open();
        }
    }
    function beginExport(uri) {
        const revision = saveRevision;
        const handoff = saveHandoff;
        saveRevision = -1;
        saveHandoff = false;
        if (exporting)
            return;
        if (revision !== sourceRevision || !svg || !cachedMatrix) {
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
        const extension = /\.(png|svg)$/i.exec(exportPath);
        if (!extension || extension[1].toUpperCase() !== saveChoice || !exportPath.startsWith('/') || exportPath.includes('\0')) {
            message = services.text('Choose a PNG or SVG file.');
            return;
        }
        exportHandoff = handoff && handoffAvailable() ? {revision, outputId:context.outputId,
            catalogRevision:services.plugins.revision, format:saveChoice,scale:saveScaleChoice,uri:LocalFile.fileUri(exportPath)} : null;
        exportInput = JSON.stringify({ operation: 'save', format: extension[1].toUpperCase(), output: exportPath,
                matrix: cachedMatrix, foreground: madeForeground, background: madeBackground, shape: madeShape,
                frame: madeFrame, scale: saveScaleChoice, eye: madeEye, gradient: madeGradient,
                eyeOuter: madeEyeOuter, eyeCenter: madeEyeCenter });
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
        const receipt = exportHandoff;
        exportHandoff = null;
        const saved = !exportCancelled && code === 0 && status === 0;
        message = exportCancelled ? services.text('QR export cancelled.') : saved ? services.text('QR image saved.') : services.text('Could not save the QR image.');
        if (!saved || !receipt || !handoffCurrent(receipt)) return;
        // The canonical owner publishes atomically and reports ok only after save.
        try {
            if (JSON.parse(exportProcess.stdout.text || '').ok !== true) return;
        } catch (error) { return; }
        readHandoff = receipt;
        handoffRequest = services.fileInput.readUris([receipt.uri], 262144);
        if (!handoffRequest) {
            readHandoff = null;
            message = services.text('QR image saved, but could not open it in a tool.');
        }
    }
    function finishHandoffRead(request, reply) {
        if (!handoffRequest || request !== handoffRequest) return;
        const receipt = readHandoff;
        handoffRequest = '';
        readHandoff = null;
        if (!handoffCurrent(receipt)) return;
        const item = Files.qrExportFile(receipt.uri, receipt.format, reply);
        const targets = Files.qrExportTargets(services.plugins.catalog, receipt.format);
        if (!item || !targets.length || !services.toolWorkspace.offerQrExport(item, targets, receipt.format, receipt.outputId, receipt.catalogRevision))
            message = services.text('QR image saved, but could not open it in a tool.');
    }
    Connections {
        target: root.services.fileInput || null
        function onCommandFinished(requestId, result) { root.finishHandoffRead(requestId, result); }
    }
    onVisibleChanged: if (!visible) cancelHandoffRead()
    Component.onDestruction: cancelHandoffRead()
    Process {
        id: exportProcess
        command: ['pentad-tools', 'qr', '--protocol', '1']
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
    Process {
        id: discovery
        command: ['pentad-tools', 'list']
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onStarted: root.discoveryStarted = true
        onRunningChanged: if (!discovery.running && !root.discoveryStarted)
            root.finishDiscovery(-1, -1)
        onExited: function (code, status) {
            root.finishDiscovery(code, status);
        }
    }
    Timer {
        id: discoveryDeadline
        interval: 4000
        onTriggered: {
            root.finishDiscovery(-1, -1);
            if (discovery.running)
                discovery.signal(9);
        }
    }
    FileDialog {
        id: saveDialog
        title: root.services.text(root.saveHandoff ? 'Save QR code and use in another tool' : 'Save QR code')
        fileMode: FileDialog.SaveFile
        nameFilters: root.saveChoice === 'PNG' ? ['PNG image (*.png)'] : ['SVG image (*.svg)']
        defaultSuffix: root.saveChoice.toLowerCase()
        onAccepted: root.beginExport(String(selectedFile))
        onRejected: { root.saveRevision = -1; root.saveHandoff = false; }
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
        Column {
            width: parent.width
            spacing: Metrics.space1
            visible: root.toolsState === 'ready'
            PentadText { text: root.services.text('QR design preset'); role: 'caption'; color: Theme.tokens.textMuted }
            PentadComboBox {
                id: themeBox
                objectName: 'qr-theme'
                width: parent.width
                accessibleName: root.services.text('QR design preset')
                model: root.qrThemes.map(theme => ({ value: theme.id, label: root.services.text(theme.label) }))
                textRole: 'label'
                valueRole: 'value'
                currentIndex: Math.max(0, root.qrThemes.findIndex(theme => theme.id === root.themeId))
                onActivated: function (index) {
                    if (index >= 0 && index < root.qrThemes.length)
                        root.pickTheme(root.qrThemes[index].id);
                    themeBox.currentIndex = Qt.binding(() => Math.max(0, root.qrThemes.findIndex(theme => theme.id === root.themeId)));
                }
            }
        }
        Column {
            visible: root.themeId === 'manual'
            width: parent.width
            spacing: Metrics.space1
            PentadText { text: root.services.text('QR style'); role: 'caption'; color: Theme.tokens.textMuted }
            PentadSegmented {
                objectName: 'qr-style'
                width: parent.width
                accessibleName: root.services.text('QR style')
                segmentMinimumWidth: 56
                options: Tools.qrStyles.map(style => ({ value: style.id, label: root.services.text(style.label) }))
                value: root.styleId
                onActivated: function(value) { root.pickStyle(value); }
            }
            Row {
                visible: root.styleId === 'custom'
                width: parent.width
                spacing: Metrics.space2
                PentadTextField {
                    id: foreground
                    objectName: 'qr-foreground'
                    width: (parent.width - parent.spacing) / 2
                    placeholderText: root.services.text('Code colour')
                    accessibleName: root.services.text('Code colour (hex RGB)')
                    text: root.customForeground
                    maximumLength: 7
                    onTextEdited: root.setCustomColors(text, root.customBackground)
                }
                PentadTextField {
                    id: background
                    objectName: 'qr-background'
                    width: (parent.width - parent.spacing) / 2
                    placeholderText: root.services.text('Background colour')
                    accessibleName: root.services.text('Background colour (hex RGB)')
                    text: root.customBackground
                    maximumLength: 7
                    onTextEdited: root.setCustomColors(root.customForeground, text)
                }
            }
        }
        PentadSegmented {
            objectName: 'qr-module-shape'
            visible: root.themeId === 'manual'
            width: parent.width
            accessibleName: root.services.text('QR module shape')
            options: Tools.qrShapes.map(shape => ({ value: shape.id, label: root.services.text(shape.label) }))
            value: root.shapeId
            onActivated: function(value) { root.pickShape(value); }
        }
        Column {
            visible: root.themeId === 'manual'
            width: parent.width
            spacing: Metrics.space1
            PentadText { text: root.services.text('QR frame'); role: 'caption'; color: Theme.tokens.textMuted }
            PentadSegmented {
                objectName: 'qr-frame'
                width: parent.width
                accessibleName: root.services.text('QR frame')
                options: Tools.qrFrames.map(frame => ({ value: frame.id, label: root.services.text(frame.label) }))
                value: root.frameId
                onActivated: function(value) { root.pickFrame(value); }
            }
        }
        Column {
            visible: root.themeId === 'manual'
            width: parent.width
            spacing: Metrics.space1
            PentadText { text: root.services.text('QR finder eyes'); role: 'caption'; color: Theme.tokens.textMuted }
            PentadSegmented {
                objectName: 'qr-eye-shape'
                width: parent.width
                accessibleName: root.services.text('QR finder eyes')
                segmentMinimumWidth: 56
                options: Tools.qrEyes.map(eye => ({ value: eye.id, label: root.services.text(eye.label) }))
                value: root.eyeId
                onActivated: function(value) { root.pickEye(value); }
            }
            PentadTextField {
                width: parent.width
                objectName: 'qr-gradient-end'
                placeholderText: root.services.text('Gradient end (optional hex RGB)')
                accessibleName: root.services.text('Gradient end (optional hex RGB)')
                text: root.gradientColor
                maximumLength: 7
                onTextEdited: root.setAccentColors(text, root.eyeOuterColor, root.eyeCenterColor)
            }
            Row {
                width: parent.width
                spacing: Metrics.space2
                PentadTextField {
                    objectName: 'qr-eye-outer'
                    width: (parent.width - parent.spacing) / 2
                    placeholderText: root.services.text('Eye ring colour')
                    accessibleName: root.services.text('Eye ring colour (optional hex RGB)')
                    text: root.eyeOuterColor
                    maximumLength: 7
                    onTextEdited: root.setAccentColors(root.gradientColor, text, root.eyeCenterColor)
                }
                PentadTextField {
                    objectName: 'qr-eye-center'
                    width: (parent.width - parent.spacing) / 2
                    placeholderText: root.services.text('Eye centre colour')
                    accessibleName: root.services.text('Eye centre colour (optional hex RGB)')
                    text: root.eyeCenterColor
                    maximumLength: 7
                    onTextEdited: root.setAccentColors(root.gradientColor, root.eyeOuterColor, text)
                }
            }
        }
        // The stage retains a full, opaque four-module quiet zone.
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
                text: root.toolsState === 'checking' ? root.services.text('Checking Pentad Tools…') : root.running ? root.services.text('Making the code…') : root.services.text('The code appears as you type.')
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
        PentadSegmented {
            objectName: 'qr-export-format'
            width: parent.width
            accessibleName: root.services.text('Image format')
            options: [{ value: 'PNG', label: 'PNG' }, { value: 'SVG', label: 'SVG' }]
            value: root.saveFormat
            onActivated: function(value) { root.saveFormat = value; }
        }
        Column {
            width: parent.width
            visible: root.saveFormat === 'PNG'
            spacing: Metrics.space1
            PentadText {
                text: root.pngPixels ? root.services.text('PNG size: {size} × {size}', { size: root.pngPixels }) : root.services.text('PNG size')
                role: 'caption'
                color: Theme.tokens.textMuted
            }
            PentadSegmented {
                objectName: 'qr-png-scale'
                width: parent.width
                accessibleName: root.services.text('PNG size')
                options: [{ value: 8, label: root.services.text('Standard') }, { value: 16, label: root.services.text('High resolution') }]
                value: root.pngScale
                onActivated: function(value) { root.pngScale = value; }
            }
        }
        PentadActionBar {
            objectName: 'qr-actions'
            width: parent.width
            primaryText: root.toolsState === 'unavailable' ? root.services.text('Retry') : root.handoffRequest ? root.services.text('Cancel handoff') : root.exporting ? root.services.text('Cancel save') : root.saveFormat === 'PNG' ? root.services.text('Save PNG') : root.services.text('Save SVG')
            primaryEnabled: root.toolsState === 'unavailable' || root.exporting || !!root.handoffRequest || !!root.svg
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
                    name: root.services.text('Save and use in another tool'),
                    enabled: !!root.svg && root.canHandoff && !root.exporting && !root.handoffRequest && root.saveRevision < 0
                }
            ]
            onPrimaryClicked: root.toolsState === 'unavailable' ? root.discoverTools() : root.saveOrCancel()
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
                    root.saveOrCancel(true);
            }
        }
    }
    readonly property int modules: Tools.qrModules(root.shownSvg)
    readonly property int pngPixels: Tools.qrPngPixels(root.svg, root.pngScale)
}
