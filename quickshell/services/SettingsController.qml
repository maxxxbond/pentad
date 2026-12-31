pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import '../logic/chat.mjs' as ChatLogic
import '../logic/change-journal.mjs' as Journal
import '../logic/language-picker.mjs' as LanguagePicker
import '../logic/settings-bindings.mjs' as Bindings
import '../logic/settings-catalog.mjs' as Catalog
import '../logic/settings-controller.mjs' as Logic
import '../logic/settings-nav.mjs' as Nav
import '../logic/settings-state.mjs' as State
import '../logic/workspaces.mjs' as Workspaces

QtObject {
    id: root

    required property var services
    property bool open: false
    signal windowRequested()
    property real transparencyPreview: -1
    property string accentPreview: ""
    property string pageId: Nav.initialNav(Catalog.pages).pageId
    // A bar tool whose panel the page should open (a search hit inside that panel asks for it).
    property string toolRequest: ""
    property string fieldRequest: ""
    property string parentPage: ""
    // One exact hotkey row requested by an in-process conflict notice.
    property string shortcutRequest: ""
    property string tabId: Nav.initialNav(Catalog.pages).tabId
    property string query: ''
    // Each actual visit to a Settings page/tab is a distinct manual session. A
    // hidden controller, welcome wizard, reset/undo or external save is not included.
    property string journalSession: ''
    property int journalOrdinal: 0
    property double journalLastAt: 0
    function rotateJournalSession() {
        journalSession = '';
        journalOrdinal = 0;
        journalLastAt = 0;
    }
    onOpenChanged: rotateJournalSession()
    onPageIdChanged: { rotateJournalSession(); if (pageId !== 'shortcuts') shortcutRequest = ''; }
    onTabIdChanged: rotateJournalSession()
    onWidgetIdChanged: rotateJournalSession()
    onFlowChanged: rotateJournalSession()
    function journalMeta(item, document, value) {
        if (!open || widgetId || flow || !recordUndo || welcomeOpen
            || !Journal.journaledDocuments.includes(document)
            || !Journal.diffDocuments(services.config.documents[document], value).length)
            return null;
        const page = Catalog.pages.find(entry => entry.id === pageId);
        if (!page || !(page.sections || []).some(section =>
            (!section.tab || section.tab === tabId) && (section.items || []).some(candidate =>
                candidate.key === item.key && candidate.document === item.document && candidate.path === item.path))) return null;
        const now = Date.now();
        if (!journalSession || now - journalLastAt > 300000 || now < journalLastAt) {
            rotateJournalSession();
            journalSession = 's' + now.toString(36) + '-' + Math.floor(Math.random() * 0x100000000).toString(36);
        }
        journalLastAt = now;
        return {source: 'settings', session: journalSession, sessionOrdinal: ++journalOrdinal,
            sessionLabel: page.label, label: item.label || ''};
    }
    property string pendingId: ''
    property string pendingKey: ''
    property string error: ''
    property string flow: ''
    // The welcome tour (shell/WelcomeWindow.qml): open on a fresh start or from Settings → About.
    property bool welcomeOpen: false
    // Edit layout (shell/LayoutEditWindow.qml): the bar's sections and the right menu as drop targets over the desktop.
    property bool layoutEditOpen: false
    // The first open creates the write queue. Settings owns it across window closes.
    property LayoutEditSession _layoutEditSession: null
    readonly property LayoutEditSession layoutEditSession: _layoutEditSession
    readonly property Component layoutSessionFactory: Component {
        LayoutEditSession {
            config: root.services.config
            readOnly: root.services.preview === true || root.services.safeMode === true
        }
    }
    // The live bar of each output, by output name, for the layout editor.
    property var layoutBars: ({})
    function registerLayoutBar(outputId, bar) {
        const next = Object.assign({}, layoutBars);
        if (bar)
            next[outputId] = bar;
        else
            delete next[outputId];
        layoutBars = next;
    }
    // Room the layout editor asks one output's bar to open while a widget is carried:
    // { output, slots: { slot: { instanceId: width } } } ('' stands for the end of the slot), or null.
    property var layoutGaps: null
    property int welcomeStep: 0
    property var checkpoints: ({})
    property var checkpointRequests: ({})
    readonly property var actionDocuments: ['layout', 'theme']
    // Instance id of the widget whose settings replace the page, or ''.
    property string widgetId: ''
    // '' | 'saving' | 'saved' | 'undo', shown in the page header.
    property string status: ''
    property var pendingChange: null
    property var lastChange: null
    property var resetQueue: []
    property bool recordUndo: true
    // Documents written only after their last read succeeded (a broken hand-edited file is never
    // replaced by defaults), and whose save is retried once after a reload on `conflict`.
    readonly property var guardedDocuments: ['models']
    // The commit in flight, for that one retry: { item, value, recordUndo, retried }.
    property var pendingCommit: null
    property string retryReload: ''

    function openWidget(instanceId) {
        widgetId = instanceId === undefined || instanceId === null ? '' : String(instanceId);
        return widgetId !== '';
    }

    function closeWidget() {
        widgetId = '';
    }

    function modified(page) {
        return State.modifiedItems(services.config.documents, page);
    }

    function resetPage(targetPageId) {
        if (pendingId) return false;
        const page = typeof targetPageId === 'object' && targetPageId !== null ? targetPageId
            : Catalog.pages.find(function(entry) { return entry.id === targetPageId; });
        const items = modified(page);
        if (items.length === 0) return false;
        lastChange = null;
        resetQueue = items;
        nextReset();
        return true;
    }

    function nextReset() {
        const item = resetQueue[0];
        resetQueue = resetQueue.slice(1);
        recordUndo = false;
        const requestId = commit(item, item.default);
        recordUndo = true;
        if (!requestId) {
            resetQueue = [];
            status = '';
        }
    }

    function undo() {
        if (pendingId || !lastChange) return false;
        const change = lastChange;
        lastChange = null;
        status = '';
        recordUndo = false;
        const requestId = commit(change.item, change.previous);
        recordUndo = true;
        return requestId !== '';
    }

    property Timer statusTimer: Timer {
        interval: 1200
        onTriggered: {
            if (root.status === 'saved' && root.lastChange) {
                root.status = 'undo';
                interval = 5000;
                restart();
            } else {
                root.status = '';
                interval = 1200;
            }
        }
    }

    function currentState() {
        return { pendingId: pendingId, pendingKey: pendingKey, error: error };
    }

    function applyState(state) {
        pendingKey = state.pendingKey;
        error = state.error;
        // Fields finish their optimistic edit when the ticket changes. Publish its result first.
        pendingId = state.pendingId;
    }

    // Pages that moved into a tab of another page keep working for IPC and older callers.
    // Older page ids that live on another page now: Bar tools is a tab of Bar, Wallpaper is part of
    // Wallpaper & appearance.
    readonly property var pageAliases: ({ 'bar-tools': { pageId: 'bar', tabId: 'tools' }, 'wallpaper': { pageId: 'appearance' } })
    // The Wallpaper & appearance page's shared state: the screen the gallery chooses for ("" for every
    // screen; picked on the hero's screens or the gallery), the image the pointer rests on in the gallery
    // (the screens preview it), and the transient hold on the eye. No window state is saved or changed.
    property string wallpaperTarget: ''
    property string wallpaperHover: ''
    property bool peeking: false
    onWallpaperTargetChanged: peeking = false
    function peekingOn(output) {
        return open && peeking && pageId === 'appearance' && !query && !widgetId && !flow && !!output
            && (!wallpaperTarget || wallpaperTarget === output);
    }

    function openShortcut(actionId) {
        const hotkeys = services.hotkeys;
        if (!hotkeys || !hotkeys.actions.some(item => item.id === actionId && !item.fixed && !item.pointer)) return false;
        openPage('shortcuts');
        shortcutRequest = actionId;
        hotkeys.read();
        return true;
    }

    function openField(page, key) {
        const target = Nav.fieldTarget(Catalog.pages, page, key);
        openPage(target ? target.pageId : page, target ? target.tabId : '');
        if (target) fieldRequest = key;
    }

    function openPage(requestedId, requestedTab) {
        fieldRequest = '';
        shortcutRequest = '';
        const current = { pageId: pageId, tabId: tabId, query: query };
        let nav = current;
        if (requestedId !== undefined && requestedId !== null && requestedId !== '') {
            const alias = pageAliases[requestedId];
            const target = alias ? alias.pageId : requestedId;
            const known = Catalog.pages.some(function(page) { return page.id === target; });
            nav = known ? Nav.selectPage(current, Catalog.pages, target) : Nav.initialNav(Catalog.pages);
            if (known && alias && alias.tabId) nav = Nav.selectTab(nav, Catalog.pages, alias.tabId);
            if (known && requestedTab) nav = Nav.selectTab(nav, Catalog.pages, requestedTab);
        }
        const destination = Catalog.pages.find(entry => entry.id === nav.pageId);
        parentPage = destination?.sidebarParent || '';
        pageId = nav.pageId;
        tabId = nav.tabId;
        query = nav.query;
        flow = '';
        widgetId = '';
        if (open) windowRequested();
        open = true;
        return true;
    }

    function close() {
        shortcutRequest = '';
        flow = '';
        widgetId = '';
        peeking = false;
        wallpaperHover = '';
        transparencyPreview = -1;
        accentPreview = '';
        open = false;
    }

    // The layout's write queue and Undo, made on first use (the editor or `pentad layout`).
    function layoutSession() {
        if (!_layoutEditSession)
            _layoutEditSession = layoutSessionFactory.createObject(root);
        return _layoutEditSession;
    }

    // Opens the layout editor on the focused screen; the Settings window steps aside for it.
    function openLayoutEdit() {
        if (!layoutSession())
            return false;
        close();
        layoutEditOpen = true;
        return true;
    }
    // For a shortcut: opens the editor, or closes it when it is open.
    function toggleLayoutEdit() {
        if (!layoutEditOpen)
            return openLayoutEdit();
        closeLayoutEdit();
        return true;
    }
    function closeLayoutEdit() {
        layoutGaps = null;
        layoutEditOpen = false;
    }

    // The marks on vertical videos are placed in the media tool of the left panel: Settings steps aside,
    // and the panel opens on the focused screen with Vertical video chosen.
    function openVideoMarks() {
        const workspace = services.toolWorkspace;
        const focused = Workspaces.focusedOutput(services.hyprland ? services.hyprland.state : null);
        if (!workspace || !services.popups || !focused)
            return false;
        close();
        workspace.requestAction('pentad.media', 'media.vertical');
        services.popups.open('left', focused.name);
        return true;
    }

    function openWelcome() {
        close();
        welcomeStep = 0;
        welcomeOpen = true;
        return true;
    }
    // Ends the tour and remembers it, so it does not come back on the next start.
    function finishWelcome(thenOpenSettings) {
        welcomeOpen = false;
        const config = services.config;
        const current = config && config.documents ? config.documents.interface : null;
        if (config && current && current.welcomed !== true && !services.preview)
            config.save('interface', Object.assign({}, current, { welcomed: true }));
        if (thenOpenSettings) open = true;
    }

    function setQuery(text) {
        query = text === undefined || text === null ? '' : String(text);
    }

    function commit(item, value, retried) {
        if (!Logic.canCommit(currentState())) return '';
        if (guardedDocuments.indexOf(item.document) >= 0) {
            const ready = ChatLogic.documentWritable(item.document, services.config.documentStates);
            if (!ready.ok) {
                error = ChatLogic.documentFailureMessage(ready, function(source, args) { return services.text(source, args); }) || ready.reason;
                return '';
            }
        }
        const checked = Bindings.commitCheck(services.config.documents, item, value);
        if (!checked.ok) {
            error = checked.message || 'invalid';
            return '';
        }
        const previous = item.document !== undefined ? Bindings.readValue(services.config.documents, item) : undefined;
        const requestId = services.config.save(checked.name, checked.document, undefined, journalMeta(item, checked.name, checked.document));
        const reduced = Logic.reduceCommit(currentState(), item.key, requestId);
        if (!reduced.accepted) return '';
        applyState(reduced.state);
        pendingCommit = { item: item, value: value, recordUndo: recordUndo, retried: retried === true,
            preview: checked.name === "theme" || checked.name === "wallpaper" ? checked.document : null };
        pendingChange = recordUndo && item.document !== undefined ? { item: item, previous: previous } : null;
        status = 'saving';
        statusTimer.stop();
        return requestId;
    }

    function runAction(name) {
        const target = Nav.linkTarget(Catalog.pages, name);
        if (target) {
            const origin = pageId;
            openPage(target.pageId, target.tabId);
            if (parentPage && origin !== pageId) parentPage = origin;
            return true;
        }
        if (name === 'screenshots.open') return services.screenshot.openSettings();
        if (name === 'videomarks.open') return openVideoMarks();
        if (name === 'gamehub.open') {
            if (!services.instantReplay) return false;
            services.instantReplay.openHub("");
            return true;
        }
        if (name === 'welcome.open') return openWelcome();
        if (name === 'translations.help') {
            if (services.preview) return false;
            return Qt.openUrlExternally(LanguagePicker.translateGuide);
        }
        if (name === 'layout.edit') return openLayoutEdit();
        if (name === 'layout.edit.toggle') return toggleLayoutEdit();
        if (name === 'hotkeys.reset') { if (services.hotkeys) services.hotkeys.resetAll(); return !!services.hotkeys; }
        if (name === 'widgets.add') {
            flow = 'add-widget';
            return true;
        }
        if (name === 'config.checkpoint') {
            const requests = Object.assign({}, checkpointRequests);
            actionDocuments.forEach(function(document) { requests[services.config.checkpoint(document)] = document; });
            checkpointRequests = requests;
            return true;
        }
        if (name === 'config.restore') {
            if (pendingId) return false;
            const ready = actionDocuments.filter(function(document) { return !!checkpoints[document]; });
            if (ready.length === 0) return false;
            ready.forEach(function(document) { services.config.restore(document, checkpoints[document]); });
            return true;
        }
        return false;
    }

    function finishRetryReload(result) {
        const again = pendingCommit;
        retryReload = '';
        pendingCommit = null;
        pendingId = '';
        pendingKey = '';
        if (!again || !result || result.ok !== true) {
            error = result && (result.message || result.reason) || 'conflict';
            pendingChange = null;
            resetQueue = [];
            status = '';
            return;
        }
        recordUndo = again.recordUndo;
        const requestId = commit(again.item, again.value, true);
        recordUndo = true;
        if (!requestId) status = '';
    }

    property Connections configEvents: Connections {
        target: root.services.config
        function onCommandFinished(requestId, result) {
            if (root.checkpointRequests[requestId] !== undefined) {
                const document = root.checkpointRequests[requestId];
                const requests = Object.assign({}, root.checkpointRequests);
                delete requests[requestId];
                root.checkpointRequests = requests;
                if (result && result.ok && result.checkpointId)
                    root.checkpoints = Object.assign({}, root.checkpoints, { [document]: result.checkpointId });
                return;
            }
            if (root.retryReload !== '' && requestId === root.retryReload) {
                root.finishRetryReload(result);
                return;
            }
            const wasPending = root.pendingId !== '' && root.pendingId === requestId;
            const again = wasPending ? root.pendingCommit : null;
            if (again && !again.retried && result && result.reason === 'conflict'
                    && root.guardedDocuments.indexOf(again.item.document) >= 0) {
                // The file changed underneath: read it once more and apply the same change to it.
                root.retryReload = root.services.config.reload(again.item.document);
                root.pendingId = root.retryReload;
                return;
            }
            if (wasPending) root.pendingCommit = null;
            root.applyState(Logic.reduceFinished(root.currentState(), requestId, result));
            if (!wasPending) return;
            if (root.error !== '') {
                root.rotateJournalSession();
                root.pendingChange = null;
                root.resetQueue = [];
                root.status = '';
                return;
            }
            if (root.pendingChange) root.lastChange = root.pendingChange;
            root.pendingChange = null;
            if (root.resetQueue.length > 0) {
                root.nextReset();
                return;
            }
            root.status = 'saved';
            root.statusTimer.interval = 1200;
            root.statusTimer.restart();
        }
    }
}
