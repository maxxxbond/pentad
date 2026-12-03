pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import '../../logic/tool-feedback.mjs' as Feedback

// One per output: the scanner over the area a tool is reading (Desktop `toolArea`), from the moment the
// area is chosen until the tool answers, then the answer's colour for a moment before it fades. It takes
// no input and no keyboard focus, and the tool already works on its own crop, so it never shows in it.
PanelWindow {
    id: root
    required property var services
    readonly property var desktopState: services.desktop ? services.desktop.state : null
    readonly property var liveArea: !!desktopState && desktopState.kind === 'ready' ? desktopState.value.toolArea || null : null
    // The area stays drawn through the finish, after the service has let go of it.
    property var area: null
    property string phase: 'idle'
    property double startedAt: 0
    property string pendingTone: ''
    readonly property var localArea: Feedback.areaOnScreen(area, root.screen
        ? { x: root.screen.x, y: root.screen.y, width: root.screen.width, height: root.screen.height } : null)

    onLiveAreaChanged: {
        if (!liveArea) return;
        finishDelay.stop();
        fadeOut.stop();
        area = liveArea;
        phase = 'scanning';
        pendingTone = '';
        startedAt = Date.now();
        effect.opacity = 1;
    }
    Connections {
        target: root.services.desktop || null
        ignoreUnknownSignals: true
        function onToolFinished(kind, result) {
            if (root.phase !== 'scanning' || Feedback.scanKinds.indexOf(kind) < 0) return;
            const feedback = Feedback.feedbackFor(kind, result);
            // A cancel or an engine list to choose from: the scanner just leaves.
            root.pendingTone = feedback ? feedback.tone : '';
            finishDelay.interval = Math.max(1, Feedback.scanFinishDelay(root.startedAt, Date.now()));
            finishDelay.restart();
        }
    }
    Timer {
        id: finishDelay
        onTriggered: {
            if (root.pendingTone) {
                root.phase = root.pendingTone === 'error' ? 'error' : 'success';
                fadeOut.interval = Feedback.SCAN_FINISH_MS;
            } else fadeOut.interval = 1;
            fadeOut.restart();
        }
    }
    Timer {
        id: fadeOut
        onTriggered: effect.opacity = 0
    }

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    exclusiveZone: 0
    color: 'transparent'
    visible: root.phase !== 'idle' && !!root.localArea
    mask: Region {}
    WlrLayershell.namespace: 'pentad-scan'
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    ScanEffect {
        id: effect
        anchors.fill: parent
        area: root.localArea ? Qt.rect(root.localArea.x, root.localArea.y, root.localArea.width, root.localArea.height) : Qt.rect(0, 0, 0, 0)
        phase: root.phase === 'idle' ? 'scanning' : root.phase
        Behavior on opacity { NumberAnimation { duration: Motion.medium; easing.type: Motion.easeStandard } }
        onOpacityChanged: if (opacity === 0 && root.phase !== 'scanning') { root.phase = 'idle'; root.area = null; }
    }
}
