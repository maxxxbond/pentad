pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/network-instrument.mjs" as Instrument

// The top of the control centre's network page: what the computer is on and how fast it moves right
// now. The network's name, one status line, and download and upload as two separate readings with the
// last minute under each. Signal strength is drawn into the Wi-Fi mark only.
Rectangle {
    id: root
    required property var services
    readonly property var networkState: services.network.state
    readonly property var value: networkState.kind === "ready" ? networkState.value : null
    readonly property var current: Instrument.currentNetwork(value)
    readonly property var rate: services.networkRate || null
    readonly property bool measuring: !!rate && !!rate.interfaceName && !!current && !current.ambiguous
    readonly property var downloadHistory: visible && measuring ? rate.downloadHistory : []
    readonly property var uploadHistory: visible && measuring ? rate.uploadHistory : []
    readonly property var sharedTrendPeak: Instrument.throughputScale(downloadHistory, uploadHistory)
    readonly property var scaleReading: Instrument.speedReading(sharedTrendPeak)
    width: parent ? parent.width : 342
    implicitHeight: content.implicitHeight + 2 * Metrics.space4
    radius: Metrics.radiusMedium
    color: Theme.tokens.surfaceOverlay
    Accessible.role: Accessible.Grouping
    Accessible.name: (current ? current.name + ". " : "") + caption.text

    onVisibleChanged: if (rate) { if (visible) rate.acquire(root); else rate.release(root); }
    Component.onCompleted: if (rate && visible) rate.acquire(root)
    Component.onDestruction: if (rate) rate.release(root)

    component Readout: Item {
        id: readout
        property bool receiving: true
        property var bytes: null
        property var history: []
        readonly property var reading: Instrument.speedReading(bytes)
        implicitHeight: label.height + Metrics.space1 + figure.height + Metrics.space2 + line.height
        Accessible.role: Accessible.StaticText
        Accessible.name: direction.text + ": " + reading.number + " " + reading.unit
        Row {
            id: label
            height: 20
            spacing: Metrics.space1
            PentadIcon {
                anchors.verticalCenter: parent.verticalCenter
                source: Qt.resolvedUrl("../../assets/icons/material/activity/download-symbolic.svg")
                pixelSize: Metrics.panelIcon
                rotation: readout.receiving ? 0 : 180
                color: readout.receiving ? Theme.tokens.accent : Theme.tokens.textMuted
            }
            PentadText {
                id: direction
                anchors.verticalCenter: parent.verticalCenter
                text: readout.receiving ? root.services.text("Download speed") : root.services.text("Upload speed")
                role: "caption"
                color: Theme.tokens.textMuted
            }
        }
        Row {
            id: figure
            y: label.height + Metrics.space1
            spacing: Metrics.space1
            PentadText {
                id: number
                text: readout.reading.number
                role: "display"
                solid: true
                font.weight: Font.Medium
                font.features: { "tnum": 1 }
            }
            PentadText {
                anchors.baseline: number.baseline
                text: readout.reading.unit
                color: Theme.tokens.textMuted
            }
        }
        NetworkSparkline {
            id: line
            y: figure.y + figure.height + Metrics.space2
            width: readout.width
            height: 32
            values: readout.history
            peak: root.sharedTrendPeak ?? 1000
            ink: readout.receiving ? Theme.tokens.accent : Theme.tokens.textMuted
        }
    }

    Column {
        id: content
        x: Metrics.space4
        y: Metrics.space4
        width: parent.width - 2 * Metrics.space4
        spacing: Metrics.space4
        Item {
            width: parent.width
            height: 44
            Rectangle {
                id: disc
                width: 44
                height: 44
                radius: height / 2
                color: root.current ? Theme.tokens.accent : Theme.tokens.surfaceRaised
                WifiGlyph {
                    anchors.centerIn: parent
                    visible: !root.current || root.current.wifi
                    width: 24
                    height: 24
                    level: root.current ? root.current.bars : 0
                    ink: root.current ? Theme.tokens.onAccent : Theme.tokens.textMuted
                }
                PentadIcon {
                    anchors.centerIn: parent
                    visible: !!root.current && !root.current.wifi
                    source: root.current && root.current.ambiguous ? Qt.resolvedUrl("../../assets/icons/material/network/public-symbolic.svg")
                        : Qt.resolvedUrl("../../assets/icons/material/network/lan-symbolic.svg")
                    pixelSize: Metrics.menuActionIcon
                    color: Theme.tokens.onAccent
                }
            }
            Column {
                x: disc.width + Metrics.space3
                width: parent.width - x
                anchors.verticalCenter: parent.verticalCenter
                PentadText {
                    width: parent.width
                    text: !root.current ? root.services.text("Not connected")
                        : root.current.ambiguous ? root.services.text("Connected") : root.current.name
                    role: "title"
                    solid: true
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                PentadText {
                    id: caption
                    width: parent.width
                    visible: !!root.current
                    text: Instrument.connectionCaption(root.value, root.services.text)
                    role: "caption"
                    solid: true
                    color: Theme.tokens.textMuted
                    elide: Text.ElideRight
                }
            }
        }
        Column {
            visible: root.measuring
            width: parent.width
            spacing: Metrics.space1
            Row {
                width: parent.width
                spacing: Metrics.space4
                Readout {
                    width: (parent.width - Metrics.space4) / 2
                    receiving: true
                    bytes: root.rate ? root.rate.download : null
                    history: root.downloadHistory
                }
                Readout {
                    width: (parent.width - Metrics.space4) / 2
                    receiving: false
                    bytes: root.rate ? root.rate.upload : null
                    history: root.uploadHistory
                }
            }
            PentadText {
                objectName: "network-trend-scale"
                visible: root.sharedTrendPeak !== null
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: visible ? "0–" + Number(root.scaleReading.number) + " " + root.scaleReading.unit : ""
                role: "caption"
                color: Theme.tokens.textMuted
                Accessible.name: root.services.text("Shared graph scale: {scale}", { scale: text })
            }
        }
    }
}
