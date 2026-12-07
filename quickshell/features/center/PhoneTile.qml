import QtQuick
import qs.components
import qs.theme
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/phone.mjs" as PhoneLogic

// The phone card (S, one cell): the paired phone, its battery, Find my phone and Send clipboard. Files
// dropped on the card go to the phone; the card shows the send as it happens.
CenterCard {
    id: root
    // The primary phone from services.phone, or null.
    required property var phone
    required property var text
    property bool readOnly: true
    property bool dragAwake: false
    // idle, working, done.
    property string phase: "idle"
    readonly property bool canShare: PhoneLogic.can(phone, "share")
    readonly property bool dragHovered: drop.containsDrag
    signal action(string name)
    signal filesDropped(var drop)
    accessibleName: phone ? phone.name : ""
    fill: drop.containsDrag || phase === "done" ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised

    Item {
        x: root.padding
        y: root.padding
        width: root.width - 2 * root.padding
        height: Metrics.controlLarge
        PentadIcon {
            anchors.verticalCenter: parent.verticalCenter
            source: Qt.resolvedUrl("../../assets/icons/material/media/smartphone-symbolic.svg")
            pixelSize: Metrics.statusIcon
            color: Theme.tokens.textStrong
        }
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space1
            visible: PhoneLogic.batteryLabel(root.phone) !== ""
            PentadIcon {
                anchors.verticalCenter: parent.verticalCenter
                visible: !!root.phone && !!root.phone.battery && root.phone.battery.charging
                source: Qt.resolvedUrl("../../assets/icons/material/phone/bolt-symbolic.svg")
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.success
            }
            PentadText {
                objectName: "center-phone-battery"
                anchors.verticalCenter: parent.verticalCenter
                text: PhoneLogic.batteryLabel(root.phone)
                role: "caption"
                wrapMode: Text.NoWrap
                color: Theme.tokens.textMuted
                font.features: {
                    "tnum": 1
                }
                renderType: Text.NativeRendering
            }
        }
    }
    PentadText {
        objectName: "center-phone-name"
        x: root.padding
        y: root.padding + Metrics.controlLarge
        width: root.width - 2 * root.padding
        text: root.phase === "working" ? root.text("Sending…") : root.phase === "done" ? root.text("Sent") : drop.containsDrag ? root.text("Release to send") : root.dragAwake && root.canShare ? root.text("Drop to send") : root.phone ? root.phone.name : ""
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
        solid: true
        renderType: Text.NativeRendering
    }
    Row {
        x: root.padding
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.padding
        spacing: Metrics.space1
        PentadButton {
            objectName: "center-phone-ring"
            controlHeight: Metrics.controlMedium
            restFill: Theme.tokens.surfaceOverlay
            visible: PhoneLogic.can(root.phone, "ring")
            iconSource: Qt.resolvedUrl("../../assets/icons/material/phone/phonelink-ring-symbolic.svg")
            text: root.text("Find my phone")
            requestedEnabled: !root.readOnly
            onPressed: root.action("ring")
            PentadToolTip {
                visible: parent.hovered
                text: parent.text
            }
        }
        PentadButton {
            objectName: "center-phone-clipboard"
            controlHeight: Metrics.controlMedium
            restFill: Theme.tokens.surfaceOverlay
            visible: PhoneLogic.can(root.phone, "clipboard")
            iconSource: Qt.resolvedUrl("../../assets/icons/material/phone/content-paste-go-symbolic.svg")
            text: root.text("Send clipboard")
            requestedEnabled: !root.readOnly
            onPressed: root.action("clipboard")
            PentadToolTip {
                visible: parent.hovered
                text: parent.text
            }
        }
    }
    DropArea {
        id: drop
        anchors.fill: parent
        onEntered: drag => {
            drag.accepted = !root.readOnly && root.canShare && root.phase !== "working" && !!DropLogic.offerMime(drag.formats, true);
            if (drag.accepted)
                drag.accept(Qt.CopyAction);
        }
        onDropped: event => root.filesDropped(event)
    }
}
