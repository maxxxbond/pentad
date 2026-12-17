pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/game-library.mjs" as Library

// Last week in games as a card to keep or share (GameHubStats.qml): the hours, the game played most,
// the week day by day and what it left behind. It is drawn at 16:9 and saved as a picture at twice
// its size, so the same layout is what the person sees and what their friends get.
Item {
    id: card
    required property var recap
    // services.text and services.plural of the hub.
    property var text: function (source, args) { return source; }
    property var plural: function (count, one, other) { return (count === 1 ? one : other).replace('{count}', count); }
    property var locale: Qt.locale()
    property var tokens: Theme.tokens
    readonly property real unit: width / 800
    implicitWidth: 800
    implicitHeight: 450

    function t(source, args) { return card.text(source, args); }
    function duration(seconds) {
        const parts = Library.durationParts(seconds);
        return parts.hours > 0 ? t('{hours} h {minutes} min', parts) : t('{minutes} min', parts);
    }
    function dateOf(day) {
        const parts = String(day).split('-').map(Number);
        return new Date(parts[0], parts[1] - 1, parts[2]);
    }
    function span() {
        if (!recap) return '';
        return dateOf(recap.from).toLocaleDateString(locale, 'd MMM') + ' – ' + dateOf(recap.to).toLocaleDateString(locale, 'd MMM');
    }
    function change() {
        if (!recap || !(recap.previous > 0)) return t('Your first week counted');
        const percent = Math.round((recap.total - recap.previous) / recap.previous * 100);
        return percent >= 0 ? t('{percent}% more than the week before', { percent: percent }) : t('{percent}% less than the week before', { percent: -percent });
    }
    readonly property var facts: !recap ? [] : [
        { value: String(recap.sessions), label: t('Sessions') },
        { value: recap.longest ? duration(recap.longest.played) : '—', label: t('Longest') },
        { value: String(recap.captures), label: t('Clips') }
    ].concat(recap.highlights > 0 ? [{ value: String(recap.highlights), label: t('Highlights') }] : [])
     .concat(recap.latest >= 0 ? [{ value: Library.latestClock(recap.latest), label: t('Latest night') }] : [])

    // A deep surface washed with the accent from one corner, like the game hub around it.
    Rectangle {
        anchors.fill: parent
        radius: Metrics.radiusLarge * card.unit
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: card.tokens.surfaceRaised }
            GradientStop { position: 1; color: Qt.tint(card.tokens.surfaceRaised, Qt.alpha(card.tokens.accent, 0.14)) }
        }
    }

    // ---- the heading ----
    PentadText {
        id: heading
        x: Metrics.space6 * card.unit
        y: Metrics.space6 * card.unit
        solid: true
        font.pixelSize: Metrics.textSection * card.unit
        font.weight: Font.Medium
        color: card.tokens.textStrong
        text: card.t('Week in games')
    }
    PentadText {
        anchors.left: heading.right
        anchors.leftMargin: Metrics.space2 * card.unit
        anchors.baseline: heading.baseline
        solid: true
        font.pixelSize: Metrics.textSection * card.unit
        color: Qt.alpha(card.tokens.textStrong, 0.6)
        text: '· ' + card.span()
    }

    // ---- the hours and the change ----
    PentadText {
        id: total
        x: heading.x
        y: heading.y + heading.height + Metrics.space6 * card.unit
        solid: true
        font.pixelSize: Metrics.textHero * card.unit
        font.weight: Font.Bold
        font.features: { 'tnum': 1 }
        color: card.tokens.textStrong
        text: card.recap ? card.duration(card.recap.total) : ''
    }
    PentadText {
        id: change
        x: heading.x
        anchors.top: total.bottom
        anchors.topMargin: Metrics.space2 * card.unit
        solid: true
        font.pixelSize: Metrics.textBody * card.unit
        color: Qt.alpha(card.tokens.textStrong, 0.65)
        text: card.change()
    }

    // ---- the game played most ----
    Column {
        id: topGame
        x: heading.x
        anchors.bottom: rule.top
        anchors.bottomMargin: Metrics.space5 * card.unit
        width: card.width * 0.46
        spacing: Metrics.space1 * card.unit
        PentadText {
            solid: true
            font.pixelSize: Metrics.textCaption * card.unit
            color: Qt.alpha(card.tokens.textStrong, 0.6)
            text: card.recap && card.recap.games > 1
                ? card.plural(card.recap.games, 'Played most of {count} game', 'Played most of {count} games')
                : card.t('Played')
        }
        PentadText {
            width: parent.width
            solid: true
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            font.pixelSize: Metrics.textTitle * card.unit
            font.weight: Font.DemiBold
            color: card.tokens.textStrong
            text: card.recap ? card.recap.top.title : ''
        }
        PentadText {
            solid: true
            font.pixelSize: Metrics.textCaption * card.unit
            color: Qt.alpha(card.tokens.textStrong, 0.6)
            text: card.recap ? card.t('{percent}% of the time', { percent: Math.round(card.recap.top.share * 100) }) : ''
        }
    }

    // ---- the week, day by day ----
    Row {
        id: bars
        anchors.right: parent.right
        anchors.rightMargin: Metrics.space6 * card.unit
        y: total.y
        width: card.width * 0.38
        height: topGame.y + topGame.height - y
        spacing: Metrics.space2 * card.unit
        readonly property real peak: card.recap ? Math.max.apply(null, card.recap.days) : 0
        Repeater {
            model: card.recap ? card.recap.days : []
            delegate: Item {
                id: day
                required property var modelData
                required property int index
                width: (bars.width - 6 * bars.spacing) / 7
                height: bars.height
                readonly property bool busiest: !!card.recap && day.index === card.recap.busiest
                Rectangle {
                    anchors.bottom: dayName.top
                    anchors.bottomMargin: Metrics.space2 * card.unit
                    width: parent.width
                    height: Math.max(Metrics.space1 * card.unit, (bars.peak > 0 ? day.modelData / bars.peak : 0) * (parent.height - dayName.height - Metrics.space2 * card.unit))
                    radius: Metrics.radiusSmall * card.unit
                    color: day.busiest ? card.tokens.accent : day.modelData > 0 ? Qt.alpha(card.tokens.accent, 0.45) : Qt.alpha(card.tokens.textStrong, 0.1)
                }
                PentadText {
                    id: dayName
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    solid: true
                    font.pixelSize: Metrics.textCaption * card.unit
                    color: day.busiest ? card.tokens.textStrong : Qt.alpha(card.tokens.textStrong, 0.55)
                    text: card.recap ? card.dateOf(Library.shiftDay(card.recap.from, day.index)).toLocaleDateString(card.locale, 'ddd') : ''
                }
            }
        }
    }

    // ---- what it left behind ----
    Rectangle {
        id: rule
        x: heading.x
        width: card.width - 2 * heading.x
        height: Math.max(1, card.unit)
        anchors.bottom: factsRow.top
        anchors.bottomMargin: Metrics.space4 * card.unit
        color: Qt.alpha(card.tokens.textStrong, 0.1)
    }
    Row {
        id: factsRow
        x: heading.x
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Metrics.space6 * card.unit
        width: rule.width
        Repeater {
            model: card.facts
            delegate: Column {
                id: fact
                required property var modelData
                width: factsRow.width / Math.max(1, card.facts.length)
                spacing: Metrics.space1 * card.unit
                PentadText {
                    solid: true
                    font.pixelSize: Metrics.textTitle * card.unit
                    font.weight: Font.DemiBold
                    font.features: { 'tnum': 1 }
                    color: card.tokens.textStrong
                    text: fact.modelData.value
                }
                PentadText {
                    solid: true
                    font.pixelSize: Metrics.textCaption * card.unit
                    color: Qt.alpha(card.tokens.textStrong, 0.6)
                    text: fact.modelData.label
                }
            }
        }
    }
    PentadText {
        anchors.right: parent.right
        anchors.rightMargin: Metrics.space6 * card.unit
        anchors.baseline: heading.baseline
        solid: true
        font.pixelSize: Metrics.textCaption * card.unit
        font.weight: Font.Medium
        color: Qt.alpha(card.tokens.textStrong, 0.45)
        text: 'Pentad'
    }
}
