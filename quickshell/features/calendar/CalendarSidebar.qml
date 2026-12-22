pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import qs.components
import qs.theme
import "../../logic/organizer.mjs" as Org

Rectangle {
    id: rail
    required property var calendar
    color: Theme.tokens.surfaceRaised
    function focusSearch() { search.forceActiveFocus(Qt.ShortcutFocusReason); search.selectAll(); }
    PentadScrollView {
        anchors.fill: parent
        anchors.margins: Metrics.space3
        contentWidth: availableWidth
        Column {
            width: parent.width
            spacing: Metrics.space3
            PentadButton {
                width: parent.width
                objectName: "calendar-app-new"
                text: rail.calendar.tr("New event")
                variant: "primary"
                leadingIcon: Qt.resolvedUrl("../../assets/icons/material/controls/add-symbolic.svg")
                requestedEnabled: rail.calendar.organizer.localEventWritable
                onClicked: rail.calendar.newEvent()
            }
            PentadTextField {
                id: search
                objectName: "calendar-app-search"
                width: parent.width; height: Metrics.controlMedium
                fill: Theme.tokens.surfaceOverlay
                placeholderText: rail.calendar.tr("Find events this month")
                text: rail.calendar.query
                onTextEdited: rail.calendar.query = text
                onAccepted: if (!rail.calendar.hasSidebar) rail.calendar.filtersOpen = false
            }
            Item { width: 1; height: Metrics.space1 }
            PentadText {
                width: parent.width; leftPadding: Metrics.space1
                text: rail.calendar.dateLabel(rail.calendar.shownDate, "MMMM yyyy")
                font.weight: Font.DemiBold
            }
            Grid {
                id: mini
                width: parent.width
                columns: 7
                Repeater {
                    model: rail.calendar.month.slice(0, 7)
                    delegate: PentadText {
                        required property var modelData
                        width: mini.width / 7; height: 22
                        text: rail.calendar.dateLabel(modelData, "ddd").slice(0, 1)
                        role: "caption"; color: Theme.tokens.textMuted; horizontalAlignment: Text.AlignHCenter
                    }
                }
                Repeater {
                    model: rail.calendar.month
                    delegate: CalendarChoice {
                        required property var modelData
                        readonly property string key: Org.dayKey(modelData)
                        width: mini.width / 7; height: 25; small: true
                        text: String(modelData.getDate())
                        accessibleName: rail.calendar.dateLabel(modelData, "dddd d MMMM yyyy")
                        rest: key === rail.calendar.shownKey ? Theme.tokens.surfaceOverlay : "transparent"
                        ink: key === rail.calendar.todayKey ? Theme.tokens.accent
                            : modelData.getMonth() === rail.calendar.shownDate.getMonth() ? Theme.tokens.text : Theme.tokens.textFaint
                        strong: key === rail.calendar.shownKey
                        onClicked: rail.calendar.pickDay(modelData)
                    }
                }
            }
            Item { width: 1; height: Metrics.space1 }
            PentadText { leftPadding: Metrics.space1; role: "caption"; text: rail.calendar.tr("Calendars"); color: Theme.tokens.textMuted }
            Column {
                width: parent.width
                Repeater {
                    model: rail.calendar.sourceList
                    delegate: CalendarChoice {
                        id: source
                        required property var modelData
                        objectName: "calendar-app-source-" + modelData.id
                        readonly property bool shown: !rail.calendar.hiddenSources.includes(modelData.id)
                        width: parent.width; height: Metrics.controlMedium
                        accessibleName: modelData.label
                        Accessible.role: Accessible.CheckBox
                        Accessible.checked: shown
                        onClicked: rail.calendar.toggleSource(modelData.id)
                        contentItem: RowLayout {
                            spacing: Metrics.space2
                            Item { implicitWidth: Metrics.space1 }
                            Rectangle {
                                implicitWidth: Metrics.space2; implicitHeight: width; radius: width / 2
                                color: source.shown ? rail.calendar.hue(source.modelData) : Theme.tokens.textFaint
                                opacity: source.shown ? 1 : 0.4
                            }
                            PentadText {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                text: source.modelData.label; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                color: source.shown ? Theme.tokens.text : Theme.tokens.textMuted
                                font.strikeout: !source.shown
                            }
                        }
                    }
                }
            }
            PentadButton {
                width: parent.width; variant: "quiet"
                text: rail.calendar.tr("Manage calendars")
                onClicked: rail.calendar.services.settings.openPage("datetime")
            }
            PentadButton {
                visible: !rail.calendar.hasSidebar; width: parent.width
                text: rail.calendar.tr("Done"); onClicked: rail.calendar.filtersOpen = false
            }
        }
    }
}
