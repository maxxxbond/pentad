import QtQuick
import Quickshell
import qs.theme
import qs.components
import '../../logic/bar-edge.mjs' as BarEdge
import '../../logic/bar-behaviour.mjs' as Behaviour

// The bar on the left or right edge (BarPlace): the parts of BarFace in one column. The tools' slot and
// the workspaces stand at the top; the telemetry, the island and the quick tools in the middle; the
// status icons and the clock at the bottom. The window title has no place in a column.
// It offers its window what BarFace does (shell/EdgeBarWindow.qml).
Item {
    id: root
    objectName: "pentad-bar-face"
    required property var services
    required property string outputId
    property point windowOffset: Qt.point(0, 0)
    readonly property point pointerGlobalOrigin: Qt.point((QsWindow.window && QsWindow.window.screen ? QsWindow.window.screen.x : 0) + windowOffset.x,
        (QsWindow.window && QsWindow.window.screen ? QsWindow.window.screen.y : 0) + windowOffset.y)
    property bool workspaceHeld: false
    property var brightness: null
    property var islandState: null
    readonly property var layout: services.config.documents.layout
    // Transparent background: no strip at rest, each group on a plate of the strip's colour (BarFace).
    readonly property bool transparent: layout.barTransparent === true
    readonly property bool capsuleMode: transparent && !keyboardActive
    readonly property int inset: transparent ? Metrics.space2 : Metrics.space1 * 2
    readonly property int groupGap: Metrics.space3
    readonly property Item islandItem: island
    // The room of the top group, which takes a file drag (DragIngress).
    readonly property real leftContentStart: start.y
    readonly property real leftContentEnd: start.y + start.height
    readonly property real centerStart: middle.y
    readonly property var desktopState: services.desktop.state
    readonly property bool recordingShown: desktopState.kind === 'ready' && !!desktopState.value.recording

    signal sideRequested(string side)
    signal sideHovered(string side)
    signal activityHovered()
    signal activityRequested(string instanceId)
    signal actionRequested(string action)
    function text(source, args) { return typeof services.text === 'function' ? services.text(source, args) : source; }
    function slotAction(action) {
        if (action === 'left' || action === 'right') sideRequested(action);
        else actionRequested(action);
    }

    // The strip opens over the room it has at rest, so the plan counts the workspaces at rest.
    readonly property var plan: BarEdge.planColumn(height, inset, groupGap,
        navigation.implicitHeight + (workspaces.visible ? workspaces.restingWidth + (navigation.implicitHeight > 0 ? start.spacing : 0) : 0),
        island.implicitHeight, end.implicitHeight, [telemetry.implicitHeight, tools.implicitHeight])

    // ---- keyboard: BarFace's, along the column ----
    property bool keyboardActive: false
    signal keyboardLeaveRequested()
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
    function keyboardStops() {
        const found = [];
        const first = root.nextItemInFocusChain(true);
        let item = first;
        for (let guard = 0; item && guard < 400; guard++) {
            if (item !== root && inBar(item) && item.visible && item.enabled && item.height >= 1 && found.indexOf(item) < 0)
                found.push(item);
            item = item.nextItemInFocusChain(true);
            if (item === first) break;
        }
        const leaves = found.filter(item => !found.some(other => other !== item && isAncestor(item, other)));
        const boxes = leaves.map(item => ({ x: item.mapToItem(root, 0, 0).y, width: item.height }));
        return Behaviour.readingOrder(boxes, root.height).map(index => leaves[index]);
    }
    function focusKeyboard(where) {
        const stops = keyboardStops();
        const current = Window.activeFocusItem;
        const at = stops.findIndex(stop => stop === current || isAncestor(stop, current));
        const index = Behaviour.step(stops.length, at, where === 'first' ? 'home' : where);
        if (index >= 0) stops[index].forceActiveFocus(Qt.TabFocusReason);
        focusRing.refresh();
    }
    function clearKeyboardFocus() {
        const current = Window.activeFocusItem;
        if (current && inBar(current)) current.focus = false;
        focusRing.refresh();
    }
    Shortcut { enabled: root.keyboardActive; sequences: ["Down", "Tab"]; onActivated: root.focusKeyboard('next') }
    Shortcut { enabled: root.keyboardActive; sequences: ["Up", "Backtab"]; onActivated: root.focusKeyboard('previous') }
    Shortcut { enabled: root.keyboardActive; sequence: "Home"; onActivated: root.focusKeyboard('home') }
    Shortcut { enabled: root.keyboardActive; sequence: "End"; onActivated: root.focusKeyboard('end') }
    Shortcut { enabled: root.keyboardActive; sequence: "Escape"; onActivated: root.keyboardLeaveRequested() }
    property var keyParts: ({ status: null, clock: null })
    onKeyboardActiveChanged: if (keyboardActive) {
        const find = moduleId => system.viewFor(moduleId) || navigation.viewFor(moduleId);
        keyParts = { status: find('pentad.status'), clock: find('pentad.clock') };
    }

    Rectangle {
        objectName: "bar-strip"
        anchors.fill: parent
        color: Theme.tokens.surface
        opacity: root.capsuleMode ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { PentadEffectsAnimation {} }
    }
    component Plate: Rectangle {
        required property Item group
        visible: root.transparent && group.visible && group.height > 0
        x: group.x + (group.width - width) / 2
        y: group.y - Metrics.space1
        width: 40
        height: group.height + 2 * Metrics.space1
        radius: width / 2
        color: Theme.tokens.surface
    }
    Plate { group: start }
    Plate { group: middle }
    Plate { group: end }
    // Empty bar: a press opens the side menu of its half, the wheel sets the brightness or the volume.
    MouseArea {
        anchors.fill: parent
        property real pending: 0
        function half(y) { return y < root.height / 2 ? 'left' : 'right'; }
        function onIsland(y) { return y >= middle.y && y <= middle.y + middle.height; }
        onPressed: function(event) { if (!onIsland(event.y)) root.sideRequested(half(event.y)); }
        onWheel: function(event) {
            event.accepted = true;
            if (onIsland(event.y)) return;
            const delta = event.angleDelta.y !== 0 ? event.angleDelta.y / 120 : event.pixelDelta.y / 40;
            if (Math.sign(delta) !== Math.sign(pending)) pending = 0;
            pending += delta;
            const steps = Math.trunc(pending);
            pending -= steps;
            if (steps && half(event.y) === 'right') root.services.audio.adjustVolume('output', steps);
            else if (steps && root.brightness) root.brightness.nudge(steps);
        }
    }
    HoverHandler { id: barHover }
    // The menu under the pointer is built before the press.
    readonly property string hoveredPart: {
        if (!barHover.hovered) return '';
        const y = barHover.point.position.y;
        return y >= middle.y && y <= middle.y + middle.height ? 'activity' : y < height / 2 ? 'left' : 'right';
    }
    onHoveredPartChanged: if (hoveredPart === 'activity') activityHovered(); else if (hoveredPart) sideHovered(hoveredPart)

    Column {
        id: start
        width: parent.width
        y: root.inset + (root.transparent ? Metrics.space1 : 0)
        z: 1
        spacing: Metrics.space2
        BarColumnSlot { id: navigation; width: parent.width; services: root.services; slot: 'navigation'; outputId: root.outputId; onActivated: function(action) { root.slotAction(action) } }
        WorkspaceSwitcher {
            id: workspaces
            anchors.horizontalCenter: parent.horizontalCenter
            vertical: true
            services: root.services
            outputId: root.outputId
            held: root.workspaceHeld
            maximumWidth: middle.y - root.groupGap - start.y - y
            presentationSuppressed: !!root.services.navigation && root.services.navigation.active
            visible: root.layout.showWorkspaces && choices.length > 0
        }
    }
    Column {
        id: middle
        width: parent.width
        y: root.plan.y
        spacing: root.groupGap
        BarColumnSlot { id: telemetry; width: parent.width; visible: root.plan.shown[0] === true; services: root.services; slot: 'telemetry'; outputId: root.outputId; onActivated: function(action) { root.slotAction(action) } }
        BarColumnSlot { id: island; width: parent.width; services: root.services; slot: 'center'; outputId: root.outputId; onActivated: function(action, instanceId) { root.activityRequested(instanceId) } }
        BarColumnSlot { id: tools; width: parent.width; visible: root.plan.shown[1] === true; services: root.services; slot: 'tools'; outputId: root.outputId; onActivated: function(action) { root.slotAction(action) } }
    }
    Column {
        id: end
        width: parent.width
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.inset + (root.transparent ? Metrics.space1 : 0)
        spacing: Metrics.statusGap
        ReplayIndicator { id: replay; services: root.services; anchors.horizontalCenter: parent.horizontalCenter }
        PrivacyIndicator {
            id: privacy
            services: root.services
            anchors.horizontalCenter: parent.horizontalCenter
            onMenuRequested: privacyMenu.open(false)
            PrivacyMenu { id: privacyMenu; services: root.services; anchorItem: privacy }
        }
        PentadIcon {
            visible: root.recordingShown
            anchors.horizontalCenter: parent.horizontalCenter
            source: Qt.resolvedUrl('../../assets/icons/material/videocam-symbolic.svg')
            color: Theme.tokens.error
            pixelSize: Metrics.statusIcon
            accessibleName: root.text('Recording')
        }
        BarColumnSlot { id: system; objectName: "bar-system-slot"; width: parent.width; services: root.services; slot: 'system'; outputId: root.outputId; onActivated: function(action) { if (action === 'left' || action === 'right') root.sideRequested(action) } }
    }
    BarKeyStop { cover: navigation; armed: root.keyboardActive; name: root.text('Tools panel'); onTriggered: root.sideRequested('left') }
    BarKeyStop { cover: privacy; armed: root.keyboardActive; name: privacy.hint; onTriggered: privacyMenu.open(true) }
    BarKeyStop { cover: replay; armed: root.keyboardActive && !!replay.capture; name: replay.hint; onTriggered: replay.capture.toggleOverlay() }
    BarKeyStop {
        cover: root.keyParts.status ? root.keyParts.status.meetingChip : null
        armed: root.keyboardActive
        name: cover ? cover.Accessible.name : ''
        onTriggered: root.keyParts.status.meetingMenu.open(true)
    }
    BarKeyStop { cover: root.keyParts.status ? root.keyParts.status.statusCluster : null; armed: root.keyboardActive; name: root.text('Control center'); onTriggered: root.sideRequested('right') }
    BarKeyStop { cover: root.keyParts.clock; armed: root.keyboardActive; name: root.text('Clock'); onTriggered: root.sideRequested('right') }
    Rectangle {
        id: focusRing
        objectName: "bar-keyboard-focus-ring"
        property Item target: null
        function refresh() {
            const current = root.keyboardActive ? Window.activeFocusItem : null;
            target = current && root.inBar(current) && current !== root ? current : null;
            if (!target) return;
            const at = target.mapToItem(root, 0, 0), margin = Metrics.focusRing + 1;
            x = Math.max(0, Math.round(at.x) - margin);
            y = Math.round(at.y) - margin;
            width = Math.min(root.width - x, Math.round(target.width) + 2 * margin);
            height = Math.round(target.height) + 2 * margin;
        }
        visible: root.keyboardActive && target !== null
        z: 100
        radius: Math.min(width, height) / 2
        color: "transparent"
        border.width: Metrics.focusRing
        border.color: Theme.tokens.accent
        Connections {
            target: root.Window.window
            enabled: root.keyboardActive
            function onActiveFocusItemChanged() { focusRing.refresh() }
        }
        Timer { interval: 120; repeat: true; running: focusRing.visible; onTriggered: focusRing.refresh() }
    }
}
