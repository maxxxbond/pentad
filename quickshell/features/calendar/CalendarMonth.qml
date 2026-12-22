pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/organizer.mjs" as Org

Item {
    id: page
    required property var calendar
    Grid {
        id: grid
        anchors.fill: parent
        anchors.margins: Metrics.space2
        columns: 7
        Repeater {
            model: page.calendar.month.slice(0, 7)
            delegate: PentadText {
                required property var modelData
                width: grid.width / 7; height: 26; leftPadding: Metrics.space2
                text: page.calendar.dateLabel(modelData, "ddd"); role: "caption"; color: Theme.tokens.textMuted
            }
        }
        Repeater {
            model: page.calendar.month
            delegate: Rectangle {
                id: day
                required property var modelData
                readonly property string key: Org.dayKey(modelData)
                readonly property var rows: Org.eventsForDay(page.calendar.visibleEvents, modelData)
                readonly property int entries: Math.max(0, Math.min(3, Math.floor((height - Metrics.controlSmall - 4) / 22)))
                readonly property int shown: rows.length > entries ? Math.max(0, entries - 1) : Math.min(entries, rows.length)
                width: grid.width / 7; height: Math.max(1, (grid.height - 26) / 6)
                radius: Metrics.radiusSmall
                color: key === page.calendar.shownKey ? Theme.tokens.layerWell : "transparent"
                clip: true
                Rectangle { width: parent.width - 4; height: 1; color: Theme.tokens.layerTrack }
                Column {
                    anchors.fill: parent; anchors.margins: Metrics.space1 / 2; spacing: Metrics.space1 / 4
                    CalendarChoice {
                        width: parent.width; height: Metrics.controlSmall - 2
                        objectName: "calendar-month-" + day.key
                        leading: true; small: true; strong: day.key === page.calendar.shownKey || day.key === page.calendar.todayKey
                        text: String(day.modelData.getDate()); accessibleName: page.calendar.dateLabel(day.modelData, "dddd d MMMM yyyy")
                        ink: day.key === page.calendar.todayKey ? Theme.tokens.accent : day.modelData.getMonth() === page.calendar.shownDate.getMonth() ? Theme.tokens.text : Theme.tokens.textFaint
                        onClicked: page.calendar.showDayAgenda(day.modelData)
                    }
                    Repeater {
                        model: day.rows.slice(0, day.shown)
                        delegate: CalendarChoice {
                            required property var modelData
                            width: day.width - 4; height: 21; leading: true; small: true; inset: Metrics.space1
                            text: modelData.title; accessibleName: page.calendar.eventTime(modelData) + " · " + text
                            rest: Qt.alpha(page.calendar.hue(modelData), 0.15)
                            onClicked: page.calendar.pickEvent(modelData, day.modelData)
                        }
                    }
                    CalendarChoice {
                        visible: day.entries > 0 && day.rows.length > day.shown
                        width: parent.width; height: 20; leading: true; small: true; inset: Metrics.space1
                        text: page.calendar.tr("+{count} more", {count: day.rows.length - day.shown})
                        onClicked: page.calendar.showDayAgenda(day.modelData)
                    }
                }
            }
        }
    }
}
