pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import qs.theme
import "../features/resources"
import "../logic/resource-sampling.mjs" as Sampling

// A Pentad window shared by every telemetry widget, not a second application.
FloatingWindow {
    id: window
    required property var services
    title: services.text("Pentad Resources")
    visible: true
    implicitWidth: 1000
    implicitHeight: 650
    minimumSize: Qt.size(420, 400)
    color: Theme.tokens.surface
    readonly property var desktop: services.desktop
    readonly property var telemetry: desktop.state.kind === "ready" ? desktop.state.value.telemetry : null
    property bool paused: false
    property var frozenCards: []
    readonly property var cards: Sampling.knownCards(desktop.gpuCards, telemetry ? telemetry.gpus : [])
    readonly property var toplevel: ToplevelManager.toplevels.values.find(item =>
        item.appId === Quickshell.appId && item.title === window.title) || null
    function togglePause() {
        if (!paused) frozenCards = cards.slice();
        paused = !paused;
    }
    onClosed: desktop.closeResourceInspector()
    Connections {
        target: window.desktop
        function onResourceInspectorRequested() {
            if (window.minimized) window.minimized = false;
            if (window.toplevel) window.toplevel.activate();
            else if (inspector.Window.window) inspector.Window.window.requestActivate();
        }
    }
    ResourceInspectorFeed {
        id: feed
        streamFactory: Component { ResourceInspectorStream {} }
        helperDir: decodeURIComponent(Qt.resolvedUrl("../helpers").toString().replace(/^file:\/\//, ""))
        shown: window.visible && !window.minimized
        paused: window.paused
        samplingAllowed: !window.services.safeMode && !window.services.preview
        route: window.desktop.inspectedResource
    }
    ResourceInspector {
        id: inspector
        anchors.fill: parent
        focus: true
        services: window.services
        resource: window.desktop.inspectedResource
        history: feed.history
        gpuDevices: window.paused ? window.frozenCards : window.cards
        gpuReport: feed.gpuReport
        paused: window.paused
        streamState: feed.streamState
        problem: !feed.samplingAllowed ? window.services.text("Process sampling is disabled in this session")
            : feed.error ? window.services.text(feed.error) : ""
        onRouteRequested: function(route) { window.desktop.openResourceInspector(route); }
        onTogglePauseRequested: window.togglePause()
        onCloseRequested: window.desktop.closeResourceInspector()
        Keys.onEscapePressed: function(event) {
            event.accepted = true;
            window.desktop.closeResourceInspector();
        }
    }
}
