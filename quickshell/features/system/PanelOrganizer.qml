pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

Item {
    id: root
    required property var services
    required property var organizer
    signal calendarOpened()
    function openDate(day, occurrence, dayAgenda) {
        if (organizer.openCalendarApp(day, occurrence, dayAgenda)) calendarOpened();
    }
    property real expandedHeight: 340
    readonly property bool collapsed: organizer.document.collapsed
    readonly property string activeTab: organizer.document.tab
    implicitHeight: collapsed ? 40 : expandedHeight
    objectName: "panel-organizer"

    Behavior on height {
        enabled: !Theme.tokens.reducedMotion
        NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
    }
    function errorText() {
        if (organizer.error === "organizer-conflict") return services.text("Organizer changed elsewhere. Try again to write your version.");
        if (organizer.error === "organizer-save-failed") return services.text("Could not save. Your changes are still here.");
        if (organizer.error === "organizer-invalid" || organizer.error === "organizer-read-failed") return services.text("Could not read the organizer file. Its contents were kept.");
        if (organizer.error === "organizer-loading") return services.text("Organizer is still loading.");
        return "";
    }
    onCollapsedChanged: if (collapsed) Qt.callLater(function() { collapseButton.forceActiveFocus(); });

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: 20
    }
    Column {
        anchors.fill: parent
        anchors.leftMargin: Metrics.space3
        anchors.rightMargin: Metrics.space3
        anchors.topMargin: root.collapsed ? 2 : 12
        anchors.bottomMargin: root.collapsed ? 2 : 12
        spacing: Metrics.space1
        Row {
            width: parent.width
            height: 36
            spacing: Metrics.space2
            Item {
                width: Math.max(0, parent.width - collapseButton.width - Metrics.space2
                    - (openApp.visible ? openApp.width + Metrics.space2 : 0))
                height: parent.height
                visible: !root.collapsed
                PentadSmoothTabs {
                    id: organizerTabs
                    objectName: "organizer-tabs"
                    width: Math.min(implicitWidth, parent.width)
                    anchors.verticalCenter: parent.verticalCenter
                    panelHeight: 0
                    fill: Theme.tokens.surfaceRaised
                    navigationFeedback: true
                    manualActivation: true
                    controlled: true
                    activateOnPress: true
                    segmentObjectName: "organizer-tab-"
                    accessibleName: root.services.text("Organizer")
                    options: [
                        { value: "calendar", label: root.services.text("Calendar") },
                        { value: "tasks", label: root.services.text("Tasks") },
                        { value: "focus", label: root.services.text("Focus") }
                    ]
                    currentIndex: options.findIndex(option => option.value === root.activeTab)
                    onActivated: function(index) { root.organizer.setTab(String(organizerTabs.options[index].value)); }
                }
            }
            PentadText {
                visible: root.collapsed
                width: Math.max(0, parent.width - collapseButton.width - 6)
                text: root.services.clock.date.toLocaleDateString(root.services.clock.locale, "ddd d MMMM")
                    + "  ·  " + root.services.text("Tasks: ") + root.organizer.incompleteCount
                role: "caption"
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
            }
            PentadButton {
                id: openApp
                objectName: "calendar-open-app"
                visible: !root.collapsed && root.activeTab === "calendar"
                width: 30
                controlHeight: 30
                anchors.verticalCenter: parent.verticalCenter
                iconSize: Metrics.panelIcon
                iconSource: Qt.resolvedUrl("../../assets/icons/material/stash/open-in-new-symbolic.svg")
                accessibleName: root.services.text("Open calendar")
                onClicked: root.openDate(root.organizer.selectedDayKey, null)
                Keys.onReturnPressed: root.openDate(root.organizer.selectedDayKey, null)
                Keys.onEnterPressed: root.openDate(root.organizer.selectedDayKey, null)
            }
            PentadButton {
                id: collapseButton
                width: 36
                controlHeight: 34
                objectName: "organizer-collapse"
                chevron: root.collapsed ? "up" : "down"
                accessibleName: root.collapsed ? root.services.text("Expand organizer") : root.services.text("Collapse organizer")
                onPressed: root.organizer.setCollapsed(!root.collapsed)
            }
        }
        Row {
            width: parent.width
            height: 30
            spacing: Metrics.space2
            visible: !root.collapsed && !!root.organizer.error
            PentadText {
                width: Math.max(0, parent.width - retryButton.width - 6)
                text: root.errorText()
                role: "caption"
                color: Theme.tokens.error
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
            }
            PentadButton {
                id: retryButton
                controlHeight: 28
                text: root.organizer.error === "organizer-invalid" || root.organizer.error === "organizer-read-failed"
                    ? root.services.text("Recover") : root.services.text("Try again")
                visible: ["organizer-conflict", "organizer-save-failed", "organizer-invalid", "organizer-read-failed"].includes(root.organizer.error)
                onPressed: {
                    if (root.organizer.error === "organizer-invalid" || root.organizer.error === "organizer-read-failed") root.organizer.recoverInvalidStorage();
                    else root.organizer.retrySave();
                }
            }
        }
        Item {
            id: content
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true
            enabled: !root.collapsed && root.organizer.initialized
            visible: !root.collapsed
            PanelCalendar {
                id: calendar
                onOpenRequested: function(day, occurrence, dayAgenda) { root.openDate(day, occurrence, dayAgenda); }
                anchors.fill: parent
                organizer: root.organizer
                services: root.services
                visible: root.activeTab === "calendar"
                enabled: visible && content.enabled
            }
            TodoList {
                id: tasks
                anchors.fill: parent
                organizer: root.organizer
                services: root.services
                visible: root.activeTab === "tasks"
                enabled: visible && content.enabled
            }
            FocusPanel {
                anchors.fill: parent
                services: root.services
                visible: root.activeTab === "focus"
                enabled: visible && content.enabled
            }
            PentadText {
                anchors.centerIn: parent
                visible: !root.organizer.initialized
                text: root.services.text("Loading organizer…")
                role: "caption"
                color: Theme.tokens.textMuted
            }
        }
    }
}
