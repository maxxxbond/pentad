pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/activity-feed.mjs' as Feed
import '../../logic/assistant-conversation.mjs' as Talk
import '../../logic/file-tools.mjs' as Files
import '../../logic/jobs.mjs' as Jobs

// The journal of the left panel: everything done from it, the newest at the bottom next to the
// field. Routine folds into one line (logic/activity-feed.mjs journalRows): runs of the same tool,
// settings changed one after another, days gone by. What needs eyes stays whole: a job that works
// or stopped, a chat with its answer, and a question that waits with its buttons.
// One line is a mark, the words, and at the edge a fact and the time; the row's
// actions take the edge while the pointer is on it.
Item {
    id: root
    required property var services
    property string outputId: ''
    property real now: Date.now()
    // The centre line of the marks, and the line the words start on.
    readonly property int rail: Metrics.space5
    readonly property int textLine: Metrics.space6 + Metrics.space4
    readonly property int lineHeight: Metrics.controlMedium + 2
    readonly property var assistant: services.assistant || null
    readonly property var journal: services.changeJournal || null
    readonly property var jobs: services.jobs || null
    // 'all', or one of Feed.JOURNAL_FILTERS.
    property string filter: 'all'
    // Keys of the folds the person opened.
    property var openFolds: ({})
    readonly property var allRows: Feed.feedRows({
        jobs: services.jobs ? services.jobs.jobs : [],
        changes: services.config && services.config.documents ? services.config.documents.changes : null,
        // With the chat turned off its threads leave the journal too; they come back with it.
        threads: assistant && assistant.active ? assistant.threads : [],
        now: root.now,
        text: root.t,
        tr: services.i18n
    })
    readonly property var counts: Feed.filterCounts(allRows)
    readonly property var rows: Feed.journalRows(allRows, {
        open: root.openFolds,
        filter: root.filter,
        now: root.now,
        text: root.t,
        plural: root.plural
    })
    // Rows of every kind, whatever the filter hides: the sheet opens on the journal while there are any.
    readonly property int count: allRows.length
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
    function toggle(key) {
        const next = Object.assign({}, root.openFolds);
        if (next[key])
            delete next[key];
        else
            next[key] = true;
        root.openFolds = next;
    }
    function ago(at) {
        return Feed.shortAgo(root.now - at, root.t);
    }
    // The times and a held change's countdown only move while someone is looking.
    Timer {
        readonly property bool counting: root.allRows.some(row => row.kind === 'thread' && row.thread.pending && row.thread.pending.kind === 'held')
        interval: counting ? 1000 : 30000
        repeat: true
        running: root.visible && root.count > 0
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }

    component SmallButton: PentadButton {
        controlHeight: Metrics.controlSmall
        restFill: Theme.tokens.surfaceOverlay
    }
    component EdgeButton: PentadButton {
        property string symbol: ''
        controlHeight: Metrics.controlSmall
        width: Metrics.controlSmall
        restFill: Theme.tokens.surfaceOverlay
        iconSource: root.icon(symbol)
        iconSize: Metrics.panelIcon
        PentadToolTip {
            visible: parent.hovered
            text: parent.accessibleName
        }
    }
    // One line of the journal. `mark` is what stands before the words; `edge` holds the buttons that
    // take the place of the fact and the time while the pointer is on the row.
    component Line: Item {
        id: line
        property string title: ''
        property string fact: ''
        // What the fact started from ("5.9 MB →"), quieter than the fact it leads to.
        property string factLead: ''
        property color factColor: Theme.tokens.textMuted
        property real at: 0
        property bool dim: false
        property bool strong: false
        // Buttons that stay in sight (a way out of a stop) instead of showing with the pointer.
        property bool pinEdge: false
        // A second, quieter line under the words.
        property string note: ''
        property color noteColor: Theme.tokens.textMuted
        property alias mark: markSlot.data
        property alias edge: edgeRow.data
        readonly property bool hovered: lineHover.hovered
        readonly property string time: at > 0 ? root.ago(at) : ''
        // The fact stands at the edge while the words and it share one line; with a long name it
        // goes under the words, so a name never breaks to make room for it.
        readonly property bool factFits: fact === '' || note !== '' || titleWidth.advanceWidth + factWidth.advanceWidth + Metrics.space2 <= width - root.textLine - Metrics.space3
        readonly property string wholeFact: [factLead, fact].filter(Boolean).join(' ')
        readonly property string under: note !== '' ? note : factFits ? '' : [wholeFact, time].filter(Boolean).join(' · ')
        TextMetrics {
            id: titleWidth
            font: words.font
            text: line.title
        }
        TextMetrics {
            id: factWidth
            font: edgeWords.font
            text: [line.wholeFact, line.time].filter(Boolean).join(' · ')
        }
        readonly property bool acting: (hovered || pinEdge) && edgeRow.implicitWidth > 0
        signal tapped
        height: Math.max(root.lineHeight, words.y + words.implicitHeight + (noteWords.visible ? noteWords.implicitHeight + Metrics.space1 / 2 : 0) + Metrics.space2)
        HoverHandler {
            id: lineHover
            cursorShape: Qt.PointingHandCursor
        }
        Rectangle {
            anchors.fill: parent
            radius: Metrics.radiusMedium
            color: line.hovered ? Theme.tokens.layerHover : 'transparent'
        }
        Item {
            id: markSlot
            x: root.rail - width / 2
            y: (root.lineHeight - height) / 2
            width: Metrics.space5
            height: Metrics.space5
        }
        PentadText {
            id: words
            anchors {
                left: parent.left
                leftMargin: root.textLine
                right: trailing.left
                rightMargin: Metrics.space2
            }
            y: (root.lineHeight - firstLine.height) / 2
            text: line.title
            color: line.dim ? Theme.tokens.textMuted : Theme.tokens.text
            font.weight: line.strong ? Font.Medium : Font.Normal
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            textFormat: Text.PlainText
            TextMetrics {
                id: firstLine
                font: words.font
                text: 'Ag'
            }
        }
        PentadText {
            id: noteWords
            visible: line.under !== ''
            anchors {
                left: words.left
                right: parent.right
                rightMargin: Metrics.space3
                top: words.bottom
                topMargin: Metrics.space1 / 2
            }
            text: line.under
            role: 'caption'
            // A fact that went under the words keeps its colour when it stands alone.
            color: line.note !== '' ? line.noteColor : line.factLead === '' && line.time === '' ? line.factColor : Theme.tokens.textMuted
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            textFormat: Text.PlainText
        }
        TapHandler {
            onTapped: line.tapped()
        }
        Item {
            id: trailing
            anchors {
                right: parent.right
                rightMargin: Metrics.space3
            }
            // The words keep their room when the buttons come: nothing in the row moves.
            width: line.pinEdge ? edgeRow.implicitWidth : edgeWords.implicitWidth
            height: root.lineHeight
            Row {
                id: edgeWords
                readonly property font font: edgeTime.font
                visible: !line.acting
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space1
                PentadText {
                    visible: line.factFits && line.factLead !== ''
                    text: line.factLead
                    role: 'caption'
                    color: Theme.tokens.textMuted
                    textFormat: Text.PlainText
                }
                PentadText {
                    visible: line.factFits && line.fact !== ''
                    text: line.fact
                    role: 'caption'
                    font.weight: line.factLead !== '' ? Font.Medium : Font.Normal
                    color: line.factColor
                    textFormat: Text.PlainText
                }
                PentadText {
                    id: edgeTime
                    visible: line.factFits && line.time !== ''
                    text: line.fact !== '' ? '· ' + line.time : line.time
                    role: 'caption'
                    color: Theme.tokens.textMuted
                    textFormat: Text.PlainText
                }
            }
            // The buttons stand on the row's own fill; the words under them fade out instead of
            // being cut.
            Rectangle {
                id: edgeBack
                readonly property color fill: Qt.tint(Theme.tokens.surfaceRaised, Theme.tokens.layerHover)
                visible: line.acting && !line.pinEdge
                anchors {
                    fill: edgeRow
                    rightMargin: -Metrics.space1
                }
                color: fill
            }
            Rectangle {
                visible: edgeBack.visible
                anchors {
                    right: edgeBack.left
                    top: edgeBack.top
                    bottom: edgeBack.bottom
                }
                width: Metrics.space5
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop {
                        position: 0
                        color: Qt.alpha(edgeBack.fill, 0)
                    }
                    GradientStop {
                        position: 1
                        color: edgeBack.fill
                    }
                }
            }
            Row {
                id: edgeRow
                visible: line.acting
                anchors {
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                }
                spacing: Metrics.space1
            }
        }
    }
    component Glyph: PentadIcon {
        property string symbol: ''
        anchors.centerIn: parent
        source: symbol ? root.icon(symbol) : ''
        pixelSize: Metrics.panelIcon
        color: Theme.tokens.textMuted
        Accessible.ignored: true
    }
    // A row's mark: a small well in the colour of what the row says (ready, waits for you,
    // stopped, changed), with a glyph or a count in it. One shape for every mark, the file's
    // picture included.
    component Mark: Rectangle {
        id: markWell
        property color tone: Theme.tokens.textMuted
        property bool toned: true
        property string symbol: ''
        property string label: ''
        anchors.fill: parent
        radius: Metrics.radiusSmall
        color: toned ? Qt.alpha(tone, 0.16) : Theme.tokens.layerWell
        Glyph {
            visible: markWell.label === ''
            symbol: markWell.symbol
            color: markWell.tone
        }
        PentadText {
            visible: markWell.label !== ''
            anchors.centerIn: parent
            text: markWell.label
            role: 'caption'
            font.weight: Font.DemiBold
            color: markWell.tone
        }
    }

    ListView {
        id: feedList
        objectName: 'sidebar-activity-feed'
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // Newest at the bottom, next to the field.
        verticalLayoutDirection: ListView.BottomToTop
        // A count, not the rows: the clock refreshes the rows every second while a change counts
        // down, and a new array would throw the list back to its newest row each time. Rows
        // update in place; only a new or removed row moves the list.
        model: root.chat.length
        // Stays on the newest row while it is in view, as a chat does when an answer grows.
        property bool atNewest: true
        onMovementEnded: atNewest = atYEnd
        onContentHeightChanged: {
            if (atNewest)
                Qt.callLater(positionViewAtBeginning);
        }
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
            sourceComponent: modelData.kind === 'day' ? dayRow : modelData.kind === 'fold' ? foldRow : modelData.kind === 'change' ? changeRow : modelData.kind === 'thread' ? threadRow : modelData.job && modelData.job.state === 'done' ? doneRow : modelData.job && !Jobs.isActive(modelData.job) ? stoppedRow : jobRow
            Component {
                id: dayRow
                // A day's heading on the text line. A day gone by holds its routine behind the
                // heading: the count says how much, a click unfolds it.
                Item {
                    id: day
                    readonly property var row: slot.modelData
                    readonly property bool folded: row.folded === true
                    height: Metrics.controlMedium
                    Accessible.role: day.folded ? Accessible.Button : Accessible.Heading
                    Accessible.name: dayWords.text
                    HoverHandler {
                        id: dayHover
                        enabled: day.folded
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        enabled: day.folded
                        onTapped: root.toggle(day.row.key)
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Metrics.radiusMedium
                        color: dayHover.hovered ? Theme.tokens.layerHover : 'transparent'
                    }
                    Item {
                        visible: day.folded
                        x: root.rail - width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: Metrics.space5
                        height: Metrics.space5
                        PentadChevron {
                            objectName: 'activity-day-fold'
                            anchors.centerIn: parent
                            direction: day.row.open ? 'down' : 'right'
                            engaged: dayHover.hovered
                        }
                    }
                    PentadText {
                        id: dayWords
                        x: root.textLine
                        anchors.verticalCenter: parent.verticalCenter
                        text: day.folded ? day.row.label + ' · ' + day.row.count : day.row.label
                        role: 'caption'
                        font.weight: Font.Medium
                        // What goes on now is the one heading in colour.
                        color: day.row.key === 'day:now' ? Theme.tokens.accent : Theme.tokens.textMuted
                    }
                    // A hairline carries the heading to the edge: the days read as sections.
                    Rectangle {
                        anchors {
                            left: dayWords.right
                            leftMargin: Metrics.space2
                            right: parent.right
                            rightMargin: Metrics.space3
                            verticalCenter: parent.verticalCenter
                        }
                        height: 1
                        color: Theme.tokens.layerTrack
                    }
                }
            }
            Component {
                id: foldRow
                Line {
                    id: fold
                    readonly property var row: slot.modelData
                    objectName: 'activity-fold'
                    title: row.title
                    at: row.at
                    Accessible.role: Accessible.Button
                    Accessible.name: row.title
                    onTapped: root.toggle(row.key)
                    // How many rows wait behind this one, in the colour of their kind.
                    mark: Mark {
                        label: String(fold.row.count)
                        tone: fold.row.of === 'job' ? Theme.tokens.success : Theme.tokens.accent
                    }
                    edge: Item {
                        implicitWidth: Metrics.controlSmall
                        implicitHeight: Metrics.controlSmall
                        PentadChevron {
                            anchors.centerIn: parent
                            direction: fold.row.open ? 'down' : 'right'
                            engaged: true
                        }
                    }
                }
            }
            Component {
                id: changeRow
                Line {
                    id: change
                    readonly property var row: slot.modelData
                    title: row.more > 0 ? root.t('{label} and {count} more', {
                        label: row.label,
                        count: row.more
                    }) : row.label
                    readonly property var parts: Feed.factParts(row.detail)
                    factLead: row.undone ? '' : parts.lead
                    fact: row.undone ? root.t('Undone') : parts.fact
                    factColor: row.undone ? Theme.tokens.textMuted : Theme.tokens.text
                    at: row.at
                    dim: row.undone
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [title, row.undone ? fact : row.detail, row.place].filter(Boolean).join(', ')
                    mark: Mark {
                        symbol: 'tools/tune'
                        tone: change.row.undone ? Theme.tokens.textMuted : Theme.tokens.accent
                        toned: !change.row.undone
                    }
                    edge: SmallButton {
                        objectName: 'activity-undo-change'
                        visible: change.row.undoable && !!root.journal
                        enabled: !!root.journal && !root.journal.undoPending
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
                id: doneRow
                // A finished run in one line: the file it made, what changed and when. The row
                // opens the file and drags it out; its buttons show in the place of the time.
                Line {
                    id: done
                    readonly property var job: slot.modelData.job
                    readonly property var view: Jobs.jobPresentation(job, [], root.now, root.t, root.plural) || ({})
                    readonly property var shown: job.outputs.length ? job.outputs[0] : job.inputs[0] || null
                    readonly property bool hasFiles: job.outputs.length > 0
                    title: view.title || ''
                    readonly property var parts: Feed.factParts(job.text ? root.t('Copied') : Jobs.jobFacts(job, root.plural))
                    factLead: parts.lead
                    fact: parts.fact
                    // What a run saved or made is its result: the one fact in the colour of success.
                    factColor: parts.lead !== '' || job.text ? Theme.tokens.success : Theme.tokens.textMuted
                    at: job.finishedAt
                    pinEdge: stashButton.feedbackActive
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [view.title, view.state, view.detail].filter(Boolean).join(', ')
                    mark: Rectangle {
                        anchors.fill: parent
                        radius: Metrics.radiusSmall
                        color: Theme.tokens.layerWell
                        FileThumb {
                            anchors.fill: parent
                            visible: !!done.shown
                            services: root.services
                            uri: done.shown ? done.shown.uri : ''
                            mimeType: done.shown ? done.shown.mimeType || '' : ''
                            kind: done.shown ? done.shown.kind || 'file' : 'file'
                            iconSize: Metrics.panelIcon
                            radius: Metrics.radiusSmall
                        }
                    }
                    FileDragSource {
                        z: -1
                        enabled: done.hasFiles
                        services: root.services
                        uris: done.hasFiles ? done.job.outputs.map(item => item.uri) : []
                        onActivated: Qt.openUrlExternally(done.job.outputs[0].uri)
                    }
                    edge: [
                        KeepInStashButton {
                            id: stashButton
                            objectName: 'activity-keep-in-stash'
                            visible: done.hasFiles && !!root.services.shelf
                            services: root.services
                            uris: done.hasFiles ? done.job.outputs.map(item => item.uri) : []
                        },
                        EdgeButton {
                            objectName: 'activity-show'
                            visible: done.hasFiles || !!done.job.text
                            symbol: done.job.text ? 'screenshot/content-copy' : 'tools/folder-open'
                            accessibleName: done.job.text ? root.t('Copy') : root.t('Show in folder')
                            onClicked: done.job.text ? root.jobs.copyText(done.job.text) : Qt.openUrlExternally(Files.parentUri(done.job.outputs[0].uri))
                        },
                        EdgeButton {
                            objectName: 'activity-remove'
                            symbol: 'close'
                            accessibleName: root.t('Remove from the list')
                            onClicked: root.jobs.remove(done.job.id)
                        }
                    ]
                }
            }
            Component {
                id: stoppedRow
                // A run that stopped never folds: what it was, why it stopped, and the way to try again.
                Line {
                    id: stop
                    readonly property var job: slot.modelData.job
                    readonly property var view: Jobs.jobPresentation(job, [], root.now, root.t, root.plural) || ({})
                    readonly property bool failed: view.tone === 'error'
                    title: view.title || ''
                    note: [view.state, view.detail].filter(Boolean).join(' · ')
                    noteColor: failed ? Theme.tokens.error : Theme.tokens.textMuted
                    pinEdge: true
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [view.title, view.state, view.detail].filter(Boolean).join(', ')
                    mark: Mark {
                        symbol: stop.failed ? 'activity/error' : 'activity/stop-circle'
                        tone: stop.failed ? Theme.tokens.error : Theme.tokens.textMuted
                        toned: stop.failed
                    }
                    edge: [
                        EdgeButton {
                            objectName: 'activity-retry'
                            symbol: 'activity/replay'
                            accessibleName: root.t('Try again')
                            onClicked: root.jobs.retry(stop.job.id)
                        },
                        EdgeButton {
                            objectName: 'activity-remove'
                            visible: stop.hovered
                            symbol: 'close'
                            accessibleName: root.t('Remove from the list')
                            onClicked: root.jobs.remove(stop.job.id)
                        }
                    ]
                }
            }
            Component {
                id: jobRow
                // A run that works or waits: the ring fills as it goes, the way to cancel stays in sight.
                Line {
                    id: live
                    readonly property var job: slot.modelData.job
                    readonly property var progress: root.jobs && root.jobs.progress ? root.jobs.progress[job.id] : undefined
                    readonly property var view: Jobs.jobPresentation(job, root.jobs ? root.jobs.jobs : [], root.now, root.t, root.plural, progress) || ({})
                    readonly property bool running: job.state === 'running'
                    title: view.title || ''
                    note: [view.state, view.detail].filter(Boolean).join(' · ')
                    noteColor: running ? Theme.tokens.accent : Theme.tokens.textMuted
                    pinEdge: true
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [view.title, view.state, view.detail].filter(Boolean).join(', ')
                    mark: [
                        Mark {
                            visible: !live.running
                            symbol: 'tools/schedule'
                            toned: false
                        },
                        PentadProgressRing {
                            anchors.centerIn: parent
                            visible: live.running
                            running: visible
                            progress: typeof live.progress === 'number' ? live.progress : -1
                        }
                    ]
                    edge: EdgeButton {
                        objectName: 'activity-cancel'
                        symbol: 'close'
                        accessibleName: root.t('Cancel')
                        onClicked: root.jobs.cancel(live.job.id)
                    }
                }
            }
            Component {
                id: threadRow
                // A chat as one entry: a status mark, what was asked, the answer under it. The steps
                // live inside the chat; a question that waits shows here with its buttons.
                Item {
                    id: thread
                    readonly property var row: slot.modelData.thread || ({})
                    readonly property var pending: row.pending
                    readonly property bool asks: row.status === 'needs' && !!pending
                    readonly property bool working: row.status === 'working'
                    readonly property int steps: row.changes && row.changes.length ? row.changes.length : 0
                    readonly property color tone: asks ? Theme.tokens.warning : working ? Theme.tokens.accent : Theme.tokens.success
                    height: card.height + Metrics.space2
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [row.asked || row.title, row.reply].filter(Boolean).join(', ')
                    // A chat is the one thing in the journal that stands on a card: what was said
                    // and answered reads first, the lines around it second.
                    ContinuousSurface {
                        anchors.fill: card
                        fill: Theme.tokens.layerWash
                        extent: Metrics.radiusCard
                    }
                    Column {
                        id: card
                        y: Metrics.space1
                        width: parent.width
                        bottomPadding: thread.asks ? 0 : Metrics.space1
                        Line {
                            id: head
                            objectName: 'activity-open-thread'
                            width: parent.width
                            title: thread.row.asked || thread.row.title
                            strong: true
                            at: thread.working || thread.asks ? 0 : thread.row.at
                            fact: thread.asks ? root.t('Needs you') : thread.working ? root.t('Thinking…') : thread.steps > 0 ? root.plural(thread.steps, '{count} change', '{count} changes') : ''
                            factColor: thread.asks || thread.working ? thread.tone : Theme.tokens.textMuted
                            onTapped: root.openThread(thread.row.id)
                            mark: [
                                Mark {
                                    visible: !thread.working
                                    symbol: thread.asks ? 'activity/radio-button-checked' : 'activity/check-circle'
                                    tone: thread.tone
                                },
                                PentadProgressRing {
                                    anchors.centerIn: parent
                                    visible: thread.working
                                    running: visible
                                }
                            ]
                            edge: EdgeButton {
                                symbol: 'window/arrow-forward'
                                accessibleName: root.t('Open chat')
                                onClicked: root.openThread(thread.row.id)
                            }
                        }
                        PentadText {
                            width: parent.width
                            visible: text !== ''
                            leftPadding: root.textLine
                            rightPadding: Metrics.space3
                            bottomPadding: Metrics.space2
                            text: thread.working ? '' : thread.row.reply
                            color: Theme.tokens.text
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            TapHandler {
                                cursorShape: Qt.PointingHandCursor
                                onTapped: root.openThread(thread.row.id)
                            }
                        }
                        // The question that waits, as the card the chat draws, answered here
                        // without opening the chat.
                        ActionCard {
                            id: pendingCard
                            readonly property bool held: !!thread.pending && thread.pending.kind === 'held'
                            width: parent.width
                            visible: thread.asks
                            flat: true
                            symbol: held ? 'activity/timer' : 'shield'
                            wellFill: Qt.alpha(Theme.tokens.warning, 0.18)
                            ink: Theme.tokens.warning
                            title: !thread.pending ? '' : held ? root.t(thread.pending.label) : thread.pending.title
                            detail: !thread.pending ? '' : held ? Talk.shown(thread.pending.before, root.t) + ' → ' + Talk.shown(thread.pending.after, root.t) + ' · ' + root.t('back in {seconds} s', {
                                seconds: root.secondsLeft(thread.pending.until)
                            }) : thread.pending.detail
                            SmallButton {
                                objectName: 'activity-thread-decline'
                                enabled: !pendingCard.held || !!root.journal && !root.journal.undoPending
                                text: thread.pending && thread.pending.kind === 'held' ? root.t('Undo') : root.t('Not now')
                                onClicked: thread.pending.kind === 'held' ? root.assistant.undoCard(thread.row.id, thread.pending.cardId) : root.assistant.decline(thread.row.id, thread.pending.cardId)
                            }
                            PentadButton {
                                objectName: 'activity-thread-confirm'
                                controlHeight: Metrics.controlSmall
                                variant: 'primary'
                                text: thread.pending && thread.pending.kind === 'held' ? root.t('Keep') : Talk.confirmVerb(thread.pending ? thread.pending.action : null, root.t)
                                accessibleName: thread.pending && thread.pending.kind === 'confirm' ? thread.pending.title : text
                                onClicked: thread.pending.kind === 'held' ? root.assistant.keepCard(thread.row.id, thread.pending.cardId) : root.assistant.confirm(thread.row.id, thread.pending.cardId, root.outputId)
                            }
                        }
                    }
                }
            }
        }
    }
    PentadText {
        visible: root.count > 0 && root.rows.length === 0
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            bottomMargin: Metrics.space6
        }
        horizontalAlignment: Text.AlignHCenter
        text: root.t('Nothing like that here')
        color: Theme.tokens.textMuted
    }
    // Older rows slide under the sheet's top through a fade, so a row cut by the scroll edge never reads as cut text.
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
