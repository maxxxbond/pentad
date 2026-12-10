pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/phone.mjs" as PhoneLogic

// The phone as one of the computer's devices, under the accessory batteries: its name, its charge, and
// the two things done with it from here, ringing it and sending it the clipboard. Files go to it from the
// left drawer's Send to row. Shown only while a paired phone is in reach.
Item {
    id: root
    required property var services
    property string outputId: ""
    property bool presented: false
    readonly property var phoneService: services && services.phone ? services.phone : null
    readonly property var phone: phoneService ? phoneService.primary : null
    readonly property string consumer: "control-center-phone:" + outputId
    readonly property bool wanted: presented && !!phoneService
    readonly property bool low: !!phone && !!phone.battery && phone.battery.percent <= 20 && !phone.battery.charging
    // A short word after an action: "Ringing", "Sent", or that the phone could not be reached.
    property string note: ""
    property bool noteFailed: false
    function text(source, args) {
        return services && typeof services.text === "function" ? services.text(source, args) : source;
    }
    function icon(path) {
        return Qt.resolvedUrl("../../assets/icons/material/" + path + "-symbolic.svg");
    }
    onWantedChanged: if (phoneService) {
        if (wanted)
            phoneService.acquire(consumer);
        else
            phoneService.release(consumer);
    }
    Component.onDestruction: if (phoneService)
        phoneService.release(consumer)
    function act(action) {
        if (!phone || !PhoneLogic.can(phone, action))
            return;
        const name = phone.name;
        const done = function (result) {
            root.noteFailed = !result || !result.ok;
            root.note = root.noteFailed ? root.text("Could not reach {name}.", {
                name: name
            }) : action === "ring" ? root.text("Ringing") : root.text("Sent");
            noteShown.restart();
        };
        if (action === "ring")
            phoneService.ring(phone.id, done);
        else if (action === "clipboard")
            phoneService.sendClipboard(phone.id, done);
    }
    Timer {
        id: noteShown
        interval: 2600
        onTriggered: root.note = ""
    }

    objectName: "control-center-phone"
    visible: !!phone
    implicitHeight: visible ? Metrics.controlLarge + 2 * Metrics.space3 : 0

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusLarge
    }
    Item {
        x: Metrics.space3
        y: Metrics.space3
        width: parent.width - 2 * Metrics.space3
        height: Metrics.controlLarge
        PentadIcon {
            id: kindIcon
            anchors.verticalCenter: parent.verticalCenter
            width: Metrics.panelIcon
            height: Metrics.panelIcon
            pixelSize: Metrics.panelIcon
            source: root.icon("devices/smartphone")
            color: Theme.tokens.textStrong
        }
        Column {
            anchors.left: kindIcon.right
            anchors.leftMargin: Metrics.space2
            anchors.right: actions.left
            anchors.rightMargin: Metrics.space3
            anchors.verticalCenter: parent.verticalCenter
            PentadText {
                width: parent.width
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                text: root.phone ? root.phone.name : ""
            }
            PentadText {
                width: parent.width
                visible: text !== ""
                role: "caption"
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                font.features: {
                    "tnum": 1
                }
                color: root.note ? (root.noteFailed ? Theme.tokens.error : Theme.tokens.textMuted) : root.low ? Theme.tokens.error : Theme.tokens.textMuted
                text: root.note || (root.phone && root.phone.battery ? (root.phone.battery.charging ? root.text("{percent}, charging", {
                    percent: root.phone.battery.percent + "%"
                }) : root.phone.battery.percent + "%") : "")
            }
        }
        Row {
            id: actions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space1
            PentadButton {
                objectName: "control-center-phone-ring"
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                visible: PhoneLogic.can(root.phone, "ring")
                iconSource: root.icon("phone/phonelink-ring")
                text: root.text("Find my phone")
                onPressed: root.act("ring")
                PentadToolTip {
                    visible: parent.hovered
                    text: parent.text
                }
            }
            PentadButton {
                objectName: "control-center-phone-clipboard"
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                visible: PhoneLogic.can(root.phone, "clipboard")
                iconSource: root.icon("phone/content-paste-go")
                text: root.text("Send clipboard")
                onPressed: root.act("clipboard")
                PentadToolTip {
                    visible: parent.hovered
                    text: parent.text
                }
            }
        }
    }
}
