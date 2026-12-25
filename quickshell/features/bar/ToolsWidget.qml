pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/bar-tools.mjs" as Tools
import "../../logic/capture.mjs" as Capture
import "../../logic/tool-feedback.mjs" as Feedback

Item {
    id: root
    objectName: "quick-tools-widget"
    required property var services
    // On a side bar the two pills stand under each other and their buttons run down.
    property bool vertical: false
    signal activated(string action)
    readonly property var desktopState: services && services.desktop ? services.desktop.state : null
    readonly property var notificationState: services && services.notifications ? services.notifications.state : null
    readonly property var toolConfig: services && services.config ? services.config.documents.layout.barTools : null
    readonly property var shown: Tools.visibleTools(toolConfig)
    readonly property int toggleCount: shown.toggles.length
    readonly property int actionCount: shown.actions.length
    property var contextControl: null
    property var contextAction: null
    readonly property bool recordingContext: !!contextAction && (contextAction.action === 'record' || contextAction.action === 'screenshot')
    readonly property bool recordingLocked: stateOf('record').active || stateOf('record').pending
    // Set while this bar waits for the area capture of an image search that asks for an engine.
    property bool awaitingSearch: false
    property string busyAction: ""
    // The button that shows a finished tool's result for a moment, and the result's tone ('success' or 'error').
    property string flashAction: ""
    property string flashTone: ""
    function flash(action, tone) {
        if (!actions.some(function(item) { return item.action === action; })) return;
        flashAction = action;
        flashTone = tone;
        flashEnd.restart();
    }
    Timer { id: flashEnd; interval: Feedback.FLASH_MS; onTriggered: { root.flashAction = ""; root.flashTone = ""; } }
    // A tool's own button shows its result; the Capture button shows the result of every tool it stands for.
    function showResult(kind, feedback) {
        if (!feedback) return;
        flash(kind, feedback.tone);
        if (Feedback.captureKinds.indexOf(kind) >= 0 && !actions.some(function(item) { return item.action === kind; }))
            flash("screenshot", feedback.tone);
    }
    readonly property Item barItem: {
        let item = parent;
        while (item) {
            if (item.objectName === "pentad-bar-face") return item;
            item = item.parent;
        }
        return null;
    }
    property int hoveredIndex: -1
    property int lastHoveredIndex: 0
    onHoveredIndexChanged: if (hoveredIndex >= 0) lastHoveredIndex = hoveredIndex
    readonly property int togglesWidth: toggleCount > 0 ? 2 + toggleCount * 26 : 0
    readonly property int actionsWidth: actionCount * 28
    readonly property int pillGap: toggleCount > 0 && actionCount > 0 ? 8 : 0
    function controlX(index) {
        return index < toggleCount ? 2 + index * 26 : togglesWidth + pillGap + 2 + (index - toggleCount) * 28;
    }
    function text(source, args) { return typeof services.text === "function" ? services.text(source, args) : source; }
    function showContext(control, action) {
        const sameTrigger = contextControl === control;
        contextControl = control;
        contextAction = action;
        if (contextMenu.opened && !sameTrigger) contextMenu.open();
        else contextMenu.toggle();
        Qt.callLater(function() {
            if (contextScroll.scrollViewport) contextScroll.scrollViewport.contentY = 0;
        });
    }
    // A bar wing without room stays laid out but disabled, so leaving the bar arrives here.
    onEnabledChanged: if (!enabled) { contextMenu.close(); searchMenu.close(); }
    function actionName(id) {
        return id === "imageSearch" ? "image-search" : id === "qrScan" ? "qr-scan" : id === "audioOutput" ? "audio-output" : id;
    }
    function iconUrl(path) { return Qt.resolvedUrl("../../assets/icons/material/" + path); }
    // Saving audio options changes the layout document, not the set of buttons. Keep the
    // delegates (including the open menu's anchor) if only those options changed.
    readonly property string visibleToolIds: shown.toggles.concat(shown.actions).map(tool => tool.id).join(',')
    readonly property var actions: visibleToolIds ? visibleToolIds.split(',').map(function(id) {
        const tool = Tools.barTools.find(entry => entry.id === id);
        return { id: tool.id, kind: tool.kind, action: root.actionName(tool.id), icon: root.iconUrl(tool.icon), label: tool.label };
    }) : []
    readonly property var engines: Tools.enabledEngines(toolConfig)
    // Active, available and pending state of one tool; every source is read here so bindings follow it.
    function stateOf(action) {
        const desktop = desktopState && desktopState.value ? desktopState.value : null;
        const ready = !!desktopState && desktopState.kind === "ready" && !!desktop
            && services.preview !== true && services.safeMode !== true;
        const toolBusy = !!desktop && desktop.toolBusy === true;
        const quick = services.quickSettings ? services.quickSettings.state : null;
        const quickValue = quick && quick.kind === "ready" ? quick.value : null;
        const quickPending = function(kind) {
            return !!quickValue && quickValue.busy && !!services.quickSettings.operation
                && services.quickSettings.operation.kind === kind;
        };
        const profile = services.power ? services.power.profileState : null;
        const profileValue = profile && profile.kind === "ready" ? profile.value : null;
        if (action === "dnd") return { available: ready && !!notificationState && notificationState.status === "available",
            active: !!notificationState && (notificationState.dnd === true || notificationState.focus === true), pending: false };
        if (action === "inhibit") return { available: ready, active: ready && desktop.inhibited === true, pending: ready && desktop.inhibitPending === true };
        if (action === "record") return { available: ready, active: ready && desktop.recording === true, pending: ready && desktop.recordPending === true };
        // Capture stands for the area tools: it turns into the stop button while recording and shows
        // their work while one of them runs.
        if (action === "screenshot") return { available: ready, active: ready && desktop.recording === true,
            pending: ready && (desktop.recordPending === true || Feedback.captureKinds.indexOf(desktop.toolWorking || "") >= 0) };
        if (action === "focus") return { available: ready, active: ready && desktop.focus === true, pending: false };
        if (action === "night") return { available: !!quickValue && quickValue.nightAvailable === true, active: !!quickValue && quickValue.night === true, pending: quickPending("night") };
        if (action === "bluetooth") return { available: !!quickValue && quickValue.bluetoothAvailable === true, active: !!quickValue && quickValue.bluetooth === true,
            pending: quickPending("bluetooth") };
        if (action === "airplane") return { available: !!quickValue && quickValue.airplaneAvailable === true, active: !!quickValue && quickValue.airplane === true,
            pending: quickPending("airplane") };
        if (action === "saver") return { available: !!profileValue, active: !!profileValue && profileValue.actual === "power-saver",
            pending: !!profileValue && profileValue.pending === true };
        if (action === "overnight") {
            const overnight = services.overnight || null;
            return { available: !!overnight && overnight.available === true, active: !!overnight && overnight.active === true,
                pending: !!overnight && overnight.pending === true };
        }
        if (action === "privacy") return { available: !!services.notifications, active: !!services.notifications && services.notifications.privacy === true, pending: false };
        if (Tools.scriptActions.indexOf(action) >= 0)
            return { available: ready && !toolBusy, active: false, pending: toolBusy && root.busyAction === action };
        return { available: ready, active: false, pending: false };
    }
    function overnightStatus() {
        const endsAt = services.overnight ? services.overnight.endsAt : 0;
        return endsAt > 0 ? text("On until {time}", { time: Qt.formatTime(new Date(endsAt), "HH:mm") })
            : text("On until turned off");
    }
    function activate(action) {
        // While recording, Capture is the stop button.
        if (action === "screenshot" && stateOf("screenshot").active) action = "record";
        if (Tools.scriptActions.indexOf(action) >= 0) busyAction = action;
        awaitingSearch = action === "image-search" && Tools.searchPlan(toolConfig).kind === "ask";
        activated(action);
    }
    readonly property alias contextPopup: contextMenu
    readonly property alias searchPopup: searchMenu
    readonly property alias buttonRepeater: controls
    implicitWidth: row.width
    implicitHeight: row.height

    Connections {
        target: root.services ? root.services.desktop : null
        ignoreUnknownSignals: true
        function onToolFinished(kind, result) {
            root.showResult(kind, Feedback.feedbackFor(kind, result, root.text));
        }
        function onCommandFinished(requestId, result) {
            if (!root.awaitingSearch) return;
            root.awaitingSearch = false;
            if (!result.ok || result.reason !== "choose") return;
            const control = controls.itemAt(root.actions.findIndex(function(item) { return item.action === "image-search"; }));
            if (!control) return;
            root.contextControl = control;
            searchMenu.open();
        }
    }

    Connections {
        target: root.services ? root.services.screenshot : null
        ignoreUnknownSignals: true
        function onExported(closeAfter) {
            if (closeAfter) root.showResult("screenshot", Feedback.exportFeedback(root.services.screenshot.lastExport, root.text));
        }
    }

    Item {
        id: row
        readonly property real length: root.togglesWidth + root.pillGap + root.actionsWidth
        width: root.vertical ? 28 : length
        height: root.vertical ? length : 28
        anchors.centerIn: parent
        Rectangle {
            objectName: "quick-tool-toggles"
            x: 0
            y: 0
            width: root.vertical ? 28 : root.togglesWidth
            height: root.vertical ? root.togglesWidth : 28
            radius: Metrics.radiusCard
            visible: root.toggleCount > 0
            color: Theme.tokens.surfaceRaised
        }
        Rectangle {
            objectName: "quick-tool-actions"
            x: root.vertical ? 0 : root.togglesWidth + root.pillGap
            y: root.vertical ? root.togglesWidth + root.pillGap : 0
            width: root.vertical ? 28 : root.actionsWidth
            height: root.vertical ? root.actionsWidth : 28
            radius: Metrics.radiusCard
            visible: root.actionCount > 0
            color: Theme.tokens.surfaceRaised
        }
        Rectangle {
            id: hoverIndicator
            objectName: "tools-hover-indicator"
            readonly property real place: root.controlX(root.lastHoveredIndex)
            property real along: place
            y: root.vertical ? along : 2
            width: 24
            height: 24
            radius: height / 2
            color: Theme.tokens.surfaceOverlay
            opacity: root.hoveredIndex >= 0 ? 1 : 0
            x: root.vertical ? 2 : along
            property bool seen: false
            Behavior on along {
                enabled: hoverIndicator.seen && !Theme.tokens.reducedMotion
                NumberAnimation { duration: Motion.medium; easing.type: Motion.easeStandard }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.tokens.reducedMotion ? 0 : 180; easing.type: Motion.easeStandard } }
            onOpacityChanged: seen = opacity > 0
        }
        Repeater {
            id: controls
            model: root.actions
            delegate: Item {
                id: control
                required property var modelData
                required property int index
                readonly property var toolState: root.stateOf(modelData.action)
                readonly property bool active: toolState.active
                width: 24
                height: 24
                x: root.vertical ? 2 : root.controlX(index)
                y: root.vertical ? root.controlX(index) : 2
                readonly property bool actionAvailable: toolState.available || toolState.pending
                readonly property bool pending: toolState.pending
                // Capture while recording: a red stop button.
                readonly property bool stopsRecording: modelData.action === "screenshot" && active
                // A mode that is on is a tonal accent disc with an accent glyph, so it never reads as off.
                readonly property bool switchedOn: modelData.kind === "toggle" && active && !flashTone
                readonly property string flashTone: root.flashAction === control.modelData.action ? root.flashTone : ""
                opacity: actionAvailable ? 1 : 0.45
                // A press answers at once: the button gives under the pointer and springs back.
                property real pressScale: pointer.pressed && control.actionAvailable && !Theme.tokens.reducedMotion ? 0.86 : 1
                Behavior on pressScale {
                    enabled: !Theme.tokens.reducedMotion
                    SpringAnimation { spring: Motion.springSnappy; damping: Motion.springSnappyDamping; epsilon: 0.002 }
                }
                property real popScale: 1
                scale: pressScale * popScale
                // A failure shakes the button once, a success pops it.
                transform: Translate { id: shake }
                onFlashToneChanged: {
                    if (Theme.tokens.reducedMotion || !flashTone) return;
                    if (flashTone === "error") shakeAnimation.restart();
                    else popAnimation.restart();
                }
                SequentialAnimation {
                    id: shakeAnimation
                    NumberAnimation { target: shake; property: "x"; to: -3; duration: Motion.press; easing.type: Easing.OutQuad }
                    NumberAnimation { target: shake; property: "x"; to: 3; duration: Motion.press; easing.type: Easing.InOutQuad }
                    NumberAnimation { target: shake; property: "x"; to: -2; duration: Motion.press; easing.type: Easing.InOutQuad }
                    NumberAnimation { target: shake; property: "x"; to: 0; duration: Motion.press; easing.type: Easing.OutQuad }
                }
                SequentialAnimation {
                    id: popAnimation
                    PropertyAction { target: control; property: "popScale"; value: 0.8 }
                    SpringAnimation { target: control; property: "popScale"; to: 1; spring: Motion.springSnappy; damping: Motion.springSnappyDamping; epsilon: 0.002 }
                }
                Accessible.role: Accessible.Button
                Accessible.checkable: modelData.kind === "toggle"
                Accessible.checked: modelData.kind === "toggle" && active
                Accessible.name: actionAvailable ? root.text(modelData.label)
                    : root.text("{control} unavailable", { control: root.text(modelData.label) })
                Accessible.description: pending ? root.text("In progress") : ""
                Rectangle {
                    anchors.fill: parent
                    radius: Metrics.radiusLarge
                    color: control.flashTone === "success" ? Qt.alpha(Theme.tokens.success, 0.14)
                        : control.flashTone === "error" ? Qt.alpha(Theme.tokens.error, 0.14)
                        : root.contextControl === control && (contextMenu.opened || searchMenu.opened) ? Theme.tokens.surface
                        : control.active
                        ? (control.modelData.action === 'record' || control.stopsRecording ? Qt.alpha(Theme.tokens.error, 0.1)
                            : control.switchedOn ? Qt.alpha(Theme.tokens.accent, pointer.containsMouse ? 0.28 : 0.2)
                            : Theme.tokens.surfaceOverlay)
                        : control.pending ? Theme.tokens.surfaceOverlay : 'transparent'
                    Behavior on color { PentadColorAnimation {} }
                }
                PentadIcon {
                    anchors.centerIn: parent
                    source: control.flashTone === "success" ? root.iconUrl("screenshot/check-symbolic.svg")
                        : control.flashTone === "error" ? root.iconUrl("screenshot/error-symbolic.svg")
                        : control.stopsRecording ? root.iconUrl("activity/stop-circle-symbolic.svg")
                        : control.modelData.icon
                    pixelSize: Metrics.panelIcon
                    color: control.flashTone === "success" ? Theme.tokens.success
                        : control.flashTone === "error" || (control.modelData.action === 'record' || control.stopsRecording) && control.active
                        ? Theme.tokens.error
                        : control.switchedOn ? Theme.tokens.accent
                        : control.modelData.kind === "toggle" && !control.active
                            ? (pointer.containsMouse ? Theme.tokens.textStrong : Theme.tokens.textMuted) : Theme.tokens.textStrong
                    accessibleName: control.stopsRecording ? root.text("Stop recording") : root.text(control.modelData.label)
                }
                // Work in progress turns a ring around the button instead of hiding its icon.
                PentadProgressRing {
                    anchors.centerIn: parent
                    width: parent.width + 2
                    height: parent.height + 2
                    visible: control.pending && !control.flashTone
                    Accessible.ignored: true
                    running: visible
                }
                MouseArea {
                    id: pointer
                    objectName: "tools-input-" + control.modelData.action
                    anchors.fill: parent
                    focus: true
                    activeFocusOnTab: true
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: {
                        if (containsMouse) root.hoveredIndex = control.index;
                        else if (root.hoveredIndex === control.index) root.hoveredIndex = -1;
                    }
                    onPressed: function(event) {
                        if (event.button === Qt.RightButton) root.showContext(control, control.modelData);
                        else if (event.button === Qt.LeftButton && control.actionAvailable && !control.pending) root.activate(control.modelData.action);
                    }
                    Keys.onReturnPressed: if (control.actionAvailable && !control.pending) root.activate(control.modelData.action)
                    Keys.onSpacePressed: if (control.actionAvailable && !control.pending) root.activate(control.modelData.action)
                    Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                            root.showContext(control, control.modelData);
                            event.accepted = true;
                        }
                    }
                }
                PentadToolTip {
                    visible: pointer.containsMouse && !(root.contextControl === control && (contextMenu.opened || searchMenu.opened))
                    text: control.stopsRecording ? root.text("Stop recording") : root.text(control.modelData.label)
                }
            }
        }
    }
    AttachedPopover {
        id: contextMenu
        objectName: "tool-context-menu"
        anchorItem: root.contextControl
        barItem: root.barItem
        manager: root.services.popups || null
        pointerDismissEnabled: false
        contentHeightFollowsPopover: true
        contentItem: PentadScrollView {
            id: contextScroll
            readonly property var scrollViewport: contentItem
            implicitHeight: contextContent.implicitHeight
            implicitWidth: Math.max(root.recordingContext ? Metrics.settingsFieldWidth : 192,
                contextLabel.implicitWidth, contextStatus.implicitWidth)
            contentWidth: availableWidth
            contentHeight: contextContent.implicitHeight
            clip: true
            Column {
                id: contextContent
                width: contextScroll.availableWidth
                height: implicitHeight
                spacing: Metrics.space1
                Column {
                    width: parent.width
                    PentadText {
                        id: contextLabel
                        width: parent.width
                        role: "caption"
                        solid: true
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        text: root.contextAction ? root.text(root.contextAction.label) : ""
                    }
                    PentadText {
                        id: contextStatus
                        width: parent.width
                        role: "caption"
                        solid: true
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        color: Theme.tokens.textMuted
                        text: !root.contextControl || !root.contextControl.actionAvailable
                            ? root.text("Unavailable")
                            : root.contextControl.pending ? root.text("In progress…")
                            : root.contextAction && root.contextAction.action === "record" && root.stateOf('record').active
                                ? root.text("Recording")
                            : root.contextAction && root.contextAction.action === "image-search"
                                ? root.text("Search with…")
                            : root.contextAction && root.contextAction.action === "overnight" && root.contextControl.active
                                ? root.overnightStatus()
                                : ""
                        visible: text !== ""
                    }
                }
                RecordingControls {
                    id: recordingControls
                    objectName: 'recording-controls'
                    width: contextContent.width
                    services: root.services
                    visible: root.recordingContext
                    active: visible && contextMenu.opened
                    locked: root.recordingLocked
                    canStart: !!root.contextControl && root.contextControl.actionAvailable
                    preferredOutput: root.barItem ? root.barItem.outputId || "" : ""
                    onStartRequested: function(action) { contextMenu.close(); root.activate(action); }
                }
                // Other Capture tools do not use a recording preflight.
                Repeater {
                    model: root.contextAction && root.contextAction.action === 'screenshot'
                        ? Capture.captureMenu.filter(entry => Capture.recordingMenu.indexOf(entry) < 0) : []
                    delegate: PentadButton {
                        id: menuEntry
                        required property var modelData
                        objectName: "capture-menu-" + modelData.id
                        width: contextContent.width
                        controlHeight: 28
                        requestedEnabled: !!root.contextControl && root.contextControl.actionAvailable
                        text: root.text(menuEntry.modelData.label)
                        onClicked: { contextMenu.close(); root.activate(menuEntry.modelData.command); }
                    }
                }
                PentadButton {
                    visible: !!root.contextAction && root.contextAction.action === "screenshot"
                    width: contextContent.width
                    controlHeight: 28
                    text: root.text("Screenshot settings")
                    onClicked: { contextMenu.close(); root.activated("screenshot-settings"); }
                }
                Repeater {
                    model: root.contextAction && root.contextAction.action === "inhibit"
                        && !(root.desktopState && root.desktopState.value && root.desktopState.value.inhibited) ? Tools.inhibitDurations : []
                    delegate: PentadButton {
                        required property int modelData
                        width: contextContent.width
                        controlHeight: 28
                        requestedEnabled: !!root.contextControl && root.contextControl.actionAvailable && !root.contextControl.pending
                        text: Tools.durationLabel(modelData, root.text)
                        onClicked: { contextMenu.close(); root.activated("inhibit:" + modelData); }
                    }
                }
                Repeater {
                    model: root.contextAction && root.contextAction.action === "overnight"
                        && !(root.services.overnight && root.services.overnight.active) ? Tools.overnightEnds : []
                    delegate: PentadButton {
                        required property string modelData
                        width: contextContent.width
                        controlHeight: 28
                        requestedEnabled: !!root.contextControl && root.contextControl.actionAvailable && !root.contextControl.pending
                        text: modelData === "none" ? root.text("No end") : root.text("Until {time}", { time: modelData })
                        onClicked: { contextMenu.close(); root.activated("overnight:" + modelData); }
                    }
                }
                Repeater {
                    model: root.contextAction && root.contextAction.action === "image-search" ? root.engines : []
                    delegate: PentadButton {
                        required property var modelData
                        width: contextContent.width
                        controlHeight: 28
                        requestedEnabled: !!root.contextControl && root.contextControl.actionAvailable && !root.contextControl.pending
                        text: modelData.name
                        onClicked: { contextMenu.close(); root.activated("image-search:" + modelData.id); }
                    }
                }
            }
        }
    }
    // Opened after an area capture when image search is set to ask which engine to use.
    AttachedPopover {
        id: searchMenu
        objectName: "image-search-menu"
        // Opens after the area pick, with the cursor far from the bar: leaving must not dismiss it.
        pointerDismissEnabled: false
        anchorItem: root.contextControl
        barItem: root.barItem
        manager: root.services.popups || null
        contentItem: Item {
            implicitHeight: searchContent.height
            implicitWidth: Math.max(192, searchTitle.implicitWidth)
            width: implicitWidth
            Column {
                id: searchContent
                width: parent.width
                spacing: Metrics.space1
                PentadText {
                    id: searchTitle
                    width: parent.width
                    role: "caption"
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    text: root.text("Snippet copied · Ctrl+V on the page")
                }
                Repeater {
                    model: root.engines
                    delegate: PentadButton {
                        required property var modelData
                        width: searchContent.width
                        controlHeight: 28
                        text: modelData.name
                        onClicked: { searchMenu.close(); root.activated("image-open:" + modelData.id); }
                    }
                }
            }
        }
    }
}
