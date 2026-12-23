pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/models-settings.mjs" as Rules

// A capsule meter of graphics memory: the models' combined allocation in the local hue,
// other allocations in a softer step of it, and the free part as the bare track. The optional
// legend names the segments; the Models hero discloses individual allocations on demand.
Column {
    id: root
    required property var services
    property var meter: ({ available: false })
    property color hue: Theme.tokens.success
    property var tr: null
    property bool legend: false
    property int barHeight: Metrics.space2
    readonly property real residentFraction: meter.available
        ? Math.min(1, meter.residentBytes / meter.totalBytes) : 0
    readonly property real otherFraction: meter.available
        ? Math.min(1 - residentFraction, meter.otherFraction) : 0
    spacing: Metrics.space2
    objectName: "settings-vram-meter"

    function t(source, args) { return services.text(source, args); }

    // The track is a capsule surface that masks its parts, so only the outer ends are round.
    ContinuousSurface {
        id: strip
        objectName: "settings-vram-track"
        width: root.width
        height: root.barHeight
        fill: Theme.tokens.surfaceOverlay
        extent: height / 2
        Row {
            height: strip.height
            Rectangle {
                objectName: "settings-vram-models-segment"
                width: strip.width * root.residentFraction
                height: strip.height
                color: root.hue
            }
            Rectangle {
                objectName: "settings-vram-other-segment"
                width: strip.width * root.otherFraction
                height: strip.height
                color: Qt.alpha(root.hue, 0.4)
            }
        }
    }
    Flow {
        visible: root.legend && root.meter.available
        width: root.width
        spacing: Metrics.space3
        Repeater {
            model: {
                if (!root.meter.available) return [];
                const list = [];
                if (root.meter.residentBytes > 0) list.push({ label: root.t("Models"), tone: 1 });
                if (root.meter.otherBytes > 0) list.push({ label: root.t("other") + " " + Rules.bytesText(root.meter.otherBytes, root.tr), tone: 0.4 });
                list.push({ label: root.t("free ") + Rules.bytesText(root.meter.freeBytes, root.tr), tone: 0 });
                return list;
            }
            delegate: Row {
                required property var modelData
                spacing: Metrics.space1
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.space2
                    height: width
                    radius: width / 2
                    color: parent.modelData.tone > 0 ? Qt.alpha(root.hue, parent.modelData.tone) : Theme.tokens.surfaceOverlay
                }
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: parent.modelData.label
                    textFormat: Text.PlainText
                    role: "caption"
                    color: Theme.tokens.textMuted
                    wrapMode: Text.NoWrap
                    font.features: ({ tnum: 1 })
                }
            }
        }
    }
}
