import QtQuick
import Quickshell
import qs.theme
import qs.components
import '../../logic/bar-density.mjs' as Density
import '../../logic/workspaces.mjs' as Workspaces
import '../../logic/bar-behaviour.mjs' as Behaviour
import '../../logic/bar-attachment.mjs' as BarAttachment

Item {
    id: root
    objectName: "pentad-bar-face"
    readonly property point pointerGlobalOrigin: Qt.point(QsWindow.window && QsWindow.window.screen ? QsWindow.window.screen.x : 0,
        QsWindow.window && QsWindow.window.screen ? QsWindow.window.screen.y : 0)
    required property var services
    required property string outputId
    property bool workspaceHeld: false
    property var brightness: null
    readonly property var layout: services.config.documents.layout
    property var islandState: services && services.activity ? services.activity : null
    // Settings → Bar → Transparent background: no strip at rest, so the wallpaper shows to the top edge.
    // The parts that sit on the strip (the window title, the status row) get capsules of the strip's
    // colour, and the capsules that are there anyway (workspaces, island, wings) stay as they are. The
    // strip fills in only while the bar has the keyboard and while karaoke hangs from the island,
    // which flows out of the strip's lower edge. At rest an anchored hint or menu uses the
    // visible capsule of its owning control instead of the hidden strip.
    readonly property bool transparent: layout.barTransparent === true
    readonly property bool stripShown: !transparent || keyboardActive
        || (!!islandState && islandState.karaoke === true)
    readonly property bool capsuleMode: transparent && !stripShown
    property real stripOpacity: stripShown ? 1 : 0
    Behavior on stripOpacity { PentadEffectsAnimation {} }
    // A capsule is the workspace capsule's height, a hair inside the bar; its ends keep the same hair
    // from the screen's sides.
    readonly property real plateHeight: Math.min(36, height - 4)
    readonly property real platePad: Metrics.space3
    // A plate holds its slot as it is: every widget in a slot already keeps 4 px on each side
    // (BarSlot), the same padding as above and below a 28 px capsule in a 36 px plate and round the
    // island's open card (CenterPanel capsulePad). The centre's plates stand a plate's gap apart.
    readonly property real centerGap: transparent ? Metrics.space2 : Metrics.centerGap
    property real horizontalInset: Math.min(24, Math.max(transparent ? platePad + (height - plateHeight) / 2 : 12, Math.round(width * 0.0125)))
    readonly property real islandCenter: center.x + activity.x + activity.width / 2
    readonly property real centerLeft: center.x
    readonly property real centerRight: center.x + center.width
    readonly property real leftContentRight: left.x + left.width
    readonly property real rightContentLeft: right.x
    // The left content without the window title, with the workspace strip at rest: the strip grows on
    // hover only into the room the telemetry wing leaves, and the title takes whatever is left.
    readonly property real leftRestingWidth: {
        const parts = [navigation.implicitWidth, workspaces.visible ? workspaces.restingWidth : 0]
            .filter(function(part) { return part > 0; });
        return parts.reduce(function(sum, part) { return sum + part; }, 0) + Math.max(0, parts.length - 1) * left.spacing;
    }
    // The three bar sections as the layout editor needs them, in window coordinates: where each
    // section may take a drop, and where its widgets stand now. A wing the bar has hidden reports none.
    function layoutProbe() {
        const origin = root.mapToItem(null, 0, 0);
        const island = activity.mapToItem(null, 0, 0);
        const seam = Metrics.centerGap / 2;
        const wing = function(slot) { return slot.enabled ? slot.placementRects() : []; };
        const room = function(slot) { return slot.enabled ? slot.placementGaps() : []; };
        return {
            height: root.height,
            left: { x: origin.x, width: island.x - seam - origin.x, entries: navigation.placementRects().concat(wing(telemetry)),
                gaps: navigation.placementGaps().concat(room(telemetry)) },
            center: { x: island.x - seam, width: activity.width + 2 * seam, entries: activity.placementRects(), gaps: activity.placementGaps() },
            right: { x: island.x + activity.width + seam, width: origin.x + root.width - island.x - activity.width - seam,
                entries: wing(tools).concat(system.placementRects()), gaps: room(tools).concat(system.placementGaps()) }
        };
    }
    readonly property real titleMinimum: 120
    readonly property real titleRoom: center.x - Metrics.statusGap - left.x - leftRestingWidth - (leftRestingWidth > 0 ? left.spacing : 0)
    property bool telemetryShown: false
    property bool toolsShown: false
    // The right side as planning sees it: the privacy capsule's one-dot room counts whether it shows or
    // not, so a push-to-talk press never changes which wings fit; at rest its room stays empty. Screen recording
    // is rare, so its icon counts only while recording, as a Row would lay it out. Every input here is
    // an item's own width or the recording state, never the outer Row's laid-out width, so planning
    // never sees a state between the icon's change and the Row's next relayout.
    readonly property bool recordingShown: desktopState.kind === 'ready' && !!desktopState.value.recording
    // The replay mark counts while it shows: it changes when replay starts or stops, not mid-game.
    readonly property real rightPlannedWidth: Density.rowWidth([replay.visible ? replay.width : 0, privacy.plannedWidth,
        recordingShown ? recording.width : 0, steadyRight.width], right.spacing) + rightPlatePad
    // Under a transparent bar the status row's plate reaches one padding past the row, so the row
    // steps in by that much: the plate's outer end keeps the same inset as the workspace capsule's
    // on the left, and the bar's two ends mirror each other.
    readonly property real rightPlatePad: transparent ? platePad : 0
    readonly property var wingInputs: ({ width: width, inset: horizontalInset, gap: Metrics.centerGap,
        spacing: Metrics.statusGap, island: activity.width, left: leftRestingWidth, right: rightPlannedWidth,
        telemetry: telemetry.implicitWidth, tools: tools.implicitWidth })
    onWingInputsChanged: planWings()
    Component.onCompleted: planWings()
    function planWings() {
        const plan = Density.planWings(wingInputs, { telemetry: telemetryShown, tools: toolsShown });
        telemetryShown = plan.telemetry;
        toolsShown = plan.tools;
    }
    readonly property real renderedHeight: Math.max(height, (height - activity.height) / 2 + activity.visualHeight)
    readonly property var inputRegions: activity.inputRegions
    readonly property alias workspaceSwitcher: workspaces
    readonly property var workspaceState: services.hyprland.state
    readonly property var desktopState: services.desktop.state
    readonly property color ink: Theme.tokens.textStrong
    readonly property string identityFont: Qt.fontFamilies().indexOf('Google Sans Flex') >= 0 ? 'Google Sans Flex' : Theme.tokens.fontFamily
    // Map the actual owning plate, not an icon's box (which is often shorter than its capsule).
    // Only the surveyed ancestors qualify; a control in an empty gutter has no painted join.
    function attachmentFor(control) {
        if (!capsuleMode || !control || control === root || !control.visible || control.width <= 0)
            return null;
        let plate = null;
        for (let item = control; item && item !== root; item = item.parent) {
            if (!plate && item.widgetAttachmentPlate && item.widgetAttachmentPlate.visible)
                plate = item.widgetAttachmentPlate;
            else if (!plate && item === activeTitle) plate = titlePlate;
            else if (!plate && item === workspaces) plate = workspaces.attachmentPlate;
            else if (!plate && item === telemetry) plate = telemetryPlate;
            else if (!plate && item === tools) plate = toolsPlate;
            else if (!plate && item === activity) plate = islandPlateItem;
            else if (!plate && item === right) plate = rightPlate;
            // Keep reading the scene transform of the trigger's chain: mapToItem by itself
            // doesn't make QML re-evaluate when a row moves, scales, or is translated.
            item.x; item.y; item.width; item.height; item.scale;
        }
        if (!plate || !plate.visible || plate.opacity <= 0 || plate.width <= 0 || plate.height <= 0)
            return null;
        for (let item = plate; item && item !== root; item = item.parent) {
            item.x; item.y; item.width; item.height; item.scale;
        }
        const start = control.mapToItem(root, 0, 0), end = control.mapToItem(root, control.width, control.height);
        const a = plate.mapToItem(root, 0, 0), b = plate.mapToItem(root, plate.width, plate.height);
        return BarAttachment.plateAttachment({ x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y },
            { x: start.x, width: end.x - start.x }, plate.radius);
    }
    readonly property alias islandPlate: islandPlateItem
    readonly property alias tooltip: sharedTooltip
    PentadToolTip {
        id: sharedTooltip
        sharedRenderer: true
        visible: false
        ready: true
        anchorItem: sourceTooltip ? sourceTooltip.anchorItem : root
        text: sourceTooltip ? sourceTooltip.text : ""
        detail: sourceTooltip ? sourceTooltip.detail : ""
        sizeMode: sourceTooltip ? sourceTooltip.activeBarSizeMode : "auto"
        animateContent: !sourceTooltip || sourceTooltip.animateContent
        direction: sourceTooltip ? sourceTooltip.direction : 1
        onVisibleChanged: ready = true
    }
    signal sideRequested(string side)
    signal sideHovered(string side)
    signal activityHovered()
    signal activityRequested(string instanceId)
    signal actionRequested(string action)

    // ---- keyboard (BarWindow.keyboardActive) ----
    // Left/Right (and Tab) step through every focusable part of the bar in reading order, Home/End
    // jump to the ends, Enter or Space opens what has focus, Escape gives the keyboard back.
    property bool keyboardActive: false
    signal keyboardLeaveRequested()
    function text(source, args) { return typeof services.text === 'function' ? services.text(source, args) : source; }
    function inBar(item) {
        for (let node = item; node; node = node.parent)
            if (node === root) return true;
        return false;
    }
    function isAncestor(item, other) {
        for (let node = other ? other.parent : null; node; node = node.parent)
            if (node === item) return true;
        return false;
    }
    // Focusable parts in reading order. A part that holds focusable parts of its own (the workspace
    // capsule around its workspaces) gives way to them.
    function keyboardStops() {
        const found = [];
        const first = root.nextItemInFocusChain(true);
        let item = first;
        for (let guard = 0; item && guard < 400; guard++) {
            if (item !== root && inBar(item) && item.visible && item.enabled && item.width >= 1 && found.indexOf(item) < 0)
                found.push(item);
            item = item.nextItemInFocusChain(true);
            if (item === first) break;
        }
        const leaves = found.filter(item => !found.some(other => other !== item && isAncestor(item, other)));
        const boxes = leaves.map(item => { const at = item.mapToItem(root, 0, 0); return { x: at.x, width: item.width }; });
        return Behaviour.readingOrder(boxes, root.width).map(index => leaves[index]);
    }
    function focusedStop(stops) {
        const current = Window.activeFocusItem;
        return stops.findIndex(stop => stop === current || isAncestor(stop, current));
    }
    function focusKeyboard(where) {
        const stops = keyboardStops();
        const index = Behaviour.step(stops.length, focusedStop(stops), where === 'first' ? 'home' : where);
        if (index >= 0) stops[index].forceActiveFocus(Qt.TabFocusReason);
        focusRing.refresh();
    }
    function clearKeyboardFocus() {
        const current = Window.activeFocusItem;
        if (current && inBar(current)) current.focus = false;
        focusRing.refresh();
    }
    Shortcut { enabled: root.keyboardActive; sequences: ["Right", "Tab"]; onActivated: root.focusKeyboard('next') }
    Shortcut { enabled: root.keyboardActive; sequences: ["Left", "Backtab"]; onActivated: root.focusKeyboard('previous') }
    Shortcut { enabled: root.keyboardActive; sequence: "Home"; onActivated: root.focusKeyboard('home') }
    Shortcut { enabled: root.keyboardActive; sequence: "End"; onActivated: root.focusKeyboard('end') }
    Shortcut { enabled: root.keyboardActive; sequence: "Escape"; onActivated: root.keyboardLeaveRequested() }
    implicitHeight: layout.barHeight

    // What a widget in a bar section asks for: 'left' and 'right' open that side's menu, the rest is a desktop action.
    function slotAction(action) {
        if (action === 'left' || action === 'right') sideRequested(action);
        else actionRequested(action);
    }
    function systemHasClock(placements) {
        return placements.some(function(item) { return item.moduleId === 'pentad.clock'; });
    }

    Rectangle {
        objectName: "bar-strip"
        anchors.fill: parent
        color: Theme.tokens.surface
        opacity: root.stripOpacity
        visible: opacity > 0
    }
    // The island's capsule in the transparent bar: the idle island is the logo alone, which the
    // wallpaper would swallow; around a running island it is a thin ring of the strip's colour.
    Rectangle {
        id: islandPlateItem
        objectName: "bar-island-plate"
        readonly property bool populated: activity.width > 0
        visible: root.transparent && populated && opacity > 0
        // The open notch's row is its own capsule, which the card flows out of: the plate gives way.
        // It widens with the island and holds until the island has made all the row's room; the
        // capsule that takes its place then is the same shape, one layer padding wider.
        readonly property real notchLead: root.islandState && root.islandState.notchOutput === root.outputId
            ? Math.max(0, Math.min(1, root.islandState.notchLead || 0)) : 0
        opacity: notchLead < 1 ? 1 : 0
        width: Math.max(activity.width, root.plateHeight) + 2 * Metrics.space1 * notchLead
        height: root.plateHeight
        x: center.x + activity.x + (activity.width - width) / 2
        anchors.verticalCenter: parent.verticalCenter
        radius: height / 2
        color: Theme.tokens.surface
    }
    // The telemetry's and the tools' plates: their own capsules sit inside, one padding in.
    component CentrePlate: Rectangle {
        required property Item slotItem
        objectName: "bar-centre-plate"
        visible: root.transparent && slotItem.enabled && slotItem.width > 0
        opacity: slotItem.opacity
        x: center.x + slotItem.x
        width: slotItem.width
        height: root.plateHeight
        anchors.verticalCenter: parent.verticalCenter
        radius: height / 2
        color: Theme.tokens.surface
    }
    CentrePlate { id: telemetryPlate; slotItem: telemetry }
    CentrePlate { id: toolsPlate; slotItem: tools }
    // The status row's capsule in the transparent bar (the title's own lives in the title).
    Rectangle {
        id: rightPlate
        objectName: "bar-right-plate"
        visible: root.transparent && right.width > 0
        x: right.x - root.platePad
        width: right.width + 2 * root.platePad
        height: root.plateHeight
        anchors.verticalCenter: parent.verticalCenter
        radius: height / 2
        color: Theme.tokens.surface
    }
    MouseArea {
        anchors.fill: parent
        property real leftWheelRemainder: 0
        property real rightWheelRemainder: 0
        hoverEnabled: true
        onExited: { leftWheelRemainder = 0; rightWheelRemainder = 0; }
        // The center belongs to the island; side menus and level scrolling live on the sides only.
        function inCenter(x) { return x >= center.x && x <= center.x + center.width }
        onPressed: function(event) {
            if (!inCenter(event.x)) root.sideRequested(event.x < width / 2 ? 'left' : 'right');
        }
        onWheel: function(event) {
            event.accepted = true;
            if (inCenter(event.x)) {
                leftWheelRemainder = 0;
                rightWheelRemainder = 0;
                return;
            }
            const rightSide = event.x >= width / 2;
            const delta = event.angleDelta.y !== 0 ? event.angleDelta.y / 120 : event.pixelDelta.y / 40;
            let remainder = rightSide ? rightWheelRemainder : leftWheelRemainder;
            if (Math.sign(delta) !== Math.sign(remainder)) remainder = 0;
            remainder += delta;
            const steps = Math.trunc(remainder);
            if (rightSide) { rightWheelRemainder = remainder - steps; leftWheelRemainder = 0; }
            else { leftWheelRemainder = remainder - steps; rightWheelRemainder = 0; }
            if (steps && rightSide) root.services.audio.adjustVolume('output', steps);
            else if (steps && root.brightness) root.brightness.nudge(steps);
        }
    }
    readonly property string hoveredSide: barHover.hovered
        ? (barHover.point.position.x < width / 2 ? 'left' : 'right') : ''
    onHoveredSideChanged: if (hoveredSide) sideHovered(hoveredSide)
    // The center island opens the activity menu, so hovering it prepares that menu as well.
    readonly property bool centerHovered: barHover.hovered && barHover.point.position.x >= center.x
        && barHover.point.position.x <= center.x + center.width
    onCenterHoveredChanged: if (centerHovered) activityHovered()
    HoverHandler { id: barHover }
    Row {
        id: left
        x: root.horizontalInset
        height: parent.height
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.space2
        BarSlot { id: navigation; services: root.services; slot: 'navigation'; outputId: root.outputId; height: parent.height; onActivated: function(action) { root.slotAction(action) } }
        WorkspaceSwitcher {
            id: workspaces
            services: root.services
            outputId: root.outputId
            held: root.workspaceHeld
            maximumWidth: center.x - Metrics.statusGap - left.x - x
            presentationSuppressed: !!root.services.navigation && root.services.navigation.active
            // The active window title next to the capsule belongs to the same hover zone.
            barRegionHovered: barHover.hovered
                && barHover.point.position.x >= left.x + workspaces.x - 40
                && barHover.point.position.x <= left.x + 40 + (activeTitle.visible
                    ? activeTitle.x + activeTitle.width : workspaces.x + workspaces.width)
            visible: root.layout.showWorkspaces && choices.length > 0
            height: root.height
        }
        // The focused window's class and title, or the Pentad desktop when the visible workspace is
        // empty (the workspace capsule then shows the colour mark, so the name stands alone here).
        // Both lines elide inside the room before the centre; nothing is cut mid-glyph.
        Item {
            id: activeTitle
            objectName: "active-window-title"
            readonly property var titleState: root.workspaceState.kind === 'ready'
                ? Workspaces.activeTitleState(root.workspaceState.value, root.outputId) : null
            readonly property bool desktop: !!titleState && titleState.kind === 'desktop'
            readonly property real room: Math.max(0, center.x - left.x - x - 8)
            // Room for the capsule around the text in the transparent bar.
            readonly property real pad: root.transparent ? root.platePad : 0
            readonly property real inkWidth: desktop ? desktopIdentity.implicitWidth : Math.max(appLine.implicitWidth, titleLine.implicitWidth)
            visible: root.layout.showActiveTitle && root.titleRoom >= root.titleMinimum && !!titleState
            width: visible ? Math.min((desktop ? desktopIdentity.implicitWidth : 320) + 2 * pad, room) : 0
            height: parent.height
            clip: true
            Rectangle {
                id: titlePlate
                objectName: "active-window-title-plate"
                visible: root.transparent
                width: Math.min(parent.width, activeTitle.inkWidth + 2 * activeTitle.pad)
                height: root.plateHeight
                anchors.verticalCenter: parent.verticalCenter
                radius: height / 2
                color: Theme.tokens.surface
            }
            Column {
                id: windowTitle
                objectName: "active-window-title-text"
                visible: !activeTitle.desktop
                x: activeTitle.pad
                width: parent.width - 2 * activeTitle.pad
                anchors.verticalCenter: parent.verticalCenter
                // The app line and the title touch, never overlap: at -2 the caption's descenders met the title's caps.
                spacing: 0
                Text { id: appLine; textFormat: Text.PlainText; width: parent.width; height: 12; text: activeTitle.titleState && !activeTitle.desktop ? activeTitle.titleState.appClass : ''; color: Theme.tokens.textMuted; font.family: root.identityFont; font.pixelSize: Metrics.textCaption; font.weight: 450; renderType: Text.NativeRendering; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
                Text { id: titleLine; textFormat: Text.PlainText; width: parent.width; height: 15; text: activeTitle.titleState && !activeTitle.desktop ? activeTitle.titleState.title : ''; color: Theme.tokens.text; font.family: root.identityFont; font.pixelSize: Metrics.textBody; font.weight: 400; renderType: Text.NativeRendering; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight }
            }
            // A click on the name opens the app menu; at rest the title looks exactly as before.
            MouseArea {
                objectName: "active-window-title-menu"
                anchors.fill: parent
                enabled: !activeTitle.desktop
                cursorShape: Qt.PointingHandCursor
                onClicked: appMenu.open(false)
            }
            AppMenu {
                id: appMenu
                services: root.services
                anchorItem: windowTitle
            }

            Row {
                id: desktopIdentity
                objectName: "empty-desktop-identity"
                visible: activeTitle.desktop
                x: activeTitle.pad
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space2
                PentadText {
                    id: desktopLabel
                    objectName: "empty-desktop-label"
                    wrapMode: Text.NoWrap
                    maximumLineCount: 1
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, activeTitle.room - 2 * activeTitle.pad)
                    text: typeof root.services.text === 'function' ? root.services.text('Pentad desktop') : 'Pentad desktop'
                    font.family: root.identityFont
                    font.weight: 500
                    renderType: Text.NativeRendering
                    elide: Text.ElideRight
                }
            }
        }
    }
    // The island sits on the bar's physical centre and each wing takes room only from its own half (see
    // logic/bar-density.mjs). A wing that does not fit stays laid out but transparent and disabled, so
    // its natural width keeps steering the plan.
    Item {
        id: center
        readonly property real leading: root.telemetryShown ? telemetry.implicitWidth + root.centerGap : 0
        readonly property real trailing: root.toolsShown ? root.centerGap + tools.implicitWidth : 0
        x: Math.round((root.width - activity.width) / 2) - leading
        width: leading + activity.width + trailing
        height: parent.height
        BarSlot {
            id: telemetry
            services: root.services; slot: 'telemetry'; outputId: root.outputId
            x: activity.x - root.centerGap - width
            height: parent.height
            enabled: root.telemetryShown
            opacity: enabled ? 1 : 0
            onActivated: function(action) { root.slotAction(action) }
            Behavior on opacity { NumberAnimation { duration: Motion.state; easing.type: Motion.easeStandard } }
        }
        BarSlot {
            id: activity
            services: root.services; slot: 'center'; outputId: root.outputId
            x: center.leading
            height: parent.height
            onActivated: function(action, instanceId) { root.activityRequested(instanceId) }
        }
        BarSlot {
            id: tools
            services: root.services; slot: 'tools'; outputId: root.outputId
            x: activity.x + activity.width + root.centerGap
            height: parent.height
            enabled: root.toolsShown
            opacity: enabled ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.state; easing.type: Motion.easeStandard } }
            onActivated: function(action) { root.slotAction(action) }
        }
    }
    Row {
        id: right
        height: parent.height
        anchors.right: parent.right
        anchors.rightMargin: root.horizontalInset + root.rightPlatePad
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.statusGap
        ReplayIndicator { id: replay; services: root.services; anchors.verticalCenter: parent.verticalCenter }
        PrivacyIndicator {
            id: privacy
            services: root.services
            anchors.verticalCenter: parent.verticalCenter
            onMenuRequested: privacyMenu.open(false)
            PrivacyMenu { id: privacyMenu; services: root.services; anchorItem: privacy }
        }
        PentadIcon {
            id: recording
            visible: root.recordingShown
            source: Qt.resolvedUrl('../../assets/icons/material/videocam-symbolic.svg')
            color: Theme.tokens.error
            pixelSize: Metrics.statusIcon
            anchors.verticalCenter: parent.verticalCenter
            accessibleName: typeof root.services.text === 'function' ? root.services.text('Recording') : 'Recording'
        }
        // Everything after the privacy icons; its width is what planning measures.
        Row {
            id: steadyRight
            height: parent.height
            anchors.verticalCenter: parent.verticalCenter
            spacing: right.spacing
            BarTiles { objectName: "bar-pinned-tiles"; services: root.services; anchors.verticalCenter: parent.verticalCenter; onDetailsRequested: root.sideRequested('right') }
            TrayWidget { id: tray; objectName: "bar-tray-widget"; services: root.services; outputId: root.outputId; mode: root.layout.trayIcons; anchors.verticalCenter: parent.verticalCenter }
            Item {
                objectName: "tray-status-divider"
                width: 10
                height: Metrics.panelControl
                visible: tray.trayItems.length > 0
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    anchors.centerIn: parent
                    width: 4; height: 4; radius: 2
                    color: Theme.tokens.textMuted
                    opacity: 0.9
                }
            }
            KeyboardLayoutIndicator {
                objectName: "bar-keyboard-indicator"
                services: root.services
                ink: root.ink
                anchors.verticalCenter: parent.verticalCenter
            }
            UpdatesIndicator { services: root.services; anchors.verticalCenter: parent.verticalCenter }
            StatusCluster { id: statusCluster; objectName: "bar-status-cluster"; services: root.services; onActivated: root.sideRequested('right') }
            Item {
                objectName: "clock-status-divider"
                width: 10; height: Metrics.panelControl
                visible: root.systemHasClock(system.placements)
                anchors.verticalCenter: parent.verticalCenter
                Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: 2; color: Theme.tokens.textMuted; opacity: 0.9 }
            }
            MeetingChip {
                id: meetingChip
                services: root.services
                anchors.verticalCenter: parent.verticalCenter
                onMenuRequested: meetingMenu.open(false)
                MeetingMenu { id: meetingMenu; services: root.services; anchorItem: meetingChip; onCalendarRequested: root.sideRequested('right') }
            }
            BarSlot { id: system; objectName: "bar-system-slot"; services: root.services; slot: 'system'; outputId: root.outputId; height: parent.height; anchors.verticalCenter: parent.verticalCenter; onActivated: function(action) { if (action === 'left' || action === 'right') root.sideRequested(action) } }
        }
    }
    // Keyboard stops for the parts without a control of their own, in no particular order: the bar
    // sorts every stop by position.
    BarKeyStop { cover: navigation; armed: root.keyboardActive; name: root.text('Tools panel'); onTriggered: root.sideRequested('left') }
    BarKeyStop { cover: activeTitle; armed: root.keyboardActive && !activeTitle.desktop; name: root.text('App menu'); onTriggered: appMenu.open(true) }
    // The island has stops of its own: the main island, the bubble and the light (LiveIsland).
    BarKeyStop { cover: privacy; armed: root.keyboardActive; name: privacy.hint; onTriggered: privacyMenu.open(true) }
    BarKeyStop { cover: meetingChip; armed: root.keyboardActive; name: meetingChip.Accessible.name; onTriggered: meetingMenu.open(true) }
    BarKeyStop { cover: replay; armed: root.keyboardActive && !!replay.capture; name: replay.hint; onTriggered: replay.capture.toggleOverlay() }
    BarKeyStop { cover: statusCluster; armed: root.keyboardActive; name: root.text('Control center'); onTriggered: root.sideRequested('right') }
    BarKeyStop { cover: system; armed: root.keyboardActive; name: root.text('Clock'); onTriggered: root.sideRequested('right') }
    // One focus ring for the whole bar, drawn only while the bar has the keyboard: a capsule edge just
    // outside whatever has focus. The parts keep their own look; nothing is drawn for the pointer.
    Rectangle {
        id: focusRing
        objectName: "bar-keyboard-focus-ring"
        property Item target: null
        function refresh() {
            const current = root.keyboardActive ? Window.activeFocusItem : null;
            target = current && root.inBar(current) && current !== root ? current : null;
            if (!target) return;
            const at = target.mapToItem(root, 0, 0);
            const inset = Metrics.focusRing + 1;
            x = Math.round(at.x) - inset;
            y = Math.max(0, Math.round(at.y) - inset);
            width = Math.round(target.width) + 2 * inset;
            height = Math.min(root.height - y, Math.round(target.height) + 2 * inset);
        }
        visible: root.keyboardActive && target !== null
        z: 100
        radius: height / 2
        color: "transparent"
        border.width: Metrics.focusRing
        border.color: Theme.tokens.accent
        Connections {
            target: root.Window.window
            enabled: root.keyboardActive
            function onActiveFocusItemChanged() { focusRing.refresh() }
        }
        // Parts move as the bar relayouts (a wing appears, the island grows); follow them while shown.
        Timer {
            interval: 120
            repeat: true
            running: focusRing.visible
            onTriggered: focusRing.refresh()
        }
    }
}
