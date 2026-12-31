pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/notifications.mjs" as Policy

Item {
    id: root
    required property var services
    required property string outputId
    property bool presented: false
    readonly property var notificationState: services.notifications.state
    readonly property var history: notificationState.history || []
    readonly property var groups: Policy.groupNotifications(history)
    property var renderedGroups: groups
    property var expandedGroups: ({})
    property var expandedCards: ({})
    property string readerKey: ""
    property Item readerOrigin: null
    readonly property bool privateContent: services && services.notifications && services.notifications.privacy === true
    readonly property var readerRecord: readerKey !== "" && !privateContent
        ? (history.find(function(record) { return record.key === readerKey; }) || null) : null
    function openReader(key, origin) {
        if (services.notifications.privacy) return;
        readerOrigin = origin;
        readerKey = key;
    }
    function closeReader(restore) {
        const origin = readerOrigin;
        readerKey = "";
        readerOrigin = null;
        if (restore && origin) Qt.callLater(function() {
            if (root.presented && origin && origin.visible) origin.forceActiveFocus(Qt.BacktabFocusReason);
        });
    }
    onPrivateContentChanged: if (privateContent && readerKey !== "") closeReader(false)
    onHistoryChanged: if (readerKey !== "" && !history.some(function(record) {
        return record.key === root.readerKey;
    })) closeReader(false)
    property string scrollAnchorKey: ""
    property real scrollAnchorOffset: 0
    property int scrollAnchorIndex: 0
    property bool scrollAnchorAtTop: true
    property real now: Date.now()
    readonly property string replyRequest: services.notifications.replyRequest || ""
    // Settings > Notifications: a folded stack is a deck of sheets, or one card that lists the next ones.
    readonly property bool stackList: services.notifications.stackStyle === "list"
    implicitHeight: 280
    // Header, optional service line and the list's own content; the panel uses it to avoid empty space.
    readonly property real preferredHeight: 28 + 8 + (statusLine.visible ? statusLine.height + 8 : 0)
        + Math.max(Metrics.controlLarge * 2, list.contentHeight)
    // A healthy empty inbox only needs its bell. A service problem keeps its explanation,
    // and a populated inbox always keeps room for its list when the drawer is short.
    readonly property real minimumViewportHeight: history.length
        ? Math.min(128, preferredHeight) : 28 + (statusLine.visible ? Metrics.space2 + statusLine.height : 0)
    readonly property bool healthyEmpty: history.length === 0 && notificationState.status === "available"
    clip: true

    function showInboxStart() { list.positionViewAtBeginning(); }

    // A popup's reply lands here: unfold its group so the card can open the field.
    function revealReplyTarget() {
        if (!replyRequest) return;
        const index = groups.findIndex(function(group) {
            return group.records.some(function(record) { return record.key === root.replyRequest; });
        });
        if (index < 0) return;
        if (groups[index].records.length > 1) setGroupExpanded(groups[index].key, true);
        Qt.callLater(function() { list.positionViewAtIndex(index, ListView.Contain); });
    }
    onReplyRequestChanged: revealReplyTarget()
    Timer {
        interval: 30000
        repeat: true
        triggeredOnStart: true
        running: root.presented
        onTriggered: root.now = Date.now()
    }

    function setGroupExpanded(key, expanded) {
        const next = Object.assign({}, expandedGroups);
        next[key] = expanded;
        expandedGroups = next;
    }
    function setCardExpanded(key, expanded) {
        const next = Object.assign({}, expandedCards);
        next[key] = expanded;
        expandedCards = next;
    }
    function updateRenderedGroups() {
        const previous = renderedGroups || [];
        if (previous.length > 0 && list.count > 0) {
            scrollAnchorAtTop = list.contentY <= list.originY + 1;
            let index = scrollAnchorAtTop ? 0 : list.indexAt(1, list.contentY + 1);
            if (index < 0) {
                for (let candidate = 0; candidate < list.count; ++candidate) {
                    const item = list.itemAtIndex(candidate);
                    if (item && item.y + item.height > list.contentY) { index = candidate; break; }
                }
            }
            if (index < 0) index = 0;
            scrollAnchorIndex = index;
            const item = list.itemAtIndex(index);
            scrollAnchorKey = previous[index] ? previous[index].key : "";
            scrollAnchorOffset = item ? list.contentY - item.y : 0;
        } else {
            scrollAnchorAtTop = true;
            scrollAnchorIndex = 0;
            scrollAnchorKey = "";
            scrollAnchorOffset = 0;
        }
        renderedGroups = groups;
        restoreScroll.restart();
    }
    onGroupsChanged: updateRenderedGroups()
    onPresentedChanged: {
        if (!presented) closeReader(false);
        if (!services || !services.notifications) return;
        services.notifications.setCenterOpen(outputId, presented);
        services.notifications.setCenterPresented(outputId, presented);
    }
    onOutputIdChanged: {
        if (!services || !services.notifications) return;
        services.notifications.setCenterOpen(outputId, presented);
        services.notifications.setCenterPresented(outputId, presented);
    }
    Component.onCompleted: {
        services.notifications.setCenterOpen(outputId, presented);
        services.notifications.setCenterPresented(outputId, presented);
        revealReplyTarget();
    }
    Component.onDestruction: {
        services.notifications.setCenterOpen(outputId, false);
        services.notifications.setCenterPresented(outputId, false);
    }

    Timer {
        id: restoreScroll
        interval: 50
        repeat: false
        onTriggered: {
            if (root.renderedGroups.length === 0) return;
            let index = root.scrollAnchorKey
                ? root.renderedGroups.findIndex(function(group) { return group.key === root.scrollAnchorKey; })
                : -1;
            if (index < 0) index = Math.min(root.scrollAnchorIndex, root.renderedGroups.length - 1);
            if (root.scrollAnchorAtTop) index = 0;
            list.positionViewAtIndex(index, ListView.Beginning);
            Qt.callLater(function() {
                const item = list.itemAtIndex(index);
                if (!item) return;
                const offset = root.scrollAnchorAtTop ? 0 : root.scrollAnchorOffset;
                const targetY = item.y + offset;
                list.contentY = Math.max(list.originY,
                    Math.min(targetY, list.originY + list.contentHeight - list.height));
            });
        }
    }

    Item {
        id: idleState
        objectName: "notification-center-empty-bell"
        anchors.centerIn: parent
        width: Math.min(root.width, 28)
        height: Math.min(root.height, 28)
        visible: root.healthyEmpty && height > 0
        Accessible.role: Accessible.StaticText
        Accessible.name: root.services.text("No notifications")
        PentadIcon {
            anchors.centerIn: parent
            source: Qt.resolvedUrl("../../assets/icons/material/notifications/notifications-symbolic.svg")
            pixelSize: Metrics.statusIcon
            color: Theme.tokens.textMuted
            Accessible.ignored: true
        }
        HoverHandler { id: emptyHover }
        PentadHint { text: idleState.Accessible.name; shown: idleState.visible && emptyHover.hovered }
    }

    Column {
        anchors.fill: parent
        visible: !root.healthyEmpty && !root.readerRecord
        spacing: Metrics.space2
        Item {
            width: parent.width
            height: 28
            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space2
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.services.text("Notifications")
                    role: "section"
                    font.weight: Font.DemiBold
                    wrapMode: Text.NoWrap
                }
                Rectangle {
                    id: unreadBadge
                    // Only unread items earn a badge; a resting zero beside visible history reads as a contradiction.
                    readonly property bool shown: root.notificationState.unread > 0
                    width: shown ? Math.max(height, count.implicitWidth + 12) : 0
                    height: 20
                    radius: Math.min(width, height) / 2
                    anchors.verticalCenter: parent.verticalCenter
                    visible: width > 0
                    opacity: shown ? 1 : 0
                    clip: true
                    color: Qt.alpha(Theme.tokens.accent, 0.22)
                    Behavior on width { NumberAnimation { duration: Motion.state; easing.type: Motion.easeStandard } }
                    Behavior on opacity { NumberAnimation { duration: Motion.state } }
                    PentadText {
                        id: count
                        anchors.centerIn: parent
                        text: root.notificationState.unread
                        role: "caption"
                        font.weight: Font.DemiBold
                        color: Theme.tokens.text
                        Accessible.name: root.services.text("Unread: ") + text
                    }
                }
            }
            PentadButton {
                id: clearAll
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: root.notificationState.history.length > 0
                text: root.services.text("Clear all")
                controlHeight: 26
                leftPadding: Metrics.space3
                rightPadding: Metrics.space3
                requestedEnabled: root.notificationState.history.length > 0
                contentItem: Row {
                    spacing: Metrics.space2
                    PentadIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        source: Qt.resolvedUrl("../../assets/icons/material/notifications/clear-all-symbolic.svg")
                        pixelSize: Metrics.panelIcon
                        color: clearAllLabel.color
                        Accessible.ignored: true
                    }
                    Text {
                        id: clearAllLabel
                        anchors.verticalCenter: parent.verticalCenter
                        text: clearAll.text
                        textFormat: Text.PlainText
                        color: clearAll.hovered ? Theme.tokens.text : Theme.tokens.textMuted
                        font.family: Theme.tokens.fontFamily
                        font.pixelSize: Metrics.textCaption
                        font.weight: Font.Medium
                    }
                }
                background: Rectangle {
                    radius: Math.min(width, height) / 2
                    color: clearAll.down || clearAll.hovered ? Theme.tokens.layerHover : Theme.tokens.layerWell
                    border.width: clearAll.activeFocus ? Metrics.focusRing : 0
                    border.color: Theme.tokens.accent
                }
                onClicked: root.services.notifications.clearAll()
            }
        }

        PentadText {
            id: statusLine
            width: parent.width
            visible: root.notificationState.status !== "available"
            text: root.notificationState.status === "another-server"
                ? root.services.text("Another notification service is active · showing saved history")
                : root.services.text("Notification service unavailable · showing saved history")
            color: Theme.tokens.textMuted
            role: "caption"
            wrapMode: Text.Wrap
        }

        ListView {
            id: list
            objectName: "notification-center-list"
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true
            spacing: Metrics.space2
            // Kept by group: a new notification inserts one group instead of rebuilding the list.
            model: groupRows.model
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            KeyedRows { id: groupRows; items: root.renderedGroups; keyField: "key" }
            delegate: Item {
                id: group
                required property string key
                readonly property var modelData: groupRows.item(key) || ({ key: key, app: "", records: [], unread: 0 })
                readonly property bool expanded: root.expandedGroups[modelData.key] === true
                readonly property bool stacked: modelData.records.length > 1
                readonly property bool folded: stacked && !expanded
                readonly property int peeks: folded && !root.stackList ? Math.min(2, modelData.records.length - 1) : 0
                // How much of each sheet shows under the card above it.
                readonly property int step: 5
                readonly property Item leadCard: cards.count > 0 ? cards.itemAt(0) : null
                width: list.width
                height: groupColumn.height + peeks * step
                Accessible.role: Accessible.Grouping
                Accessible.name: modelData.app

                // A folded stack is a deck: up to two narrower cards show under the newest one, one per
                // further notification. Each is a step darker than the card, sinking toward the panel with
                // depth: the palette's own surfaces, never a light wash, so the deck reads as lying behind
                // the card instead of as a pale lip under it.
                Repeater {
                    model: group.peeks
                    delegate: ContinuousSurface {
                        required property int index
                        readonly property int depth: index + 1
                        x: depth * 10
                        y: (group.leadCard ? group.leadCard.y + groupColumn.y : 0) + depth * group.step
                        z: -depth
                        width: Math.max(0, group.width - depth * 20)
                        height: group.leadCard ? group.leadCard.height : 0
                        extent: group.leadCard ? Math.min(group.leadCard.cornerRadius, height / 2) : Metrics.radiusCard
                        // Read the depth locally: while a group is torn down its peeks can outlive `group`.
                        fill: Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.surface, depth > 1 ? 0.6 : 0.3))
                    }
                }
                MouseArea {
                    // The visible sheet edges unfold the stack.
                    x: 0
                    y: group.height - group.peeks * group.step
                    width: group.width
                    height: group.peeks * group.step
                    enabled: group.peeks > 0
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.setGroupExpanded(group.modelData.key, true)
                }

                Column {
                    id: groupColumn
                    width: parent.width
                    spacing: Metrics.space2
                    // A folded stack is one card that carries its own count; an unfolded one gets a slim
                    // heading to fold it again or clear the app.
                    Item {
                        width: parent.width
                        height: group.stacked && group.expanded ? 26 : 0
                        visible: height > 0
                        PentadText {
                            anchors.left: parent.left
                            // Level with the cards' icons.
                            anchors.leftMargin: Metrics.space3
                            anchors.right: foldGroup.left
                            anchors.rightMargin: Metrics.space2
                            anchors.verticalCenter: parent.verticalCenter
                            text: group.modelData.app
                            textFormat: Text.PlainText
                            role: "caption"
                            font.weight: Font.DemiBold
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }
                        PentadButton {
                            id: foldGroup
                            anchors.right: clearGroup.left
                            anchors.rightMargin: Metrics.space1
                            anchors.verticalCenter: parent.verticalCenter
                            controlHeight: 26
                            leftPadding: Metrics.space3
                            rightPadding: Metrics.space2
                            text: root.services.text("Show less")
                            accessibleName: group.modelData.app + root.services.text(", collapse")
                            contentItem: Row {
                                spacing: Metrics.space1
                                Text {
                                    id: foldLabel
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: foldGroup.text
                                    textFormat: Text.PlainText
                                    color: foldGroup.hovered ? Theme.tokens.text : Theme.tokens.textMuted
                                    font.family: Theme.tokens.fontFamily
                                    font.pixelSize: Metrics.textCaption
                                    font.weight: Font.Medium
                                }
                                PentadChevron {
                                    anchors.verticalCenter: parent.verticalCenter
                                    direction: "up"
                                    engaged: foldGroup.hovered || foldGroup.activeFocus
                                    pixelSize: Metrics.panelIcon
                                }
                            }
                            background: Rectangle {
                                radius: Math.min(width, height) / 2
                                color: foldGroup.down || foldGroup.hovered ? Theme.tokens.layerHover : Theme.tokens.layerWell
                                border.width: foldGroup.activeFocus ? Metrics.focusRing : 0
                                border.color: Theme.tokens.accent
                            }
                            onClicked: root.setGroupExpanded(group.modelData.key, false)
                        }
                        PentadButton {
                            id: clearGroup
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 26
                            controlHeight: 26
                            iconSource: Qt.resolvedUrl("../../assets/icons/material/notifications/close-symbolic.svg")
                            iconSize: Metrics.panelIcon
                            accessibleName: root.services.text("Clear ") + group.modelData.app
                            background: Rectangle {
                                radius: Math.min(width, height) / 2
                                color: clearGroup.down || clearGroup.hovered ? Theme.tokens.layerHover : Theme.tokens.layerWell
                                border.width: clearGroup.activeFocus ? Metrics.focusRing : 0
                                border.color: Theme.tokens.accent
                            }
                            onClicked: root.services.notifications.clearGroup(group.modelData.key)
                        }
                    }
                    Repeater {
                        id: cards
                        model: group.expanded ? group.modelData.records : group.modelData.records.slice(0, 1)
                        delegate: NotificationCard {
                            required property var modelData
                            services: root.services
                            record: modelData
                            readerAvailable: true
                            primaryLookupEnabled: root.presented && !root.readerRecord
                            onFullTextRequested: function(origin) { root.openReader(modelData.key, origin); }
                            outputId: root.outputId
                            now: root.now
                            expanded: root.expandedCards[modelData.key] === true
                            groupCount: group.stacked && !group.expanded ? group.modelData.records.length : 1
                            groupUnread: group.modelData.unread
                            groupKey: group.stacked && !group.expanded ? group.modelData.key : ""
                            stackPreview: group.folded && root.stackList ? group.modelData.records.slice(1, 3) : []
                            onGroupExpandRequested: root.setGroupExpanded(group.modelData.key, true)
                            objectName: "notification-card-" + modelData.key
                            onExpandedChangedByUser: function(value) { root.setCardExpanded(modelData.key, value); }
                            onActivated: if (root.services.popups) root.services.popups.closeSurface("right", root.outputId)
                        }
                    }
                }
            }
            Column {
                // Optional saved-history placeholder. In a tight panel the service warning is enough.
                x: (parent.width - width) / 2
                y: (Metrics.controlLarge * 2 - height) / 2
                width: Math.max(0, parent.width - 20)
                spacing: Metrics.space2
                visible: root.groups.length === 0 && root.height >= root.preferredHeight
                PentadIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    source: Qt.resolvedUrl("../../assets/icons/material/notifications/notifications-symbolic.svg")
                    pixelSize: Metrics.statusIcon
                    color: Theme.tokens.textFaint
                    Accessible.ignored: true
                }
                PentadText {
                    width: parent.width
                    text: root.services.text("No saved notifications")
                    role: "caption"
                    color: Theme.tokens.textMuted
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }
    }

    // Reading does not make the history row taller or lose the list's position. The reader and
    // its text are destroyed immediately on Back, privacy mode, removal, or closing this panel.
    Loader {
        anchors.fill: parent
        active: !!root.readerRecord
        onLoaded: if (root.presented) item.forceActiveFocus(Qt.OtherFocusReason)
        sourceComponent: NotificationReader {
            services: root.services
            record: root.readerRecord || ({})
            onClosed: root.closeReader(true)
        }
    }

}
