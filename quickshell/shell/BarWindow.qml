import QtQuick
import Quickshell
import Quickshell.Wayland
import "../services"
import "../features/bar"
import '../features/center'
import '../features/system'
import '../features/notifications'
import '../features/sidebar'
import qs.components
import qs.theme
import "../logic/bar-behaviour.mjs" as Behaviour

PanelWindow {
    id: window
    required property Services services
    // One OutputHost delegate per screen. Qt can change or clear screen during unplug, before
    // destruction. Release what this delegate actually registered, never the fallback monitor.
    property string registeredOutput: ""
    readonly property string outputId: registeredOutput || (screen ? screen.name : "")
    property var brightness: null
    property string lastSurface: 'activity'
    readonly property var popup: lastSurface === 'left' ? leftSurface : lastSurface === 'right' ? rightSurface : surface
    readonly property alias leftPopup: leftSurface
    readonly property alias rightPopup: rightSurface
    readonly property alias activityPopup: surface
    // OutputHost builds this bar's menus ahead of time (the "speed" bar menu mode) once this long has
    // passed since the bar appeared; -1 means never, so a bar on its own builds menus on hover or open.
    property int menuPrebuildDelay: -1
    property bool menuPrebuildDue: false
    readonly property var menusPrepared: ({ right: rightSurface.rightPrepared, left: leftSurface.leftPrepared,
        activity: surface.activityPrepared })
    function prebuildMenu(side) {
        (side === 'left' ? leftSurface : side === 'right' ? rightSurface : surface).prebuild(side);
    }
    Timer {
        interval: Math.max(0, window.menuPrebuildDelay)
        running: window.menuPrebuildDelay >= 0 && !window.menuPrebuildDue
        onTriggered: window.menuPrebuildDue = true
    }
    Connections {
        target: window.services.popups
        function onChanged() {
            if (window.services.popups.outputId === window.outputId && window.services.popups.surface)
                window.lastSurface = window.services.popups.surface;
            // A menu takes the keyboard from here on.
            if (window.services.popups.surface) window.leaveKeyboard();
        }
        function onChildrenChanged() {
            // Tray menus register children directly and do not send the main-surface changed signal.
            if (window.keyboardActive && window.services.popups.children.some(entry => entry.child.grabFocus !== false))
                window.leaveKeyboard();
        }
    }
    readonly property alias barFace: bar
    // Game mode's "Hide the bar": while a game has this screen the bar is not drawn and takes no
    // input. The window and its reserved space stay, so nothing behind the game moves.
    readonly property bool gameHidden: !!services.gameMode && services.gameMode.barHiddenOn !== ""
        && services.gameMode.barHiddenOn === outputId
    // Settings → Bar → Hide automatically (logic/bar-behaviour.mjs). Game mode's own hide wins on the
    // game's screen.
    readonly property bool autoHide: window.services.config.documents.layout.barAutoHide === true && !window.gameHidden
    readonly property bool menuOpenHere: {
        const popups = window.services.popups;
        if (!popups) return false;
        return popups.surfaces.some(entry => entry.output === window.outputId)
            || popups.children.some(entry => entry.output === window.outputId);
    }
    property bool edgeHovered: false
    property bool dragAtEdge: false
    readonly property bool revealWanted: Behaviour.shown(window.autoHide, {
        pointer: stageHover.hovered,
        edge: window.edgeHovered,
        menu: window.menuOpenHere,
        superHeld: window.services.workspaceHeld && !window.services.navigation.active,
        keyboard: window.keyboardActive,
        drag: window.dragAtEdge || dragIngress.inside
    })
    // Lags revealWanted by a moment when it ends, so a pointer that slips off does not flicker the bar.
    property bool revealed: true
    onRevealWantedChanged: {
        if (window.revealWanted) {
            hideTimer.stop();
            window.revealed = true;
        } else {
            hideTimer.restart();
        }
    }
    onAutoHideChanged: {
        hideTimer.stop();
        window.revealed = window.revealWanted;
    }
    Timer {
        id: hideTimer
        interval: Behaviour.hideDelay
        onTriggered: window.revealed = window.revealWanted
    }
    readonly property bool barHidden: window.gameHidden || (window.autoHide && !window.revealed)
    // The edge strip goes away once the bar is out; the bar's own hover takes over from there.
    onBarHiddenChanged: if (!window.barHidden) window.edgeHovered = false
    // Where cards that sit under the bar start: below the bar, or at the top edge while it is hidden.
    readonly property int belowBar: window.barHidden ? 0 : window.services.config.documents.layout.barHeight

    // ---- keyboard (Settings → Shortcuts → Focus the bar, Super+F2) ----
    // The bar takes the keyboard until Escape, an activation, a click elsewhere or a menu opening.
    property bool keyboardActive: false
    function enterKeyboard() {
        if (window.services.preview || window.gameHidden) return;
        window.keyboardActive = true;
        hideTimer.stop();
        window.revealed = true;
        Qt.callLater(function() { if (window.keyboardActive) bar.focusKeyboard('first'); });
    }
    function leaveKeyboard() {
        if (!window.keyboardActive) return;
        window.keyboardActive = false;
        bar.clearKeyboardFocus();
    }
    Connections {
        target: window.services
        function onBarFocusRequested(output) {
            if (output !== window.outputId || window.keyboardActive) window.leaveKeyboard();
            else window.enterKeyboard();
        }
    }
    OutsideGrab {
        active: window.keyboardActive
        windows: [window]
        onCleared: window.leaveKeyboard()
    }
    readonly property var activityController: {
        var selectedId = services.popups.instanceFor('activity', outputId);
        if (!selectedId) {
            var placement = services.config.documents.layout.widgets.find(function(item) { return item.enabled && item.moduleId === 'pentad.activity' });
            selectedId = placement ? placement.instanceId : '';
        }
        var wrapper = services.plugins.controllers[selectedId];
        return wrapper ? wrapper.item : null;
    }
    readonly property var activityServices: activityController ? activityController.serviceFacade : services
    function registerOutput() {
        if (registeredOutput || !outputId) return;
        registeredOutput = outputId;
        const settings = services.settings;
        if (settings && typeof settings.registerLayoutBar === "function")
            settings.registerLayoutBar(registeredOutput, bar);
        brightness = services.brightnessFor(registeredOutput);
    }
    function unregisterOutput() {
        if (!registeredOutput) return;
        const settings = services.settings;
        const current = settings && settings.layoutBars && settings.layoutBars[registeredOutput];
        if (current && current !== bar) return;
        if (settings && typeof settings.registerLayoutBar === "function")
            settings.registerLayoutBar(registeredOutput, null);
        services.popups.disposeOutput(registeredOutput);
        services.releaseBrightness(registeredOutput);
    }
    onOutputIdChanged: if (!registeredOutput && outputId) Qt.callLater(window.registerOutput)
    function toggleSaver() {
        const power = window.services.power;
        const state = power.profileState;
        if (state.kind !== "ready") return;
        const balanced = state.value.profiles.indexOf("balanced") >= 0 ? "balanced" : state.value.profiles[0];
        power.setProfile(state.value.actual === "power-saver" ? balanced : "power-saver");
    }
    anchors { top: true; left: true; right: true }
    // The centre's notch is drawn in this window (ActivityStage below): the window grows down to hold
    // it, before it opens where the pointer gives it away. The space reserved for the bar stays the
    // bar's, so nothing on the desktop moves.
    // At rest the window is one clear row taller than the bar. When it grows, the compositor shows
    // the old picture in the new size for a frame and fills the new room with the picture's last row:
    // under a filled bar that was a flash of the bar's colour down the screen.
    // The window only ever grows. A layer whose height changes is shown for one frame with its old
    // picture squeezed into the new height: a shorter card after a longer one, or the window shrinking
    // back some seconds after the pointer left, flattened the whole bar for a frame. So the room once
    // taken is kept (it is clear and takes no pointer), until the bar is hidden for a game.
    readonly property real wantedHeight: surface.open || surface.primed
        ? Math.max(bar.renderedHeight, window.services.config.documents.layout.barHeight + surface.height)
        : bar.renderedHeight + 1
    property real keptHeight: 0
    onWantedHeightChanged: if (wantedHeight > keptHeight) keptHeight = wantedHeight
    implicitHeight: window.gameHidden ? wantedHeight : Math.max(wantedHeight, keptHeight)
    onGameHiddenChanged: if (window.gameHidden) window.leaveKeyboard()
    margins.top: 0
    exclusiveZone: Behaviour.reservedHeight(window.autoHide, window.services.config.documents.layout.barHeight, window.services.preview)
    color: "transparent"
    WlrLayershell.namespace: "pentad-bar"
    WlrLayershell.layer: WlrLayer.Top
    // The open notch takes the keyboard as a menu does (Escape, its text fields).
    WlrLayershell.keyboardFocus: window.keyboardActive || surface.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    // While hidden, a strip along the top edge brings the bar back: the pointer touching it, or a drag
    // reaching it.
    Item {
        id: edgeStrip
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: Behaviour.edgeStrip
        visible: window.autoHide && window.barHidden
        HoverHandler { onHoveredChanged: window.edgeHovered = hovered }
        DropArea {
            anchors.fill: parent
            onEntered: window.dragAtEdge = true
            onExited: dragReleaseTimer.restart()
            onDropped: window.dragAtEdge = false
        }
    }
    Timer {
        id: dragReleaseTimer
        interval: 600
        onTriggered: window.dragAtEdge = false
    }
    // The bar and anything hanging from it (the island's card) slide up together.
    Item {
        id: stage
        anchors { left: parent.left; right: parent.right }
        height: bar.renderedHeight
        y: window.barHidden && window.autoHide && !Theme.tokens.reducedMotion ? -bar.renderedHeight : 0
        // Reduced motion fades in place instead of sliding.
        opacity: window.barHidden && window.autoHide && Theme.tokens.reducedMotion ? 0 : 1
        // Out of sight it draws nothing and does no work.
        visible: !window.gameHidden && !(window.barHidden && (y <= -height + 0.5 || opacity === 0))
        HoverHandler { id: stageHover; enabled: window.autoHide }
        Behavior on y {
            enabled: window.autoHide
            PentadSpatialAnimation {}
        }
        Behavior on opacity {
            enabled: window.autoHide
            NumberAnimation { duration: Motion.state; easing.type: Motion.easeStandard }
        }
    // What opens from the centre hangs under the bar in this same window, so a shape that joins the
    // bar is one scene with it (shell/ActivityStage.qml).
    ActivityStage {
        id: surface
        x: Math.round((parent.width - width) / 2)
        y: bar.height
        services: window.services
        barWindow: window
        outputId: window.outputId
        activityComponent: activityPanel
        crownHost: notchCrown
        barHeight: bar.height
    }
    BarFace {
        id: bar
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: services.config.documents.layout.barHeight
        keyboardActive: window.keyboardActive
        onKeyboardLeaveRequested: window.leaveKeyboard()
        services: window.services
        outputId: window.outputId
        brightness: window.brightness
        workspaceHeld: window.services.workspaceHeld && !window.services.navigation.active
        onSideRequested: function(side) { window.services.popups.toggle(side, window.outputId) }
        onSideHovered: function(side) { (side === 'left' ? leftSurface : rightSurface).prepareSide(side) }
        onActivityHovered: surface.prepareSide('activity')
        onActivityRequested: function(instanceId) { window.services.popups.toggle('activity', window.outputId, instanceId) }
        onActionRequested: function(action) {
            if (action === "dnd") window.services.notifications.toggleDnd(!window.services.notifications.quiet);
            else if (action === "screenshot") window.services.screenshot.open('capture', window.outputId);
            else if (action === "screenshot-copy") window.services.screenshot.open('copy', window.outputId);
            else if (action === "screenshot-settings") window.services.screenshot.openSettings();
            else if (action === "night") window.services.quickSettings.toggleNight();
            else if (action === "bluetooth") window.services.quickSettings.toggleBluetooth();
            else if (action === "airplane") window.services.quickSettings.toggleAirplane();
            else if (action === "saver") window.toggleSaver();
            else if (action === "overnight") window.services.overnight.toggle();
            else if (action.startsWith("overnight:")) window.services.overnight.start(action.slice("overnight:".length));
            else if (action === "privacy") window.services.notifications.privacy = !window.services.notifications.privacy;
            else if (action === "focus") {
                // Focus mode also silences notifications, matching the quiet-mode marker.
                const entering = !window.services.desktop.state.value.focus;
                window.services.desktop.command("focus");
                window.services.notifications.setDnd(entering);
            }
            else window.services.desktop.command(action);
        }
    }
    // The part of the notch that stands on the bar (its row and the tab's top), above the bar's own
    // face and cut at the bar's edge, where the part under the bar carries on.
    Item {
        id: notchCrown
        x: surface.x + surface.contentLeft
        width: surface.contentWidth
        height: bar.height
        visible: surface.open
        clip: true
    }
    // A palette change fades through a blur instead of snapping (components/PentadRecolorVeil.qml).
    // It sits beside the bar inside the stage, because it anchors to it.
    PentadRecolorVeil { source: bar }
    }
    // What the open centre menu covers below the bar, for the sheet that closes menus on an outside press.
    readonly property var outsideExempt: surface.open ? [surface.activitySurface] : []
    mask: Region {
        regions: window.gameHidden ? [] : window.barHidden ? [edgeRegion]
            : [barRegion].concat(bar.inputRegions).concat(surface.open ? [surface.inputRegion] : [])
    }
    property Region edgeRegion: Region { width: window.width; height: Behaviour.edgeStrip }
    property Region barRegion: Region { width: window.width; height: window.services.config.documents.layout.barHeight }
    DragIngress {
        id: dragIngress
        anchors { top: stage.top; left: stage.left; right: stage.right }
        height: bar.height
        services: window.services
        surfaceHost: surface
        leftHost: leftSurface
        barFace: bar
        outputId: window.outputId
        sidebarWidth: bar.centerLeft
        leftContentStart: bar.horizontalInset
        leftContentEnd: bar.leftContentRight
    }
    ScanOverlay {
        screen: window.screen
        services: window.services
    }
    RecordOverlay {
        screen: window.screen
        services: window.services
    }
    LevelOverlay {
        screen: window.screen
        services: window.services
        outputId: window.outputId
        brightness: window.brightness
        topInset: window.margins.top + window.belowBar + 12
    }
    SurfaceHost {
        id: leftSurface
        services: window.services
        barWindow: window
        outputId: window.outputId
        surfaceName: 'left'
        leftComponent: sidebarPanel
        surfaceComponent: sidebarPanel
    }
    SurfaceHost {
        id: rightSurface
        services: window.services
        barWindow: window
        outputId: window.outputId
        surfaceName: 'right'
        rightComponent: rightPanel
        surfaceComponent: rightPanel
    }
    NotificationPopupHost {
        services: window.services
        barWindow: window
        outputId: window.outputId
    }
    Component {
        id: activityPanel
        CenterPanel {
            services: window.activityServices
            stashServices: window.services
            outputId: window.outputId
            // The panel and its shoulders stay clear of the screen edges; outer bands drop beyond that.
            maxWidth: (window.screen ? window.screen.width : 1280)
                - 2 * (Metrics.attachedShoulder + Metrics.activityPadding + Metrics.overlayShadowRoom + Metrics.space6)
            readOnly: window.services.preview || window.services.safeMode
            onCloseRequested: window.services.popups.closeSurface('activity', window.outputId)
        }
    }
    Component { id: rightPanel; RightPanel {
        services: window.services
        outputId: window.outputId
        presented: rightSurface.open
    } }
    Component { id: sidebarPanel; SidebarView { services: window.services; outputId: window.outputId } }
    Component.onDestruction: unregisterOutput()
    Component.onCompleted: registerOutput()
}
