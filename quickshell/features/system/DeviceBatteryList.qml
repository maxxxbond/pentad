pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import qs.features.send
import "../../logic/device-batteries.mjs" as Rules
import "../../logic/phone.mjs" as PhoneLogic

// The control center's devices: the paired phone first (its charge, Find my phone and Send clipboard),
// then one line per connected gamepad, headset, mouse or keyboard with its charge. Shown only while one
// is connected. The phone is a device, so it lives here; sending files to it is a destination in the
// left drawer, and the island shows it only while something happens with it (2026-12-10).
Item {
    id: root
    required property var services
    property string outputId: ""
    // The phone service is held only while the panel is shown.
    property bool presented: false
    readonly property var phone: sender.phone
    readonly property bool phoneShown: !!phone && phone.reachable
    // What the last phone action said, shown under the pointer for a moment.
    property string phoneNotice: ""
    readonly property var deviceState: services && services.deviceBatteries ? services.deviceBatteries.state : null
    readonly property var devices: deviceState && deviceState.kind === "ready" ? deviceState.value.devices || [] : []
    readonly property int rowHeight: Metrics.controlSmall
    readonly property int levelWidth: 56
    function text(source, args) { return services && typeof services.text === "function" ? services.text(source, args) : source; }

    objectName: "control-center-device-batteries"
    visible: devices.length > 0 || phoneShown
    implicitHeight: visible ? list.implicitHeight + 2 * Metrics.space3 : 0

    FileSender {
        id: sender
        services: root.services
        active: root.presented
        consumer: "right-phone:" + root.outputId
        readOnly: !root.services || !!root.services.preview || !!root.services.safeMode
        onFinished: function (ok, message) {
            root.phoneNotice = message;
            noticeHold.restart();
        }
    }
    Timer {
        id: noticeHold
        interval: 3000
        onTriggered: root.phoneNotice = ""
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusLarge
    }
    Column {
        id: list
        x: Metrics.space3
        y: Metrics.space3
        width: parent.width - 2 * Metrics.space3
        Item {
            id: phoneLine
            readonly property var battery: root.phone ? root.phone.battery : null
            readonly property bool low: !!battery && battery.percent <= 20
            objectName: "device-phone-row"
            visible: root.phoneShown
            width: list.width
            height: visible ? root.rowHeight : 0
            Accessible.role: Accessible.StaticText
            Accessible.name: root.phone ? root.phone.name + (battery ? ", " + battery.percent + "%" : "") : ""
            PentadIcon {
                id: phoneIcon
                anchors.verticalCenter: parent.verticalCenter
                width: Metrics.panelIcon
                height: Metrics.panelIcon
                pixelSize: Metrics.panelIcon
                source: Qt.resolvedUrl("../../assets/icons/material/media/smartphone-symbolic.svg")
                color: Theme.tokens.textStrong
            }
            PentadText {
                anchors.left: phoneIcon.right
                anchors.leftMargin: Metrics.space2
                anchors.right: phoneActions.left
                anchors.rightMargin: Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                text: root.phone ? root.phone.name : ""
            }
            Row {
                id: phoneActions
                anchors.right: phoneLevel.visible ? phoneLevel.left : parent.right
                anchors.rightMargin: Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space1
                PentadButton {
                    objectName: "device-phone-ring"
                    visible: PhoneLogic.can(root.phone, "ring")
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.surfaceOverlay
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/phone/phonelink-ring-symbolic.svg")
                    accessibleName: root.text("Find my phone")
                    requestedEnabled: !sender.readOnly
                    onClicked: sender.phoneAction("ring")
                    PentadHint {
                        text: root.phoneNotice || parent.accessibleName
                        shown: parent.hovered || parent.visualFocus
                    }
                }
                PentadButton {
                    objectName: "device-phone-clipboard"
                    visible: PhoneLogic.can(root.phone, "clipboard")
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.surfaceOverlay
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/phone/content-paste-go-symbolic.svg")
                    accessibleName: root.text("Send clipboard")
                    requestedEnabled: !sender.readOnly
                    onClicked: sender.phoneAction("clipboard")
                    PentadHint {
                        text: root.phoneNotice || parent.accessibleName
                        shown: parent.hovered || parent.visualFocus
                    }
                }
            }
            // The charge as the same short capsule as the accessories below.
            Item {
                id: phoneLevel
                visible: !!phoneLine.battery
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: visible ? root.levelWidth + Metrics.space2 + Math.ceil(phoneWidest.implicitWidth) : 0
                height: parent.height
                Rectangle {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: root.levelWidth
                    height: 4
                    radius: height / 2
                    color: Theme.tokens.layerTrack
                    Rectangle {
                        width: Math.max(parent.height, parent.width * (phoneLine.battery ? phoneLine.battery.percent : 0) / 100)
                        height: parent.height
                        radius: parent.radius
                        color: phoneLine.low ? Theme.tokens.error : Theme.tokens.accent
                    }
                }
                PentadText {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.ceil(phoneWidest.implicitWidth)
                    horizontalAlignment: Text.AlignRight
                    wrapMode: Text.NoWrap
                    font.features: {
                        "tnum": 1
                    }
                    color: phoneLine.low ? Theme.tokens.error : Theme.tokens.textMuted
                    text: PhoneLogic.batteryLabel(root.phone)
                    PentadText {
                        id: phoneWidest
                        visible: false
                        text: "100%"
                        font.features: {
                            "tnum": 1
                        }
                    }
                }
            }
        }
        Repeater {
            model: root.devices
            delegate: Item {
                id: line
                required property var modelData
                readonly property bool low: Rules.isLow(modelData)
                readonly property color levelInk: low ? Theme.tokens.error : Theme.tokens.accent
                objectName: "device-battery-row"
                width: list.width
                height: root.rowHeight
                Accessible.role: Accessible.StaticText
                Accessible.name: Rules.summary(modelData, root.text)
                PentadIcon {
                    id: kindIcon
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.panelIcon
                    height: Metrics.panelIcon
                    pixelSize: Metrics.panelIcon
                    source: Qt.resolvedUrl("../../assets/icons/material/devices/" + Rules.kindIcon(line.modelData.kind, line.modelData.label))
                    color: Theme.tokens.textStrong
                }
                PentadText {
                    anchors.left: kindIcon.right
                    anchors.leftMargin: Metrics.space2
                    anchors.right: charging.visible ? charging.left : level.left
                    anchors.rightMargin: Metrics.space3
                    anchors.verticalCenter: parent.verticalCenter
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    text: Rules.displayName(line.modelData, root.text)
                }
                // The charge as a short capsule: accent while fine, error from 20% down.
                Rectangle {
                    id: level
                    objectName: "device-battery-level"
                    anchors.right: percent.left
                    anchors.rightMargin: Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    width: root.levelWidth
                    height: 4
                    radius: height / 2
                    color: Theme.tokens.layerTrack
                    Rectangle {
                        width: Math.max(parent.height, parent.width * line.modelData.percent / 100)
                        height: parent.height
                        radius: parent.radius
                        color: line.levelInk
                    }
                }
                PentadIcon {
                    id: charging
                    objectName: "device-battery-charging"
                    visible: line.modelData.charging
                    anchors.right: level.left
                    anchors.rightMargin: Metrics.space1
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.panelIcon
                    height: Metrics.panelIcon
                    pixelSize: Metrics.panelIcon
                    color: Theme.tokens.textMuted
                    source: Qt.resolvedUrl("../../assets/icons/material/activity/bolt-symbolic.svg")
                }
                PentadText {
                    id: percent
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    // Wide enough for "100%", so the capsules line up whatever the numbers.
                    width: Math.ceil(widest.implicitWidth)
                    horizontalAlignment: Text.AlignRight
                    wrapMode: Text.NoWrap
                    font.features: { "tnum": 1 }
                    color: line.low ? Theme.tokens.error : Theme.tokens.textMuted
                    text: line.modelData.percent + "%"
                    PentadText { id: widest; visible: false; text: "100%"; font.features: { "tnum": 1 } }
                }
            }
        }
    }
}
