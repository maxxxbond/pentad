pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/activity-feed.mjs' as Feed
import '../../logic/assistant-conversation.mjs' as Talk

// The Activity feed: everything done from the left panel, read like a chat with the newest at the bottom. Tool runs (from a button,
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
    readonly property var chat: Feed.chatOrder(rows)
    readonly property alias list: feedList
    signal openThread(string id)

    function t(source, args) {
        if (services && typeof services.text === 'function')
            return services.text(source, args);
        return String(source).replace(/\{(\w+)\}/g, (match, key) => args && args[key] !== undefined ? String(args[key]) : match);
    }
    function plural(count, one, other) {
        if (services && typeof services.plural === 'function')
            return services.plural(count, one, other);
        return (count === 1 ? one : other).replace('{count}', String(count));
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
        // Newest at the bottom, next to the field, as in a chat.
        verticalLayoutDirection: ListView.BottomToTop
        // A count, not the rows: the clock refreshes the rows every second while a change counts
        // down, and a new array would throw the list back to its newest row each time. Rows
        // update in place; only a new or removed row moves the list.
        model: root.chat.length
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
            required property int index
            readonly property var modelData: root.chat[index] || ({})
            width: feedList.width
            sourceComponent: modelData.kind === 'day' ? dayRow : modelData.kind === 'job' ? jobRow : modelData.kind === 'change' ? changeRow : threadRow
            Component {
                id: dayRow
                // A day starts in the middle, as in a chat.
                Item {
                    height: Metrics.controlSmall
                    PentadText {
                        anchors.horizontalCenter: parent.horizontalCenter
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
                    height: Math.max(56, changeWords.implicitHeight + 2 * Metrics.space3)
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [row.label, row.undone ? root.t('Undone') : row.detail].join(', ')
                    Well {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: 'tools/tune'
                        ink: change.row.undone ? Theme.tokens.textMuted : Theme.tokens.textStrong
                    }
                    Column {
                        id: changeWords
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
                            wrapMode: Text.Wrap
                        }
                        PentadText {
                            width: parent.width
                            text: (change.row.undone ? root.t('Undone') : change.row.detail) + (change.row.place ? ' · ' + change.row.place : '')
                            role: 'caption'
                            color: Theme.tokens.textMuted
                            wrapMode: Text.Wrap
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
                // A chat as a chat: the person's latest words in a bubble on the right, the answer
                // under it as plain text, the question that waits with its buttons, and a line that
                // opens the whole chat.
                Column {
                    id: thread
                    readonly property var row: slot.modelData.thread
                    readonly property var pending: row.pending
                    readonly property bool asks: row.status === 'needs' && !!pending
                    readonly property bool working: row.status === 'working'
                    spacing: Metrics.space2
                    topPadding: Metrics.space1
                    bottomPadding: Metrics.space1
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [row.asked || row.title, row.reply].filter(Boolean).join(', ')
                    Item {
                        width: parent.width
                        height: bubble.height
                        visible: !!(thread.row.asked || thread.row.title)
                        Rectangle {
                            id: bubble
                            anchors.right: parent.right
                            width: Math.min(parent.width * 0.85, asked.implicitWidth + 2 * Metrics.space3)
                            height: asked.implicitHeight + 2 * Metrics.space2
                            radius: Metrics.radiusCard
                            color: Theme.tokens.surfaceOverlay
                            PentadText {
                                id: asked
                                x: Metrics.space3
                                y: Metrics.space2
                                width: Math.min(implicitWidth, thread.width * 0.85 - 2 * Metrics.space3)
                                text: thread.row.asked || thread.row.title
                                wrapMode: Text.Wrap
                                textFormat: Text.PlainText
                            }
                        }
                    }
                    PentadText {
                        width: parent.width
                        visible: text !== ''
                        leftPadding: Metrics.space2
                        rightPadding: Metrics.space4
                        text: thread.working ? root.t('Thinking…') : thread.row.reply
                        color: thread.working ? Theme.tokens.textMuted : Theme.tokens.text
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                    }
                    // The question that waits, as the same card the chat draws, answered here
                    // without opening the chat.
                    ActionCard {
                        readonly property bool held: !!thread.pending && thread.pending.kind === 'held'
                        width: parent.width
                        visible: thread.asks
                        symbol: held ? 'activity/timer' : 'shield'
                        wellFill: Qt.alpha(Theme.tokens.warning, 0.18)
                        ink: Theme.tokens.warning
                        title: !thread.pending ? '' : held ? root.t(thread.pending.label) : thread.pending.title
                        detail: !thread.pending ? '' : held ? Talk.shown(thread.pending.before, root.t) + ' → ' + Talk.shown(thread.pending.after, root.t) + ' · ' + root.t('back in {seconds} s', {
                            seconds: root.secondsLeft(thread.pending.until)
                        }) : thread.pending.detail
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
                    // The way into the whole chat, with its state.
                    AbstractButton {
                        id: open
                        objectName: 'activity-open-thread'
                        width: parent.width
                        height: Metrics.controlSmall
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
                            PentadIcon {
                                id: openGlyph
                                x: Metrics.space2
                                anchors.verticalCenter: parent.verticalCenter
                                source: root.icon('tools/chat-bubble')
                                pixelSize: Metrics.panelIcon
                                color: Theme.tokens.textMuted
                                Accessible.ignored: true
                            }
                            PentadText {
                                anchors {
                                    left: openGlyph.right
                                    leftMargin: Metrics.space2
                                    right: parent.right
                                    rightMargin: Metrics.space2
                                    verticalCenter: parent.verticalCenter
                                }
                                text: [thread.row.status === 'needs' ? root.t('Needs you') : thread.working ? root.t('Working') : root.t('Open chat'),
                                    thread.row.changes > 0 ? root.plural(thread.row.changes, '{count} change', '{count} changes') : ''].filter(Boolean).join(' · ')
                                role: 'caption'
                                font.weight: Font.Medium
                                color: thread.row.status === 'needs' ? Theme.tokens.warning : Theme.tokens.textMuted
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }
        }
    }
    // Older rows slide under the header through a fade, so a row cut by the scroll edge never reads as cut text.
    Rectangle {
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
        }
        height: Metrics.space5
        visible: feedList.contentHeight > feedList.height
        opacity: feedList.atYBeginning ? 0 : 1
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Theme.tokens.surfaceRaised
            }
            GradientStop {
                position: 1
                color: Qt.alpha(Theme.tokens.surfaceRaised, 0)
            }
        }
        Behavior on opacity {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation {
                duration: Motion.short
            }
        }
    }
}
