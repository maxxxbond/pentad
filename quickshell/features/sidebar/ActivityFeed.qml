pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/activity-feed.mjs' as Feed
import '../../logic/assistant-conversation.mjs' as Talk

// The Activity feed: everything done from the left panel, newest first. Tool runs (from a button,
// a drop or the assistant), settings changes with their Undo, and one row per assistant thread.
// A thread that waits for a click carries its buttons on the row, so the person can answer
// without opening it. The rows come from logic/activity-feed.mjs.
Item {
    id: root
    required property var services
    property real now: Date.now()
    // Titles start on the catalog's text line, past the 32 px well.
    readonly property int textLine: Metrics.space6 + Metrics.space4
    readonly property var assistant: services.assistant || null
    readonly property var journal: services.changeJournal || null
    readonly property var rows: Feed.feedRows({
        jobs: services.jobs ? services.jobs.jobs : [],
        changes: services.config && services.config.documents ? services.config.documents.changes : null,
        threads: assistant ? assistant.threads : [],
        now: root.now,
        text: root.t,
        tr: services.i18n
    })
    readonly property int count: rows.length
    readonly property alias list: feedList
    signal openThread(string id)

    function t(source, args) {
        if (services && typeof services.text === 'function')
            return services.text(source, args);
        return String(source).replace(/\{(\w+)\}/g, (match, key) => args && args[key] !== undefined ? String(args[key]) : match);
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    function secondsLeft(until) {
        return Math.max(0, Math.ceil((until - root.now) / 1000));
    }

    // "2 min ago" and a held change's countdown only move while someone is looking.
    Timer {
        readonly property bool counting: root.rows.some(row => row.kind === 'thread' && row.thread.pending && row.thread.pending.kind === 'held')
        interval: counting ? 1000 : 30000
        repeat: true
        running: root.visible && root.count > 0
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }

    component Well: Rectangle {
        property string symbol: ''
        property color ink: Theme.tokens.textStrong
        x: Metrics.space2
        width: 32
        height: 32
        radius: Metrics.radiusMedium
        color: Theme.tokens.layerWell
        PentadIcon {
            anchors.centerIn: parent
            source: parent.symbol ? root.icon(parent.symbol) : ''
            pixelSize: Metrics.statusIcon
            color: parent.ink
            Accessible.ignored: true
        }
    }
    component SmallButton: PentadButton {
        controlHeight: Metrics.controlSmall
        restFill: Theme.tokens.surfaceOverlay
    }

    ListView {
        id: feedList
        objectName: 'sidebar-activity-feed'
        anchors.fill: parent
        clip: true
        spacing: Metrics.space1
        boundsBehavior: Flickable.StopAtBounds
        model: root.rows
        ScrollBar.vertical: ScrollBar {
            id: feedBar
            policy: ScrollBar.AsNeeded
            implicitWidth: 8
            contentItem: Rectangle {
                implicitWidth: 4
                implicitHeight: 36
                radius: Metrics.radiusPill
                color: feedBar.pressed ? Theme.tokens.accent : feedBar.hovered ? Theme.tokens.textFaint : Theme.tokens.layerHandle
                opacity: feedBar.active ? 1 : 0
                Behavior on opacity {
                    enabled: !Theme.tokens.reducedMotion
                    NumberAnimation {
                        duration: Motion.short
                    }
                }
            }
        }
        delegate: Loader {
            id: slot
            required property var modelData
            width: feedList.width
            sourceComponent: modelData.kind === 'day' ? dayRow : modelData.kind === 'job' ? jobRow : modelData.kind === 'change' ? changeRow : threadRow
            Component {
                id: dayRow
                Item {
                    height: 28
                    PentadText {
                        x: 14
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Metrics.space1
                        text: slot.modelData.label
                        role: 'caption'
                        font.weight: Font.Medium
                        color: Theme.tokens.textMuted
                        Accessible.role: Accessible.Heading
                    }
                }
            }
            Component {
                id: jobRow
                JobRow {
                    services: root.services
                    modelData: slot.modelData.job
                    now: root.now
                }
            }
            Component {
                id: changeRow
                Item {
                    id: change
                    readonly property var row: slot.modelData
                    height: 56
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [row.label, row.undone ? root.t('Undone') : row.detail].join(', ')
                    Well {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: 'tools/tune'
                        ink: change.row.undone ? Theme.tokens.textMuted : Theme.tokens.textStrong
                    }
                    Column {
                        anchors {
                            left: parent.left
                            leftMargin: root.textLine
                            right: undo.left
                            rightMargin: Metrics.space2
                            verticalCenter: parent.verticalCenter
                        }
                        spacing: Metrics.space1 / 2
                        PentadText {
                            width: parent.width
                            text: change.row.more > 0 ? root.t('{label} and {count} more', {
                                label: change.row.label,
                                count: change.row.more
                            }) : change.row.label
                            color: change.row.undone ? Theme.tokens.textMuted : Theme.tokens.text
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }
                        PentadText {
                            width: parent.width
                            text: (change.row.undone ? root.t('Undone') : change.row.detail) + (change.row.place ? ' · ' + change.row.place : '')
                            role: 'caption'
                            color: Theme.tokens.textMuted
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }
                    }
                    SmallButton {
                        id: undo
                        objectName: 'activity-undo-change'
                        visible: change.row.undoable && !!root.journal
                        anchors {
                            right: parent.right
                            rightMargin: Metrics.space3
                            verticalCenter: parent.verticalCenter
                        }
                        width: visible ? implicitWidth : 0
                        text: root.t('Undo')
                        accessibleName: root.t('Undo {label}', {
                            label: change.row.label
                        })
                        onClicked: root.journal.undo([change.row.entry.id], 'feed:' + change.row.entry.id)
                    }
                }
            }
            Component {
                id: threadRow
                Item {
                    id: thread
                    readonly property var row: slot.modelData.thread
                    readonly property var pending: row.pending
                    readonly property bool asks: row.status === 'needs' && !!pending
                    height: 56 + (asks ? Metrics.controlSmall + Metrics.space2 : 0)
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [row.title, statusLabel.text, row.summary].filter(Boolean).join(', ')
                    AbstractButton {
                        id: open
                        objectName: 'activity-open-thread'
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                        }
                        height: 56
                        hoverEnabled: true
                        padding: 0
                        horizontalPadding: 0
                        Accessible.name: root.t('Open {title}', {
                            title: thread.row.title
                        })
                        onClicked: root.openThread(thread.row.id)
                        background: ContinuousSurface {
                            fill: open.down ? Theme.tokens.layerPressed : open.hovered || open.visualFocus ? Theme.tokens.layerHover : 'transparent'
                            extent: Metrics.radiusMedium
                        }
                        contentItem: Item {
                            Well {
                                anchors.verticalCenter: parent.verticalCenter
                                symbol: 'tools/chat-bubble'
                            }
                            Column {
                                anchors {
                                    left: parent.left
                                    leftMargin: root.textLine
                                    right: statusLabel.left
                                    rightMargin: Metrics.space2
                                    verticalCenter: parent.verticalCenter
                                }
                                spacing: Metrics.space1 / 2
                                PentadText {
                                    width: parent.width
                                    text: thread.row.title
                                    font.weight: Font.Medium
                                    wrapMode: Text.NoWrap
                                    elide: Text.ElideRight
                                }
                                PentadText {
                                    width: parent.width
                                    visible: text !== ''
                                    // The seconds come first, so a narrow panel cuts the label and not the countdown.
                                    text: thread.row.status === 'working' ? root.t('Thinking…') : thread.pending && thread.pending.kind === 'held' ? root.t('Goes back in {seconds} s: {label}', {
                                        label: thread.pending.label,
                                        seconds: root.secondsLeft(thread.pending.until)
                                    }) : thread.pending ? thread.pending.title : thread.row.summary
                                    role: 'caption'
                                    color: Theme.tokens.textMuted
                                    wrapMode: Text.NoWrap
                                    elide: Text.ElideRight
                                }
                            }
                            PentadText {
                                id: statusLabel
                                anchors {
                                    right: parent.right
                                    rightMargin: Metrics.space3
                                    verticalCenter: parent.verticalCenter
                                }
                                // A thread that asks says so beside its buttons; the title keeps the width.
                                text: thread.row.status === 'needs' && !thread.asks ? root.t('Needs you') : thread.row.status === 'working' ? root.t('Working') : ''
                                role: 'caption'
                                font.weight: Font.Medium
                                color: thread.row.status === 'needs' ? Theme.tokens.warning : Theme.tokens.textMuted
                            }
                        }
                    }
                    // The question of the thread, answered from the feed.
                    PentadText {
                        visible: thread.asks
                        x: root.textLine
                        anchors.verticalCenter: answers.verticalCenter
                        text: root.t('Needs you')
                        role: 'caption'
                        font.weight: Font.Medium
                        color: Theme.tokens.warning
                    }
                    Row {
                        id: answers
                        visible: thread.asks
                        anchors {
                            right: parent.right
                            rightMargin: Metrics.space3
                            top: open.bottom
                        }
                        spacing: Metrics.space2
                        SmallButton {
                            objectName: 'activity-thread-decline'
                            text: thread.pending && thread.pending.kind === 'held' ? root.t('Undo') : root.t('Not now')
                            onClicked: thread.pending.kind === 'held' ? root.assistant.undoCard(thread.row.id, thread.pending.cardId) : root.assistant.decline(thread.row.id, thread.pending.cardId)
                        }
                        PentadButton {
                            objectName: 'activity-thread-confirm'
                            controlHeight: Metrics.controlSmall
                            variant: 'primary'
                            text: thread.pending && thread.pending.kind === 'held' ? root.t('Keep') : Talk.confirmVerb(thread.pending ? thread.pending.action : null, root.t)
                            accessibleName: thread.pending && thread.pending.kind === 'confirm' ? thread.pending.title : text
                            onClicked: thread.pending.kind === 'held' ? root.assistant.keepCard(thread.row.id, thread.pending.cardId) : root.assistant.confirm(thread.row.id, thread.pending.cardId)
                        }
                    }
                }
            }
        }
    }
}
