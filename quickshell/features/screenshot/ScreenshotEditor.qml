pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.theme
import qs.components
import "../../logic/screenshot.mjs" as Model
import "../../logic/screenshot-settings.mjs" as Settings
import "../../logic/screenshot-toolbar.mjs" as Dock
import "../../logic/capture.mjs" as Capture
import "../../logic/local-file-uri.mjs" as Files

Item {
    id: root
    required property var services
    required property var screenshot
    property string outputId: screenshot.outputId
    property var capture: ({
            path: screenshot.imagePath,
            width: screenshot.imageWidth,
            height: screenshot.imageHeight,
            windowRegions: screenshot.windowRegions
        })
    property string mode: 'edit'
    property var initialCrop: null
    property var document: Model.createDocument(Math.max(1, capture.width), Math.max(1, capture.height))
    property string tool: 'select'
    property string color: services.config.documents.screenshots?.color || '#ff5252'
    property real strokeWidth: services.config.documents.screenshots?.strokeWidth || 4
    property real fontSize: services.config.documents.screenshots?.fontSize || 24
    // Caps and dash last chosen for each of the two line tools, kept for this editor session.
    property var lineStyles: ({
            line: {
                startCap: 'none',
                endCap: 'none',
                dash: 'solid'
            },
            arrow: {
                startCap: 'none',
                endCap: 'arrow',
                dash: 'solid'
            }
        })
    readonly property bool selectedIsLine: !!selectedAnnotation && (selectedAnnotation.type === 'line' || selectedAnnotation.type === 'arrow')
    // What the toolbar shows: the selected line's own style, otherwise the style the active tool will draw with.
    readonly property var shownLineStyle: selectedIsLine && (tool === 'select' || tool === selectedAnnotation.type) ? selectedAnnotation : lineStyles[tool] || lineStyles.arrow
    property string localError: ''
    property string statusMessage: ''
    property bool copied: false
    readonly property var selectedAnnotation: document.annotations.find(function (item) {
        return item.id === canvas.selectedId;
    }) || null
    property string lastAction: ''
    property string failedAction: ''
    property bool awaitingExport: false
    property bool lastCloseAfter: false
    // The next saved picture also goes into Stash.
    property bool stashNext: false
    // Where the pin being made opens: the crop's place on its output, taken before the overlay closes.
    property var pinPlacement: null
    property bool confirmDiscard: false
    property string savedState: ''
    property string editingTextId: ''
    property var textPoint: null
    property var toolbarDock: null
    readonly property var toolbarPlacement: Dock.dockGeometry(canvas.cropView, {
            width: width,
            height: height
        }, toolbar.length, toolbar.thickness, toolbarDock || Dock.defaultDock(canvas.cropView, {
            width: width,
            height: height
        }, toolbar.length, toolbar.thickness))
    // Capture mode: the area is chosen, the action is not; the action bar takes the toolbar's place.
    readonly property bool choosingAction: mode === 'capture'
    // Live text is on over the chosen area (Screenshot.liveText); a new area turns it off.
    readonly property bool liveTextOn: choosingAction && screenshot.liveText.state !== 'idle'
    readonly property string cropKey: JSON.stringify(document.crop)
    onCropKeyChanged: {
        if (searchChoosing)
            searchPanel.resetChoice();
        if (screenshot.liveText.state !== 'idle')
            screenshot.clearLiveText();
    }
    // Before the area: what letting go of it does (the mode strip at the bottom).
    readonly property var captureMode: Capture.captureMode(screenshot.captureMode)
    readonly property var actionBarPlacement: Dock.dockGeometry(canvas.cropView, {
            width: width,
            height: height
        }, actionBar.length, actionBar.thickness, toolbarDock || Dock.defaultDock(canvas.cropView, {
            width: width,
            height: height
        }, actionBar.length, actionBar.thickness))
    // Saved captures, opened from the action bar.
    property bool historyOpen: false
    property var historyPos: null
    readonly property var historyAuto: Dock.dockGeometry(canvas.cropView, {
            width: width,
            height: height
        }, historyPanel.height, historyPanel.width, Dock.defaultSideDock(canvas.cropView, {
            width: width,
            height: height
        }, historyPanel.height, historyPanel.width))
    // Image search: the engine list stays beside the chosen area until Search is pressed.
    readonly property bool searchPanelWanted: mode === 'pick' && screenshot.pickEngines.length > 0
    property bool searchChoosing: false
    property var searchPanelPos: null
    readonly property var searchPanelAuto: Dock.dockGeometry(canvas.cropView, {
            width: width,
            height: height
        }, searchPanel.height, searchPanel.width, Dock.defaultSideDock(canvas.cropView, {
            width: width,
            height: height
        }, searchPanel.height, searchPanel.width))
    // Layer list: opened from the toolbar, it stays beside the chosen area until moved or closed.
    property bool layersOpen: false
    property var layersPos: null
    readonly property var layersAuto: Dock.dockGeometry(canvas.cropView, {
            width: width,
            height: height
        }, layersPanel.height, layersPanel.width, Dock.defaultSideDock(canvas.cropView, {
            width: width,
            height: height
        }, layersPanel.height, layersPanel.width))
    readonly property bool busy: screenshot.busy || screenshot.phase === 'exporting'
    readonly property bool ready: canvas.imageReady
    focus: true

    // Asked only when the editor is about to close: as a binding it exported and serialised the
    // whole document after every edit.
    function hasUnsavedEdits() {
        return JSON.stringify(Model.exportDocument(document)) !== savedState;
    }
    function resetDocument() {
        document = Model.createDocument(capture.width, capture.height);
        if (initialCrop && initialCrop.width > 0 && initialCrop.height > 0)
            document = Model.setCrop(document, initialCrop);
        canvas.selecting = !initialCrop;
        searchChoosing = false;
        searchPanelPos = null;
        historyOpen = false;
        historyPos = null;
        toolbarDock = null;
        layersPos = null;
        canvas.selectedId = '';
        canvas.resetView();
        savedState = JSON.stringify(Model.exportDocument(document));
        localError = '';
        failedAction = '';
        awaitingExport = false;
        copied = false;
        confirmDiscard = false;
        forceActiveFocus();
    }
    function edit(next) {
        document = next;
        localError = '';
        statusMessage = '';
    }
    function style(patch) {
        if (!canvas.selectedId)
            return;
        try {
            edit(Model.updateAnnotation(document, canvas.selectedId, patch));
        } catch (error) {
            localError = String(error);
        }
    }
    function rememberStyle() {
        if (services.preview || services.safeMode)
            return;
        const settings = services.config.documents.screenshots;
        if (settings.color === color && settings.strokeWidth === strokeWidth && settings.fontSize === fontSize)
            return;
        services.config.save('screenshots', Object.assign({}, settings, {
            color: color,
            strokeWidth: strokeWidth,
            fontSize: fontSize
        }));
    }
    function exportAction(action, closeAfter) {
        if (busy || canvas.selecting)
            return;
        if (textInput.visible && !commitText())
            return;
        lastAction = action;
        lastCloseAfter = closeAfter;
        // Stash is a save whose file is then handed to Stash.
        stashNext = action === 'stash';
        if (stashNext)
            action = 'save';
        pinPlacement = action === 'pin' ? screenshot.outputPlacement(document.crop) : null;
        localError = '';
        statusMessage = '';
        copied = false;
        failedAction = '';
        awaitingExport = true;
        if (!screenshot.exportImage(Model.exportDocument(document), action, closeAfter)) {
            awaitingExport = false;
            failedAction = lastAction;
            localError = services.text('Could not start export. Try again.');
        }
    }
    function retry() {
        if (lastAction)
            exportAction(lastAction, lastCloseAfter);
    }
    function requestClose() {
        if (screenshot.phase === 'exporting')
            return;
        if (textInput.visible) {
            cancelText();
            return;
        }
        if (canvas.gesture) {
            canvas.cancelGesture();
            return;
        }
        if (hasUnsavedEdits() && mode !== 'pick') {
            confirmDiscard = true;
            return;
        }
        rememberStyle();
        screenshot.close();
    }
    // The area picker crops the frozen frame, not the editor's export. Never send original pixels
    // underneath annotations (including live-text redactions); leave the edited document available.
    function canSearchArea() {
        if (!document.annotations.length)
            return true;
        localError = services.text('Save the edited image first. Image search uses the original selection.');
        return false;
    }
    function beginText(point, id) {
        editingTextId = id;
        textPoint = point;
        const a = id ? document.annotations.find(function (item) {
            return item.id === id;
        }) : null;
        textInput.text = a ? a.text : '';
        textInput.visible = true;
        textInput.forceActiveFocus();
    }
    function commitText() {
        if (!textInput.visible)
            return true;
        if (textInput.text.length > 4096) {
            localError = services.text('Text can contain up to 4096 characters.');
            return false;
        }
        const value = textInput.text.replace(/\s+$/, '');
        if (value) {
            const old = editingTextId ? document.annotations.find(function (item) {
                return item.id === editingTextId;
            }) : null;
            const size = old ? old.fontSize : fontSize;
            const lines = value.split('\n');
            const bounds = {
                width: lines.reduce(function (width, line) {
                    return Math.max(width, line.length * size * 0.65);
                }, 1),
                height: lines.length * size * 1.2
            };
            try {
                if (old)
                    edit(Model.updateAnnotation(document, old.id, Object.assign({
                        text: value
                    }, bounds)));
                else
                    edit(Model.addAnnotation(document, Object.assign({
                        id: 'a-' + Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 7),
                        type: 'text',
                        x: textPoint.x,
                        y: textPoint.y,
                        points: [],
                        text: value,
                        color: color,
                        strokeWidth: strokeWidth,
                        fontSize: size
                    }, bounds)));
            } catch (error) {
                localError = String(error);
                return false;
            }
        } else if (editingTextId) {
            edit(Model.deleteAnnotation(document, editingTextId));
        }
        textInput.visible = false;
        editingTextId = '';
        textPoint = null;
        forceActiveFocus();
        return true;
    }
    function cancelText() {
        textInput.visible = false;
        editingTextId = '';
        textPoint = null;
        forceActiveFocus();
    }
    function shortcutMatches(event, spec) {
        return Settings.matchesScreenshotShortcut(event.key, event.modifiers, spec);
    }
    function handleKey(event) {
        if (textInput.visible)
            return;
        if (screenshot.phase === 'exporting')
            return;
        const keys = services.config.documents.screenshots?.localKeys || {};
        if (confirmDiscard) {
            if (event.key === Qt.Key_Escape) {
                confirmDiscard = false;
                event.accepted = true;
            }
            return;
        }
        if (canvas.gesture) {
            if (shortcutMatches(event, keys.cancel))
                canvas.cancelGesture();
            event.accepted = true;
            return;
        }
        if (liveTextOn) {
            // Live text keeps the keys of a text selection; Escape leaves it before the overlay.
            if (shortcutMatches(event, keys.cancel)) {
                screenshot.clearLiveText();
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_A && (event.modifiers & Qt.ControlModifier)) {
                liveTextLayer.selectAll();
                event.accepted = true;
                return;
            }
            if (shortcutMatches(event, keys.copy) && liveTextLayer.copySelection()) {
                event.accepted = true;
                return;
            }
        }
        if (shortcutMatches(event, keys.cancel)) {
            requestClose();
            event.accepted = true;
            return;
        }
        // Return/Ctrl+C must not invoke the editor's copy/export shortcut while choosing destinations.
        // Focused rows and the explicit confirmation button handle their own activation first.
        if (searchPanelWanted)
            return;
        if (shortcutMatches(event, keys.undo)) {
            edit(Model.undo(document));
            event.accepted = true;
            return;
        }
        if (shortcutMatches(event, keys.redo)) {
            edit(Model.redo(document));
            event.accepted = true;
            return;
        }
        if (shortcutMatches(event, keys.delete)) {
            canvas.deleteSelected();
            event.accepted = true;
            return;
        }
        if (shortcutMatches(event, keys.copy)) {
            exportAction('copy', false);
            event.accepted = true;
            return;
        }
        if (shortcutMatches(event, keys.accept)) {
            exportAction('copy', true);
            event.accepted = true;
            return;
        }
        if (shortcutMatches(event, keys.save)) {
            exportAction('save', false);
            event.accepted = true;
            return;
        }
        if (choosingAction)
            return;
        for (const name of ['select', 'brush', 'line', 'arrow', 'rectangle', 'ellipse', 'text', 'highlight', 'redact', 'crop'])
            if (shortcutMatches(event, keys[name])) {
                tool = name;
                event.accepted = true;
                return;
            }
    }
    Keys.onPressed: function (event) {
        root.handleKey(event);
    }
    Component.onCompleted: resetDocument()
    // A capture that turned into an image search already has its area: go straight to the engines.
    onModeChanged: {
        if (mode === 'pick' && !canvas.selecting && screenshot.pickEngines.length > 0) {
            searchPanelPos = null;
            searchChoosing = true;
        }
    }
    Connections {
        target: root.screenshot
        function onPhaseChanged() {
            if (!root.awaitingExport || root.screenshot.phase === 'exporting')
                return;
            root.awaitingExport = false;
            if (root.screenshot.phase === 'error')
                root.failedAction = root.lastAction;
        }
        function onExported(closeAfter) {
            root.awaitingExport = false;
            root.localError = '';
            const result = root.screenshot.lastExport || {};
            root.statusMessage = result.saved ? root.services.text('Saved: ') + result.path : '';
            root.copied = !!result.copied;
            if (root.copied)
                copyFeedback.restart();
            if (root.stashNext) {
                root.stashNext = false;
                if (result.saved && result.path && root.services.shelf)
                    root.services.shelf.addUris([Files.fileUri(result.path)]);
            }
            if (result.pin) {
                const placement = root.pinPlacement;
                root.pinPlacement = null;
                if (root.services.capturePins)
                    root.services.capturePins.add(result.pin, Object.assign({
                        width: result.width,
                        height: result.height
                    }, placement || {}));
            }
            root.rememberStyle();
            if (!closeAfter)
                root.savedState = JSON.stringify(Model.exportDocument(root.document));
        }
    }

    Timer {
        id: copyFeedback
        interval: 1800
        onTriggered: root.copied = false
    }

    ScreenshotCanvas {
        id: canvas
        objectName: 'screenshot-canvas'
        anchors.fill: parent
        document: root.document
        imagePath: root.capture.path
        windowRegions: root.capture.windowRegions
        contentRegions: root.capture.contentRegions || []
        kindLabels: ({
            image: root.services.text('Image'),
            text: root.services.text('Text'),
            panel: root.services.text('Panel'),
            window: root.services.text('Window'),
            screen: root.services.text('Whole screen')
        })
        tool: root.tool
        color: root.color
        strokeWidth: root.strokeWidth
        fontSize: root.fontSize
        lineStyle: root.lineStyles[root.tool] || ({})
        interactive: canvas.imageReady && !root.busy && !root.confirmDiscard && !textInput.visible
        onEdited: function (next) {
            root.edit(next);
        }
        onCropChosen: function (rect) {
            if (!root.screenshot.chooseOutput(root.outputId))
                return;
            // Picking hands the chosen area to another tool instead of opening the editor.
            if (root.mode === 'pick') {
                if (root.searchPanelWanted) {
                    root.searchPanelPos = null;
                    root.searchChoosing = true;
                } else
                    root.screenshot.finishPick(rect);
                return;
            }
            root.screenshot.phase = 'editing';
            if (root.mode === 'copy')
                root.exportAction('copy', true);
            else if (root.mode === 'capture' && root.captureMode.action) {
                // Record and Text act on the area at once instead of offering the action bar.
                const action = root.captureMode.action;
                if (!root.screenshot.runAction(action, rect) && action !== 'record')
                    root.localError = root.services.text('Could not start this tool. Try again.');
            }
        }
        onTextRequested: function (point, id) {
            root.beginText(point, id);
        }
        onOperationError: function (message) {
            root.localError = message;
        }
        onImageFailed: {
            const service = root.screenshot, output = root.outputId;
            service.error = root.services.text('Could not open the captured image.');
            service.phase = 'error';
            Qt.callLater(function () {
                service.imagePath = '';
                service.outputId = output;
                service.choosingOutput = false;
                service.frames = ({});
            });
        }
    }
    Rectangle {
        id: instruction
        visible: canvas.selecting && !root.busy && !canvas.gesture
        anchors.horizontalCenter: parent.horizontalCenter
        y: 20
        width: Math.min(parent.width - 16, message.implicitWidth + 28)
        height: 32
        radius: height / 2
        color: Theme.tokens.glass
        border.width: 1
        border.color: Qt.alpha(Theme.tokens.onGlass, 0.12)
        PentadText {
            id: message
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 28)
            color: Theme.tokens.onGlass
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            readonly property string cancelKey: root.services.config.documents.screenshots?.localKeys?.cancel || ''
            text: (root.mode === 'pick' && root.screenshot.pickLabel ? root.screenshot.pickLabel + ' · ' : '')
                + (root.mode === 'capture' && root.captureMode.id !== 'screenshot' ? root.services.text(root.captureMode.hint) + ' · '
                    + root.services.text('wheel for bigger/smaller')
                    : root.services.text('Drag an area or click what is highlighted · wheel for bigger/smaller'))
                + (cancelKey ? ' · ' + cancelKey + root.services.text(' to cancel') : '')
        }
    }
    CaptureModeStrip {
        id: modeStrip
        objectName: 'capture-mode-strip'
        visible: root.mode === 'capture' && canvas.selecting && !root.busy && !canvas.gesture && canvas.imageReady
        services: root.services
        current: root.captureMode.id
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - 32
        onModeChosen: function (id) {
            root.screenshot.setCaptureMode(id);
            root.forceActiveFocus();
        }
    }
    ScreenshotToolbar {
        id: toolbar
        objectName: 'screenshot-toolbar'
        visible: !canvas.selecting && root.mode !== 'pick' && !root.choosingAction
        services: root.services
        tool: root.tool
        layersOpen: root.layersOpen
        onLayersToggled: {
            root.layersOpen = !root.layersOpen;
            root.forceActiveFocus();
        }
        pendingAction: root.screenshot.phase === 'exporting' ? root.lastAction : ''
        failedAction: root.failedAction
        copied: root.copied
        busy: root.busy
        canUndo: root.document.history.length > 0
        canRedo: root.document.future.length > 0
        horizontal: root.toolbarPlacement.horizontal
        x: root.toolbarPlacement.x
        y: root.toolbarPlacement.y
        onDragged: function (x, y, grabAlong) {
            root.toolbarDock = Dock.dockFromPointer(canvas.cropView, {
                x: x,
                y: y
            }, toolbar.length, grabAlong);
        }
        onToolChosen: function (value) {
            // A pending text must be committed first; otherwise the tool changes while the input still owns the canvas.
            if (textInput.visible && !root.commitText())
                return;
            root.tool = value;
            root.forceActiveFocus();
        }
        onUndoRequested: root.edit(Model.undo(root.document))
        onRedoRequested: root.edit(Model.redo(root.document))
        onCopyRequested: root.exportAction('copy', false)
        onSaveRequested: root.exportAction('save', false)
        onCloseRequested: root.requestClose()
    }
    // What the active tool draws, or the selected annotation: its own properties beside the toolbar.
    ScreenshotInspector {
        id: inspector
        objectName: 'screenshot-inspector'
        readonly property bool fitsBelow: toolbar.y + toolbar.height + Metrics.space2 + 5 * Metrics.controlSmall <= root.height - Metrics.space2
        readonly property bool fitsRight: toolbar.x + toolbar.width + Metrics.space2 + width <= root.width - Metrics.space2
        visible: toolbar.visible && hasContent
        services: root.services
        kind: root.tool === 'select' ? (root.selectedAnnotation ? root.selectedAnnotation.type : '') : root.tool
        editingSelection: !!root.selectedAnnotation && (root.tool === 'select' || root.tool === root.selectedAnnotation.type)
        locked: editingSelection && !!root.selectedAnnotation.locked
        title: editingSelection && root.selectedAnnotation.name ? root.selectedAnnotation.name : toolbar.toolLabel(kind)
        annotationColor: root.selectedAnnotation && root.tool === 'select' ? root.selectedAnnotation.color : root.color
        strokeWidth: root.selectedAnnotation && root.tool === 'select' ? root.selectedAnnotation.strokeWidth : root.strokeWidth
        fontSize: root.selectedAnnotation && root.tool === 'select' ? root.selectedAnnotation.fontSize : root.fontSize
        startCap: root.shownLineStyle.startCap || 'none'
        endCap: root.shownLineStyle.endCap || 'none'
        dash: root.shownLineStyle.dash || 'solid'
        busy: root.busy
        // Next to the button of the active tool: under (or over) a horizontal toolbar, beside a vertical one.
        // It unfolds away from the toolbar, so over the toolbar its bottom edge stays put.
        readonly property real anchorAlong: toolbar.toolOffset(root.tool)
        x: toolbar.horizontal ? Math.max(Metrics.space2, Math.min(root.width - width - Metrics.space2, toolbar.x + anchorAlong - width / 2)) : fitsRight ? toolbar.x + toolbar.width + Metrics.space2 : toolbar.x - width - Metrics.space2
        y: toolbar.horizontal ? (fitsBelow ? toolbar.y + toolbar.height + Metrics.space2 : toolbar.y - height - Metrics.space2) : Math.max(Metrics.space2, Math.min(root.height - height - Metrics.space2, toolbar.y + anchorAlong - toolbar.thickness / 2))
        opacity: visible ? 1 : 0
        Behavior on opacity {
            NumberAnimation {
                duration: Motion.short
                easing.type: Motion.easeStandard
            }
        }
        onDeleteRequested: {
            canvas.selectedPoint = -1;
            canvas.deleteSelected();
            root.forceActiveFocus();
        }
        onColorChosen: function (value) {
            root.color = value;
            root.style({
                color: value
            });
            root.forceActiveFocus();
        }
        onWidthChosen: function (value) {
            root.strokeWidth = value;
            root.style({
                strokeWidth: value
            });
        }
        onFontSizeChosen: function (value) {
            root.fontSize = value;
            const a = root.selectedAnnotation;
            if (a && a.type === 'step') {
                // A step is as big as its number: resize the circle around its centre.
                const r = Math.max(10, value * 0.75);
                root.style({
                    fontSize: value,
                    x: a.x + a.width / 2 - r,
                    y: a.y + a.height / 2 - r,
                    width: 2 * r,
                    height: 2 * r
                });
                return;
            }
            root.style({
                fontSize: value
            });
        }
        onLineStyleChosen: function (patch) {
            const kind = root.tool === 'select' ? (root.selectedAnnotation ? root.selectedAnnotation.type : '') : root.tool;
            if (kind === 'line' || kind === 'arrow') {
                const next = Object.assign({}, root.lineStyles);
                next[kind] = Object.assign({}, next[kind], patch);
                root.lineStyles = next;
            }
            if (root.selectedAnnotation && root.selectedAnnotation.type === kind)
                root.style(patch);
        }
    }
    ScreenshotLiveText {
        id: liveTextLayer
        objectName: 'screenshot-live-text'
        anchors.fill: parent
        visible: root.liveTextOn && !canvas.selecting
        services: root.services
        view: canvas
        liveText: root.screenshot.liveText
        avoidStatus: actionBar.visible ? Qt.rect(actionBar.x, actionBar.y, actionBar.width, actionBar.height) : null
        retryAllowed: !root.busy && root.screenshot.phase === 'editing'
        writeText: function (text, done) { return root.screenshot.copyText(text, done); }
        onRetryRequested: {
            if (liveTextLayer.retryAllowed && root.liveTextOn && root.screenshot.liveText.state === 'failed' && root.screenshot.liveText.retryable === true) {
                root.screenshot.readText(root.document.crop);
                root.forceActiveFocus();
            }
        }
        onRedactRequested: function (boxes) {
            let next = root.document;
            for (const box of boxes)
                next = Model.addAnnotation(next, {
                    id: 'a-' + Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 7),
                    type: 'redact',
                    x: box.x,
                    y: box.y,
                    width: box.width,
                    height: box.height,
                    points: [],
                    text: '',
                    color: root.color,
                    strokeWidth: root.strokeWidth,
                    fontSize: root.fontSize
                });
            root.edit(next);
        }
    }
    ScreenshotActionBar {
        id: actionBar
        objectName: 'screenshot-action-bar'
        visible: !canvas.selecting && root.choosingAction
        services: root.services
        pendingAction: root.screenshot.phase === 'exporting' ? root.lastAction : ''
        failedAction: root.failedAction
        copied: root.copied
        busy: root.busy
        horizontal: root.actionBarPlacement.horizontal
        x: root.actionBarPlacement.x
        y: root.actionBarPlacement.y
        onDragged: function (x, y, grabAlong) {
            root.toolbarDock = Dock.dockFromPointer(canvas.cropView, {
                x: x,
                y: y
            }, actionBar.length, grabAlong);
        }
        activeAction: root.liveTextOn ? 'ocr' : ''
        onActionChosen: function (id) {
            if (id === 'ocr') {
                // Recognize text turns live text on and off over the area.
                if (root.liveTextOn)
                    root.screenshot.clearLiveText();
                else
                    root.screenshot.readText(root.document.crop);
            } else if (id === 'copy' || id === 'save' || id === 'stash' || id === 'pin')
                root.exportAction(id, true);
            else if (id === 'image-search' && !root.canSearchArea())
                return;
            else if (!root.screenshot.runAction(id, root.document.crop) && id !== 'record')
                root.localError = root.services.text('Could not start this tool. Try again.');
            root.forceActiveFocus();
        }
        historyOpen: root.historyOpen
        onHistoryToggled: {
            root.historyOpen = !root.historyOpen;
            if (root.historyOpen) {
                if (root.services.captureHistory)
                    root.services.captureHistory.refresh();
                historyPanel.focusSearch();
            } else
                root.forceActiveFocus();
        }
        onCloseRequested: root.requestClose()
    }
    ScreenshotHistory {
        id: historyPanel
        objectName: 'screenshot-history'
        visible: root.historyOpen && actionBar.visible
        services: root.services
        store: root.services.captureHistory || null
        x: root.historyPos ? root.historyPos.x : root.historyAuto.x
        y: root.historyPos ? root.historyPos.y : root.historyAuto.y
        onDragged: function (x, y) {
            root.historyPos = {
                x: Math.max(8, Math.min(root.width - width - 8, x)),
                y: Math.max(8, Math.min(root.height - height - 8, y))
            };
        }
        onCopyRequested: function (path) {
            if (root.services.captureHistory.copy(path))
                root.screenshot.close();
        }
        onOpenRequested: function (path) {
            if (root.services.captureHistory.openFile(path))
                root.screenshot.close();
        }
        onCloseRequested: {
            root.historyOpen = false;
            root.forceActiveFocus();
        }
    }
    ScreenshotLayers {
        id: layersPanel
        objectName: 'screenshot-layers'
        visible: root.layersOpen && toolbar.visible
        services: root.services
        document: root.document
        captureScope: root.capture.path || ''
        selectedId: canvas.selectedId
        busy: root.busy
        x: root.layersPos ? root.layersPos.x : root.layersAuto.x
        y: root.layersPos ? root.layersPos.y : root.layersAuto.y
        onDragged: function (x, y) {
            root.layersPos = {
                x: Math.max(8, Math.min(root.width - width - 8, x)),
                y: Math.max(8, Math.min(root.height - height - 8, y))
            };
        }
        onSelected: function (id) {
            canvas.selectedId = id;
        }
        onPatched: function (id, patch) {
            try {
                root.edit(Model.updateAnnotation(root.document, id, patch));
            } catch (error) {
                root.localError = String(error);
            }
        }
        onMoved: function (id, index) {
            try {
                root.edit(Model.moveAnnotation(root.document, id, index));
            } catch (error) {
                root.localError = String(error);
            }
        }
        onRenameFinished: root.forceActiveFocus()
    }
    ScreenshotSearchPanel {
        id: searchPanel
        objectName: 'screenshot-search-panel'
        visible: root.searchPanelWanted && root.searchChoosing && !canvas.selecting && !root.busy
        services: root.services
        engines: root.screenshot.pickEngines
        x: root.searchPanelPos ? root.searchPanelPos.x : root.searchPanelAuto.x
        y: root.searchPanelPos ? root.searchPanelPos.y : root.searchPanelAuto.y
        onDragged: function (x, y) {
            root.searchPanelPos = {
                x: Math.max(8, Math.min(root.width - width - 8, x)),
                y: Math.max(8, Math.min(root.height - height - 8, y))
            };
        }
        onCancelRequested: root.requestClose()
        onSearchRequested: function (ids) {
            if (visible && root.canSearchArea() && root.screenshot.finishPick(root.document.crop, ids))
                root.searchChoosing = false;
        }
    }
    ContinuousSurface {
        visible: !!root.statusMessage && !root.busy && !root.confirmDiscard
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(8, parent.height - height - 8)
        width: Math.min(parent.width - 16, statusText.implicitWidth + 16)
        height: statusText.contentHeight + 16
        extent: 16
        fill: Theme.tokens.surface
        PentadText {
            id: statusText
            x: 8
            y: 8
            width: parent.width - 16
            text: root.statusMessage
            wrapMode: Text.WrapAnywhere
            horizontalAlignment: Text.AlignHCenter
        }
    }
    ContinuousSurface {
        visible: !!(root.localError || root.screenshot.error)
        width: Math.min(parent.width - 16, 520)
        height: errorBody.implicitHeight + 16
        x: (parent.width - width) / 2
        y: 8
        extent: 16
        fill: Theme.tokens.surface
        Column {
            id: errorBody
            x: 8
            y: 8
            width: parent.width - 16
            spacing: Metrics.space2
            Row {
                width: parent.width
                spacing: Metrics.space2
                PentadIcon {
                    source: Qt.resolvedUrl('../../assets/icons/material/screenshot/error-symbolic.svg')
                    color: Theme.tokens.error
                    pixelSize: Metrics.exposedIcon
                }
                PentadText {
                    text: root.localError || root.screenshot.error
                    width: parent.width - Metrics.exposedIcon - 8
                    wrapMode: Text.WrapAnywhere
                }
            }
            ScreenshotIconButton {
                visible: !!root.lastAction
                text: root.services.text('Try again')
                iconSource: Qt.resolvedUrl('../../assets/icons/material/screenshot/redo-symbolic.svg')
                onClicked: root.retry()
            }
        }
    }
    Rectangle {
        visible: root.confirmDiscard
        anchors.fill: parent
        color: Theme.tokens.scrim
        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }
        ContinuousSurface {
            anchors.centerIn: parent
            width: Math.min(parent.width - 16, 350)
            height: discardBody.implicitHeight + 16
            extent: 16
            fill: Theme.tokens.surface
            Column {
                id: discardBody
                x: 8
                y: 8
                width: parent.width - 16
                spacing: Metrics.space2
                PentadText {
                    width: parent.width
                    text: root.services.text('Discard changes?')
                    role: 'section'
                }
                Flow {
                    width: parent.width
                    spacing: Metrics.space2
                    ScreenshotIconButton {
                        text: root.services.text('Keep editing')
                        iconSource: Qt.resolvedUrl('../../assets/icons/material/screenshot/edit-symbolic.svg')
                        onClicked: {
                            root.confirmDiscard = false;
                            root.forceActiveFocus();
                        }
                    }
                    ScreenshotIconButton {
                        text: root.services.text('Discard')
                        iconSource: Qt.resolvedUrl('../../assets/icons/material/media/close-symbolic.svg')
                        onClicked: {
                            root.rememberStyle();
                            root.screenshot.close();
                        }
                    }
                }
            }
        }
    }
    MouseArea {
        // The canvas is frozen while text is typed; clicking away keeps the text instead of silently doing nothing.
        anchors.fill: parent
        visible: textInput.visible
        z: 9
        onPressed: root.commitText()
    }
    TextArea {
        id: textInput
        visible: false
        z: 10
        x: root.textPoint ? Math.max(8, Math.min(parent.width - width - 8, canvas.viewPoint(root.textPoint).x)) : 0
        y: root.textPoint ? Math.max(8, Math.min(parent.height - height - 8, canvas.viewPoint(root.textPoint).y)) : 0
        width: Math.min(360, parent.width - 16)
        height: Math.max(54, Math.min(180, contentHeight + 16))
        color: Theme.tokens.text
        selectionColor: Theme.tokens.accent
        font.family: Theme.tokens.fontFamily
        font.pixelSize: Math.max(12, root.fontSize * canvas.imageScale)
        wrapMode: TextEdit.Wrap
        placeholderText: root.services.text('Enter text')
        padding: Metrics.space2
        background: ContinuousSurface {
            fill: textInput.activeFocus ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.accent, 0.12)) : Theme.tokens.surface
            extent: 16
        }
        Keys.onPressed: function (event) {
            if (event.key === Qt.Key_Escape) {
                root.cancelText();
                event.accepted = true;
            } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                root.commitText();
                event.accepted = true;
            }
        }
    }
}
