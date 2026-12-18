pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools
import '../../logic/file-tools.mjs' as Files
import '../../logic/settings-catalog.mjs' as SettingsCatalog
import '../../logic/settings-search.mjs' as SettingsSearch
import '../../logic/activity-feed.mjs' as Feed
import '../../logic/models-settings.mjs' as ModelRules

Item {
    id: root
    required property var sidebar
    readonly property var state: sidebar.toolState
    readonly property var entries: sidebar.visibleTools
    // At rest the catalog reads as sections under pinned tiles; any filter flattens it.
    readonly property bool resting: !state.searchQuery && state.catalogView === 'all' && !state.catalogCategory && !state.pendingInput
    readonly property var rows: Tools.catalogRows(entries, { sectioned: resting })
    readonly property var pendingTiles: state.pendingInput ? Files.quickActions(state.pendingInput.value || [], sidebar.toolIds) : []
    readonly property var pinned: resting ? Tools.pinnedTools(sidebar.toolEntries, state.favorites, state.recent)
        .map(entry => ({ toolId: entry.manifest.id, label: root.t(entry.manifest.name), symbol: sidebar.toolSymbol(entry.manifest.id), purpose: root.t(sidebar.toolPurpose(entry.manifest)) })) : []
    // What the open sheet shows: the Activity feed, the tool catalog, one assistant thread or the list
    // of threads. A search always shows the catalog's results.
    property string page: 'feed'
    // The journal's filter marks stand in the pinned tools' place.
    property bool filtering: false
    property string threadId: ''
    readonly property var assistant: sidebar.services.assistant || null
    readonly property var jobsService: sidebar.services.jobs || null
    // The open sheet lands on the journal and its field, also while nothing is in it yet: the
    // panel is where you talk to Pentad; the catalog is one icon away.
    readonly property bool feedShown: open && page === 'feed' && !state.searchQuery && !state.pendingInput && (canAsk || feedCount > 0)
    readonly property bool threadShown: open && (page === 'thread' || page === 'chats')
    readonly property int threadCount: assistant ? assistant.threads.length : 0
    readonly property int feedCount: activityFeed.count
    // The assistant takes a question when it runs; the row offers setting up a model when none is.
    readonly property bool canAsk: !!assistant && assistant.active
    // Which model answers in the panel: the chat role of the models document, switched from the
    // field without opening Settings. The lists are read only while the picker is open.
    readonly property var modelSettings: sidebar.services.modelSettings || null
    readonly property var modelsDocument: modelSettings ? modelSettings.document : null
    readonly property var chatModel: ModelRules.currentChoice(modelsDocument, 'chat', modelSettings ? modelSettings.lists : ({}))
    property bool pickingModel: false
    onPickingModelChanged: if (modelSettings) { if (pickingModel) modelSettings.acquire(); else modelSettings.release(); }
    function pickModel(choice) {
        pickingModel = false;
        if (modelSettings && choice && (!chatModel || choice.value !== chatModel.value))
            modelSettings.setRole('chat', choice.providerId, choice.model);
    }
    readonly property bool modelReady: canAsk && assistant.modelReady()
    // Settings that match the search, the way the Settings window finds them.
    // The search can become a question: the last row offers it whenever the assistant runs.
    readonly property bool askOffered: canAsk && !!state.searchQuery.trim() && !state.pendingInput
    readonly property var settingHits: state.searchQuery.trim() ? SettingsSearch.bestHits(SettingsCatalog.pages, state.searchQuery, sidebar.services.i18n, 4) : []
    // At rest, one line above the search: a thread that waits for a click, or a result nobody saw.
    readonly property var unseenJobs: jobsService ? jobsService.jobs.filter(job => (job.state === 'done' || job.state === 'failed') && job.finishedAt > jobsService.seenAt) : []
    readonly property var peek: sidebar.sheetRests ? Feed.restingPeek(canAsk ? assistant.threads : [], unseenJobs) : null
    onCanAskChanged: if (!canAsk && threadShown) leaveThread()
    onFeedShownChanged: if (feedShown && jobsService) jobsService.markSeen()
    readonly property var categories: Tools.orderedCategories(sidebar.toolEntries.map(entry => entry.manifest.tool.category))
    readonly property alias listView: results
    readonly property alias searchField: search
    property bool keyboardSelection: false
    // Something is dragged over the drawer: the drop plan takes the whole catalog, with only the
    // tools that take the input (DropPlanView).
    readonly property bool dragging: !!sidebar.dragHover.mime
    // The tools are a sheet under the info widgets. At rest it shows the search and the pinned
    // tiles; it opens over the widgets for the whole catalog, and stays open while it is in use.
    property bool expanded: false
    readonly property bool open: !sidebar.sheetRests || expanded || !resting || search.activeFocus || !!search.text
    // Over the widgets: the sheet is open or the drop plan is shown.
    readonly property bool covering: open || dragging
    // At rest: the grip and what waits on top, the pinned tools, and the field at the bottom.
    readonly property real restingHeight: sidebar.sheetRests ? sheetTop.implicitHeight + restingTools.implicitHeight + Metrics.space3 + search.height : height
    objectName: 'sidebar-catalog'

    function collapse() {
        expanded = false;
        page = 'feed';
        threadId = '';
        state.searchQuery = '';
        state.catalogView = 'all';
        state.catalogCategory = '';
        search.focus = false;
    }
    // Filter chips: the views, then the categories. One is chosen at a time.
    readonly property var chipModel: [{ id: 'all', kind: 'view', text: t('All', { context: 'tool view' }) }]
        .concat(state.favorites.length || state.catalogView === 'favorites' ? [{ id: 'favorites', kind: 'view', text: t('Favorites') }] : [])
        .concat(state.recent.length || state.catalogView === 'recent' ? [{ id: 'recent', kind: 'view', text: t('Recent') }] : [])
        .concat(categories.map(category => ({ id: category, kind: 'category', text: t(category, { context: 'tool category' }) })))
    function chipChecked(chip) {
        return chip.kind === 'category' ? state.catalogCategory === chip.id : !state.catalogCategory && state.catalogView === chip.id;
    }
    function chooseChip(chip) {
        if (chip.kind === 'category') {
            state.catalogView = 'all';
            state.catalogCategory = state.catalogCategory === chip.id ? '' : chip.id;
        } else {
            state.catalogCategory = '';
            state.catalogView = chip.id;
        }
    }
    function resetFilters() {
        state.searchQuery = '';
        state.catalogView = 'all';
        state.catalogCategory = '';
        search.forceActiveFocus();
    }
    function showFeed() {
        page = 'feed';
        expanded = true;
    }
    // The island, the activity widget, the panel's card and the shortcut ask for the feed through the
    // tool workspace (showActivity). A panel built by that same request takes it when it appears.
    function showRequestedFeed() {
        threadId = '';
        showFeed();
    }
    Connections {
        target: root.state
        function onActivityRequestChanged() { root.showRequestedFeed(); }
    }
    Component.onCompleted: if (state && state.activityRequest > 0 && Date.now() - state.activityRequestedAt < 2000) showRequestedFeed()
    function showCatalog() {
        page = 'catalog';
        expanded = true;
    }
    function openThread(id) {
        threadId = id;
        page = 'thread';
        expanded = true;
    }
    function showThreads() {
        page = 'chats';
        expanded = true;
    }
    // Starts a thread with the search text as its first message.
    function ask() {
        const words = state.searchQuery.trim();
        if (!words || !canAsk)
            return;
        if (!modelReady) {
            if (sidebar.services.settings)
                sidebar.services.settings.openPage('models');
            return;
        }
        const id = assistant.start();
        assistant.send(id, words, false);
        state.searchQuery = '';
        // The question and its answer show in the feed, as in a chat.
        showFeed();
    }
    function settingPage(id) {
        const page = SettingsCatalog.pages.find(entry => entry.id === id);
        return page ? t(page.label) : '';
    }
    function openSetting(hit) {
        if (sidebar.services.settings)
            sidebar.services.settings.openPage(hit.pageId, hit.tabId);
    }
    // Enter sends the words to Pentad as a chat when a model is set up, unless a tool was picked
    // with the arrow keys; Ctrl+Enter always asks. Without a model Enter opens the first tool.
    readonly property bool enterAsks: modelReady && !keyboardSelection && !state.pendingInput
    function submit(event) {
        if (canAsk && state.searchQuery.trim() && (event.modifiers & Qt.ControlModifier || enterAsks))
            ask();
        else
            openCurrent();
    }
    // Leaves a thread or the list of threads for the journal.
    function leaveThread() {
        threadId = '';
        showFeed();
    }
    function newThread() {
        if (!canAsk)
            return;
        openThread(assistant.start());
        Qt.callLater(() => threadView.field.forceActiveFocus());
    }
    function openPeek() {
        if (!peek)
            return;
        if (peek.kind === 'thread')
            openThread(peek.thread.id);
        else
            showFeed();
    }
    function moveSelection(delta) {
        if (!results.count) return;
        keyboardSelection = true;
        results.currentIndex = Math.max(0, Math.min(results.count - 1, results.currentIndex + delta));
        results.positionViewAtIndex(results.currentIndex, ListView.Contain);
    }
    function openCurrent() {
        if (results.currentIndex >= 0 && results.currentIndex < rows.length) openTool(rows[results.currentIndex].manifest.id);
    }
    function openTool(id) {
        // Stored relative to the list origin: the pinned/activity header gives the list a negative originY.
        state.catalogScrollY = results.contentY - results.originY;
        state.selectTool(id, !!sidebar.toolState.pendingInput);
    }
    function t(source, args) { const services = sidebar.services; return services && typeof services.text === 'function' ? services.text(source, args) : source; }
    function plural(count, one, other) {
        const services = sidebar.services;
        if (services && typeof services.plural === 'function') return services.plural(count, one, other);
        return (count === 1 ? one : other).replace('{count}', String(count));
    }
    function description(manifest) { return t(sidebar.toolPurpose(manifest)); }
    function symbol(id) { return sidebar.toolSymbol(id); }
    onVisibleChanged: if (visible) Qt.callLater(function() {
        results.contentY = Math.max(results.originY, Math.min(results.originY + state.catalogScrollY,
            results.originY + Math.max(0, results.contentHeight - results.height)));
    });
    Shortcut {
        sequence: 'Ctrl+F'
        enabled: root.visible
        onActivated: { root.showCatalog(); search.forceActiveFocus(); search.selectAll(); }
    }
    // A round icon button with its name in a tooltip: the panel's quiet way to offer a place.
    component IconButton: PentadButton {
        property string symbol: ''
        width: Metrics.controlMedium
        controlHeight: Metrics.controlMedium
        restFill: 'transparent'
        iconSource: Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg')
        iconSize: Metrics.statusIcon
        // The icon row sits right above the field: its names show above it.
        property bool tipAbove: true
        PentadToolTip {
            visible: parent.hovered
            text: parent.accessibleName
            above: parent.tipAbove
        }
    }
    component Glyph: PentadIcon {
        property string symbol: ''
        source: symbol ? Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg') : ''
        pixelSize: Metrics.statusIcon
        color: Theme.tokens.textMuted
        Accessible.ignored: true
    }
    // The drop plan replaces the catalog while something is dragged over the drawer.
    DropPlanView {
        objectName: 'sidebar-drop-plan'
        anchors.fill: parent
        z: 2
        sidebar: root.sidebar
        active: root.dragging
    }
    // The tools are a card like the Stash and the widgets: 8 px around the sheet's content, so the
    // card's 22 px corners are concentric with the 14 px tiles. It follows the sheet as it opens.
    ContinuousSurface {
        objectName: 'sidebar-tool-card'
        x: sheet.x - Metrics.space2
        y: sheet.y - Metrics.space2
        width: sheet.width + 2 * Metrics.space2
        height: sheet.height + 2 * Metrics.space2
        fill: Theme.tokens.surfaceRaised
        extent: root.sidebar.cardRadius
        opacity: sheet.opacity
        visible: sheet.visible
    }
    Item {
        id: sheet
        objectName: 'sidebar-tool-sheet'
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: root.covering ? root.height : root.restingHeight
        Behavior on height { enabled: root.sidebar.sheetRests; PentadSpatialAnimation {} }
        clip: true
        opacity: root.dragging ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { PentadEffectsAnimation { speed: 'fast' } }
        Column {
            id: sheetTop
            width: parent.width
            spacing: Metrics.space2
            // The grip that opens the sheet over the widgets and closes it again.
            Item {
                id: grip
                objectName: 'sidebar-sheet-grip'
                visible: root.sidebar.sheetRests
                width: parent.width
                height: 20
                Accessible.role: Accessible.Button
                Accessible.name: root.open ? root.t('Show widgets') : root.t('Show all tools')
                Rectangle {
                    anchors.centerIn: parent
                    width: 36; height: 4
                    radius: Metrics.radiusPill
                    color: gripArea.containsMouse ? Theme.tokens.textMuted : Theme.tokens.outline
                    Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                }
                MouseArea {
                    id: gripArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.open ? root.collapse() : root.showFeed()
                }
            }
            // At rest: one line for what waits, a thread that needs a click or a result nobody saw.
            AbstractButton {
                id: peekRow
                objectName: 'sidebar-peek'
                visible: !!root.peek && !root.open
                width: parent.width
                height: visible ? Math.max(Metrics.controlMedium, peekLabel.implicitHeight + 2 * Metrics.space2) : 0
                hoverEnabled: true
                padding: 0
                horizontalPadding: 0
                readonly property bool needs: !!root.peek && root.peek.kind === 'thread'
                readonly property string label: !root.peek ? ''
                    : needs ? root.peek.thread.title
                    : root.peek.count > 1 ? root.plural(root.peek.count, '{count} result', '{count} results')
                    : root.peek.job.state === 'failed' ? root.t('Failed') : root.t('Done')
                Accessible.name: needs ? root.t('{title} needs you', { title: label }) : label
                onClicked: root.openPeek()
                background: ContinuousSurface {
                    fill: peekRow.down ? Theme.tokens.layerPressed : peekRow.hovered || peekRow.visualFocus ? Theme.tokens.layerHover : 'transparent'
                    extent: Metrics.radiusMedium
                    Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                }
                contentItem: Item {
                    Rectangle {
                        id: peekDot
                        x: Metrics.space2 + 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: 8; height: 8; radius: Metrics.radiusPill
                        color: peekRow.needs ? Theme.tokens.warning : root.peek && root.peek.kind === 'job' && root.peek.job.state === 'failed' ? Theme.tokens.error : Theme.tokens.accent
                    }
                    PentadText {
                        id: peekLabel
                        x: Metrics.space6 + Metrics.space4
                        width: parent.width - x - (peekHint.visible ? peekHint.implicitWidth : 0) - Metrics.space4
                        anchors.verticalCenter: parent.verticalCenter
                        text: peekRow.label
                        textFormat: Text.PlainText
                        color: Theme.tokens.textStrong; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    }
                    PentadText {
                        id: peekHint
                        anchors { right: parent.right; rightMargin: Metrics.space3; verticalCenter: parent.verticalCenter }
                        visible: peekRow.needs
                        text: root.t('Needs you')
                        role: 'caption'; color: peekRow.needs ? Theme.tokens.warning : Theme.tokens.textMuted
                    }
                }
            }
        }
        // At rest: the pinned tools and the way into the whole catalog.
        Column {
            id: restingTools
            objectName: 'sidebar-resting-tools'
            anchors { left: parent.left; right: parent.right; top: sheetTop.bottom }
            topPadding: Metrics.space2
            spacing: Metrics.space2
            opacity: root.open ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { PentadEffectsAnimation {} }
            Grid {
                objectName: 'sidebar-resting-pinned'
                width: parent.width
                columns: 2; rowSpacing: 8; columnSpacing: 8
                Repeater {
                    model: root.pinned
                    delegate: QuickTile {
                        required property var modelData
                        width: (restingTools.width - 8) / 2
                        sidebar: root.sidebar
                        tile: modelData
                        description: modelData.purpose
                    }
                }
            }
            // The way into the whole catalog, built like a pinned tile across the card: the same 48 px
            // height, 14 px corners, wash and 32 px glyph well, so the resting card is one grid.
            AbstractButton {
                id: allTools
                objectName: 'sidebar-all-tools'
                width: parent.width; height: 48
                hoverEnabled: true
                padding: 0
                horizontalPadding: 0
                Accessible.name: root.t('Show all tools')
                onClicked: root.showCatalog()
                scale: down ? 0.97 : 1
                Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.press } }
                background: ContinuousSurface {
                    fill: allTools.down ? Theme.tokens.layerPressed
                        : allTools.hovered || allTools.visualFocus ? Theme.tokens.layerHover : Theme.tokens.layerWash
                    extent: Metrics.radiusCard
                    Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                }
                contentItem: Item {
                    Rectangle {
                        id: well
                        x: Metrics.space2
                        anchors.verticalCenter: parent.verticalCenter
                        width: 32; height: 32
                        radius: Metrics.radiusSmall
                        color: Theme.tokens.layerWell
                        PentadChevron {
                            anchors.centerIn: parent
                            direction: 'up'
                            opticallyCentred: true
                            pixelSize: Metrics.chevronIcon
                            color: Theme.tokens.textStrong
                            engaged: allTools.hovered || allTools.visualFocus
                        }
                    }
                    PentadText {
                        x: well.x + well.width + Metrics.space2
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.t('All tools', { context: 'tool view' })
                        color: allTools.visualFocus ? Theme.tokens.text : Theme.tokens.textStrong
                        font.weight: Font.Medium
                    }
                    PentadText {
                        anchors { right: parent.right; rightMargin: Metrics.space3; verticalCenter: parent.verticalCenter }
                        text: String(root.sidebar.toolEntries.length)
                        role: 'caption'; color: Theme.tokens.textMuted; font.features: ({ tnum: 1 })
                    }
                }
            }
        }
        PentadTextField {
            id: search
            objectName: 'sidebar-tool-search'
            // The input sits at the bottom of the sheet, where a chat's reply field is too.
            visible: !root.threadShown
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            placeholderText: root.canAsk ? root.t('Ask Pentad or find a tool…') : root.t('Find a tool or action…')
            accessibleName: root.canAsk ? root.t('Message Pentad, or search tools by name, category or keyword') : root.t('Search tools by name, category or keyword')
            leftPadding: 48; rightPadding: (modelChip.visible ? modelChip.width + Metrics.space1 : 0) + (text ? 40 : Metrics.space2)
            background: ContinuousSurface {
                objectName: 'sidebar-search-surface'
                // On the card the field rests in the tiles' wash and lifts while typing.
                fill: search.activeFocus ? Theme.tokens.surfaceOverlay : Theme.tokens.layerWash
                extent: Metrics.radiusSmall
                Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
            }
            text: root.state.searchQuery
            onTextChanged: root.state.searchQuery = text
            // A message to Pentad first, a search second: the loupe stays only where there is no chat.
            Glyph { objectName: 'sidebar-field-mark'; x: 14; anchors.verticalCenter: parent.verticalCenter; symbol: root.canAsk ? 'tools/chat-bubble' : 'media/search' }
            // The model that answers, as a quiet chip at the end of the field; a click lists the others.
            Item {
                id: modelChip
                objectName: 'sidebar-model-chip'
                visible: root.modelReady && !!root.chatModel
                anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: search.text ? 40 : Metrics.space1 }
                width: chipWords.implicitWidth + chipChevron.width + Metrics.space1 + 2 * Metrics.space2
                height: Metrics.controlSmall
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: root.t('Model: {model}. Choose another', { model: chipWords.text })
                Keys.onReturnPressed: root.pickingModel = !root.pickingModel
                Keys.onSpacePressed: root.pickingModel = !root.pickingModel
                ContinuousSurface {
                    anchors.fill: parent
                    fill: root.pickingModel || chipHover.hovered || modelChip.activeFocus ? Theme.tokens.surfaceOverlay : 'transparent'
                    extent: Metrics.radiusTag
                }
                PentadText {
                    id: chipWords
                    x: Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.chatModel ? root.chatModel.model : ''
                    role: 'caption'
                    color: chipHover.hovered || root.pickingModel ? Theme.tokens.text : Theme.tokens.textMuted
                }
                PentadChevron {
                    id: chipChevron
                    x: chipWords.x + chipWords.implicitWidth + Metrics.space1
                    anchors.verticalCenter: parent.verticalCenter
                    direction: root.pickingModel ? 'up' : 'down'
                }
                HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.pickingModel = !root.pickingModel }
            }
            SidebarButton {
                visible: !!search.text
                anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: Metrics.space1 }
                width: 32; text: ''; accessibleName: root.t('Clear search')
                background: ContinuousSurface { fill: parent.visualFocus || parent.hovered ? Theme.tokens.surfaceOverlay : 'transparent'; extent: Metrics.radiusTag }
                Glyph { anchors.centerIn: parent; symbol: 'media/close'; pixelSize: Metrics.panelIcon }
                onClicked: { root.state.searchQuery = ''; search.forceActiveFocus(); }
            }
            Keys.onDownPressed: root.moveSelection(1)
            Keys.onUpPressed: root.moveSelection(-1)
            Keys.onReturnPressed: function(event) { root.submit(event); }
            Keys.onEnterPressed: function(event) { root.submit(event); }
            Keys.onEscapePressed: function(event) {
                if (root.pickingModel) root.pickingModel = false;
                else if (text) root.state.searchQuery = '';
                else if (root.sidebar.sheetRests && root.open) root.collapse();
                else event.accepted = false;
            }
        }
        // Open: filters, the list and the file chooser.
        Item {
            id: openTools
            objectName: 'sidebar-open-tools'
            anchors { left: parent.left; right: parent.right; top: sheetTop.bottom; topMargin: Metrics.space3; bottom: search.top; bottomMargin: Metrics.space3 }
            readonly property bool shown: root.open && !root.feedShown && !root.threadShown
            opacity: shown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { PentadEffectsAnimation {} }
            transform: Translate {
                y: openTools.shown ? 0 : 16
                Behavior on y { PentadSpatialAnimation {} }
            }
            // Back to the feed, as an arrow instead of a word.
            IconButton {
                id: feedBack
                objectName: 'sidebar-back-to-feed'
                tipAbove: false
                visible: root.canAsk || root.feedCount > 0
                anchors { left: parent.left; verticalCenter: chips.verticalCenter }
                width: visible ? Metrics.controlMedium : 0
                symbol: 'media/arrow-back'
                accessibleName: root.t('Back')
                onClicked: { root.state.searchQuery = ''; root.showFeed(); }
            }
            ListView {
                id: chips
                objectName: 'sidebar-filter-chips'
                anchors { left: feedBack.right; leftMargin: feedBack.visible ? Metrics.space1 : 0; right: parent.right; top: parent.top }
                height: Metrics.controlSmall
                orientation: ListView.Horizontal
                spacing: Metrics.space2
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.chipModel
                delegate: PentadChip {
                    required property var modelData
                    objectName: 'sidebar-chip-' + modelData.id
                    text: modelData.text
                    checked: root.chipChecked(modelData)
                    onToggled: root.chooseChip(modelData)
                }
            }
            // Chips that do not fit fade out at the edge instead of being cut through a word.
            component EdgeFade: Rectangle {
                property bool trailing: true
                width: 40
                height: chips.height
                anchors.top: chips.top
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(Theme.tokens.surfaceRaised, trailing ? 0 : 1) }
                    GradientStop { position: 1; color: Qt.alpha(Theme.tokens.surfaceRaised, trailing ? 1 : 0) }
                }
                Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
            }
            EdgeFade { anchors.right: chips.right; opacity: chips.atXEnd ? 0 : 1 }
            EdgeFade { trailing: false; anchors.left: chips.left; opacity: chips.atXBeginning ? 0 : 1 }
            Item {
                id: countRow
                anchors { left: parent.left; right: parent.right; top: chips.bottom; topMargin: visible ? 12 : 0 }
                // "0 tools found" says nothing when settings or the question answer the search instead.
                visible: !!root.state.pendingInput || !!root.state.searchQuery && (root.entries.length > 0 || !root.settingHits.length && !root.askOffered)
                height: visible ? (inputSummary.visible ? inputSummary.implicitHeight + 4 : 18) : 0
                PentadText {
                    visible: !inputSummary.visible
                    text: root.state.searchQuery ? root.plural(root.entries.length, '{count} tool found', '{count} tools found')
                        : root.plural(root.entries.length, '{count} tool', '{count} tools')
                    role: 'caption'; color: Theme.tokens.textMuted; font.features: ({ tnum: 1 })
                }
                PentadText {
                    id: inputSummary
                    visible: !!root.state.pendingInput
                    width: parent.width - cancelInput.width - 8
                    text: root.t('Compatible with: {types}', { types: root.sidebar.pendingTypes })
                    role: 'caption'; color: Theme.tokens.accent; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                }
                SidebarButton {
                    id: cancelInput
                    visible: !!root.state.pendingInput
                    anchors.right: parent.right
                    text: root.t('Cancel'); controlHeight: 28
                    onClicked: root.state.clearIngress()
                }
            }
        ListView {
            id: results
            objectName: 'sidebar-tool-results'
            anchors { top: countRow.bottom; topMargin: Metrics.space1; left: parent.left; right: parent.right; bottom: catalogFooter.top; bottomMargin: Metrics.space3 }
            clip: true
            model: root.rows
            spacing: Metrics.space1
            section.property: root.resting ? 'section' : ''
            section.delegate: Item {
                required property string section
                width: results.width
                height: 32
                PentadText {
                    x: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: Metrics.space1
                    text: root.t(parent.section, { context: 'tool category' })
                    role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                }
            }
            header: Column {
                width: results.width
                spacing: Metrics.space2
                topPadding: Metrics.space3
                bottomPadding: root.pendingTiles.length || root.pinned.length || root.settingHits.length ? 4 : 0
                // Settings that match the search open their page in Settings.
                PentadText {
                    visible: root.settingHits.length > 0
                    x: 14; height: 20
                    verticalAlignment: Text.AlignBottom
                    text: root.t('Settings')
                    role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                }
                // The rows keep the tool list's 4 px rhythm.
                Column {
                    width: parent.width
                    spacing: Metrics.space1
                    Repeater {
                        model: root.settingHits
                        delegate: AbstractButton {
                            id: hitRow
                            required property var modelData
                            objectName: 'sidebar-setting-' + modelData.key
                            width: results.width
                            height: Math.max(56, hitWords.implicitHeight + 2 * Metrics.space3)
                            hoverEnabled: true
                            padding: 0
                            horizontalPadding: 0
                            readonly property string label: root.t(modelData.label, modelData.labelArgs)
                            Accessible.name: root.t('{setting} in Settings', { setting: label })
                            onClicked: root.openSetting(modelData)
                            scale: down ? 0.97 : 1
                            Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.press } }
                            background: ContinuousSurface {
                                fill: hitRow.down ? Theme.tokens.layerPressed
                                    : hitRow.visualFocus ? Theme.tokens.surfaceOverlay
                                    : hitRow.hovered ? Theme.tokens.layerHover : 'transparent'
                                extent: Metrics.radiusMedium
                                Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                            }
                            contentItem: Item {
                                Rectangle {
                                    id: hitWell
                                    x: Metrics.space2; anchors.verticalCenter: parent.verticalCenter
                                    width: 32; height: 32; radius: Metrics.radiusMedium
                                    color: Theme.tokens.layerWell
                                }
                                Glyph { anchors.centerIn: hitWell; symbol: 'tools/tune'; color: Theme.tokens.textStrong }
                                Column {
                                    id: hitWords
                                    x: 48; width: parent.width - x - Metrics.space4 - Metrics.space1 - Metrics.panelIcon - Metrics.space2
                                    anchors.verticalCenter: parent.verticalCenter
                                    PentadText {
                                        width: parent.width
                                        text: hitRow.label
                                        color: hitRow.visualFocus ? Theme.tokens.text : Theme.tokens.textStrong
                                        font.weight: Font.Medium; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    }
                                    PentadText {
                                        width: parent.width
                                        text: root.settingPage(hitRow.modelData.pageId)
                                        role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    }
                                }
                                Glyph {
                                    anchors { right: parent.right; rightMargin: Metrics.space4 + Metrics.space1; verticalCenter: parent.verticalCenter }
                                    symbol: 'media/arrow-forward'; pixelSize: Metrics.panelIcon
                                }
                            }
                        }
                    }
                }
                PentadText {
                    visible: root.settingHits.length > 0 && results.count > 0
                    x: 14; height: 20
                    verticalAlignment: Text.AlignBottom
                    text: root.t('Tools')
                    role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                }
                Grid {
                    objectName: 'sidebar-pending-actions'
                    visible: root.pendingTiles.length > 0
                    width: parent.width
                    columns: 2; rowSpacing: 8; columnSpacing: 8
                    Repeater {
                        model: root.pendingTiles
                        delegate: QuickTile {
                            required property var modelData
                            width: (results.width - 8) / 2
                            sidebar: root.sidebar
                            tile: modelData
                        }
                    }
                }
                PentadText {
                    visible: root.pinned.length > 0
                    x: 14; height: 20
                    verticalAlignment: Text.AlignBottom
                    text: root.t('Pinned', { context: 'tool view' })
                    role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                }
                Grid {
                    objectName: 'sidebar-pinned'
                    visible: root.pinned.length > 0
                    width: parent.width
                    columns: 2; rowSpacing: 8; columnSpacing: 8
                    Repeater {
                        model: root.pinned
                        delegate: QuickTile {
                            required property var modelData
                            width: (results.width - 8) / 2
                            sidebar: root.sidebar
                            tile: modelData
                            description: modelData.purpose
                        }
                    }
                }
            }
            // The last row turns the search into a question for Pentad.
            footer: Item {
                width: results.width
                height: root.askOffered ? askRow.height + Metrics.space1 : 0
                AbstractButton {
                    id: askRow
                    objectName: 'sidebar-ask'
                    visible: root.askOffered
                    y: Metrics.space1
                    width: parent.width
                    height: Math.max(56, askWords.implicitHeight + 2 * Metrics.space3)
                    hoverEnabled: true
                    padding: 0
                    horizontalPadding: 0
                    readonly property string title: root.modelReady ? root.t('Ask Pentad') : root.t('Set up a model to ask Pentad')
                    Accessible.name: title
                    Accessible.description: root.state.searchQuery
                    onClicked: root.ask()
                    scale: down ? 0.97 : 1
                    Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.press } }
                    background: ContinuousSurface {
                        fill: askRow.down ? Theme.tokens.layerPressed
                            : askRow.visualFocus ? Theme.tokens.surfaceOverlay
                            : askRow.hovered ? Theme.tokens.layerHover : 'transparent'
                        extent: Metrics.radiusMedium
                        Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                    }
                    contentItem: Item {
                        Rectangle {
                            id: askWell
                            x: Metrics.space2; anchors.verticalCenter: parent.verticalCenter
                            width: 32; height: 32; radius: Metrics.radiusMedium
                            color: Theme.tokens.layerWell
                        }
                        Glyph { anchors.centerIn: askWell; symbol: 'tools/chat-bubble'; color: Theme.tokens.textStrong }
                        Column {
                            id: askWords
                            x: 48; width: parent.width - x - askKeys.implicitWidth - Metrics.space6
                            anchors.verticalCenter: parent.verticalCenter
                            PentadText {
                                width: parent.width
                                text: askRow.title
                                color: askRow.visualFocus ? Theme.tokens.text : Theme.tokens.textStrong
                                font.weight: Font.Medium; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                            PentadText {
                                width: parent.width
                                text: '\u201c' + root.state.searchQuery.trim() + '\u201d'
                                textFormat: Text.PlainText
                                role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                        }
                        PentadText {
                            id: askKeys
                            visible: root.modelReady
                            // Ends where the settings rows' arrows end.
                            anchors { right: parent.right; rightMargin: Metrics.space4 + Metrics.space1; verticalCenter: parent.verticalCenter }
                            text: root.enterAsks ? root.t('Enter') : root.t('Ctrl+Enter')
                            role: 'caption'; color: Theme.tokens.textMuted
                        }
                    }
                }
            }
            boundsBehavior: Flickable.StopAtBounds
            reuseItems: true
            currentIndex: -1
            // The pinned tiles and Activity above the list fill in after the list is laid out, which moves
            // its origin up; a list that stood at its top stays there instead of hiding them under the chips.
            property real seenOrigin: originY
            onOriginYChanged: {
                if (Math.abs(contentY - seenOrigin) < 1) contentY = originY;
                seenOrigin = originY;
            }
            onModelChanged: { currentIndex = count ? 0 : -1; root.keyboardSelection = false; }
            Keys.onDownPressed: root.moveSelection(1)
            Keys.onUpPressed: root.moveSelection(-1)
            Keys.onReturnPressed: root.openCurrent()
            Keys.onEnterPressed: root.openCurrent()
            ScrollBar.vertical: ScrollBar {
                id: resultsBar
                policy: ScrollBar.AsNeeded
                implicitWidth: 8
                contentItem: Rectangle {
                    implicitWidth: 4
                    implicitHeight: 36
                    radius: Metrics.radiusPill
                    color: resultsBar.pressed ? Theme.tokens.accent
                        : resultsBar.hovered ? Theme.tokens.textFaint : Theme.tokens.layerHandle
                    opacity: resultsBar.active ? 1 : 0
                    Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                    Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
                }
            }
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property var manifest: modelData.manifest
                readonly property bool engaged: launch.hovered || launch.visualFocus || favoriteAction.hovered || favoriteAction.visualFocus
                readonly property bool favorite: root.state.favorites.indexOf(manifest.id) >= 0
                objectName: 'sidebar-tool-' + manifest.id
                width: results.width
                height: Math.max(56, toolName.height + purpose.height + 2 * Metrics.space3)
                ContinuousSurface {
                    anchors.fill: parent
                    objectName: 'sidebar-row-surface'
                    fill: launch.down ? Theme.tokens.layerPressed
                        : launch.visualFocus || root.keyboardSelection && row.ListView.isCurrentItem ? Theme.tokens.surfaceOverlay
                        : launch.hovered || favoriteAction.hovered ? Theme.tokens.layerHover : 'transparent'
                    Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                    extent: Metrics.radiusMedium
                }
                Button {
                    id: launch
                    objectName: 'sidebar-launch-' + row.manifest.id
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: favoriteAction.left; rightMargin: Metrics.space1 }
                    hoverEnabled: true
                    Accessible.name: root.t(row.manifest.name)
                    Accessible.description: root.description(row.manifest) + '. ' + root.t(row.manifest.tool.execution, { context: 'tool execution' })
                    background: Item {}
                    contentItem: Item {
                        // The same 32 px well as the pinned tiles; the glyph stays on the 14 px line.
                        Rectangle {
                            id: rowWell
                            x: Metrics.space2; anchors.verticalCenter: parent.verticalCenter
                            width: 32; height: 32; radius: Metrics.radiusMedium
                            color: Theme.tokens.layerWell
                        }
                        Glyph { anchors.centerIn: rowWell; symbol: root.symbol(row.manifest.id); color: Theme.tokens.textStrong }
                        Item {
                            x: 48; width: parent.width - 56; height: parent.height
                            PentadText {
                                id: toolName
                                y: Math.round((parent.height - height - purpose.height) / 2)
                                width: Math.min(implicitWidth, parent.width - (executionBadge.visible ? executionBadge.implicitWidth + 8 : 0))
                                text: root.t(row.manifest.name); color: launch.visualFocus ? Theme.tokens.text : Theme.tokens.textStrong; font.weight: Font.Medium; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                            PentadText {
                                id: executionBadge
                                visible: row.manifest.tool.execution !== 'local'
                                anchors { left: toolName.right; leftMargin: Metrics.space2; baseline: toolName.baseline }
                                text: row.manifest.tool.execution === 'ai' ? root.t('AI') : root.t('Web')
                                role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap
                            }
                            // What the tool does, so the list answers "which one?" without opening each.
                            PentadText {
                                id: purpose
                                anchors.top: toolName.bottom
                                width: parent.width
                                text: root.description(row.manifest)
                                role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                        }
                    }
                    padding: 0
                    // The Basic style adds 2 px on each side unless told otherwise; rows align to the glyph line.
                    horizontalPadding: 0
                    scale: down ? 0.97 : 1
                    Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.press } }
                    onClicked: root.openTool(row.manifest.id)
                }
                SidebarButton {
                    id: favoriteAction
                    objectName: 'sidebar-favorite-' + row.manifest.id
                    anchors { right: parent.right; rightMargin: Metrics.space3; verticalCenter: parent.verticalCenter }
                    width: 32; text: ''; accessibleName: row.favorite ? root.t('Remove favorite {name}', { name: root.t(row.manifest.name) }) : root.t('Favorite {name}', { name: root.t(row.manifest.name) })
                    background: ContinuousSurface { fill: favoriteAction.visualFocus || favoriteAction.hovered ? Theme.tokens.surfaceOverlay : 'transparent'; extent: Metrics.radiusSmall }
                    // Only pinned tools show their star at rest; others reveal it on hover or keyboard focus.
                    Glyph {
                        anchors.centerIn: parent; symbol: 'tools/star'; pixelSize: Metrics.panelIcon
                        opacity: row.favorite || row.engaged ? 1 : 0
                        Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
                        color: row.favorite ? Theme.tokens.accent
                            : favoriteAction.hovered || favoriteAction.visualFocus ? Theme.tokens.textStrong : Theme.tokens.textFaint
                    }
                    onClicked: root.state.toggleFavorite(row.manifest.id)
                }
            }
            Column {
                visible: results.count === 0 && !root.settingHits.length && !root.askOffered
                anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: Metrics.space6 }
                spacing: Metrics.space3
                PentadText { width: parent.width; text: root.state.pendingInput ? root.t('No compatible tools found') : root.t('No tools found'); role: 'section'; horizontalAlignment: Text.AlignHCenter; Accessible.role: Accessible.StaticText }
                SidebarButton { objectName: 'sidebar-reset-filters'; anchors.horizontalCenter: parent.horizontalCenter; text: root.t('Reset filters'); onClicked: root.resetFilters() }
            }
        }
        Column {
            id: catalogFooter
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            spacing: Metrics.space2
            PentadText { visible: !!root.sidebar.ingressError; width: parent.width; text: root.sidebar.ingressError; role: 'caption'; color: Theme.tokens.error }
            SidebarButton { visible: !!root.sidebar.fileReadRequestId; text: root.t('Cancel file read'); onClicked: root.sidebar.services.fileInput.cancel(root.sidebar.fileReadRequestId) }
            Button {
                id: fileImport
                objectName: 'sidebar-choose-files'
                width: parent.width; height: Math.max(56, importWords.implicitHeight + 2 * Metrics.space3)
                enabled: !root.sidebar.fileReadRequestId && !(root.sidebar.services.filePicker && root.sidebar.services.filePicker.busy)
                hoverEnabled: true
                padding: 0; horizontalPadding: 0
                scale: down ? 0.97 : 1
                Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.press } }
                Accessible.name: root.t('Choose files')
                Accessible.description: root.t('Choose local files to find a compatible tool. You can also drop text, links or files here.')
                PentadToolTip {
                    visible: fileImport.hovered || fileImport.visualFocus
                    text: fileImport.Accessible.description
                }
                onClicked: root.sidebar.chooseFiles('', [], '')
                HoverHandler { cursorShape: Qt.PointingHandCursor; enabled: fileImport.enabled }
                background: ContinuousSurface {
                    extent: Metrics.radiusCard
                    objectName: 'sidebar-import-surface'
                    fill: fileImport.down ? Theme.tokens.layerPressed
                        : root.sidebar.dragHover.mime || fileImport.visualFocus ? Theme.tokens.surfaceOverlay
                        : fileImport.hovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
                    Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                }
                contentItem: Item {
                    Rectangle {
                        id: importWell
                        x: Metrics.space2; anchors.verticalCenter: parent.verticalCenter
                        width: 32; height: 32; radius: Metrics.radiusMedium
                        color: Theme.tokens.layerWell
                    }
                    Glyph {
                        anchors.centerIn: importWell
                        symbol: root.sidebar.dragHover.mime ? 'tools/input' : 'tools/folder-open'
                        color: Theme.tokens.textStrong
                    }
                    Column {
                        id: importWords
                        x: 48; width: parent.width - 84
                        anchors.verticalCenter: parent.verticalCenter
                        PentadText {
                            objectName: 'sidebar-import-label'
                            width: parent.width
                            text: root.sidebar.dragHover.mime ? root.t('Release to find a tool') : root.t('Choose files')
                            font.weight: Font.Medium; color: fileImport.visualFocus ? Theme.tokens.text : Theme.tokens.textStrong; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        }
                        PentadText {
                            visible: !root.sidebar.dragHover.mime
                            width: parent.width
                            text: root.t('or drop files, text or a link here')
                            role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        }
                    }
                    BusyIndicator {
                        id: importBusy
                        anchors { right: parent.right; rightMargin: Metrics.space3; verticalCenter: parent.verticalCenter }
                        width: 20; height: 20
                        running: !!root.sidebar.fileReadRequestId || !!(root.sidebar.services.filePicker && root.sidebar.services.filePicker.busy)
                        visible: running
                        Accessible.name: root.t('Reading files')
                    }
                    Glyph {
                        visible: !importBusy.running
                        anchors { right: parent.right; rightMargin: Metrics.space4 + Metrics.space1; verticalCenter: parent.verticalCenter }
                        symbol: 'media/arrow-forward'; pixelSize: Metrics.panelIcon
                    }
                }
                DropArea {
                    id: importDrop
                    anchors.fill: parent
                    onEntered: function(drag) { root.sidebar.offer(drag, root.sidebar.generalAccepts(root.sidebar.enterDrag(drag, importDrop))); }
                    onPositionChanged: function(drag) { root.sidebar.trackDrag(drag, importDrop); }
                    onExited: root.sidebar.leaveDrag()
                    onDropped: function(drop) { root.sidebar.dropOnTile(drop, null, importDrop); }
                }
            }
        }
        }
        // Open on the feed: everything done from the panel, newest first.
        Item {
            id: feedPage
            objectName: 'sidebar-feed-page'
            anchors { left: parent.left; right: parent.right; top: sheetTop.bottom; topMargin: Metrics.space3; bottom: search.top; bottomMargin: Metrics.space3 }
            opacity: root.feedShown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { PentadEffectsAnimation {} }
            ActivityFeed {
                id: activityFeed
                objectName: 'sidebar-activity'
                anchors { left: parent.left; right: parent.right; top: parent.top; bottom: toolChips.top; bottomMargin: Metrics.space2 }
                services: root.sidebar.services
                onOpenThread: id => root.openThread(id)
            }
            // Under the feed, icons only: the pinned tools, then the chats and all tools. Names show
            // on hover; a dot on the chats says one of them waits for you.
            Item {
                id: toolChips
                objectName: 'sidebar-feed-tools'
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: Metrics.controlMedium
                // The first icon sits on the journal's mark centre, 24 px in.
                Row {
                    visible: !root.filtering
                    anchors { left: parent.left; leftMargin: Metrics.space2 + (Metrics.space6 - Metrics.controlMedium) / 2; right: places.left; rightMargin: Metrics.space2 }
                    spacing: Metrics.space1
                    clip: true
                    Repeater {
                        model: root.pinned.slice(0, 5)
                        delegate: IconButton {
                            required property var modelData
                            objectName: 'sidebar-feed-tool-' + modelData.toolId
                            symbol: modelData.symbol
                            accessibleName: modelData.label
                            onClicked: root.openTool(modelData.toolId)
                        }
                    }
                }
                // The journal's filter takes the pinned tools' place while it is open: what waits
                // for you, what stopped, what is ready, each as a mark with its count.
                Row {
                    objectName: 'sidebar-journal-filters'
                    visible: root.filtering
                    anchors { left: parent.left; leftMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                    spacing: Metrics.space1
                    Repeater {
                        model: [
                            { id: 'needs', symbol: 'activity/radio-button-checked', name: root.t('Needs you') },
                            { id: 'errors', symbol: 'activity/error', name: root.t('Stopped') },
                            { id: 'results', symbol: 'activity/check-circle', name: root.t('Ready') }
                        ]
                        delegate: PentadButton {
                            id: filterChip
                            required property var modelData
                            objectName: 'sidebar-journal-filter-' + modelData.id
                            controlHeight: Metrics.controlSmall
                            restFill: Theme.tokens.surfaceOverlay
                            checkable: true
                            checked: activityFeed.filter === modelData.id
                            filledChecked: true
                            leadingIcon: Qt.resolvedUrl('../../assets/icons/material/' + modelData.symbol + '-symbolic.svg')
                            text: String(activityFeed.counts[modelData.id] || 0)
                            accessibleName: modelData.name + ' · ' + text
                            onClicked: activityFeed.filter = activityFeed.filter === modelData.id ? 'all' : modelData.id
                            PentadToolTip { visible: filterChip.hovered; text: filterChip.modelData.name; above: true }
                        }
                    }
                }
                Row {
                    id: places
                    anchors.right: parent.right
                    spacing: Metrics.space1
                    IconButton {
                        objectName: 'sidebar-journal-filter'
                        symbol: 'tools/filter-list'
                        checkable: true
                        checked: root.filtering
                        accessibleName: root.t('Filter')
                        onClicked: {
                            root.filtering = !root.filtering;
                            if (!root.filtering)
                                activityFeed.filter = 'all';
                        }
                    }
                    IconButton {
                        objectName: 'sidebar-show-chats'
                        visible: root.canAsk && root.threadCount > 0
                        symbol: 'tools/chat-bubble'
                        accessibleName: root.t('Chats · {count}', { count: root.threadCount })
                        onClicked: root.showThreads()
                        Rectangle {
                            visible: root.peek && root.peek.kind === 'thread'
                            x: parent.width / 2 + Metrics.space1
                            y: Metrics.space2
                            width: 8; height: 8; radius: Metrics.radiusPill
                            color: Theme.tokens.warning
                        }
                    }
                    IconButton {
                        objectName: 'sidebar-feed-tool-all'
                        symbol: 'window/grid-view'
                        accessibleName: root.t('All tools', { context: 'tool view' })
                        onClicked: root.showCatalog()
                    }
                }
            }
            // Nothing done yet: the panel says what it is for, next to the field. Without a model
            // it offers the one step that is missing; with one, things to ask for.
            Column {
                id: welcome
                objectName: 'sidebar-welcome'
                visible: activityFeed.count === 0 && root.canAsk
                anchors { left: parent.left; right: parent.right; bottom: toolChips.top; bottomMargin: Metrics.space4 }
                spacing: Metrics.space3
                readonly property var ideas: [root.t('Show seconds in the clock'), root.t('Make the bar transparent'), root.t('Hide the bar automatically')]
                PentadText {
                    width: parent.width
                    leftPadding: Metrics.space2
                    rightPadding: Metrics.space2
                    text: root.t('Ask Pentad in your own words')
                    role: 'section'
                    font.weight: Font.Medium
                    wrapMode: Text.Wrap
                }
                PentadText {
                    width: parent.width
                    leftPadding: Metrics.space2
                    rightPadding: Metrics.space2
                    text: root.t('It changes settings and works on files for you. What you and it do shows up here, with a way back.')
                    color: Theme.tokens.textMuted
                    wrapMode: Text.Wrap
                }
                // No model yet: a local Ollama is offered in one click (its models are bound to the
                // empty roles, as on the Models page); without one, the way to the Models page.
                ActionCard {
                    id: modelCard
                    objectName: 'sidebar-welcome-model'
                    width: parent.width
                    visible: root.canAsk && !root.modelReady
                    onVisibleChanged: if (visible) root.assistant.probeLocal()
                    Component.onCompleted: if (visible) root.assistant.probeLocal()
                    readonly property var chat: root.sidebar.services.chat || null
                    readonly property string local: root.canAsk ? root.assistant.localChat : ''
                    readonly property bool connecting: !!chat && !!chat.busy && !!root.assistant && !!chat.busy[root.assistant.instanceId]
                    property string failure: ''
                    symbol: 'tools/chat-bubble'
                    wellFill: Qt.alpha(Theme.tokens.accent, 0.18)
                    ink: Theme.tokens.accent
                    title: local ? root.t('Ollama is on this computer') : root.t('Choose a model first')
                    detail: failure ? failure
                        : local ? root.t('Pentad can talk with {model}. Nothing leaves this computer.', { model: local })
                        : root.t('One that runs on this computer works too.')
                    Connections {
                        target: modelCard.chat
                        ignoreUnknownSignals: true
                        function onSetupFinished(instanceId, result) {
                            if (instanceId !== root.assistant.instanceId) return;
                            modelCard.failure = result && result.ok ? '' : root.t('Ollama did not answer. Choose a model in Settings instead.');
                        }
                    }
                    PentadButton {
                        objectName: 'sidebar-welcome-other-model'
                        visible: !!modelCard.local
                        controlHeight: Metrics.controlSmall
                        variant: 'quiet'
                        text: root.t('Another model')
                        onClicked: if (root.sidebar.services.settings) root.sidebar.services.settings.openPage('models')
                    }
                    PentadButton {
                        objectName: 'sidebar-welcome-choose-model'
                        controlHeight: Metrics.controlSmall
                        variant: 'primary'
                        enabled: !modelCard.connecting
                        text: !modelCard.local ? root.t('Choose a model') : modelCard.connecting ? root.t('Connecting…') : root.t('Use Ollama')
                        onClicked: {
                            if (modelCard.local && modelCard.chat) {
                                modelCard.failure = '';
                                modelCard.chat.connectLocalOllama(root.assistant.instanceId);
                            } else if (root.sidebar.services.settings) {
                                root.sidebar.services.settings.openPage('models');
                            }
                        }
                    }
                }
                // Things to write, set as quoted words and not as buttons: a tap puts them in the
                // field, where they can be changed before they are sent.
                Column {
                    width: parent.width
                    visible: root.modelReady
                    spacing: 0
                    PentadText {
                        leftPadding: Metrics.space2
                        bottomPadding: Metrics.space2
                        text: root.t('Try writing')
                        role: 'caption'
                        color: Theme.tokens.textMuted
                    }
                    Repeater {
                        model: welcome.ideas
                        // A row in the field's own wash with a pencil: it reads as "write this", and a tap
                        // puts the words in the field instead of sending them.
                        delegate: Item {
                            id: idea
                            required property string modelData
                            objectName: 'sidebar-welcome-idea'
                            width: parent.width
                            height: Math.max(Metrics.controlMedium, ideaText.implicitHeight + 2 * Metrics.space2) + Metrics.space1
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: root.t('Write “{words}” in the field', { words: modelData })
                            readonly property bool lit: ideaHover.hovered || idea.activeFocus
                            function use() {
                                root.state.searchQuery = modelData;
                                search.forceActiveFocus();
                                search.cursorPosition = search.text.length;
                            }
                            Keys.onReturnPressed: use()
                            Keys.onSpacePressed: use()
                            ContinuousSurface {
                                anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; bottomMargin: Metrics.space1 }
                                fill: idea.lit ? Theme.tokens.surfaceOverlay : Theme.tokens.layerWash
                                extent: Metrics.radiusSmall
                                Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                            }
                            Glyph {
                                id: ideaMark
                                x: 14
                                y: (parent.height - Metrics.space1 - height) / 2
                                symbol: 'controls/edit'
                                color: idea.lit ? Theme.tokens.accent : Theme.tokens.textMuted
                            }
                            PentadText {
                                id: ideaText
                                x: 48
                                width: parent.width - x - Metrics.space3
                                y: (parent.height - Metrics.space1 - height) / 2
                                text: idea.modelData
                                color: idea.lit ? Theme.tokens.text : Theme.tokens.textMuted
                                wrapMode: Text.Wrap
                            }
                            HoverHandler { id: ideaHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: idea.use() }
                        }
                    }
                }
            }
        }
        // The models that can answer, from every provider in the models document, over the panel
        // right above the field. Local providers first; a pick binds the chat role.
        Item {
            id: modelPicker
            objectName: 'sidebar-model-picker'
            z: 20
            visible: root.pickingModel && search.visible
            anchors { left: parent.left; right: parent.right; bottom: search.top; bottomMargin: Metrics.space2 }
            height: Math.min(pickerColumn.implicitHeight + 2 * Metrics.space2, parent.height - search.height - Metrics.space6 * 2)
            readonly property var choices: ModelRules.roleChoices(root.modelsDocument, 'chat', root.modelSettings ? root.modelSettings.lists : ({}))
            readonly property bool loading: !!root.modelSettings && Object.keys(root.modelSettings.lists || {}).some(id => root.modelSettings.lists[id].state === 'loading')
            ContinuousSurface {
                anchors.fill: parent
                fill: Theme.tokens.surfaceOverlay
                extent: Metrics.radiusCard
            }
            Flickable {
                anchors { fill: parent; margins: Metrics.space2 }
                contentHeight: pickerColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: pickerColumn
                    width: parent.width
                    Repeater {
                        model: modelPicker.choices
                        delegate: Item {
                            id: choiceRow
                            required property var modelData
                            required property int index
                            readonly property bool firstOfProvider: index === 0 || modelPicker.choices[index - 1].providerId !== modelData.providerId
                            readonly property bool current: !!root.chatModel && root.chatModel.value === modelData.value
                            objectName: 'sidebar-model-choice'
                            width: parent.width
                            // A provider's name over its first model; a gap before every provider but the first.
                            readonly property real head: firstOfProvider ? (index > 0 ? 40 : 28) : 0
                            height: head + Metrics.controlMedium
                            PentadText {
                                visible: choiceRow.firstOfProvider
                                x: Metrics.space3
                                anchors { bottom: parent.top; bottomMargin: -choiceRow.head + Metrics.space1 }
                                text: choiceRow.modelData.providerName + (choiceRow.modelData.local ? ' · ' + root.t('on this computer') : '')
                                role: 'caption'
                                color: Theme.tokens.textMuted
                            }
                            ContinuousSurface {
                                x: 0; y: choiceRow.head
                                width: parent.width; height: Metrics.controlMedium
                                fill: choiceHover.hovered ? Qt.alpha(Theme.tokens.text, Metrics.stateHover) : 'transparent'
                                extent: Metrics.radiusSmall
                            }
                            PentadText {
                                x: Metrics.space3
                                y: choiceRow.head + (Metrics.controlMedium - height) / 2
                                width: parent.width - x - 40
                                text: choiceRow.modelData.model
                                color: choiceRow.current ? Theme.tokens.text : Theme.tokens.textMuted
                                font.weight: choiceRow.current ? Font.Medium : Font.Normal
                                wrapMode: Text.WrapAnywhere
                            }
                            PentadIcon {
                                visible: choiceRow.current
                                x: parent.width - 32
                                y: choiceRow.head + (Metrics.controlMedium - height) / 2
                                source: Qt.resolvedUrl('../../assets/icons/material/controls/check-symbolic.svg')
                                pixelSize: Metrics.panelIcon
                                color: Theme.tokens.accent
                                Accessible.ignored: true
                            }
                            HoverHandler { id: choiceHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: root.pickModel(choiceRow.modelData) }
                            Accessible.role: Accessible.Button
                            Accessible.name: choiceRow.modelData.model + ', ' + choiceRow.modelData.providerName
                        }
                    }
                    PentadText {
                        visible: !modelPicker.choices.length
                        width: parent.width
                        height: Metrics.controlMedium
                        leftPadding: Metrics.space3
                        verticalAlignment: Text.AlignVCenter
                        text: modelPicker.loading ? root.t('Asking the providers…') : root.t('No provider lists a chat model')
                        color: Theme.tokens.textMuted
                    }
                    Rectangle {
                        width: parent.width; height: 1
                        color: Theme.tokens.layerTrack
                    }
                    Item {
                        objectName: 'sidebar-model-manage'
                        width: parent.width
                        height: Metrics.controlMedium
                        ContinuousSurface {
                            anchors.fill: parent
                            fill: manageHover.hovered ? Qt.alpha(Theme.tokens.text, Metrics.stateHover) : 'transparent'
                            extent: Metrics.radiusSmall
                        }
                        PentadText {
                            x: Metrics.space3
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.t('Add models and keys…')
                            color: Theme.tokens.textMuted
                        }
                        HoverHandler { id: manageHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: {
                                root.pickingModel = false;
                                if (root.sidebar.services.settings) root.sidebar.services.settings.openPage('models');
                            }
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: root.t('Add models and keys…')
                    }
                }
            }
        }
        // One assistant thread, or the list of them, over the whole sheet under the grip.
        Item {
            id: threadPage
            objectName: 'sidebar-thread-page'
            anchors { left: parent.left; right: parent.right; top: sheetTop.bottom; topMargin: Metrics.space2; bottom: parent.bottom }
            opacity: root.threadShown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { PentadEffectsAnimation {} }
            ThreadView {
                id: threadView
                anchors.fill: parent
                visible: root.page === 'thread'
                services: root.sidebar.services
                threadId: root.threadId
                onBack: root.leaveThread()
                onRemoved: root.leaveThread()
            }
            ThreadList {
                anchors.fill: parent
                visible: root.page === 'chats'
                services: root.sidebar.services
                onBack: root.leaveThread()
                onOpenThread: id => root.openThread(id)
                onNewThread: root.newThread()
            }
        }
    }
}
