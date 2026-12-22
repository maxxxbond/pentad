pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/organizer.mjs" as OrganizerLogic

Item {
    id: root
    objectName: "panel-calendar"
    required property var organizer
    required property var services
    signal openRequested(string day, var occurrence, bool dayAgenda)
    readonly property date monthDate: OrganizerLogic.parseDayKey(organizer.monthKey + "-01") || new Date()
    readonly property var dates: {
        const grid = OrganizerLogic.monthDates(monthDate, organizer.firstDayOfWeek);
        // Keep real complete weeks, not a gratuitous empty sixth row (or fifth in February).
        while (grid.length > 28 && grid[grid.length - 7].getMonth() !== monthDate.getMonth()) grid.splice(-7);
        return grid;
    }
    readonly property var marks: OrganizerLogic.eventMarksByDay(organizer.events, dates)
    readonly property date selectedDate: OrganizerLogic.parseDayKey(organizer.selectedDayKey) || new Date()
    readonly property date today: services.clock.date
    readonly property string todayKey: OrganizerLogic.dayKey(today)
    readonly property var dayEvents: OrganizerLogic.eventsForDay(organizer.events, selectedDate)
    readonly property var peek: {
        const timed = dayEvents.filter(function(e) { return !e.allDay; });
        if (todayKey === organizer.selectedDayKey) {
            const upcoming = timed.find(function(e) { return new Date(e.end).getTime() > root.today.getTime(); });
            if (upcoming) return upcoming;
            return dayEvents.find(function(e) { return e.allDay; }) || timed[timed.length - 1] || null;
        }
        return timed[0] || dayEvents[0] || null;
    }
    readonly property bool sourceError: organizer.sourceErrors.length > 0
    readonly property int cellsHigh: dates.length / 7
    readonly property int cellSize: Math.max(20, Math.min(36, Math.floor((gridScroll.height - 44) / cellsHigh)))
    readonly property bool selectedInGrid: dates.some(function(d) { return OrganizerLogic.dayKey(d) === root.organizer.selectedDayKey; })
    implicitHeight: 276

    function timeText(event) {
        if (!event) return "";
        if (event.allDay) return services.text("All day");
        const start = new Date(event.start);
        if (OrganizerLogic.dayKey(start) !== organizer.selectedDayKey) return services.text("Continues");
        return start.toLocaleTimeString(services.clock.locale, Locale.ShortFormat);
    }
    function stepMonth(by) {
        const year = monthDate.getFullYear(), target = monthDate.getMonth() + by;
        const day = Math.min(selectedDate.getDate(), new Date(year, target + 1, 0).getDate());
        organizer.setSelectedDay(OrganizerLogic.dayKey(new Date(year, target, day)));
        gridScroll.contentY = 0;
    }
    function focusSelectedDate() {
        for (let i = 0; i < dateRepeater.count; ++i) {
            const item = dateRepeater.itemAt(i);
            if (!item || item.objectName !== "calendar-day-" + organizer.selectedDayKey) continue;
            item.forceActiveFocus(Qt.TabFocusReason);
            const y = item.mapToItem(calendarGrid, 0, 0).y;
            if (y < gridScroll.contentY) gridScroll.contentY = Math.max(0, y);
            else if (y + item.height > gridScroll.contentY + gridScroll.height)
                gridScroll.contentY = Math.min(Math.max(0, gridScroll.contentHeight - gridScroll.height), y + item.height - gridScroll.height);
            return;
        }
    }

    Flickable {
        id: gridScroll
        anchors { top: parent.top; bottom: footer.top; left: parent.left; right: parent.right; bottomMargin: Metrics.space1 }
        contentWidth: width
        contentHeight: calendarGrid.height
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: calendarGrid
            width: parent.width
            Row {
                height: 28
                width: parent.width
                spacing: Metrics.space1
                PentadText {
                    width: Math.max(0, parent.width - 3 * (28 + Metrics.space1))
                    readonly property string monthName: root.services.clock.locale.standaloneMonthName(root.monthDate.getMonth(), Locale.LongFormat)
                    text: monthName.charAt(0).toLocaleUpperCase() + monthName.slice(1) + " " + root.monthDate.getFullYear()
                    role: "section"
                    font.weight: Font.DemiBold
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    anchors.verticalCenter: parent.verticalCenter
                }
                PentadButton {
                    objectName: "calendar-previous-month"; width: 28; controlHeight: 28; chevron: "left"
                    accessibleName: root.services.text("Previous month")
                    onClicked: root.stepMonth(-1)
                }
                PentadButton {
                    objectName: "calendar-today"; width: 28; controlHeight: 28; iconSize: Metrics.panelIcon
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/radio-button-checked-symbolic.svg")
                    accessibleName: root.services.text("Today")
                    onClicked: root.organizer.setSelectedDay(root.todayKey)
                }
                PentadButton {
                    objectName: "calendar-next-month"; width: 28; controlHeight: 28; chevron: "right"
                    accessibleName: root.services.text("Next month")
                    onClicked: root.stepMonth(1)
                }
            }
            Row {
                width: parent.width
                height: 16
                Repeater {
                    model: root.dates.slice(0, 7)
                    delegate: PentadText {
                        required property var modelData
                        width: calendarGrid.width / 7
                        text: modelData.toLocaleDateString(root.services.clock.locale, "ddd")
                        role: "caption"
                        color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
            Grid {
                id: monthGrid
                objectName: "panel-calendar-dates"
                width: parent.width
                columns: 7
                Repeater {
                    id: dateRepeater
                    model: root.dates
                    delegate: Button {
                        id: dayButton
                        required property var modelData
                        readonly property string key: OrganizerLogic.dayKey(modelData)
                        readonly property bool selected: key === root.organizer.selectedDayKey
                        readonly property bool isToday: key === root.todayKey
                        readonly property bool currentMonth: modelData.getMonth() === root.monthDate.getMonth()
                        readonly property var dayMarks: root.marks[key] || []
                        objectName: "calendar-day-" + key
                        width: monthGrid.width / 7
                        height: root.cellSize
                        padding: 0
                        text: String(modelData.getDate())
                        focusPolicy: activeFocus || selected || (!root.selectedInGrid && currentMonth && modelData.getDate() === 1) ? Qt.StrongFocus : Qt.ClickFocus
                        Accessible.name: modelData.toLocaleDateString(root.services.clock.locale, "dddd d MMMM yyyy")
                        Accessible.selectable: true
                        Accessible.selected: selected
                        PentadButtonCursor {}
                        background: Item {
                            Rectangle {
                                anchors.centerIn: parent
                                width: Math.min(parent.width, Math.max(height + Metrics.space2, 28))
                                height: Math.max(18, parent.height - 2)
                                radius: height / 2
                                color: dayButton.selected || dayButton.visualFocus
                                    ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.accent, dayButton.visualFocus ? 0.32 : 0.18))
                                    : dayButton.hovered ? Theme.tokens.surfaceOverlay : "transparent"
                            }
                        }
                        contentItem: Item {
                            PentadText {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: dayButton.dayMarks.length ? -2 : 0
                                text: dayButton.text
                                role: "caption"
                                color: dayButton.isToday ? Theme.tokens.accent : dayButton.currentMonth ? Theme.tokens.text : Theme.tokens.textMuted
                                font.weight: dayButton.isToday || dayButton.selected ? Font.DemiBold : Font.Normal
                            }
                            Row {
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottomMargin: root.cellSize >= 28 ? 3 : 1
                                spacing: Metrics.space1 / 2
                                Repeater {
                                    model: dayButton.dayMarks
                                    delegate: Rectangle {
                                        required property var modelData
                                        width: 3; height: 3; radius: width / 2
                                        color: modelData || Theme.tokens.accent
                                    }
                                }
                            }
                        }
                        onClicked: root.organizer.setSelectedDay(key)
                        Keys.onPressed: function(event) {
                            const day = dayButton.modelData;
                            let date = new Date(day.getFullYear(), day.getMonth(), day.getDate());
                            if (event.key === Qt.Key_Left) date.setDate(date.getDate() - 1);
                            else if (event.key === Qt.Key_Right) date.setDate(date.getDate() + 1);
                            else if (event.key === Qt.Key_Up) date.setDate(date.getDate() - 7);
                            else if (event.key === Qt.Key_Down) date.setDate(date.getDate() + 7);
                            else if (event.key === Qt.Key_Home) date = root.today;
                            else if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                                root.stepMonth(event.key === Qt.Key_PageUp ? -1 : 1);
                                Qt.callLater(root.focusSelectedDate); event.accepted = true; return;
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.openRequested(dayButton.key, null, false); event.accepted = true; return;
                            } else return;
                            root.organizer.setSelectedDay(OrganizerLogic.dayKey(date));
                            Qt.callLater(root.focusSelectedDate);
                            event.accepted = true;
                        }
                    }
                }
            }
        }
    }

    Column {
        id: footer
        objectName: "panel-calendar-agenda"
        anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
        spacing: Metrics.space1 / 2
        Rectangle { width: parent.width; height: 1; color: Theme.tokens.outline; opacity: 0.45 }
        PentadText {
            width: parent.width
            role: "caption"
            color: Theme.tokens.textMuted
            text: (root.organizer.selectedDayKey === root.todayKey ? root.services.text("Today") + " · " : "")
                + root.selectedDate.toLocaleDateString(root.services.clock.locale, "ddd d MMM")
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
        }
        Row {
            id: peekRow
            width: parent.width
            height: 28
            spacing: Metrics.space1
            Button {
                id: eventButton
                objectName: "calendar-peek-event"
                visible: !!root.peek
                width: Math.max(0, parent.width - (overflow.visible ? overflow.width + parent.spacing : 0))
                height: parent.height
                padding: Metrics.space2
                topPadding: 0; bottomPadding: 0
                focusPolicy: Qt.StrongFocus
                Accessible.name: root.peek ? root.peek.title + ", " + root.timeText(root.peek) : ""
                PentadButtonCursor {}
                background: Rectangle {
                    radius: height / 2
                    color: eventButton.visualFocus || eventButton.hovered
                        ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.accent, 0.14)) : Theme.tokens.surfaceOverlay
                }
                contentItem: Row {
                    id: peekContents
                    spacing: Metrics.space1
                    PentadText {
                        id: timeLabel
                        width: Math.min(implicitWidth, peekContents.width * 0.35)
                        anchors.verticalCenter: parent.verticalCenter
                        role: "caption"; color: Theme.tokens.textMuted
                        text: root.timeText(root.peek)
                        wrapMode: Text.NoWrap; elide: Text.ElideRight
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 5; height: 5; radius: width / 2
                        color: (root.peek && root.peek.color) || Theme.tokens.accent
                    }
                    PentadText {
                        width: Math.max(0, parent.width - timeLabel.width - 5 - 2 * parent.spacing)
                        anchors.verticalCenter: parent.verticalCenter
                        role: "caption"; font.weight: Font.DemiBold
                        text: root.peek ? root.peek.title : ""
                        wrapMode: Text.NoWrap; elide: Text.ElideRight
                    }
                }
                onClicked: if (root.peek) root.openRequested(root.organizer.selectedDayKey, root.peek, false)
                Keys.onReturnPressed: if (root.peek) root.openRequested(root.organizer.selectedDayKey, root.peek, false)
                Keys.onEnterPressed: if (root.peek) root.openRequested(root.organizer.selectedDayKey, root.peek, false)
            }
            PentadButton {
                id: overflow
                objectName: "calendar-peek-more"
                visible: root.dayEvents.length > 1
                width: Math.min(parent.width * 0.3, Math.max(32, implicitWidth))
                controlHeight: 28
                text: root.services.text("+{count}", { count: Math.max(0, root.dayEvents.length - 1) })
                accessibleName: root.services.text("Show all events for this day")
                onClicked: root.openRequested(root.organizer.selectedDayKey, null, true)
                Keys.onReturnPressed: root.openRequested(root.organizer.selectedDayKey, null, true)
                Keys.onEnterPressed: root.openRequested(root.organizer.selectedDayKey, null, true)
            }
            PentadText {
                visible: !root.peek
                width: parent.width; height: parent.height
                role: "caption"; color: Theme.tokens.textMuted
                text: root.sourceError ? root.services.text("Calendar unavailable") : root.services.text("No events")
                verticalAlignment: Text.AlignVCenter
                wrapMode: Text.NoWrap; elide: Text.ElideRight
            }
        }
        PentadText {
            visible: root.sourceError && !!root.peek
            width: parent.width
            text: root.services.text("Some calendars could not be loaded")
            role: "caption"; color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap; elide: Text.ElideRight
        }
    }
}
