import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// One number of a sound filter on the settings grid: a slider and what it says now.
SettingsRow {
    id: root
    property real from: 0
    property real to: 1
    property real step: 1
    property real value: 0
    property string valueText: ""
    signal moved(real value)
    controlWidth: Metrics.settingsFieldWidth
    Row {
        width: parent ? parent.width : Metrics.settingsFieldWidth
        spacing: Metrics.space3
        PentadSlider {
            objectName: root.objectName + "-slider"
            width: parent.width - number.width - parent.spacing
            implicitHeight: Metrics.controlSmall
            from: root.from
            to: root.to
            stepSize: root.step
            snapMode: Slider.SnapAlways
            value: root.value
            accessibleName: root.label
            valueText: root.valueText
            onMoved: root.moved(value)
        }
        PentadText {
            id: number
            anchors.verticalCenter: parent.verticalCenter
            width: 2 * Metrics.space6
            horizontalAlignment: Text.AlignRight
            text: root.valueText
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            font.features: ({
                    "tnum": 1
                })
        }
    }
}
