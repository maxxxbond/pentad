pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/activity-feed.mjs' as Feed
import '../../logic/chat-timeline.mjs' as Timeline
import '../../logic/file-tools.mjs' as Files
import '../../logic/jobs.mjs' as Jobs
import '../../logic/result-text.mjs' as ResultText
import '../../logic/quick-look.mjs' as Preview

// Overview, not a transcript: current work first, then the latest journal entries. Routine folds
// into one line; a thread shows its own action rather than repeating the assistant's reply.
Item {
    id: root
    required property var services
    property string outputId: ''
    property real now: Date.now()
    // The centre line of the marks, and the line the words start on.
    readonly property int rail: Metrics.space5 - 1
    readonly property int textLine: Metrics.space6 + Metrics.space4 + 1
    readonly property int lineHeight: Metrics.controlMedium + 2
    readonly property var assistant: services.assistant || null
    readonly property var journal: services.changeJournal || null
    readonly property var jobs: services.jobs || null
    readonly property var documents: services.config ? services.config.documents : null
    // 'all', or one of Feed.JOURNAL_FILTERS.
    property string filter: 'all'
    property string category: 'all'
    property string query: ''
    property var review: null
    property string pendingSession: ''
    property string pendingToken: ''
    property string noticeSession: ''
    property string sessionNotice: ''
    property int requestSerial: 0
    function offerJobResult(id) {
        const job = root.jobs?.find?.(id);
        const workspace = root.services.toolWorkspace;
        if (!job || !workspace || !root.services.plugins || root.services.preview || root.services.safeMode) return false;
        return workspace.offerResult(Files.jobHandoffItems(job), root.services.plugins.catalog,
            root.services.plugins.revision, root.outputId, '');
    }
    function dismissReview() { review = null; }
    function resultMessage(reason) {
        if (reason === 'busy') return t('A settings save is still running. Try again.');
        if (['conflict','changed','stale','membership','revision'].includes(reason)) return t('Settings changed since this session. Nothing else was restored.');
        return t('This session cannot be restored safely.');
    }
    function reviewSession(group) {
        if (pendingSession || !journal || !journal.active || typeof journal.sessionPreview !== 'function') return;
        const receipt = journal.sessionPreview(group.members.map(m => m.entry.id), group.sessionId);
        noticeSession = group.sessionId;
        sessionNotice = receipt && receipt.ok ? '' : resultMessage(receipt?.reason);
        review = receipt && receipt.ok ? receipt : null;
    }
    function restoreSession(group) {
        const receipt = review;
        if (!receipt || !receipt.ok || receipt.sessionId !== group.sessionId || pendingSession || !journal || typeof journal.undoSession !== 'function') return;
        // Submit precisely what the user inspected; never regenerate a fresh receipt here.
        pendingSession = group.sessionId;
        pendingToken = 'chat-session:' + group.sessionId + ':' + now + ':' + (++requestSerial);
        noticeSession = pendingSession; sessionNotice = ''; review = null;
        journal.undoSession(receipt, pendingToken);
    }
    Connections {
        target: root.journal
        ignoreUnknownSignals: true
        function onUndoFinished(token, result) {
            if (!root.pendingToken || token !== root.pendingToken) return;
            root.noticeSession = root.pendingSession; root.pendingSession = ''; root.pendingToken = '';
            const count = result?.undone?.length || 0;
            root.sessionNotice = result?.ok ? root.t('Session restored')
                : result?.reason === 'journal-io' ? root.t('Values restored: {count}. History could not be saved.', {count:count})
                : count ? root.t('Stopped after {count} changes. Check the remaining values.', {count:count})
                : root.resultMessage(result?.reason);
        }
    }
    onCategoryChanged: { dismissReview(); openFolds = ({}); resetScroll = true; }
    onQueryChanged: { dismissReview(); openFolds = ({}); resetScroll = true; }
    onVisibleChanged: {
        if (visible) { now = Date.now(); modelVisit++; }
        else dismissReview();
    }
    onJournalChanged: { dismissReview(); pendingSession = ''; pendingToken = ''; noticeSession = ''; sessionNotice = ''; }
    function disclosed(key, initial) {
        return Object.prototype.hasOwnProperty.call(openFolds,key) ? openFolds[key] === true : !!initial;
    }
    function disclose(key, initial) {
        openFolds = Object.assign({}, openFolds, { [key]: !disclosed(key, initial) });
    }
    // Keys of the folds the person opened.
    property var openFolds: ({})
    // Countdown/relative-time labels always use the live clock. The expensive
    // timeline topology only changes on data, calendar day/timezone, or the
    // clock crossing a fixed event time (including future-dated events).
    property int modelVisit: 0
    readonly property var modelInput: ({
        jobs: services.jobs ? services.jobs.jobs : [],
        changes: root.documents ? root.documents.changes : null,
        // With the chat turned off its threads leave the journal too; they come back with it.
        threads: assistant && assistant.active ? assistant.threads : []
    })
    readonly property var modelTimes: Feed.activityTimelineTimes(modelInput)
    readonly property real modelTime: Feed.activityTimelineTime(now, modelTimes)
    // Qt's local timezone name and current offset catch timezone/DST changes;
    // also observe a timezone changed through the built-in Settings surface.
    readonly property string modelZone: {
        const instant = new Date(now);
        return Qt.formatDateTime(instant, 'tttt') + '/' + instant.getTimezoneOffset()
            + '/' + (services.systemSettings?.time?.timezone || '');
    }
    readonly property var allRows: Feed.feedRows(Object.assign({}, modelInput, {
        now: root.modelTime,
        zone: root.modelZone,
        visit: root.modelVisit,
        allDates: true,
        includeSessions: true,
        text: root.t,
        tr: services.i18n
    }))
    readonly property var timelineOptions: ({
        filter: root.filter, category: root.category, query: root.query, now: root.modelTime,
        zone: root.modelZone, visit: root.modelVisit,
        text: root.t, tr: services.i18n, conversations: assistant && assistant.active ? assistant.conversations : null,
        busy: assistant && assistant.active ? assistant.busy : null
    })
    // Status counts only serve the open submenu. Avoid four extra tree passes on
    // normal timeline refreshes and while typing; keep the last values through dismissal.
    property bool statusMenuOpen: false
    property var counts: ({})
    function refreshCounts() { if (statusMenuOpen) counts = Timeline.timelineCounts(allRows,timelineOptions); }
    onStatusMenuOpenChanged: refreshCounts()
    onTimelineOptionsChanged: refreshCounts()
    onAllRowsChanged: refreshCounts()
    readonly property var rows: Timeline.timelineRows(allRows,timelineOptions)
    // Rows of every kind, whatever the filter hides: the sheet opens on the journal while there are any.
    readonly property int count: allRows.length
    readonly property string defaultOpenThread: rows.find(row => row.kind === 'thread' &&
        (row.thread.journalActions?.length || row.thread.journalAction || row.branches?.length))?.key || ''
    readonly property alias list: feedList
    readonly property alias filePreview: quickLook
    readonly property var rowsByKey: {
        const index = {};
        for (const row of root.rows)
            index[row.key] = row;
        return index;
    }
    readonly property var previewFiles: {
        if (!root.visible) return [];
        const files = [];
        for (const row of root.rows) {
            if (row.job?.state === 'done')
                files.push(...Preview.previewFiles(row.job.outputs, row.key));
        }
        return files;
    }
    property bool resetScroll: false
    signal openThread(string id)

    onRowsChanged: Qt.callLater(syncRows)
    onFilterChanged: {
        dismissReview(); openFolds = ({}); resetScroll = true;
        Qt.callLater(syncRows);
    }
    Component.onCompleted: syncRows()

    // Updating a JS array or an integer model resets a ListView, including when a single row
    // arrives. Keep the existing delegates keyed by identity; row facts change independently.
    ListModel { id: journalItems }
    function syncRows() {
        const keepNewest = resetScroll || (feedList.atYBeginning && !feedList.moving);
        let changed = resetScroll;
        resetScroll = false;
        const keys = root.rows.map(row => row.key);
        const wanted = new Set(keys);
        for (let at = journalItems.count - 1; at >= 0; --at) {
            if (!wanted.has(journalItems.get(at).rowKey)) {
                journalItems.remove(at);
                changed = true;
            }
        }
        for (let at = 0; at < keys.length; ++at) {
            if (at < journalItems.count && journalItems.get(at).rowKey === keys[at])
                continue;
            let from = at + 1;
            while (from < journalItems.count && journalItems.get(from).rowKey !== keys[at])
                ++from;
            if (from < journalItems.count)
                journalItems.move(from, at, 1);
            else
                journalItems.insert(at, { rowKey: keys[at] });
            changed = true;
        }
        if (changed && keepNewest) {
            feedList.forceLayout();
            feedList.positionViewAtBeginning();
        }
    }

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
    // The title takes the space of hidden hover controls. Revealing actions can elide it,
    // but never changes its baseline or turns a short title into a column of letters.
    component Line: Control {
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
        property real minimumEdgeWidth: 0
        // A second, quieter line under the words.
        property string note: ''
        property color noteColor: Theme.tokens.textMuted
        property alias mark: markSlot.data
        property alias edge: edgeRow.data
        readonly property bool lineHovered: lineHover.hovered
        readonly property string time: at > 0 ? root.ago(at) : ''
        readonly property real edgeWidth: acting ? Math.max(minimumEdgeWidth, edgeRow.implicitWidth) : 0
        // The fact stands at the edge while the words and it share one line; with a long name it
        // goes under the words, so a name never breaks to make room for it.
        readonly property bool factFits: fact === '' || note !== ''
            || titleWidth.advanceWidth + factWidth.advanceWidth + Metrics.space2 <= width - root.textLine
                - Metrics.space3 - (edgeWidth > 0 ? edgeWidth + Metrics.space2 : 0)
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
        readonly property bool focusWithin: {
            let item = line.Window.window ? line.Window.window.activeFocusItem : null;
            while (item) { if (item === line) return true; item = item.parent; }
            return false;
        }
        readonly property bool acting: (lineHovered || focusWithin || pinEdge) && edgeRow.implicitWidth > 0
        signal tapped
        height: Math.max(root.lineHeight, words.y + words.implicitHeight + (noteWords.visible ? noteWords.implicitHeight + Metrics.space1 / 2 : 0) + Metrics.space2)
        HoverHandler {
            id: lineHover
            cursorShape: Qt.PointingHandCursor
        }
        ContinuousSurface {
            anchors.fill: parent
            extent: Metrics.radiusMedium
            clipContent: false
            fill: line.lineHovered ? Theme.tokens.layerHover : 'transparent'
            edge: line.visualFocus ? Theme.tokens.accent : 'transparent'
            edgeWidth: Metrics.focusRing
        }
        Item {
            id: markSlot
            x: root.rail - width / 2
            y: (root.lineHeight - height) / 2
            width: 30
            height: 30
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
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            maximumLineCount: 1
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
            maximumLineCount: 2
            elide: Text.ElideRight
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
            width: edgeWords.implicitWidth + line.edgeWidth
                + (edgeWords.implicitWidth > 0 && line.edgeWidth > 0 ? Metrics.space2 : 0)
            height: root.lineHeight
            Row {
                id: edgeWords
                readonly property font font: edgeTime.font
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
                    visible: line.factFits && line.time !== '' && (!line.acting || line.width >= 300)
                    text: line.fact !== '' ? '· ' + line.time : line.time
                    role: 'caption'
                    color: Theme.tokens.textMuted
                    textFormat: Text.PlainText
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
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom
            top: deletionNotice.visible ? deletionNotice.bottom : parent.top }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // Short or long, the newest journal rows start at the top. Live updates preserve
        // the reader's place when looking further back.
        model: journalItems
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
            required property string rowKey
            readonly property var modelData: root.rowsByKey[rowKey] || ({})
            width: feedList.width
            sourceComponent: modelData.kind === 'day' ? dayRow : modelData.kind === 'session' ? sessionRow
                : modelData.kind === 'change' ? changeRow : modelData.kind === 'thread' ? threadRow
                : !modelData.job ? null : modelData.job.state === 'done' ? doneRow
                : Jobs.isActive(modelData.job) ? jobRow : stoppedRow
            Component {
                id: dayRow
                Item {
                    height: Metrics.controlSmall
                    PentadText {
                        x: Metrics.space2; anchors.verticalCenter: parent.verticalCenter
                        text: slot.modelData.label || ''; role:'caption'; font.weight:Font.Medium
                        color: slot.modelData.key === 'day:now' ? Theme.tokens.accent : Theme.tokens.textMuted
                        Accessible.role: Accessible.Heading
                    }
                }
            }
            Component {
                id: sessionRow
                ChatSessionRow { group: slot.modelData; feed: root }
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
                        readonly property bool canUndo: change.row.undoable && !!root.journal && root.journal.active !== false
                        visible: canUndo
                        enabled: canUndo && !root.journal.undoPending
                        width: canUndo ? implicitWidth : 0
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
                // opens the file and drags it out; its buttons show beside the time.
                Line {
                    id: done
                    objectName: 'activity-file-' + slot.rowKey
                    readonly property var job: slot.modelData.job
                    readonly property var view: Jobs.jobPresentation(job, [], root.now, root.t, root.plural) || ({})
                    readonly property var shown: job.outputs.length ? job.outputs[0] : job.inputs[0] || null
                    readonly property bool hasFiles: job.outputs.length > 0
                    readonly property bool completeText: ResultText.completeArchivedText(job)
                    readonly property bool copyTextResult: !!job.text && (completeText || !hasFiles)
                    readonly property var resultTargets: (done.lineHovered || done.focusWithin) && root.services.plugins && root.services.toolWorkspace
                        ? root.services.toolWorkspace.resultTargets(Files.jobHandoffItems(job), root.services.plugins.catalog, root.outputId, '') : []
                    title: job.text ? view.title : root.t(job.label) || view.title || ''
                    // Action first, actual file/result underneath; do not imply a file was
                    // saved when the result was text or the helper returned no output.
                    strong: true
                    note: [job.outputs.length === 1 ? job.outputs[0].name : (job.inputs.length === 1 ? job.inputs[0].name : ''),
                        job.text ? root.t(done.completeText ? 'Ready' : 'Saved text preview only') : Jobs.jobFacts(job, root.plural)].filter(Boolean).join(' · ')
                    at: job.finishedAt
                    pinEdge: stashButton.feedbackActive
                    focusPolicy: Preview.previewUri(done.job.outputs[0]) || !!done.job.text ? Qt.TabFocus : Qt.NoFocus
                    Keys.onPressed: event => {
                        if (!done.activeFocus || event.modifiers !== Qt.NoModifier || !done.hasFiles) return;
                        if (event.key === Qt.Key_Space) {
                            if (!event.isAutoRepeat) quickLook.showFile(slot.rowKey + ':0', done);
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            if (!event.isAutoRepeat) Qt.openUrlExternally(done.job.outputs[0].uri);
                        } else return;
                        event.accepted = true;
                    }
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
                            symbol: done.copyTextResult ? 'screenshot/content-copy' : 'tools/folder-open'
                            accessibleName: done.copyTextResult ? root.t(done.completeText ? 'Copy' : 'Copy preview') : root.t('Show in folder')
                            onClicked: done.copyTextResult ? root.jobs.copyText(done.job.text) : Qt.openUrlExternally(Files.parentUri(done.job.outputs[0].uri))
                        },
                        EdgeButton {
                            objectName: 'activity-use-in-tool'
                            visible: done.resultTargets.length > 0
                            symbol: 'tools/input'
                            accessibleName: root.t('Use in another tool')
                            onClicked: root.offerJobResult(done.job.id)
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
                    minimumEdgeWidth: 2 * Metrics.controlSmall + Metrics.space1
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
                            visible: stop.lineHovered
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
                            Accessible.ignored: true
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
                ChatThreadRow { group: slot.modelData; feed: root }
            }
        }
    }
    QuickLookPopup {
        id: quickLook
        parent: root
        owner: root
        restoreFallback: feedList
        services: root.services
        files: root.previewFiles
    }
    ThreadRemovalNotice {
        id: deletionNotice
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Metrics.space1 }
        services: root.services
        onRestored: id => root.openThread(id)
    }
    PentadText {
        visible: (root.count > 0 || root.query.length > 0) && root.rows.length === 0
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            topMargin: Metrics.space6
        }
        horizontalAlignment: Text.AlignHCenter
        text: root.t('Nothing like that here')
        color: Theme.tokens.textMuted
    }
    // At scroll depth, a soft top edge signals that there is more above the viewport.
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
