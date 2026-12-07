import QtQuick
import qs.components
import qs.theme

// The next-event card (S, one cell): when (now, in N minutes, at a time), and the title. An event with
// a web link joins on a press; the island takes over the meeting once it starts.
CenterCard {
    id: root
    // From logic/center-panel.mjs nextEvent(), or null.
    required property var event
    // From logic/center-panel.mjs eventWhen().
    required property var when
    required property var text
    readonly property bool joinable: !!event && /^https?:\/\//i.test(event.url)
    pressable: joinable
    accessibleName: event ? text(when.source, when.args) + ", " + event.title : ""
    onActivated: if (joinable)
        Qt.openUrlExternally(event.url)

    PentadIcon {
        x: root.padding
        y: root.padding
        source: Qt.resolvedUrl("../../assets/icons/material/" + (root.joinable ? "videocam" : "planner-review") + "-symbolic.svg")
        pixelSize: Metrics.statusIcon
        color: Theme.tokens.textStrong
    }
    Column {
        x: root.padding
        width: root.width - 2 * root.padding
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.padding
        spacing: Metrics.space1
        PentadText {
            objectName: "center-event-when"
            width: parent.width
            text: root.event ? root.text(root.when.source, root.when.args) : ""
            role: "caption"
            color: root.event && root.event.running ? Theme.tokens.accent : Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            solid: true
            renderType: Text.NativeRendering
        }
        PentadText {
            objectName: "center-event-title"
            width: parent.width
            text: root.event ? root.event.title || root.text("Event") : ""
            font.weight: Font.DemiBold
            maximumLineCount: 2
            elide: Text.ElideRight
            solid: true
            renderType: Text.NativeRendering
        }
    }
}
