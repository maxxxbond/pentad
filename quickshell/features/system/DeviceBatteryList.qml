pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/device-batteries.mjs" as Rules

// The control center's accessory batteries: one line per connected gamepad, headset, mouse or keyboard
// with its charge. Shown only while one is connected; there is nothing to set here.
Item {
    id: root
    required property var services
    readonly property var deviceState: services && services.deviceBatteries ? services.deviceBatteries.state : null
    readonly property var devices: deviceState && deviceState.kind === "ready" ? deviceState.value.devices || [] : []
    readonly property int rowHeight: Metrics.controlSmall
    readonly property int levelWidth: 56
    function text(source, args) { return services && typeof services.text === "function" ? services.text(source, args) : source; }

    objectName: "control-center-device-batteries"
    visible: devices.length > 0
    implicitHeight: visible ? list.implicitHeight + 2 * Metrics.space3 : 0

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
        // Kept by device: a new battery reading updates its row in place (components/KeyedRows.qml).
        KeyedRows { id: deviceRows; items: root.devices }
        Repeater {
            model: deviceRows.model
            delegate: Item {
                id: line
                required property string key
                readonly property var modelData: deviceRows.item(key) || ({ id: key, label: "" })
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
