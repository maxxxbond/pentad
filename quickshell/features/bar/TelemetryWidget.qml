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
    readonly property bool detailsOpen: details.opened
    readonly property alias detailsPopup: details.window
    readonly property alias capsuleItem: capsule
    readonly property var detailsInputRegion: details.window.mask
    readonly property alias detailsPopover: details
    readonly property alias metricRepeater: metrics
    // In a menu the section asks for a row or a tile; the bar keeps the capsule of discs.
    property bool menuFace: false
    property string menuSize: 'row'
    implicitWidth: menuFace ? face.implicitWidth : capsule.width
    implicitHeight: menuFace ? face.implicitHeight : 28
    function tr(source, args) {
        return typeof services.text === "function" ? services.text(source, args) : source;
    }
    function percentText(name) {
        const ratio = metricRatio(name);
        return Number.isFinite(ratio) ? Math.round(ratio * 100) + '%' : '—';
    }
    PentadWidgetFace {
        id: face
        visible: root.menuFace
        menu: true
        width: parent.width
        size: root.menuSize
        iconSource: Qt.resolvedUrl("../../assets/icons/tabler/gauge-symbolic.svg")
        title: root.tr("Processor")
        value: root.percentText('CPU')
        detail: root.tr("Memory {memory} · Graphics {graphics}", { memory: root.percentText('Memory'), graphics: root.percentText('GPU') })
    }
    FontMetrics {
        id: labelMetrics
        font.family: Theme.tokens.fontFamily
        font.pixelSize: Metrics.panelFont
        font.features: ({ tnum: 1 })
    }

    function metricRatio(name) {
        if (!value) return null;
        if (name === 'CPU') return value.cpuPercent;
        if (name === 'GPU') return value.gpuPercent;
        if (name === 'Memory') return value.memory && value.memory.total > 0
            ? value.memory.used / value.memory.total : null;
        return null;
    }
    function metricText(name) {
        if (name === 'Network') return value && Number.isFinite(value.rxBytesPerSecond)
            && Number.isFinite(value.txBytesPerSecond)
            ? Telemetry.compactByteRate(value.rxBytesPerSecond + value.txBytesPerSecond) : '—';
        const ratio = metricRatio(name);
        return Number.isFinite(ratio) ? String(Math.round(ratio * 100)) : '—';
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
        height: 28
        // The first disc sits concentric in the capsule's end (4 px all round); the last reading
        // ends one text inset from the other end.
        width: row.childrenRect.width + Metrics.space1 + Metrics.space3
        radius: Metrics.radiusPill
        color: root.detailsOpen ? details.fill : Theme.tokens.surfaceRaised
        Row {
            id: row
            width: childrenRect.width
            height: childrenRect.height
            anchors.left: parent.left
            anchors.leftMargin: Metrics.space1
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space2
            Repeater {
                id: metrics
                model: [
                    { name: "CPU", glyph: "planner_review", fallback: Qt.resolvedUrl("../../assets/icons/tabler/cpu-symbolic.svg") },
                    { name: "GPU", glyph: "developer_board", fallback: Qt.resolvedUrl("../../assets/icons/fluent/fluent-developer-board-symbolic.svg") },
                    { name: "Network", glyph: "swap_vert", fallback: Qt.resolvedUrl("../../assets/icons/tabler/arrows-up-down-symbolic.svg") },
                    { name: "Memory", glyph: "memory", fallback: Qt.resolvedUrl("../../assets/icons/fluent/fluent-memory-symbolic.svg") }
                ]
                delegate: Row {
                    required property var modelData
                    readonly property var metricRatio: root.metricRatio(modelData.name)
                    // What the disc shows: it moves only when the reading changes visibly
                    // (Telemetry.discRatio), so a small wobble does not animate and repaint the bar.
                    property real discRatio: NaN
                    onMetricRatioChanged: discRatio = Telemetry.discRatio(discRatio, metricRatio)
                    Component.onCompleted: discRatio = Telemetry.discRatio(NaN, metricRatio)
                    readonly property string labelText: root.metricText(modelData.name)
                    spacing: Metrics.space1
                    height: 20
                    TelemetryDisc {
                        glyph: modelData.glyph
                        fallbackSource: modelData.fallback
                        ratio: Number.isFinite(parent.discRatio) ? parent.discRatio : 0
                        ink: Theme.tokens.textStrong
                    }
                    Text {
                        textFormat: Text.PlainText
                        height: parent.height
                        verticalAlignment: Text.AlignVCenter
                        text: parent.labelText
                        width: Math.max(implicitWidth, Math.ceil(Math.max(labelMetrics.averageCharacterWidth,
                            labelMetrics.advanceWidth('0'))) * (modelData.name === 'Network' ? 5 : 2))
                        font.family: Theme.config.fontFamily || "Geist"
                        font.pixelSize: Metrics.panelFont
                        font.weight: Font.Normal
                        font.features: ({ tnum: 1 })
                        renderType: Text.NativeRendering
                        color: Theme.tokens.textStrong
                        Accessible.name: modelData.name + ": " + parent.labelText
                    }
                }
            }
        }
        TapHandler {
            acceptedButtons: Qt.LeftButton
            onTapped: root.toggleDetails()
        }
        // Reached with the bar's keyboard (Focus the bar): Enter or Space opens the details.
        activeFocusOnTab: visible && root.enabled
        Accessible.role: Accessible.Button
        Accessible.name: typeof root.services.text === 'function' ? root.services.text('System telemetry') : 'System telemetry'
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
        }
    }
    Accessible.name: typeof services.text === "function" ? services.text("System telemetry") : "System telemetry"
}
