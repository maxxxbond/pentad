pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/game-library.mjs" as Library

// The game hub's "Stats" tab: the week's play time per day and per game, compared with the week
// before, the sessions and their frame rate (services/GameHub.qml keeps both in play-time.json).
HubTab {
    id: root
    readonly property var gameHub: services.gameHub || null
    readonly property var playTime: gameHub ? gameHub.playTime : ({ games: {} })
    property string today: Library.dayOf(new Date())
    readonly property var week: Library.weekStats(playTime, today)
    readonly property var sessions: Library.sessionStats(playTime.recent || [], today)
    readonly property var locale: services.i18n ? services.i18n.locale : Qt.locale()
    readonly property bool counting: !!services.gameMode && !!services.gameMode.settings && services.gameMode.settings.playTime === true

    function duration(seconds) {
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h {minutes} min', parts) : t('{minutes} min', parts);
    }
    function short(seconds) {
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h', parts) : t('{minutes} min', parts);
    }
    function change() {
        if (!(week.lastWeek > 0))
            return '';
        const percent = Math.round((week.total - week.lastWeek) / week.lastWeek * 100);
        return percent >= 0 ? t('{percent}% more than last week', { percent: percent }) : t('{percent}% less than last week', { percent: -percent });
    }

    onPresentedChanged: if (presented)
        today = Library.dayOf(new Date())

    // ---- the numbers ----
    Row {
        id: numbers
        width: parent.width
        spacing: Metrics.space4
        readonly property real cardWidth: (width - 3 * spacing) / 4
        Repeater {
            model: [
                { value: root.duration(root.week.total), label: root.t('Played this week'), detail: root.change() },
                { value: String(root.sessions.count), label: root.t('Sessions'), detail: root.sessions.longest ? root.t('Longest: {title}, {time}', { title: root.sessions.longest.title, time: root.short(root.sessions.longest.played) }) : '' },
                { value: root.week.top.length ? root.week.top[0].title : '—', label: root.t('Played most'), detail: root.week.top.length ? root.duration(root.week.top[0].seconds) : '' },
                { value: root.sessions.fps > 0 ? root.t('{fps} FPS', { fps: root.sessions.fps }) : '—', label: root.t('Average frame rate'), detail: root.sessions.fps > 0 ? '' : root.t('Needs MangoHud') }
            ]
            delegate: HubCard {
                id: number
                required property var modelData
                width: numbers.cardWidth
                PentadText {
                    width: parent.width
                    role: 'body'
                    solid: true
                    color: Theme.tokens.textMuted
                    text: number.modelData.label
                }
                PentadText {
                    width: parent.width
                    role: 'display'
                    solid: true
                    font.weight: Font.Bold
                    color: Theme.tokens.textStrong
                    text: number.modelData.value
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
                PentadText {
                    width: parent.width
                    role: 'caption'
                    solid: true
                    color: Theme.tokens.textMuted
                    text: number.modelData.detail || ' '
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
            }
        }
    }

    // ---- the week, day by day ----
    HubCard {
        id: chart
        anchors.top: numbers.bottom
        anchors.topMargin: Metrics.space4
        anchors.left: parent.left
        width: Math.round((parent.width - Metrics.space4) * 0.6)
        title: root.t('This week')
        Row {
            id: bars
            width: parent.width
            height: 220
            spacing: Metrics.space3
            readonly property real barWidth: (width - 6 * spacing) / 7
            Repeater {
                model: root.week.days
                delegate: Item {
                    id: day
                    required property var modelData
                    required property int index
                    width: bars.barWidth
                    height: bars.height
                    readonly property real share: root.week.peak > 0 ? modelData.seconds / root.week.peak : 0
                    PentadText {
                        id: amount
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: bar.top
                        anchors.bottomMargin: Metrics.space1
                        role: 'caption'
                        solid: true
                        color: Theme.tokens.textMuted
                        text: day.modelData.seconds >= 60 ? root.short(day.modelData.seconds) : ''
                    }
                    Rectangle {
                        id: bar
                        anchors.bottom: dayName.top
                        anchors.bottomMargin: Metrics.space2
                        width: parent.width
                        height: Math.max(4, day.share * (parent.height - dayName.height - amount.height - 3 * Metrics.space2))
                        radius: Metrics.radiusSmall
                        color: day.index === 6 ? Theme.tokens.accent : day.modelData.seconds > 0 ? Qt.alpha(Theme.tokens.accent, 0.55) : Theme.tokens.layerWell
                    }
                    PentadText {
                        id: dayName
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: 'caption'
                        solid: true
                        color: day.index === 6 ? Theme.tokens.textStrong : Theme.tokens.textMuted
                        text: {
                            const parts = day.modelData.day.split('-').map(Number);
                            return day.index === 6 ? root.t('Today') : new Date(parts[0], parts[1] - 1, parts[2]).toLocaleDateString(root.locale, 'ddd');
                        }
                    }
                }
            }
        }
    }

    // ---- the week, game by game ----
    HubCard {
        anchors.top: numbers.bottom
        anchors.topMargin: Metrics.space4
        anchors.left: chart.right
        anchors.leftMargin: Metrics.space4
        anchors.right: parent.right
        title: root.t('Games this week')
        PentadText {
            width: parent.width
            visible: root.week.top.length === 0
            role: 'body'
            color: Theme.tokens.textMuted
            text: root.counting ? root.t('Play something and it shows up here.') : root.t('Play time is off in Settings → Games.')
        }
        Repeater {
            model: root.week.top
            delegate: Column {
                id: entry
                required property var modelData
                width: parent.width
                spacing: Metrics.space2
                Item {
                    width: parent.width
                    height: name.height
                    PentadText {
                        id: name
                        anchors.left: parent.left
                        anchors.right: time.left
                        anchors.rightMargin: Metrics.space3
                        role: 'body'
                        solid: true
                        color: Theme.tokens.text
                        text: entry.modelData.title
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }
                    PentadText {
                        id: time
                        anchors.right: parent.right
                        role: 'body'
                        solid: true
                        color: Theme.tokens.textMuted
                        text: root.duration(entry.modelData.seconds)
                    }
                }
                Rectangle {
                    width: parent.width
                    height: 6
                    radius: height / 2
                    color: Theme.tokens.layerWell
                    Rectangle {
                        width: parent.width * (root.week.top.length ? entry.modelData.seconds / root.week.top[0].seconds : 0)
                        height: parent.height
                        radius: height / 2
                        color: Theme.tokens.accent
                    }
                }
            }
        }
    }
}
