pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import qs.components
import qs.theme
import "../../logic/organizer.mjs" as Org
import "../../logic/calendar-workspace.mjs" as Dates

Item {
    id: page
    required property var calendar
    readonly property int gutter: width < 550 ? 39 : 52
    readonly property real dayWidth: Math.max(1, (width - gutter - Metrics.space1) / 7)
    readonly property int hourHeight: width < 550 ? 49 : 56
    readonly property var dayRows: calendar.week.map(date => Org.eventsForDay(calendar.visibleEvents, date))
    readonly property bool anyAllDay: dayRows.some(rows => rows.some(e => e.allDay))
    function scrollToDate() {
        const event = calendar.organizer.calendarAppEvent;
        const date = event && Dates.dateOf(event);
        const relevant = date && !event.allDay && calendar.isSelected(event);
        const hour = relevant ? Math.max(0, date.getHours() - 2) : 8;
        scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, hour * hourHeight));
    }
    Component.onCompleted: Qt.callLater(scrollToDate)
    Connections {
        target: page.calendar.organizer
        function onCalendarAppRouteRequested() { Qt.callLater(page.scrollToDate); }
    }
    ColumnLayout {
        anchors.fill: parent; spacing: 0
        Row {
            Layout.fillWidth: true
            Item { width: page.gutter; height: 1 }
            Repeater {
                model: page.calendar.week
                delegate: CalendarChoice {
                    id: heading
                    required property var modelData
                    readonly property string key: Org.dayKey(modelData)
                    objectName: "calendar-week-" + key
                    width: page.dayWidth; height: 56
                    accessibleName: page.calendar.dateLabel(modelData, "dddd d MMMM yyyy")
                    onClicked: page.calendar.pickDay(modelData)
                    contentItem: Column {
                        topPadding: Metrics.space1; spacing: Metrics.space1 / 2
                        PentadText {
                            width: parent.width; horizontalAlignment: Text.AlignHCenter; role: "caption"; wrapMode: Text.NoWrap
                            color: heading.key === page.calendar.todayKey ? Theme.tokens.accent : Theme.tokens.textMuted
                            text: page.calendar.dateLabel(heading.modelData, "ddd")
                        }
                        Rectangle {
                            width: 28; height: width; radius: width / 2; anchors.horizontalCenter: parent.horizontalCenter
                            color: heading.key === page.calendar.shownKey ? Theme.tokens.surfaceOverlay : "transparent"
                            PentadText {
                                anchors.centerIn: parent; font.weight: Font.DemiBold
                                color: heading.key === page.calendar.todayKey ? Theme.tokens.accent : Theme.tokens.text
                                text: String(heading.modelData.getDate())
                            }
                        }
                    }
                }
            }
        }
        Row {
            Layout.fillWidth: true; visible: page.anyAllDay
            Item {
                width: page.gutter; height: 40
                PentadText {
                    anchors.fill: parent; anchors.rightMargin: Metrics.space1; horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter; wrapMode: Text.Wrap
                    role: "caption"; color: Theme.tokens.textMuted; text: page.calendar.tr("All day")
                }
            }
            Repeater {
                model: page.calendar.week
                delegate: Column {
                    id: allDay
                    required property var modelData
                    required property int index
                    readonly property var entries: page.dayRows[index].filter(e => e.allDay)
                    width: page.dayWidth; height: 40; spacing: 0
                    CalendarChoice {
                        id: first
                        readonly property var event: allDay.entries.length ? allDay.entries[0] : null
                        objectName: "calendar-all-day-event"
                        visible: event !== null; width: parent.width - 3; height: 21
                        text: event ? event.title : ""; leading: true; small: true; inset: Metrics.space1
                        rest: event ? Qt.alpha(page.calendar.hue(event), 0.18) : "transparent"
                        accessibleName: page.calendar.tr("All day") + " · " + text
                        onClicked: page.calendar.pickEvent(event, allDay.modelData)
                    }
                    CalendarChoice {
                        visible: allDay.entries.length > 1; width: parent.width - 3; height: 18
                        small: true; leading: true; inset: Metrics.space1
                        text: page.calendar.tr("+{count} more", {count: Math.max(0, allDay.entries.length - 1)})
                        onClicked: page.calendar.showDayAgenda(allDay.modelData)
                    }
                }
            }
        }
        Flickable {
            id: scroll
            objectName: "calendar-week-scroll"
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 0
            contentHeight: 24 * page.hourHeight; contentWidth: width
            clip: true; boundsBehavior: Flickable.StopAtBounds; flickableDirection: Flickable.VerticalFlick
            ScrollBar.vertical: ScrollBar { width: Metrics.space1 }
            Repeater {
                model: 24
                delegate: Item {
                    id: hourTick
                    required property int index
                    y: index * page.hourHeight; width: scroll.width; height: page.hourHeight
                    PentadText {
                        width: page.gutter - Metrics.space1; y: 1
                        horizontalAlignment: Text.AlignRight; role: "caption"; color: Theme.tokens.textMuted
                        text: page.calendar.clock(new Date(2000, 0, 15, hourTick.index))
                    }
                    Rectangle { x: page.gutter; width: parent.width - x; height: 1; color: Theme.tokens.layerTrack }
                }
            }
            Repeater {
                model: page.calendar.week
                delegate: Rectangle {
                    id: track
                    required property int index
                    required property var modelData
                    readonly property string key: Org.dayKey(modelData)
                    x: page.gutter + index * page.dayWidth; width: page.dayWidth; height: scroll.contentHeight
                    color: key === page.calendar.shownKey ? Qt.alpha(Theme.tokens.accent, 0.04) : "transparent"
                    Rectangle { width: 1; height: parent.height; color: Theme.tokens.layerTrack }
                    Repeater {
                        model: Dates.positioned(page.dayRows[track.index], track.modelData, 34, page.calendar.selectedEvent)
                        delegate: CalendarChoice {
                            id: block
                            required property var modelData
                            readonly property var entry: modelData.event
                            readonly property bool selected: page.calendar.isSelected(entry)
                            readonly property color tint: page.calendar.hue(entry)
                            objectName: "calendar-week-event"
                            x: 2 + modelData.offset * (track.width - 3)
                            y: modelData.startMinute * page.hourHeight / 60 + 1
                            width: Math.max(1, (track.width - 3) * modelData.fraction - 2)
                            height: (modelData.endMinute - modelData.startMinute) * page.hourHeight / 60 - 2
                            clip: true
                            accessibleName: page.calendar.eventTime(entry) + " · " + entry.title
                            rest: Qt.alpha(tint, selected ? 0.32 : 0.17)
                            onClicked: page.calendar.pickEvent(entry, track.modelData)
                            onActiveFocusChanged: if (activeFocus && visualFocus) {
                                if (y < scroll.contentY) scroll.contentY = y;
                                else if (y + height > scroll.contentY + scroll.height) scroll.contentY = Math.max(0, y + height - scroll.height);
                            }
                            contentItem: Item {
                                Rectangle { width: 3; height: parent.height; radius: width / 2; color: block.tint }
                                Column {
                                    visible: block.width >= 39
                                    x: 6; y: 2; width: Math.max(0, parent.width - 8); spacing: 0
                                    PentadText {
                                        width: parent.width; visible: block.height >= 39 && block.width >= 52; role: "caption"; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                        text: page.calendar.clock(Dates.dateOf(block.entry))
                                        color: Theme.tokens.textMuted
                                    }
                                    PentadText {
                                        width: parent.width; role: "caption"; font.weight: Font.DemiBold
                                        wrapMode: Text.WordWrap; maximumLineCount: block.width >= 58 && block.height >= 56 ? 2 : 1; elide: Text.ElideRight; text: block.entry.title
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
