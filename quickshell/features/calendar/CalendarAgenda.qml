pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import qs.components
import qs.theme
import "../../logic/calendar-workspace.mjs" as Dates
import "../../logic/organizer.mjs" as Org

Item {
    id: page
    required property var calendar
    readonly property var day: !calendar.searching && calendar.agendaDayKey ? Org.parseDayKey(calendar.agendaDayKey) : null
    readonly property var groups: Dates.agendaGroups(calendar.visibleEvents,
        day ? [day] : calendar.month.filter(d => d.getMonth() === calendar.shownDate.getMonth()))
    ColumnLayout {
        anchors.fill: parent; anchors.margins: Metrics.space3; spacing: Metrics.space2
        RowLayout {
            Layout.fillWidth: true; visible: page.calendar.searching || page.day !== null
            PentadText {
                Layout.fillWidth: true; role: "caption"; color: Theme.tokens.textMuted
                text: page.day ? page.calendar.dateLabel(page.day, "dddd d MMMM") : page.calendar.tr("Results for “{query}”", {query: page.calendar.query})
            }
            PentadButton { text: page.calendar.tr("Clear"); variant: "quiet"; onClicked: { page.calendar.query = ""; page.calendar.agendaDayKey = ""; } }
        }
        ListView {
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
            model: page.groups
            spacing: Metrics.space4
            ScrollBar.vertical: ScrollBar {}
            delegate: Column {
                id: group
                required property var modelData
                width: ListView.view.width; spacing: Metrics.space1
                PentadText {
                    text: page.calendar.dateLabel(group.modelData.date, "dddd, d MMMM")
                    font.weight: Font.DemiBold; leftPadding: Metrics.space2
                }
                Repeater {
                    model: group.modelData.rows
                    delegate: CalendarChoice {
                        id: entry
                        required property var modelData
                        width: group.width; height: Metrics.controlLarge
                        objectName: "calendar-agenda-event"
                        accessibleName: page.calendar.eventTime(modelData) + " · " + modelData.title
                        rest: page.calendar.isSelected(modelData) ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
                        onClicked: page.calendar.pickEvent(modelData, group.modelData.date)
                        contentItem: RowLayout {
                            spacing: Metrics.space2
                            Item { implicitWidth: Metrics.space2 }
                            Rectangle { implicitWidth: 3; implicitHeight: Metrics.space4; radius: width / 2; color: page.calendar.hue(entry.modelData) }
                            PentadText { role: "caption"; color: Theme.tokens.textMuted; text: page.calendar.eventTime(entry.modelData) }
                            PentadText { Layout.fillWidth: true; Layout.minimumWidth: 0; text: entry.modelData.title; wrapMode: Text.NoWrap; elide: Text.ElideRight }
                            Item { implicitWidth: Metrics.space2 }
                        }
                    }
                }
            }
            PentadText {
                anchors.centerIn: parent; visible: page.groups.length === 0
                text: page.calendar.searching ? page.calendar.tr("No matching events this month") : page.calendar.tr("No events")
                color: Theme.tokens.textMuted
            }
        }
    }
}
