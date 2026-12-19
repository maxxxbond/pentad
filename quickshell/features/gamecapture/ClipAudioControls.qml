pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/clip-audio.mjs" as Audio

// Levels are per file and do not touch the live microphone or the system mixer.
Column {
    id: root
    required property var session
    required property var textFor
    property real zoom: 1
    property bool trackUnavailable: false
    property var focusedItem
    property var stops: []
    readonly property bool canRetry: session.status === "failed" || session.mixFailed
    readonly property string detail: {
        if (session.status === "reading") return textFor("Reading audio tracks…");
        if (session.status === "failed") return textFor("Track details unavailable. Using the file’s default audio. Retry to export with sound.");
        if (session.mixFailed) return textFor("Mix preview unavailable. Leave one track on to listen.");
        if (trackUnavailable) return textFor("This player cannot preview the selected track.");
        if (session.holding && session.wantsPlayback) return textFor("Preparing audio mix…");
        if (session.status !== "ready") return "";
        const note = Audio.trackNote(session.tracks);
        return note ? textFor(note) : "";
    }
    visible: session.status !== "idle"
    spacing: Metrics.space1
    function refreshStops() {
        const found = [];
        for (let i = 0; i < rows.count; ++i) {
            const row = rows.itemAt(i);
            if (row) found.push(row.actions);
        }
        if (canRetry) found.push([retry]);
        stops = found;
    }
    onCanRetryChanged: Qt.callLater(refreshStops)
    PentadText {
        role: "section"
        text: root.textFor("Clip audio")
        color: Theme.tokens.textStrong
    }
    Repeater {
        id: rows
        model: root.session.tracks
        onItemAdded: Qt.callLater(root.refreshStops)
        onItemRemoved: Qt.callLater(root.refreshStops)
        delegate: Item {
            id: row
            required property var modelData
            width: root.width
            height: Metrics.controlMedium
            readonly property string name: Audio.trackName(modelData, root.textFor)
            readonly property real gain: Audio.gainOf(root.session.levels, modelData.index)
            readonly property var actions: [mute, level]
            PentadButton {
                id: mute
                anchors.left: parent.left
                width: Metrics.controlMedium
                iconRasterScale: root.zoom
                iconSource: Qt.resolvedUrl("../../assets/icons/material/" + (row.modelData.role === "mic"
                    ? (row.gain > 0 ? "media/mic" : "media/mic-off") : (row.gain > 0 ? "volume-up" : "volume-off")) + "-symbolic.svg")
                ink: row.gain > 0 ? Theme.tokens.accent : Theme.tokens.textMuted
                accessibleName: root.textFor(row.gain > 0 ? "Mute {name}" : "Unmute {name}", {name:row.name})
                onClicked: root.session.toggle(row.modelData.index)
                HubFocusRing { shown: root.focusedItem === mute }
            }
            PentadText {
                id: nameLabel
                anchors.left: mute.right
                anchors.leftMargin: Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(Math.max(0, root.width * 0.32), Metrics.controlLarge * 4)
                role: "body"
                color: row.gain > 0 ? Theme.tokens.text : Theme.tokens.textMuted
                elide: Text.ElideRight
                text: row.name
            }
            PentadSlider {
                id: level
                anchors.left: nameLabel.right
                anchors.leftMargin: Metrics.space3
                anchors.right: percent.left
                anchors.rightMargin: Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                size: "thin"
                from: 0
                to: 100
                stepSize: 1
                wheelStepSize: 5
                value: Math.round(row.gain * 100)
                accessibleName: root.textFor("Volume: {name}", {name:row.name})
                valueText: Math.round(position * 100) + "%"
                onMoved: if (!pressed) root.session.setLevel(row.modelData.index, value / 100)
                onPressedChanged: if (!pressed) root.session.setLevel(row.modelData.index, value / 100)
                // HubTab sends d-pad events to this stop; pointer and keyboard share the same state.
                signal clicked
                onClicked: root.session.toggle(row.modelData.index)
                function nudge(direction) {
                    if (direction !== "left" && direction !== "right") return false;
                    root.session.setLevel(row.modelData.index, row.gain + (direction === "left" ? -0.05 : 0.05));
                    return true;
                }
                HubFocusRing { shown: root.focusedItem === level; grow: 1 }
            }
            PentadText {
                id: percent
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(Metrics.controlLarge, implicitWidth)
                horizontalAlignment: Text.AlignRight
                font.features: {"tnum":1}
                role: "caption"
                color: Theme.tokens.textMuted
                text: Math.round(level.position * 100) + "%"
            }
        }
    }
    PentadText {
        width: parent.width
        visible: text !== ""
        role: "caption"
        wrapMode: Text.Wrap
        color: Theme.tokens.textMuted
        text: root.detail
    }
    PentadButton {
        id: retry
        visible: root.canRetry
        variant: "quiet"
        text: root.textFor("Try again")
        onClicked: root.session.retry()
        HubFocusRing { shown: root.focusedItem === retry }
    }
}
