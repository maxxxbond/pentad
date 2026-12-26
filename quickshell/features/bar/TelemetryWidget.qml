pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/telemetry.mjs" as Telemetry

Item {
    id: root
    objectName: 'telemetry-widget'
    required property var services
    readonly property var availability: services.desktop.state
    readonly property var value: availability.kind === "ready" ? availability.value.telemetry : null
    readonly property var network: Telemetry.networkReadings(value)
    readonly property bool hasNetwork: network.download.compact !== "" || network.upload.compact !== ""
    readonly property bool detailsOpen: details.opened
    readonly property alias detailsPopup: details.window
    readonly property alias capsuleItem: capsule
    readonly property var detailsInputRegion: details.window.mask
    readonly property alias detailsPopover: details
    readonly property alias metricRepeater: metrics
    // In a menu the section asks for a row or a tile; the bar keeps the capsule of discs.
    property bool menuFace: false
    property string menuSize: 'row'
    // On a side bar the discs stand under each other without their numbers; a press opens the details.
    property bool vertical: false
    implicitWidth: menuFace ? face.implicitWidth : capsule.width
    implicitHeight: menuFace ? face.implicitHeight : capsule.height
    function tr(source, args) {
        return typeof services.text === "function" ? services.text(source, args) : source;
    }
    function describeNetwork() {
        return root.tr("Download: ") + (network.download.full || root.tr("Unavailable")) + ". "
            + root.tr("Upload: ") + (network.upload.full || root.tr("Unavailable"));
    }
    PentadWidgetFace {
        id: face
        readonly property var readings: {
            if (!root.menuFace) return [];
            const result = [];
            for (const name of ["CPU", "Memory", "GPU"]) {
                const reading = root.metricText(name);
                if (!reading) continue;
                const label = name === "CPU" ? root.tr("Processor") : name === "Memory" ? root.tr("Memory") : "GPU";
                result.push({ label, reading: reading + "%" });
            }
            return result;
        }
        readonly property bool networkOnly: root.menuFace && !readings.length && root.hasNetwork
        readonly property string networkDetail: [
            root.network.download.compact ? "↓ " + root.network.download.compact : "",
            root.network.upload.compact ? "↑ " + root.network.upload.compact : ""
        ].filter(rate => rate !== "").join("  ")
        visible: root.menuFace
        menu: true
        width: parent.width
        size: root.menuSize
        iconSource: Qt.resolvedUrl("../../assets/icons/tabler/gauge-symbolic.svg")
        title: readings.length ? readings[0].label : networkOnly ? root.tr("Network") : root.tr("System telemetry")
        value: readings.length ? readings[0].reading : (networkOnly && size === "icon" ? networkDetail : "")
        detail: readings.length ? readings.slice(1).map(item => item.label + " " + item.reading).join(" · ")
            : networkOnly ? networkDetail : root.tr("Unavailable")
        Accessible.name: networkOnly ? title + ". " + root.describeNetwork()
            : [title, value, detail].filter(part => part !== "").join(", ")
    }
    FontMetrics {
        id: labelMetrics
        font.family: Theme.tokens.fontFamily
        font.pixelSize: Metrics.panelFont
        font.features: ({ tnum: 1 })
    }
    FontMetrics {
        id: rateMetrics
        font.family: Theme.tokens.fontFamily
        font.pixelSize: Metrics.textCaption
        font.features: ({ tnum: 1 })
    }

    component NetworkLane: Item {
        id: lane
        required property bool receiving
        readonly property string reading: (receiving ? root.network.download : root.network.upload).compact
        // Reserve space for the compact formatter's longest rate in the chosen font, not this sample.
        readonly property int rateWidth: Math.ceil(Math.max(rateMetrics.advanceWidth("999T+/s"),
            rateMetrics.advanceWidth("999M/s"), rateMetrics.advanceWidth("99.9M/s")))
        width: Metrics.space3 + rateWidth
        height: Metrics.textCaption

        PentadText {
            width: Metrics.space3
            height: parent.height
            horizontalAlignment: Text.AlignLeft
            verticalAlignment: Text.AlignVCenter
            role: "caption"
            color: Theme.tokens.textMuted
            text: lane.receiving ? "↓" : "↑"
        }
        PentadText {
            objectName: lane.receiving ? "telemetry-bar-download" : "telemetry-bar-upload"
            x: Metrics.space3
            width: lane.rateWidth
            height: parent.height
            horizontalAlignment: Text.AlignLeft
            verticalAlignment: Text.AlignVCenter
            role: "caption"
            color: Theme.tokens.textStrong
            font.features: ({ tnum: 1 })
            wrapMode: Text.NoWrap
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Metrics.textCaption - 2
            text: lane.reading
        }
    }

    function metricRatio(name) {
        if (!value) return null;
        if (name === 'CPU') return value.cpuPercent;
        if (name === 'GPU') return value.gpuPercent;
        if (name === 'Memory') return Telemetry.memoryRatio(value.memory);
        return null;
    }
    function metricText(name) {
        const ratio = metricRatio(name);
        return Number.isFinite(ratio) ? String(Math.round(ratio * 100)) : '';
    }
    function openDetails() {
        if (root.visible && root.enabled && !root.menuFace) details.open();
    }
    function toggleDetails() {
        if (details.opened) details.close();
        else openDetails();
    }
    onVisibleChanged: if (!visible) details.close()
    // A bar wing without room stays laid out but disabled, so leaving the bar arrives here.
    onEnabledChanged: if (!enabled) details.close()

    Rectangle {
        id: capsule
        visible: !root.menuFace
        anchors.centerIn: parent
        height: root.vertical && row.implicitHeight ? row.implicitHeight + 2 * Metrics.space1 : 28
        // The first disc sits concentric in the capsule's end (4 px all round); the last reading
        // ends one text inset from the other end.
        width: root.vertical ? 28 : row.implicitWidth ? row.implicitWidth + Metrics.space1 + Metrics.space3 : height
        radius: Metrics.radiusPill
        color: root.detailsOpen ? details.fill : Theme.tokens.surfaceRaised
        // Keep a target for the details even while the first sample is pending.
        PentadIcon {
            visible: !row.implicitWidth
            anchors.centerIn: parent
            source: face.iconSource
            color: Theme.tokens.textMuted
        }
        Grid {
            id: row
            anchors.left: parent.left
            anchors.leftMargin: Metrics.space1
            anchors.verticalCenter: parent.verticalCenter
            height: root.vertical ? implicitHeight : 2 * Metrics.textCaption
            rows: root.vertical ? -1 : 1
            columns: root.vertical ? 1 : -1
            verticalItemAlignment: Grid.AlignVCenter
            spacing: root.vertical ? Metrics.space1 : Metrics.space2
            Repeater {
                id: metrics
                model: [
                    { name: "CPU", glyph: "planner_review", fallback: Qt.resolvedUrl("../../assets/icons/tabler/cpu-symbolic.svg") },
                    { name: "GPU", glyph: "developer_board", fallback: Qt.resolvedUrl("../../assets/icons/fluent/fluent-developer-board-symbolic.svg") },
                    { name: "Network" },
                    { name: "Memory", glyph: "memory", fallback: Qt.resolvedUrl("../../assets/icons/fluent/fluent-memory-symbolic.svg") }
                ]
                delegate: Loader {
                    id: metric
                    required property var modelData
                    readonly property bool isNetwork: modelData.name === "Network"
                    readonly property string labelText: isNetwork ? "" : root.metricText(modelData.name)
                    visible: isNetwork ? root.hasNetwork && !root.vertical : labelText !== ""
                    sourceComponent: isNetwork ? duplex : resource
                    Component {
                        id: duplex
                        Column {
                            Accessible.ignored: true
                            LayoutMirroring.enabled: false
                            LayoutMirroring.childrenInherit: true
                            NetworkLane { receiving: true }
                            NetworkLane { receiving: false }
                        }
                    }
                    Component {
                        id: resource
                        Row {
                            id: reading
                            readonly property var metricRatio: root.metricRatio(metric.modelData.name)
                            // Ignore changes too small to be visible in the disc.
                            property real discRatio: NaN
                            onMetricRatioChanged: discRatio = Telemetry.discRatio(discRatio, metricRatio)
                            Component.onCompleted: discRatio = Telemetry.discRatio(NaN, metricRatio)
                            spacing: Metrics.space1
                            height: Metrics.metricCircle
                            TelemetryDisc {
                                glyph: metric.modelData.glyph
                                fallbackSource: metric.modelData.fallback
                                ratio: Number.isFinite(reading.discRatio) ? reading.discRatio : 0
                                ink: Theme.tokens.textStrong
                            }
                            Text {
                                visible: !root.vertical
                                textFormat: Text.PlainText
                                height: reading.height
                                verticalAlignment: Text.AlignVCenter
                                text: metric.labelText
                                width: Math.max(implicitWidth, Math.ceil(Math.max(labelMetrics.averageCharacterWidth,
                                    labelMetrics.advanceWidth("0"))) * 2)
                                font.family: Theme.tokens.fontFamily
                                font.pixelSize: Metrics.panelFont
                                font.weight: Font.Normal
                                font.features: ({ tnum: 1 })
                                renderType: Text.NativeRendering
                                color: Theme.tokens.textStrong
                                Accessible.name: metric.modelData.name + ": " + metric.labelText
                            }
                        }
                    }
                }
            }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler {
            acceptedButtons: Qt.LeftButton
            onTapped: root.toggleDetails()
        }
        // Reached with the bar's keyboard (Focus the bar): Enter or Space opens the details.
        activeFocusOnTab: visible && root.enabled
        Accessible.role: Accessible.Button
        Accessible.name: root.tr("System telemetry")
            + (root.hasNetwork ? ". " + root.tr("Network") + ". " + root.describeNetwork() : "")
        Accessible.onPressAction: root.toggleDetails()
        Keys.onPressed: function(event) {
            if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space) return;
            root.toggleDetails();
            event.accepted = true;
        }
    }

    AttachedPopover {
        id: details
        anchorItem: capsule
        pointerDismissEnabled: false
        manager: root.services.popups || null
        contentItem: TelemetryDetails {
            services: root.services
            value: root.value
            animated: details.opened
            onInspectRequested: function(resource) {
                if (typeof root.services.desktop.openResourceInspector !== "function") return;
                details.close("bar-handoff");
                root.services.desktop.openResourceInspector(resource);
            }
        }
    }
    Accessible.name: typeof services.text === "function" ? services.text("System telemetry") : "System telemetry"
}
