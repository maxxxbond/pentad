pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.components
import qs.theme
import "../../logic/calendar-workspace.mjs" as Dates

PentadScrollView {
    id: formPane
    required property var calendar
    readonly property var initial: calendar.draft || ({})
    readonly property var repetitions: ["none", "daily", "weekly", "monthly"]
    readonly property var reminders: {
        const list = [null, 0, 5, 15, 30, 60, 1440];
        if (initial.reminderMinutes != null && !list.includes(initial.reminderMinutes))
            list.push(initial.reminderMinutes);
        return list;
    }
    property string validation: ""
    contentWidth: availableWidth
    function submitForm() {
        const result = Dates.inputFrom(Object.assign({}, initial, {title:titleField.text, allDay:allDay.checked,
            startDay:startDay.text, endDay:endDay.text, startTime:startTime.text, endTime:endTime.text,
            repeat:repetitions[repeatField.currentIndex], reminderMinutes:reminders[reminderField.currentIndex], note:notes.text}));
        validation = result.error === "title" ? calendar.tr("Enter an event title.")
            : result.error === "date" ? calendar.tr("Use a valid local date and time.")
            : result.error === "order" ? calendar.tr("The event must end after it starts.")
            : notes.text.trim().length > 2048 ? calendar.tr("Keep notes under 2,049 characters.") : "";
        if (!validation && result.value) calendar.submit(result.value);
    }
    Component.onCompleted: Qt.callLater(function() { titleField.forceActiveFocus(Qt.ShortcutFocusReason); })
    ColumnLayout {
        width: formPane.availableWidth
        spacing: Metrics.space2
        enabled: !formPane.calendar.pendingRequest
        PentadText {
            Layout.fillWidth: true; role: "title"; font.weight: Font.DemiBold
            text: formPane.initial.uid ? formPane.calendar.tr("Edit event") : formPane.calendar.tr("New event")
        }
        PentadText {
            visible: !!formPane.initial.uid && formPane.initial.repeat !== "none"; Layout.fillWidth: true
            role: "caption"; color: Theme.tokens.textMuted
            text: formPane.calendar.tr("Changes apply to the entire series.")
        }
        PentadTextField {
            id: titleField; objectName: "calendar-editor-title"
            Layout.fillWidth: true; implicitHeight: Metrics.controlMedium; fill: Theme.tokens.surfaceOverlay
            text: formPane.initial.title || ""; placeholderText: formPane.calendar.tr("Event title"); maximumLength: 200
        }
        RowLayout {
            Layout.fillWidth: true
            PentadText { Layout.fillWidth: true; text: formPane.calendar.tr("All day") }
            PentadToggle { id: allDay; objectName: "calendar-editor-all-day"; accessibleName: formPane.calendar.tr("All day"); checked: !!formPane.initial.allDay }
        }
        PentadText { text: formPane.calendar.tr("Starts"); role: "caption"; color: Theme.tokens.textMuted }
        RowLayout {
            Layout.fillWidth: true; spacing: Metrics.space1
            PentadTextField {
                id: startDay; objectName: "calendar-editor-start-date"
                Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: Metrics.controlMedium; fill: Theme.tokens.surfaceOverlay
                text: formPane.initial.startDay || ""; placeholderText: "YYYY-MM-DD"; accessibleName: formPane.calendar.tr("Start date, YYYY-MM-DD")
            }
            PentadTextField {
                id: startTime; objectName: "calendar-editor-start-time"; visible: !allDay.checked
                Layout.preferredWidth: 68; implicitHeight: Metrics.controlMedium; fill: Theme.tokens.surfaceOverlay
                text: formPane.initial.startTime || ""; placeholderText: "HH:MM"; accessibleName: formPane.calendar.tr("Start time, HH:MM")
            }
        }
        PentadText { text: allDay.checked ? formPane.calendar.tr("Last day") : formPane.calendar.tr("Ends"); role: "caption"; color: Theme.tokens.textMuted }
        RowLayout {
            Layout.fillWidth: true; spacing: Metrics.space1
            PentadTextField {
                id: endDay; objectName: "calendar-editor-end-date"
                Layout.fillWidth: true; Layout.minimumWidth: 0; implicitHeight: Metrics.controlMedium; fill: Theme.tokens.surfaceOverlay
                text: formPane.initial.endDay || ""; placeholderText: "YYYY-MM-DD"; accessibleName: formPane.calendar.tr("End date, YYYY-MM-DD")
            }
            PentadTextField {
                id: endTime; objectName: "calendar-editor-end-time"; visible: !allDay.checked
                Layout.preferredWidth: 68; implicitHeight: Metrics.controlMedium; fill: Theme.tokens.surfaceOverlay
                text: formPane.initial.endTime || ""; placeholderText: "HH:MM"; accessibleName: formPane.calendar.tr("End time, HH:MM")
            }
        }
        PentadText { text: formPane.calendar.tr("Repeat"); role: "caption"; color: Theme.tokens.textMuted }
        PentadComboBox {
            id: repeatField; objectName: "calendar-editor-repeat"
            Layout.fillWidth: true; implicitHeight: Metrics.controlMedium; fill: Theme.tokens.surfaceOverlay
            accessibleName: formPane.calendar.tr("Repeat")
            model: [formPane.calendar.tr("Does not repeat"), formPane.calendar.tr("Every day"), formPane.calendar.tr("Every week"), formPane.calendar.tr("Every month")]
            currentIndex: Math.max(0, formPane.repetitions.indexOf(formPane.initial.repeat))
        }
        PentadText { text: formPane.calendar.tr("Reminder"); role: "caption"; color: Theme.tokens.textMuted }
        PentadComboBox {
            id: reminderField; objectName: "calendar-editor-reminder"
            Layout.fillWidth: true; implicitHeight: Metrics.controlMedium; fill: Theme.tokens.surfaceOverlay
            accessibleName: formPane.calendar.tr("Reminder")
            model: formPane.reminders.map(n => n === null ? formPane.calendar.tr("None") : n === 0 ? formPane.calendar.tr("At start")
                : n === 1440 ? formPane.calendar.tr("1 day before") : formPane.calendar.tr("{minutes} min before", {minutes:n}))
            currentIndex: Math.max(0, formPane.reminders.indexOf(formPane.initial.reminderMinutes))
        }
        PentadTextArea {
            id: notes; objectName: "calendar-editor-note"; Layout.fillWidth: true; maximumHeight: 84; fill: Theme.tokens.surfaceOverlay
            text: formPane.initial.note || ""; placeholderText: formPane.calendar.tr("Notes")
        }
        PentadText {
            visible: text !== ""; Layout.fillWidth: true
            text: formPane.validation || formPane.calendar.notice
            role: "caption"; color: Theme.tokens.error
        }
        Flow {
            Layout.fillWidth: true; spacing: Metrics.space2
            PentadButton { text: formPane.calendar.tr("Cancel"); variant: "quiet"; onClicked: formPane.calendar.closeDetails() }
            PentadButton {
                objectName: "calendar-editor-save"; text: formPane.calendar.tr("Save"); variant: "primary"
                pending: !!formPane.calendar.pendingRequest
                requestedEnabled: formPane.calendar.organizer.localEventWritable
                onClicked: formPane.submitForm()
            }
        }
    }
}
