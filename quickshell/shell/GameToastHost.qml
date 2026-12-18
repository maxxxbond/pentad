pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.components
import qs.features.gamecapture
import "../logic/tool-feedback.mjs" as Feedback
import "../logic/jobs.mjs" as JobsLogic

// While game mode hides the bar on a game's screen, the island is not there to say that a clip, a
// recording or a screenshot was saved. A short note in the top right corner of that screen says it
// instead, for a few seconds, and lets every click through to the game. No hidden bar, no window.
Loader {
    id: host
    required property var services
    readonly property var gameMode: services.gameMode || null
    readonly property var capture: services.instantReplay || null
    readonly property string output: gameMode ? gameMode.barHiddenOn : ''
    property var toast: null
    readonly property int showMs: 3500

    function text(source, args) {
        return typeof services.text === 'function' ? services.text(source, args) : source;
    }
    function plural(count, one, other, args) {
        return typeof services.plural === 'function' ? services.plural(count, one, other, args) : (count === 1 ? one : other);
    }
    function show(next) {
        if (!next || !output)
            return;
        toast = next;
        hideTimer.restart();
    }

    active: !!toast && output !== ''
    property Timer hideTimer: Timer {
        interval: host.showMs
        onTriggered: host.toast = null
    }
    property Connections results: Connections {
        target: host.services.desktop || null
        ignoreUnknownSignals: true
        function onToolFinished(kind, result) {
            if (['replay', 'game-record', 'game-shot', 'game-mark', 'game-note'].indexOf(kind) < 0)
                return;
            host.show(Feedback.feedbackFor(kind, result, host.text, host.plural));
        }
    }
    property Connections recording: Connections {
        target: host.capture
        ignoreUnknownSignals: true
        function onRecordingChanged() {
            if (host.capture.recording)
                host.show({
                    tone: 'recording',
                    title: host.text('Recording the game'),
                    detail: ''
                });
        }
    }
    property Connections exports: Connections {
        target: host.services.jobs || null
        ignoreUnknownSignals: true
        function onJobFinished(jobId) {
            const job = host.services.jobs.find(jobId);
            if (job && job.source === 'clip')
                host.show(JobsLogic.finishedNotice(job, host.text, host.plural));
        }
    }

    sourceComponent: Component {
        PanelWindow {
            id: window
            screen: Quickshell.screens.find(item => item.name === host.output) || null
            anchors {
                top: true
                right: true
            }
            margins {
                top: Metrics.space5
                right: Metrics.space5
            }
            // A shorter toast after a longer one leaves the window as large as it was (PentadSteadySize);
            // the toast stays in the corner the window is anchored by.
            PentadSteadySize {
                id: steadyWidth
                wanted: view.implicitWidth + 2 * Metrics.overlayShadowRoom
            }
            PentadSteadySize {
                id: steadyHeight
                wanted: view.implicitHeight + 2 * Metrics.overlayShadowRoom
            }
            implicitWidth: steadyWidth.value
            implicitHeight: steadyHeight.value
            exclusionMode: ExclusionMode.Ignore
            color: 'transparent'
            // No input region: the game keeps every click.
            mask: Region {}
            WlrLayershell.namespace: 'pentad-game-toast'
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            GameToast {
                id: view
                x: window.width - Metrics.overlayShadowRoom - width
                y: Metrics.overlayShadowRoom
                width: implicitWidth
                height: implicitHeight
                services: host.services
                toast: host.toast
                // Slides in from the corner; instant with reduced motion.
                opacity: 0
                Component.onCompleted: opacity = 1
                Behavior on opacity {
                    enabled: !Theme.tokens.reducedMotion
                    NumberAnimation {
                        duration: Motion.short
                        easing.type: Motion.easeEnter
                    }
                }
            }
        }
    }
}
