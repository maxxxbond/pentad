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
import "../logic/bar-edge.mjs" as BarEdge
import "../services/bar-action-effects.mjs" as BarEffects

// The bar on the bottom, left or right edge of one screen (Settings → Bar → Position; BarPlace). The
// top bar is BarWindow, whose menus grow out of it in one drawing; here the menus are free cards beside
// the bar (EdgeSurface). The bottom bar shows the same row as the top one (BarFace), a side bar the
// same parts in a column (BarColumn). OutputHost picks between the two windows, which offer it, the
// popup manager and the notification cards the same things.
PanelWindow {
    id: window
    required property Services services
    property string registeredOutput: ""
    readonly property string outputId: registeredOutput || (screen ? screen.name : "")
    property var brightness: null
    property string lastSurface: 'activity'
    readonly property var popup: lastSurface === 'left' ? leftSurface : lastSurface === 'right' ? rightSurface : centerSurface
    readonly property alias leftPopup: leftSurface
    readonly property alias rightPopup: rightSurface
    readonly property alias activityPopup: centerSurface
    readonly property Item barFace: face.item
    readonly property int barSize: BarPlace.size

    // ---- menus built ahead of time (OutputHost) ----
    property int menuPrebuildDelay: -1
    property bool menuPrebuildDue: false
    readonly property var menusPrepared: ({ right: rightSurface.prepared, left: leftSurface.prepared, activity: centerSurface.prepared })
    function hostFor(side) { return side === 'left' ? leftSurface : side === 'right' ? rightSurface : centerSurface; }
    function prebuildMenu(side) { hostFor(side).prebuild(side); }
    Timer {
        interval: Math.max(0, window.menuPrebuildDelay)
        running: window.menuPrebuildDelay >= 0 && !window.menuPrebuildDue
        onTriggered: window.menuPrebuildDue = true
    }
    Connections {
        target: window.services.popups
        function onChanged() {
            const popups = window.services.popups;
            if (popups.outputId === window.outputId && popups.surface) window.lastSurface = popups.surface;
            if (popups.surface) window.leaveKeyboard();
            // Beside a side bar the menus share one place, so the newest one stays.
            const crowded = BarEdge.crowdedOut(BarPlace.edge, popups.surfaces, window.outputId);
            if (crowded.length) Qt.callLater(function() { crowded.forEach(name => popups.closeSurface(name, window.outputId)); });
        }
        function onChildrenChanged() {
            if (window.keyboardActive && window.services.popups.children.some(entry => entry.child.grabFocus !== false))
                window.leaveKeyboard();
        }
    }

    // ---- hiding: game mode and auto-hide, as in BarWindow ----
    readonly property bool gameHidden: !!services.gameMode && services.gameMode.barHiddenOn !== ""
        && services.gameMode.barHiddenOn === outputId
    readonly property bool autoHide: services.config.documents.layout.barAutoHide === true && !gameHidden
    readonly property bool menuOpenHere: {
        const popups = window.services.popups;
        return !!popups && (popups.surfaces.some(entry => entry.output === window.outputId)
            || popups.children.some(entry => entry.output === window.outputId));
    }
    property bool edgeHovered: false
    property bool dragAtEdge: false
    readonly property bool revealWanted: Behaviour.shown(autoHide, {
        pointer: stageHover.hovered,
        edge: edgeHovered,
        menu: menuOpenHere,
        superHeld: services.workspaceHeld && !services.navigation.active,
        keyboard: keyboardActive,
        drag: dragAtEdge || dragIngress.inside
    })
    property bool revealed: true
    onRevealWantedChanged: {
        if (revealWanted) {
            hideTimer.stop();
            revealed = true;
        } else {
            hideTimer.restart();
        }
    }
    onAutoHideChanged: {
        hideTimer.stop();
        revealed = revealWanted;
    }
    Timer { id: hideTimer; interval: Behaviour.hideDelay; onTriggered: window.revealed = window.revealWanted }
    readonly property bool barHidden: gameHidden || (autoHide && !revealed)
    onBarHiddenChanged: if (!barHidden) edgeHovered = false
    onGameHiddenChanged: if (gameHidden) leaveKeyboard()
    // Nothing of this bar stands at the top of the screen.
    readonly property int belowBar: 0

    // ---- keyboard (Focus the bar) ----
    property bool keyboardActive: false
    function enterKeyboard() {
        if (services.preview || gameHidden) return;
        keyboardActive = true;
        hideTimer.stop();
        revealed = true;
        Qt.callLater(function() { if (window.keyboardActive && window.barFace) window.barFace.focusKeyboard('first'); });
    }
    function leaveKeyboard() {
        if (!keyboardActive) return;
        keyboardActive = false;
        if (barFace) barFace.clearKeyboardFocus();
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
        let selected = services.popups.instanceFor('activity', outputId);
        if (!selected) {
            const placement = services.config.documents.layout.widgets.find(item => item.enabled && item.moduleId === 'pentad.activity');
            selected = placement ? placement.instanceId : '';
        }
        const wrapper = services.plugins.controllers[selected];
        return wrapper ? wrapper.item : null;
    }
    readonly property var activityServices: activityController ? activityController.serviceFacade : services

    // ---- this screen's registration, released exactly once (BarWindow says why) ----
    property Item registeredFace: null
    function registerOutput() {
        if (!registeredOutput && outputId) {
            registeredOutput = outputId;
            brightness = services.brightnessFor(registeredOutput);
        }
        if (registeredOutput && barFace && registeredFace !== barFace) {
            registeredFace = barFace;
            if (services.settings && typeof services.settings.registerLayoutBar === "function")
                services.settings.registerLayoutBar(registeredOutput, barFace);
        }
    }
    function unregisterOutput() {
        if (!registeredOutput) return;
        const settings = services.settings;
        const current = settings && settings.layoutBars && settings.layoutBars[registeredOutput];
        if (current && current !== registeredFace) return;
        if (settings && typeof settings.registerLayoutBar === "function")
            settings.registerLayoutBar(registeredOutput, null);
        services.popups.disposeOutput(registeredOutput);
        services.releaseBrightness(registeredOutput);
    }
    onOutputIdChanged: if (!registeredOutput && outputId) Qt.callLater(window.registerOutput)
    Component.onCompleted: registerOutput()
    Component.onDestruction: unregisterOutput()

    // ---- the window ----
    readonly property rect screenRect: Qt.rect(0, 0, screen ? screen.width : 1280, screen ? screen.height : 800)
    readonly property var origin: BarEdge.barOrigin(BarPlace.edge, barSize, screenRect)
    anchors {
        top: BarPlace.edge !== 'bottom'
        bottom: true
        left: BarPlace.edge !== 'right'
        right: BarPlace.edge !== 'left'
    }
    implicitWidth: barSize
    implicitHeight: barSize
    exclusiveZone: Behaviour.reservedHeight(autoHide, barSize, services.preview)
    color: "transparent"
    WlrLayershell.namespace: "pentad-bar"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: keyboardActive ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    readonly property var outsideExempt: []
    mask: Region { regions: window.gameHidden ? [] : window.barHidden ? [edgeRegion] : [barRegion] }
    property Region edgeRegion: Region { x: edgeStrip.x; y: edgeStrip.y; width: edgeStrip.width; height: edgeStrip.height }
    property Region barRegion: Region { width: window.width; height: window.height }
    Item {
        id: edgeStrip
        x: BarPlace.edge === 'right' ? parent.width - width : 0
        y: BarPlace.edge === 'bottom' ? parent.height - height : 0
        width: BarPlace.vertical ? Behaviour.edgeStrip : parent.width
        height: BarPlace.vertical ? parent.height : Behaviour.edgeStrip
        visible: window.autoHide && window.barHidden
        HoverHandler { onHoveredChanged: window.edgeHovered = hovered }
        DropArea {
            anchors.fill: parent
            onEntered: window.dragAtEdge = true
            onExited: dragReleaseTimer.restart()
            onDropped: window.dragAtEdge = false
        }
    }
    Timer { id: dragReleaseTimer; interval: 600; onTriggered: window.dragAtEdge = false }

    Item {
        id: stage
        width: parent.width
        height: parent.height
        // Out over its own edge.
        readonly property var away: BarEdge.slideOffset(BarPlace.edge, { width: window.barSize, height: window.barSize }, 0, 1 - slide.value)
        x: away.x
        y: away.y
        PentadEasedValue {
            id: slide
            to: window.barHidden && window.autoHide && !Theme.tokens.reducedMotion ? 1 : 0
            animated: window.autoHide
        }
        opacity: window.barHidden && window.autoHide && Theme.tokens.reducedMotion ? 0 : 1
        visible: !window.gameHidden && !(window.barHidden && (slide.value >= 0.99 || opacity === 0))
        Behavior on opacity {
            enabled: window.autoHide
            NumberAnimation { duration: Motion.state; easing.type: Motion.easeStandard }
        }
        HoverHandler { id: stageHover; enabled: window.autoHide }
        Loader {
            id: face
            anchors.fill: parent
            sourceComponent: BarPlace.vertical ? columnFace : rowFace
            onItemChanged: Qt.callLater(window.registerOutput)
        }
        PentadRecolorVeil { source: face }
    }
    Component {
        id: rowFace
        BarFace {
            services: window.services
            outputId: window.outputId
            windowOffset: Qt.point(window.origin.x, window.origin.y)
            brightness: window.brightness
            keyboardActive: window.keyboardActive
            islandState: window.activityServices.activity
            workspaceHeld: window.services.workspaceHeld && !window.services.navigation.active
        }
    }
    Component {
        id: columnFace
        BarColumn {
            services: window.services
            outputId: window.outputId
            windowOffset: Qt.point(window.origin.x, window.origin.y)
            brightness: window.brightness
            keyboardActive: window.keyboardActive
            islandState: window.activityServices.activity
            workspaceHeld: window.services.workspaceHeld && !window.services.navigation.active
        }
    }
    Connections {
        target: window.barFace
        function onKeyboardLeaveRequested() { window.leaveKeyboard() }
        function onSideRequested(side) { window.services.popups.toggle(side, window.outputId) }
        function onSideHovered(side) { window.hostFor(side).prepareSide(side) }
        function onActivityHovered() { centerSurface.prepareSide('activity') }
        function onActivityRequested(instanceId) { window.services.popups.toggle('activity', window.outputId, instanceId) }
        function onActionRequested(action) {
            if (BarEffects.dispatchSharedToggle(action, window.services)) return;
            if (action === "screenshot") window.services.screenshot.open('capture', window.outputId);
            else if (action === "screenshot-copy") window.services.screenshot.open('copy', window.outputId);
            else if (action === "long-screenshot") window.services.screenshot.openInMode('long', window.outputId);
            else if (action === "screenshot-settings") window.services.screenshot.openSettings();
            else if (action.startsWith("overnight:")) window.services.overnight.start(action.slice("overnight:".length));
            else window.services.desktop.command(action);
        }
    }
    DragIngress {
        id: dragIngress
        anchors.fill: stage
        services: window.services
        surfaceHost: centerSurface
        leftHost: leftSurface
        barFace: window.barFace
        outputId: window.outputId
        vertical: BarPlace.vertical
        sidebarWidth: !window.barFace ? 0 : BarPlace.vertical ? window.barFace.centerStart : window.barFace.centerLeft
        leftContentStart: !window.barFace ? 0 : BarPlace.vertical ? window.barFace.leftContentStart : window.barFace.horizontalInset
        leftContentEnd: !window.barFace ? 0 : BarPlace.vertical ? window.barFace.leftContentEnd : window.barFace.leftContentRight
    }
    ScanOverlay { screen: window.screen; services: window.services }
    RecordOverlay { screen: window.screen; services: window.services }
    LevelOverlay {
        screen: window.screen
        services: window.services
        outputId: window.outputId
        brightness: window.brightness
        topInset: 12
    }
    EdgeSurface {
        id: leftSurface
        services: window.services
        barWindow: window
        outputId: window.outputId
        surfaceName: 'left'
        contentComponent: Component { SidebarView { services: window.services; outputId: window.outputId } }
    }
    EdgeSurface {
        id: rightSurface
        services: window.services
        barWindow: window
        outputId: window.outputId
        surfaceName: 'right'
        contentComponent: Component {
            RightPanel {
                services: window.services
                outputId: window.outputId
                presented: rightSurface.open
            }
        }
    }
    EdgeSurface {
        id: centerSurface
        services: window.services
        barWindow: window
        outputId: window.outputId
        surfaceName: 'activity'
        // The island's place on the screen, followed through every relayout of the bar.
        anchorRect: {
            const island = window.barFace ? window.barFace.islandItem : null;
            let offsets = 0;
            for (let item = island; item && item !== window.barFace; item = item.parent) offsets += item.x + item.y;
            const at = island && isFinite(offsets) ? island.mapToItem(window.barFace, 0, 0) : Qt.point(0, 0);
            return Qt.rect(window.origin.x + at.x, window.origin.y + at.y, island ? island.width : 0, island ? island.height : 0);
        }
        contentComponent: Component {
            CenterPanel {
                services: window.activityServices
                stashServices: window.services
                outputId: window.outputId
                maxWidth: window.screenRect.width - BarPlace.insets.left - BarPlace.insets.right
                    - 2 * (centerSurface.padding + centerSurface.gap)
                readOnly: window.services.preview || window.services.safeMode
                onCloseRequested: window.services.popups.closeSurface('activity', window.outputId)
            }
        }
    }
    NotificationPopupHost {
        services: window.services
        barWindow: window
        outputId: window.outputId
    }
}
