pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/instant-replay.mjs" as Rules

// Instant replay as a bar status icon, next to the microphone: shown while the buffer keeps the
// screen (Settings → Games → Show in the bar), red while a game recording runs. The hint says how
// much is kept; a click opens the game overlay.
Item {
    id: root
    objectName: "bar-replay-indicator"
    required property var services
    readonly property var capture: services.instantReplay || null
    readonly property bool recording: !!capture && capture.recording === true
    readonly property bool buffering: !!capture && capture.active === true && capture.settings.indicator === true
    readonly property string hint: recording ? text("Recording the game")
        : text("Instant replay keeps the last {length}", { length: capture ? Rules.formatLength(capture.settings.seconds) : "" })

    function text(source, args) { return typeof services.text === "function" ? services.text(source, args) : source; }

    implicitWidth: Metrics.statusIcon
    implicitHeight: Metrics.statusIcon
    visible: recording || buffering

    PentadIcon {
        objectName: "bar-replay-icon"
        anchors.fill: parent
        pixelSize: Metrics.statusIcon
        color: root.recording ? Theme.tokens.error : Theme.tokens.textMuted
        accessibleName: root.hint
        source: Qt.resolvedUrl("../../assets/icons/material/activity/" + (root.recording ? "radio-button-checked" : "replay") + "-symbolic.svg")
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.capture.toggleOverlay()
    }
    PentadToolTip {
        objectName: "replay-tooltip"
        visible: pointer.containsMouse
        text: root.hint
    }
}
