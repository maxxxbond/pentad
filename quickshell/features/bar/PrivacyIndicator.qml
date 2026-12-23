pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/privacy.mjs" as PrivacyLogic

// Camera, microphone and screen sharing in use, as coloured dots in one small capsule on the bar
// (logic/privacy.mjs). Only dots: who uses what is in the tooltip and in the menu a press opens.
// Hidden while nothing is in use.
Item {
    id: root
    objectName: "bar-privacy-indicator"
    required property var services
    // { camera, microphone, screen }, each { active, muted?, apps: [{ key, label }] }.
    readonly property var usage: PrivacyLogic.privacyUsage(services.privacy ? services.privacy.state : null,
        services.audio ? services.audio.state : null)
    readonly property var dots: PrivacyLogic.privacyDots(usage)
    readonly property bool active: dots.length > 0
    readonly property string hint: PrivacyLogic.privacyHint(usage, root.text,
        services.hyprland ? services.hyprland.shareHiddenWindows || [] : [])
    signal menuRequested(Item anchor)

    function text(source, args) { return typeof services.text === "function" ? services.text(source, args) : source; }
    function tone(kind) {
        return kind === "camera" ? Theme.tokens.success : kind === "screen" ? Theme.tokens.error : Theme.tokens.warning;
    }

    readonly property int dotSize: 6
    readonly property int dotGap: 4
    readonly property int inset: 7
    // The room bar planning keeps for the capsule (one dot), shown or not.
    readonly property int plannedWidth: dotSize + inset * 2
    visible: active
    implicitWidth: active ? dotRow.implicitWidth + inset * 2 : 0
    implicitHeight: Metrics.statusIcon

    Accessible.role: Accessible.Button
    Accessible.name: root.hint

    Rectangle {
        objectName: "bar-privacy-capsule"
        anchors.fill: parent
        radius: height / 2
        color: pointer.containsMouse ? Theme.tokens.layerHover : Theme.tokens.layerWell
    }
    Row {
        id: dotRow
        anchors.centerIn: parent
        spacing: root.dotGap
        Repeater {
            model: root.dots
            delegate: Item {
                id: dot
                required property var modelData
                objectName: "bar-privacy-dot-" + modelData.kind
                width: root.dotSize
                height: root.dotSize
                // A muted microphone keeps its place as a ring, so the row does not jump when it is muted.
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: dot.modelData.muted ? "transparent" : root.tone(dot.modelData.kind)
                    border.width: dot.modelData.muted ? 1.5 : 0
                    border.color: root.tone(dot.modelData.kind)
                }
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
    PentadToolTip {
        objectName: "privacy-tooltip"
        visible: pointer.containsMouse
        text: root.hint
    }
}
