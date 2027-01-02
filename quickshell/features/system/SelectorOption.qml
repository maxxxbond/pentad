import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// One choice in a control-center list (a network, a Bluetooth device, an audio output, a profile).
// The current choice is shown the way the control center's own rows show "on": its leading disc
// fills with the accent and the glyph turns to the accent's ink. The status line names the state in
// words ("Connected"), and the trailing edge holds facts about the item (a lock, signal bars), never
// the selection itself. There is no checkmark, side bar or tinted row.
Button {
    id: root
    property bool selected: false
    // Opt into the compact shared grid only for the Wi-Fi list. Other selector families keep their existing layout.
    property bool sharedRowGrid: false
    property string subtitle: ""
    // Keep the distinguishing end of a wireless name on a single line above its subtitle.
    property bool preserveLabelEnd: false
    property bool preserveSubtitleEnd: false
    property url iconSource: ""
    // 1..4 draws signal bars at the trailing edge; -1 hides them.
    property int signalLevel: -1
    // 0..4 draws the Wi-Fi mark with this strength in the leading disc instead of the icon, so a
    // network shows its strength once, on its own mark; -1 keeps the icon.
    property int discSignal: -1
    // Draws a lock before the signal bars, for a network that asks for a key.
    property bool secured: false
    property string tooltipText: text
    property string accessibleName: text + (selected ? " · selected" : "")
    readonly property bool hasDisc: iconSource.toString() !== "" || discSignal >= 0
    readonly property int discSize: Metrics.selectorDisc
    // Rows with a disc share one height whether or not they have a status line, so a list keeps one rhythm.
    implicitHeight: hasDisc ? 56 : subtitle ? 64 : 52
    leftPadding: Metrics.space4
    rightPadding: Metrics.space4
    topPadding: Metrics.space2
    bottomPadding: Metrics.space2
    Accessible.name: accessibleName
    Accessible.role: Accessible.Button
    Accessible.description: selected ? "Selected" : ""

    PentadHint {
        text: root.tooltipText
        shown: (root.hovered || root.activeFocus) && ((root.sharedRowGrid ? sharedText.truncated : truncatedLabel.truncated) || root.tooltipText !== root.text)
    }

    background: Rectangle {
        radius: Metrics.radiusCard
        color: root.down || root.hovered ? Theme.tokens.surfaceOverlay : "transparent"
        opacity: root.enabled ? 1 : Metrics.stateDisabled
        border.width: root.activeFocus ? Metrics.focusRing : 0
        border.color: Theme.tokens.accent
    }
    contentItem: Item {
        PentadRowGeometry {
            id: grid
            availableWidth: root.width
            reservedTail: Metrics.panelIcon
            rtl: root.mirrored
        }
        // The shared grid coordinates include the row inset, while this
        // content item already lives inside the Button padding.
        readonly property real contentInset: root.sharedRowGrid ? Metrics.space2 : 0
        opacity: root.enabled ? 1 : Metrics.stateDisabled
        Rectangle {
            id: disc
            objectName: "selector-leading-disc"
            visible: root.hasDisc
            x: root.sharedRowGrid ? grid.leadX - parent.contentInset : 0
            width: root.discSize
            height: root.discSize
            radius: height / 2
            anchors.verticalCenter: parent.verticalCenter
            // The same disc as the control center's rows: accent when on, a tonal step when off,
            // and an accent tint under the pointer so it stays visible on the hovered row.
            color: root.selected ? Theme.tokens.accent
                : root.down || root.hovered ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.accent, 0.4))
                : Theme.tokens.surfaceOverlay
            Behavior on color { ColorAnimation { duration: Motion.state } }
            PentadIcon {
                anchors.centerIn: parent
                visible: root.discSignal < 0
                source: root.iconSource
                pixelSize: Metrics.exposedIcon
                color: root.selected ? Theme.tokens.onAccent : Theme.tokens.text
                Accessible.ignored: true
            }
            WifiGlyph {
                anchors.centerIn: parent
                visible: root.discSignal >= 0
                width: Metrics.exposedIcon
                height: Metrics.exposedIcon
                level: root.discSignal
                ink: root.selected ? Theme.tokens.onAccent : Theme.tokens.text
            }
        }
        Column {
            visible: !root.sharedRowGrid
            x: disc.visible ? disc.width + Metrics.space3 : 0
            width: Math.max(0, parent.width - x - (trailing.width > 0 ? trailing.width + Metrics.space3 : 0))
            anchors.verticalCenter: parent.verticalCenter
            PentadText {
                id: truncatedLabel
                objectName: root.sharedRowGrid ? "" : "selector-choice-label"
                width: parent.width
                text: root.text
                role: "body"
                solid: true
                elide: root.preserveLabelEnd && root.subtitle !== "" ? Text.ElideMiddle : Text.ElideRight
                wrapMode: root.preserveLabelEnd && root.subtitle !== "" ? Text.NoWrap : Text.Wrap
                maximumLineCount: root.subtitle !== "" ? 1 : 2
            }
            PentadText {
                visible: root.subtitle !== ""
                width: parent.width
                text: root.subtitle
                role: "caption"
                solid: true
                color: Theme.tokens.textMuted
                elide: root.preserveSubtitleEnd ? Text.ElideMiddle : Text.ElideRight
                wrapMode: Text.NoWrap
            }
        }
        PentadRowText {
            id: sharedText
            visible: root.sharedRowGrid
            titleObjectName: root.sharedRowGrid ? "selector-choice-label" : ""
            rtl: root.mirrored
            x: grid.textX - parent.contentInset
            width: grid.textWidth
            height: parent.height
            title: root.text
            subtitle: root.subtitle
            titleElide: root.preserveLabelEnd ? Text.ElideMiddle : Text.ElideRight
            subtitleElide: root.preserveSubtitleEnd ? Text.ElideMiddle : Text.ElideRight
        }
        // A Wi-Fi row has a fixed lock slot even when it is open or connected.
        // The general selector keeps its legacy trailing group for other uses.
        PentadIcon {
            objectName: root.sharedRowGrid ? "selector-lock-glyph" : ""
            visible: root.sharedRowGrid && root.secured
            x: grid.tailX - parent.contentInset + (grid.tailWidth - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            source: Qt.resolvedUrl("../../assets/icons/material/lock-symbolic.svg")
            pixelSize: Metrics.panelIcon
            color: Theme.tokens.textMuted
            Accessible.ignored: true
        }
        Row {
            id: trailing
            visible: !root.sharedRowGrid
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space2
            PentadIcon {
                objectName: root.sharedRowGrid ? "" : "selector-lock-glyph"
                visible: root.secured
                anchors.verticalCenter: parent.verticalCenter
                source: Qt.resolvedUrl("../../assets/icons/material/lock-symbolic.svg")
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.textMuted
                Accessible.ignored: true
            }
            SignalBars {
                visible: root.signalLevel >= 0
                anchors.verticalCenter: parent.verticalCenter
                level: Math.max(0, root.signalLevel)
            }
        }
    }
}
