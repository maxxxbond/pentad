import QtQuick
import Quickshell.Services.Pipewire
import qs.theme
import "../../logic/sound-filters.mjs" as Rules

// How loud one PipeWire node is right now. It reads only while it shows.
Item {
    id: root
    property string nodeName: ""
    readonly property var node: nodeName === "" ? null : Pipewire.nodes.values.find(function (item) {
        return item && item.name === root.nodeName;
    }) || null
    readonly property real level: node && visible ? Rules.meterShare(monitor.peak) : 0
    implicitWidth: Metrics.settingsFieldWidth
    implicitHeight: Metrics.space1

    PwNodePeakMonitor {
        id: monitor
        node: root.node
        enabled: root.visible && !!root.node
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Qt.alpha(Theme.tokens.text, Metrics.trackRest)
    }
    Rectangle {
        width: Math.max(height, parent.width * root.level)
        visible: root.level > 0
        height: parent.height
        radius: height / 2
        color: root.level > 0.95 ? Theme.tokens.warning : Theme.tokens.accent
    }
}
