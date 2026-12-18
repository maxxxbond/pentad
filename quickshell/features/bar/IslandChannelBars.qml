pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// Four bars for one channel. LiveIsland owns the visualizer and supplies its frame.
Row {
    id: channel
    required property var levels
    required property var restingHeights
    required property bool playing

    spacing: Metrics.space1 / 2

    Repeater {
        model: 4
        Rectangle {
            required property int index
            width: 3
            height: channel.playing && channel.levels.length
                ? 5 + channel.levels[Math.floor((index + 1) * channel.levels.length / 5)] * 11
                : channel.restingHeights[index]
            radius: 1.5
            color: channel.playing ? Theme.tokens.textStrong : Theme.tokens.textMuted
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
