pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/meetings.mjs" as Meetings

// The next meeting from the user's calendars, fifteen minutes before it starts: "Standup · 8 min" in a
// small capsule beside the clock (logic/meetings.mjs). Two minutes before the start it moves to the
// island, so the chip shows only the 'soon' phase. A press opens its menu (Join, Open calendar, Hide).
Item {
    id: root
    objectName: "bar-meeting-chip"
    required property var services
    readonly property var calendars: services.calendars || null
    readonly property var meeting: calendars && calendars.meeting && calendars.meeting.phase === "soon" ? calendars.meeting : null
    readonly property bool active: meeting !== null
    readonly property string when: Meetings.meetingWhen(meeting, root.text)
    readonly property color dotColor: meeting && meeting.color ? meeting.color : Theme.tokens.accent
    // On a side bar the chip is the calendar's dot alone; the menu names the meeting.
    property bool compact: false
    signal menuRequested(Item anchor)

    function text(source, args) { return typeof services.text === "function" ? services.text(source, args) : source; }

    readonly property int maxTitleWidth: 160
    visible: active
    implicitWidth: !active ? 0 : compact ? implicitHeight
        : content.implicitWidth + Metrics.space2 + Metrics.space3
    implicitHeight: 24

    Accessible.role: Accessible.Button
    Accessible.name: meeting ? meeting.title + ", " + when : ""

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: pointer.containsMouse ? Theme.tokens.layerHover : Theme.tokens.layerWell
    }
    Row {
        id: content
        anchors.verticalCenter: parent.verticalCenter
        x: root.compact ? (parent.width - width) / 2 : Metrics.space2
        spacing: Metrics.space2
        Rectangle {
            objectName: "bar-meeting-dot"
            width: 8; height: 8; radius: width / 2
            color: root.dotColor
            anchors.verticalCenter: parent.verticalCenter
        }
        Row {
            visible: !root.compact
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space1
            PentadText {
                objectName: "bar-meeting-title"
                text: root.meeting ? root.meeting.title : ""
                width: Math.min(implicitWidth, root.maxTitleWidth)
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                renderType: Text.NativeRendering
            }
            PentadText {
                objectName: "bar-meeting-when"
                text: root.when
                wrapMode: Text.NoWrap
                color: Theme.tokens.textMuted
                font.features: { "tnum": 1 }
                renderType: Text.NativeRendering
            }
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.menuRequested(root)
    }
}
