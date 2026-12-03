pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

Item {
    id: root
    required property var services
    required property var organizer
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
        if (organizer.error === "organizer-conflict") return services.text("Organizer changed elsewhere. Retry writes your local version.");
        if (organizer.error === "organizer-save-failed") return services.text("Save failed. Your changes are still here.");
        if (organizer.error === "organizer-invalid" || organizer.error === "organizer-read-failed") return services.text("Organizer file is invalid or unreadable. Its contents were preserved.");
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
                width: Math.max(0, parent.width - collapseButton.width - Metrics.space2)
                height: parent.height
                visible: !root.collapsed
                PentadSegmented {
                    objectName: "organizer-tabs"
                    width: Math.min(implicitWidth, parent.width)
                    anchors.verticalCenter: parent.verticalCenter
                    tabList: true
                    activateOnPress: true
                    segmentObjectName: "organizer-tab-"
                    accessibleName: root.services.text("Organizer")
                    options: [
                        { value: "calendar", label: root.services.text("Calendar") },
                        { value: "tasks", label: root.services.text("Tasks") },
                        { value: "focus", label: root.services.text("Focus") }
                    ]
                    value: root.activeTab
                    onActivated: function(tab) { root.organizer.setTab(String(tab)); }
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
                    ? root.services.text("Recover") : root.services.text("Retry")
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
