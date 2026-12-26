pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.theme
import qs.components
import "../../logic/telemetry.mjs" as Telemetry
import "../../logic/telemetry-layout.mjs" as Layout

Item {
    id: root
    required property var services
    property var value: null
    // False while the popover is closed: a hidden gauge then follows the value without
    // animating, so a closed popover does no work on every telemetry sample.
    property bool animated: true
    readonly property var memory: value ? value.memory : null
    readonly property var gpus: value && value.gpus ? value.gpus : []
    readonly property alias gpuDelegates: gpuRepeater
    readonly property int metricCount: Math.max(1, gpus.length) + 3
    readonly property var grid: Layout.telemetryLayout(metricCount, width)
    readonly property int columns: grid.columns
    readonly property real cellWidth: grid.cells[0].width
    implicitWidth: Layout.telemetryLayout(metricCount).width
    implicitHeight: grid.height

    // A slot's cell. While the card is being built a gauge can ask before the grid has a cell for it.
    function cell(slot) { return grid.cells[slot] || ({ x: 0, y: 0, width: 0 }); }
    function slotX(slot) { return cell(slot).x; }
    function text(source, args) {
        return typeof services.text === "function" ? services.text(source, args) : source;
    }
    function percent(ratio) {
        return Number.isFinite(ratio) ? Math.round(ratio * 100) + "%" : "";
    }
    function gb(bytes) {
        return (bytes / 1073741824).toFixed(1).replace(/\.0$/, "");
    }
    function memoryText(sample) {
        return Telemetry.memoryRatio(sample) === null ? "" : gb(sample.used) + "/" + gb(sample.total) + " GB";
    }

    signal inspectRequested(string resource)

    component GaugeTarget: Item {
        id: target
        required property string route
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.onPressAction: root.inspectRequested(route)
        objectName: "telemetry-gauge-" + route
        Keys.onPressed: function(event) {
            if (![Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key)) return;
            root.inspectRequested(route);
            event.accepted = true;
        }
        Rectangle {
            anchors.fill: parent
            visible: target.activeFocus || gaugeHover.hovered
            radius: Metrics.radiusMedium
            color: Theme.tokens.surfaceOverlay
        }
        HoverHandler { id: gaugeHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { acceptedButtons: Qt.LeftButton; onTapped: root.inspectRequested(target.route) }
    }

    component ResourceGauge: GaugeTarget {
        id: resource
        required property string label
        required property int slot
        property string detail: ""
        property string description: detail
        property var ratio: null
        x: root.slotX(slot)
        y: root.cell(slot).y
        width: root.cellWidth
        height: 96
        Accessible.name: label + ": " + (root.percent(ratio) || root.text("Unavailable"))
            + (description ? ". " + description : "")

        Item {
            width: Math.max(0, Math.min(76, parent.width))
            height: width
            anchors.horizontalCenter: parent.horizontalCenter
            Shape {
                id: ring
                objectName: "telemetry-resource-gauge"
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                readonly property real fraction: Number.isFinite(resource.ratio)
                    ? Math.max(0, Math.min(1, resource.ratio)) : 0
                property real displayedFraction: fraction
                Behavior on displayedFraction {
                    enabled: root.animated && !Motion.reducedMotion && Number.isFinite(resource.ratio)
                    NumberAnimation { duration: Motion.medium; easing.type: Motion.easeStandard }
                }
                ShapePath {
                    fillColor: Theme.tokens.surfaceRaised
                    strokeColor: Theme.tokens.surfaceOverlay
                    strokeWidth: 3
                    PathAngleArc {
                        centerX: ring.width / 2; centerY: ring.height / 2
                        radiusX: Math.max(0, ring.width / 2 - 2); radiusY: radiusX
                        startAngle: -90; sweepAngle: 360
                    }
                }
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: ring.displayedFraction > 0 ? Theme.tokens.textMuted : "transparent"
                    strokeWidth: 3
                    capStyle: ShapePath.RoundCap
                    PathAngleArc {
                        centerX: ring.width / 2; centerY: ring.height / 2
                        radiusX: Math.max(0, ring.width / 2 - 2); radiusY: radiusX
                        startAngle: -90; sweepAngle: 360 * ring.displayedFraction
                    }
                }
            }
            Column {
                anchors.centerIn: parent
                width: parent.width - 12
                PentadText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: resource.label
                    role: "caption"
                    solid: true
                    color: Theme.tokens.textMuted
                }
                PentadText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    visible: Number.isFinite(resource.ratio)
                    text: visible ? root.percent(ring.displayedFraction) : ""
                    role: "title"
                    solid: true
                    font.weight: Font.Medium
                    font.features: ({ tnum: 1 })
                    color: Theme.tokens.text
                }
            }
        }
        PentadText {
            y: 80
            width: parent.width
            visible: text.length > 0
            text: resource.detail || (Number.isFinite(resource.ratio) ? "" : root.text("Unavailable"))
            role: "caption"
            color: Theme.tokens.textMuted
            font.features: ({ tnum: 1 })
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.NoWrap
        }
    }

    Item {
        id: layout
        anchors.fill: parent
        ResourceGauge {
            slot: 0
            route: "cpu"
            label: "CPU"
            ratio: root.value ? root.value.cpuPercent : null
        }
        Repeater {
            id: gpuRepeater
            model: Math.max(1, root.gpus.length)
            delegate: ResourceGauge {
                required property int index
                readonly property var modelData: root.gpus[index] || null
                slot: index + 1
                route: modelData ? "gpu:" + modelData.id : "gpu"
                label: root.gpus.length > 1 && modelData ? "GPU " + modelData.id.replace(/^card/, "") : "GPU"
                ratio: modelData ? modelData.load : null
                detail: root.memoryText(modelData && modelData.memory)
                description: detail ? "VRAM: " + detail : ""
            }
        }
        ResourceGauge {
            slot: Math.max(1, root.gpus.length) + 1
            label: "RAM"
            route: "ram"
            ratio: Telemetry.memoryRatio(root.memory)
            detail: root.memoryText(root.memory)
            description: detail + (detail ? " · " + root.gb(root.memory.total - root.memory.used)
                + root.text(" GB free") : "")
        }
        GaugeTarget {
            id: networkCell
            route: "network"
            objectName: "telemetry-network-cell"
            readonly property var network: Telemetry.networkReadings(root.value)
            readonly property bool available: network.download.compact !== "" || network.upload.compact !== ""
            x: root.slotX(root.metricCount - 1)
            y: root.cell(root.metricCount - 1).y
            width: root.cellWidth
            height: 96
            Accessible.name: root.text("Network") + ". "
                + root.text("Download: ") + (network.download.full || root.text("Unavailable")) + ". "
                + root.text("Upload: ") + (network.upload.full || root.text("Unavailable"))

            Item {
                id: networkCircle
                objectName: "telemetry-network-circle"
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(76, parent.width)
                height: width
                LayoutMirroring.enabled: false
                LayoutMirroring.childrenInherit: true
                Accessible.ignored: true
                Rectangle {
                    visible: !networkCell.available
                    anchors.fill: parent
                    radius: width / 2
                    color: Theme.tokens.surfaceRaised
                    PentadText {
                        anchors.centerIn: parent
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        role: "caption"
                        color: Theme.tokens.textMuted
                        text: root.text("Network")
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                }
                Repeater {
                    model: networkCell.available ? 2 : 0
                    delegate: Item {
                        id: half
                        required property int index
                        readonly property bool receiving: index === 0
                        readonly property string reading: (receiving
                            ? networkCell.network.download : networkCell.network.upload).compact
                        width: networkCircle.width
                        height: Math.max(0, networkCircle.height / 2 - 1)
                        y: receiving ? 0 : networkCircle.height - height
                        clip: true
                        // Fixed silhouettes, not percentage rings: link capacity is unknown.
                        Rectangle {
                            width: networkCircle.width
                            height: width
                            y: half.receiving ? 0 : half.height - height
                            radius: width / 2
                            color: half.receiving ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
                        }
                        PentadText {
                            objectName: half.receiving ? "telemetry-download" : "telemetry-upload"
                            width: Math.max(0, parent.width - (parent.width < 76 ? Metrics.space3 : Metrics.space4 + 2))
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: half.receiving ? Metrics.space1 + 1 : -Metrics.space1 - 1
                            horizontalAlignment: Text.AlignHCenter
                            color: half.reading ? Theme.tokens.text : Theme.tokens.textMuted
                            font.weight: Font.Medium
                            font.features: ({ tnum: 1 })
                            wrapMode: Text.NoWrap
                            minimumPixelSize: Metrics.textCaption
                            fontSizeMode: Text.HorizontalFit
                            text: (half.receiving ? "↓" : "↑") + (half.reading ? "\u2009" + half.reading : "")
                        }
                    }
                }
            }
            PentadText {
                objectName: "telemetry-network-caption"
                y: 80
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: networkCell.available ? root.text("Network") : root.text("Unavailable")
                role: "caption"
                color: Theme.tokens.textMuted
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                Accessible.ignored: true
            }
        }
    }
}
