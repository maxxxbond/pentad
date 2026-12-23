pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/center-panel.mjs" as CenterLogic

// The agenda, a list region of the center panel's sheet: three tabs in one place. Today is what is
// still ahead today, Tasks are the organizer's tasks with their marks, Soon is what starts within a
// week. Four rows fit; Soon can jump to the organizer at the first event that did not fit.
Item {
    id: root
    // The region's box from logic/center-panel.mjs, or null while there is no organizer.
    property var box: null
    required property var organizer
    required property var text
    // The plural form of a count: (count, one, other) to a string.
    required property var plural
    required property date now
    property bool readOnly: true
    property string tab: "today"
    signal calendarOpened
    readonly property var eventPage: organizer && tab !== "tasks" ? CenterLogic.agendaPreview(organizer.events, now, tab) : null
    readonly property bool soonOverflow: !!eventPage && tab === "soon" && eventPage.hidden > 0
    readonly property bool canOpenMore: soonOverflow && !readOnly && typeof organizer.openCalendarApp === "function"
    readonly property real noteRoom: canOpenMore ? overflowAction.width + Metrics.space1
        : note !== "" ? passiveNote.implicitWidth + Metrics.space1 : 0
    readonly property int padding: Metrics.space4 + Metrics.space1
    readonly property int rowHeight: 48
    // A fixed number, so the panel can size the card from the count without waiting on the card.
    readonly property int maxRows: CenterLogic.LIST_MAX_ROWS
    readonly property var tabs: [
        {
            id: "today",
            label: text("Today")
        },
        {
            id: "tasks",
            label: text("Tasks")
        },
        {
            id: "soon",
            label: text("Soon")
        }
    ]
    // Let long translated labels use spare space from short ones. Measure the selected weight so
    // changing tab cannot move its neighbours, including beside the overflow action.
    readonly property var tabLabelWidths: measureTabs.font.pixelSize > 0
        ? tabs.map(item => Math.ceil(measureTabs.advanceWidth(item.label) + 1)) : []
    readonly property var events: eventPage ? eventPage.rows : []
    readonly property var tasks: organizer && tab === "tasks" ? organizer.orderedTasks.slice(0, maxRows) : []
    readonly property int count: tab === "tasks" ? tasks.length : events.length
    readonly property string note: {
        if (!organizer)
            return "";
        if (tab === "tasks")
            return organizer.incompleteCount > 0 ? text("{count} left", {
                count: organizer.incompleteCount
            }) : "";
        if (tab === "soon")
            return soonOverflow ? text("+{count}", {count:eventPage.hidden}) : text("7 days");
        const total = eventPage ? eventPage.total : 0;
        return total > 0 ? root.plural(total, "{count} event", "{count} events") : "";
    }
    visible: !!box
    x: box ? box.x : 0
    y: box ? box.y : 0
    width: box ? box.width : 0
    height: box ? box.height : 0

    FontMetrics {
        id: measureTabs
        font.family: Theme.tokens.fontFamily
        font.pixelSize: Metrics.textBody
        font.weight: Font.Medium
    }

    function sub(row) {
        if (row.next) {
            const when = CenterLogic.eventWhen({
                start: row.start,
                end: row.end,
                running: row.start <= root.now.getTime()
            }, root.now);
            return root.text(when.source, when.args);
        }
        if (row.allDay)
            return root.text("All day");
        const minutes = Math.round((row.end - row.start) / 60000);
        return minutes >= 60 && minutes % 60 === 0 ? root.text("{count} h", {
            count: minutes / 60
        }) : root.text("{count} min", {
            count: minutes
        });
    }
    function time(row) {
        const label = CenterLogic.agendaTime(row, root.now);
        return label.source ? root.text(label.source, label.args) : label.args.time;
    }

    Row {
        id: tabRow
        objectName: "center-agenda-tabs"
        readonly property real available: Math.max(0, width - (root.tabs.length - 1) * spacing)
        readonly property real labelsTotal: root.tabLabelWidths.reduce((sum, item) => sum + item, 0)
        readonly property real labelScale: labelsTotal > 0 ? Math.min(1, available / labelsTotal) : 1
        readonly property real padPerTab: Math.min(2 * Metrics.space2 + Metrics.space1,
            Math.max(0, available - labelsTotal) / root.tabs.length)
        x: root.padding - Metrics.space2
        y: 14
        height: Metrics.space5
        width: Math.max(0, root.width - x - root.padding - root.noteRoom)
        spacing: Metrics.space1 / 2
        Repeater {
            model: root.tabs
            delegate: Rectangle {
                id: tabButton
                required property var modelData
                required property int index
                readonly property bool current: root.tab === modelData.id
                objectName: "center-agenda-tab-" + modelData.id
                width: (root.tabLabelWidths[index] || 0) * tabRow.labelScale + tabRow.padPerTab
                height: tabRow.height
                radius: height / 2
                color: current ? Theme.tokens.surfaceOverlay : tabHover.hovered ? Qt.alpha(Theme.tokens.surfaceOverlay, 0.6) : "transparent"
                activeFocusOnTab: true
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.label
                Accessible.selected: current
                Accessible.onPressAction: root.tab = modelData.id
                Keys.onReturnPressed: root.tab = modelData.id
                Keys.onSpacePressed: root.tab = modelData.id
                PentadText {
                    id: tabLabel
                    anchors.centerIn: parent
                    text: tabButton.modelData.label
                    width: Math.min(implicitWidth, Math.max(0, parent.width - Math.min(Metrics.space1, tabRow.padPerTab)))
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    font.weight: tabButton.current ? Font.Medium : Font.Normal
                    color: tabButton.current ? Theme.tokens.text : Theme.tokens.textMuted
                    wrapMode: Text.NoWrap
                    renderType: Text.NativeRendering
                }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -Metrics.focusRing
                    radius: height / 2
                    color: "transparent"
                    border.width: Metrics.focusRing
                    border.color: Theme.tokens.accent
                    visible: tabButton.activeFocus
                }
                HoverHandler {
                    id: tabHover
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    onTapped: root.tab = tabButton.modelData.id
                }
            }
        }
    }
    PentadText {
        id: passiveNote
        anchors.right: parent.right
        anchors.rightMargin: root.padding
        anchors.verticalCenter: tabRow.verticalCenter
        visible: !root.canOpenMore && root.note !== ""
        width: Math.min(implicitWidth, Math.max(0, root.width - root.padding - tabRow.x - tabRow.childrenRect.width - Metrics.space1))
        text: root.note
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        role: "caption"
        color: Theme.tokens.textMuted
        wrapMode: Text.NoWrap
        renderType: Text.NativeRendering
    }
    PentadButton {
        id: overflowAction
        objectName: "center-agenda-more"
        anchors.right: parent.right
        anchors.rightMargin: root.padding
        anchors.verticalCenter: tabRow.verticalCenter
        visible: root.canOpenMore
        variant: "quiet"
        width: Math.min(implicitWidth, Metrics.space5 * 3)
        controlHeight: Metrics.controlSmall
        iconSize: Metrics.panelIcon
        leadingIcon: Qt.resolvedUrl("../../assets/icons/tabler/calendar-event-symbolic.svg")
        text: root.note
        accessibleName: visible ? root.plural(root.eventPage.hidden,
            "{count} more event. Open calendar", "{count} more events. Open calendar") : ""
        onClicked: {
            if (root.canOpenMore && root.organizer.openCalendarApp(root.eventPage.targetDay, null, true))
                root.calendarOpened();
        }
    }

    Column {
        id: rows
        x: root.padding
        y: tabRow.y + tabRow.height + 6
        width: root.width - 2 * root.padding
        Repeater {
            model: root.events
            delegate: Item {
                id: eventRow
                required property var modelData
                required property int index
                objectName: "center-agenda-event-" + index
                width: rows.width
                height: root.rowHeight
                Rectangle {
                    width: parent.width
                    height: 1
                    visible: eventRow.index > 0
                    color: Theme.tokens.text
                    opacity: 0.07
                }
                PentadText {
                    id: timeText
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.space6 + Metrics.space3
                    text: root.time(eventRow.modelData)
                    font.weight: eventRow.modelData.next ? Font.DemiBold : Font.Normal
                    color: eventRow.modelData.next ? Theme.tokens.accent : Theme.tokens.textMuted
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    font.features: {
                        "tnum": 1
                    }
                    renderType: Text.NativeRendering
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    x: timeText.width + Metrics.space2
                    width: parent.width - x
                    PentadText {
                        width: parent.width
                        text: eventRow.modelData.title
                        textFormat: Text.PlainText
                        font.weight: Font.Medium
                        height: 18
                        verticalAlignment: Text.AlignVCenter
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        renderType: Text.NativeRendering
                    }
                    PentadText {
                        width: parent.width
                        text: root.sub(eventRow.modelData)
                        role: "caption"
                        height: 15
                        verticalAlignment: Text.AlignVCenter
                        color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        renderType: Text.NativeRendering
                    }
                }
            }
        }
        Repeater {
            model: root.tasks
            delegate: Item {
                id: taskRow
                required property var modelData
                required property int index
                objectName: "center-agenda-task-" + index
                width: rows.width
                height: root.rowHeight
                activeFocusOnTab: true
                Accessible.role: Accessible.CheckBox
                Accessible.name: modelData.text
                Accessible.checked: modelData.done
                Accessible.onPressAction: taskRow.toggle()
                Keys.onSpacePressed: taskRow.toggle()
                function toggle() {
                    if (!root.readOnly)
                        root.organizer.setDone(modelData.id, !modelData.done);
                }
                Rectangle {
                    width: parent.width
                    height: 1
                    visible: taskRow.index > 0
                    color: Theme.tokens.text
                    opacity: 0.07
                }
                Rectangle {
                    id: mark
                    anchors.verticalCenter: parent.verticalCenter
                    x: Metrics.space2 + 2
                    width: Metrics.exposedIcon
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: taskRow.modelData.done ? 0 : 1.5
                    border.color: taskRow.activeFocus ? Theme.tokens.accent : Theme.tokens.textMuted
                    PentadIcon {
                        anchors.centerIn: parent
                        visible: taskRow.modelData.done
                        source: Qt.resolvedUrl("../../assets/icons/material/activity/check-circle-symbolic.svg")
                        pixelSize: parent.width + 2
                        color: Theme.tokens.accent
                    }
                }
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    x: Metrics.space6 + Metrics.space3 + Metrics.space2
                    width: parent.width - x
                    text: taskRow.modelData.text
                    textFormat: Text.PlainText
                    font.weight: Font.Medium
                    font.strikeout: taskRow.modelData.done
                    color: taskRow.modelData.done ? Theme.tokens.textMuted : Theme.tokens.text
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    renderType: Text.NativeRendering
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: taskRow.toggle()
                }
            }
        }
    }
    PentadText {
        objectName: "center-agenda-empty"
        x: root.padding
        y: rows.y + Metrics.space3
        width: root.width - 2 * root.padding
        visible: root.count === 0
        text: root.tab === "tasks" ? root.text("No tasks") : root.tab === "soon" ? root.text("Nothing in the next 7 days") : root.text("Nothing more today")
        role: "caption"
        color: Theme.tokens.textMuted
        renderType: Text.NativeRendering
    }
}
