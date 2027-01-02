import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import '../logic/spotlight-apps.mjs' as Apps
import '../logic/spotlight-presentation.mjs' as Presentation
import '../logic/launch-profile-view.mjs' as LaunchProfiles
import '../logic/window-activation.mjs' as Activation
import '../logic/spotlight-providers.mjs' as Search
import '../logic/spotlight-intent.mjs' as Intent
import '../logic/spotlight-personalization.mjs' as Personalization
import '../logic/spotlight-saved-actions.mjs' as Saved
import '../logic/spotlight-game-identity.mjs' as GameIdentity
import '../logic/game-hub.mjs' as GameHubLogic
import '../logic/spotlight-filters.mjs' as Filters
import '../logic/clipboard-recovery.mjs' as ClipboardRecovery
import '../logic/spotlight-dispatch.mjs' as Dispatch
import '../logic/spotlight-sources.mjs' as Sources
import '../logic/settings-catalog.mjs' as SettingsCatalog
import '../logic/snippets.mjs' as Snippets
import '../logic/bar-tools.mjs' as BarTools
import './bar-action-effects.mjs' as BarEffects
import '../logic/workspaces.mjs' as Workspaces
import '../logic/spotlight-contributions.mjs' as ContributionLogic
import '../logic/spotlight-file-actions.mjs' as FileActions
import '../logic/spotlight-text-actions.mjs' as TextActions
import '../logic/spotlight-tool-commands.mjs' as ToolCommands

QtObject {
    id: root
    required property var services
    property bool visible: false
    property string outputName: ''
    property string query: ''
    property string page: 'results'
    property int selectedIndex: 0
    property int actionIndex: 0
    property string error: ''
    property string status: ''
    property var folderFallback: null
    readonly property bool canOpenContainingFolder: visible && !pending && !!folderFallback
        && selectedResult?.id === folderFallback.id && selectedResult?.preview?.path === folderFallback.path
    readonly property string fileRevealLabel: canOpenContainingFolder ? tr('Open containing folder') : tr('Show in folder')
    property bool searchPending: false
    property bool actionPending: false
    readonly property bool pending: searchPending || actionPending
    property var results: []
    // The text the current results were ranked for.
    property string rankedQuery: ''
    readonly property var selectedResult: results[selectedIndex] || null
    // Prepare from the native observable model, not from launch history.
    // Only a changed duplicate winner invalidates this prepared catalog.
    readonly property var catalogPlan: Apps.prepareApplicationCatalog(DesktopEntries.applications.values)
    readonly property string catalogPreferredKey: catalogPlan.preferenceKey(history)
    readonly property var catalog: catalogPlan.prepared ? catalogPlan.resolve(JSON.parse(catalogPreferredKey))
        : Apps.indexApplications(DesktopEntries.applications.values, JSON.parse(catalogPreferredKey))
    property var history: Dispatch.emptyHistory()
    // Only the visible nonempty search owns a derived metadata cache. Replacing
    // the catalog (even with the same length) or clearing/closing drops it.
    readonly property bool appSearchCacheWanted: visible && query.trim().length > 0 && catalog.length >= 100
    readonly property var appSearchCache: appSearchCacheWanted ? Search.createAppSearchCache(catalog) : null
    property var previousAppSearchCache: null
    onAppSearchCacheChanged: {
        if (previousAppSearchCache && previousAppSearchCache !== appSearchCache)
            previousAppSearchCache.dispose()
        previousAppSearchCache = appSearchCache
    }
    // These are derived from immutable config/catalog replacements, not from individual letters.
    // Empty Home and the closed launcher hold neither derived index.
    readonly property var configuredAliasLists: [services.config.documents.spotlight?.appAliases || [],
        services.config.documents.spotlight?.launchAliases || []]
    readonly property bool aliasIndexWanted: visible && query.trim().length > 0
        && (configuredAliasLists[0].length > 0 || configuredAliasLists[1].length > 0)
    // QML may notify a var binding even when the object identity has not changed.
    // These small primitive keys invalidate only for relevant configuration/source changes.
    readonly property string aliasConfigKey: aliasIndexWanted ? JSON.stringify(configuredAliasLists) : ''
    readonly property string aliasReservedKey: aliasIndexWanted
        ? JSON.stringify(Array.from(new Set(sources.map(source => source.keyword).filter(Boolean))).sort()) : ''
    readonly property var aliasIndex: {
        if (!aliasIndexWanted || !aliasConfigKey || !aliasReservedKey) return null;
        const lists = JSON.parse(aliasConfigKey);
        return Personalization.compileAliasIndex(lists[0], JSON.parse(aliasReservedKey), lists[1]);
    }
    readonly property string savedConfiguredKey: services.config.documents.spotlight?.savedActions?.length
        && (services.preview || services.config.documentStates.spotlight?.kind === 'ready')
        ? JSON.stringify(services.config.documents.spotlight.savedActions) : ''
    readonly property string savedActionConfigKey: visible ? savedConfiguredKey : ''
    readonly property var savedActionIndex: savedActionConfigKey
        ? Saved.compileSavedActions(JSON.parse(savedActionConfigKey), catalog,
            gamesDedupEnabled ? sourceItems.games || [] : [], commands) : null
    onSavedConfiguredKeyChanged: if (visible && !choosingWindowsFor) queryTimer.restart()
    readonly property bool gamesDedupEnabled: sources.some(source => source.id === 'games')
    readonly property string steamSourceKey: visible && gamesDedupEnabled
        ? JSON.stringify(GameIdentity.steamSourceIds(sourceItems.games || [])) : ''
    readonly property var steamRoutes: visible && (gamesDedupEnabled || configuredAliasLists[1].some(item => item.target.kind === 'game') || gameActivityWanted)
        ? GameIdentity.steamIdentity(catalog, steamSourceKey ? JSON.parse(steamSourceKey) : []) : null
    // Two explicit existing settings are required. No new tracker or query leaves Spotlight.
    readonly property bool gameActivityWanted: visible && !services.preview && !services.safeMode
        && services.config.documents.spotlight?.useGameActivity === true && services.gameHub?.countPlayTime === true
    readonly property var weeklyGameSeconds: {
        if (!gameActivityWanted || !steamRoutes) return null;
        if (!steamRoutes.keys.length) return Object.create(null);
        // Read the same built-in history once, with one calendar boundary for every route.
        return GameHubLogic.weeklyPlayTotals(services.gameHub.playTime, steamRoutes.keys, GameHubLogic.dayOf(new Date()));
    }
    readonly property var rankingHistory: steamRoutes
        ? GameIdentity.projectGameHistory(history, steamRoutes, weeklyGameSeconds) : history
    readonly property bool dedupIndexWanted: visible && query.trim().length >= 2 && gamesDedupEnabled
        && Intent.detectIntent(query).mode === 'all' && Sources.gamesQueryText(query) === null
    readonly property string gameDedupKey: dedupIndexWanted
        ? JSON.stringify(Array.from(new Set(Sources.sourceDuplicateLinks([sourceItems.games]))).sort()) : ''
    readonly property var dedupCatalog: dedupIndexWanted && gameDedupKey
        ? GameIdentity.restoreSteamApps(catalog, Sources.withoutSourceLinks(catalog, JSON.parse(gameDedupKey)), steamRoutes) : null
    property var clipboard: []
    // One query-independent native list request per active clipboard visit.
    // No completed list reply is reused as a substitute for a fresh read.
    property var clipboardFlight: null
    property int clipboardPreviewEpoch: 0
    readonly property bool clipboardMode: query.trim() === 'cb' || query.trim().startsWith('cb ')
    property string clipboardRecovery: ''
    property bool clipboardWatchWanted: false
    readonly property bool clipboardWatching: clipboardWatchWanted && clipboardWatch.running
    readonly property string clipboardRecoveryAction: ClipboardRecovery.recoveryAction(clipboardRecovery, clipboardWatching)
    function applyClipboardReply(result) {
        const entries = result.ok ? Search.parseCliphistList(result.text) : [];
        if (!result.ok || !Search.sameClipboardEntries(clipboard, entries)) {
            clearClipboardPreviews();
            clipboard = entries;
        }
        clipboardRecovery = ClipboardRecovery.clipboardRecovery(result, clipboardWatching);
    }
    function clearClipboardPreviews() {
        clipboardPreviewEpoch++;
        selectionTimer.stop();
        selectionImage = ''; selectionText = null; previewImage = '';
        imageCache.clear(); textCache.clear();
    }
    function releaseClipboard() {
        // Retire both the native reply and any pending decode for this visit.
        const hadRows = results.some(item => item.category === 'clipboard');
        if (!clipboardFlight && !clipboard.length && !hadRows && !imageCache.size && !textCache.size
                && !selectionText && !selectionImage && !clipboardMode) return;
        clipboardFlight = null;
        clipboard = [];
        clearClipboardPreviews();
        clipboardRecovery = '';
        dispatcher.cancel();
        dispatcher = Dispatch.createSearchDispatcher([]);
        if (hadRows) { results = []; selectedIndex = 0; }
        if (session.results.some(item => item.category === 'clipboard')) {
            session.results = []; session.selected = 0;
        }
    }
    function requestClipboardList(token) {
        if (!visible || !clipboardMode || services.preview || services.safeMode) {
            applyClipboardReply({ok:false,reason:'denied'});
            accept(token);
            return;
        }
        // The list does not depend on search text. A second search while it
        // is in flight waits for the same reply, but only its latest token
        // may publish. Every search after completion still asks cliphist.
        if (clipboardFlight && session.live(clipboardFlight.token)) {
            clipboardFlight.token = token;
            return;
        }
        const flight = {token};
        clipboardFlight = flight;
        requestLatest('clipboard-list', {operation:'clipboard-list'}, result => {
            if (clipboardFlight !== flight) return;
            clipboardFlight = null;
            const latest = flight.token;
            if (!session.current(latest) || !visible || !clipboardMode || services.preview || services.safeMode) return;
            applyClipboardReply(result);
            accept(latest);
        });
    }
    function retryClipboard() {
        if (!visible || !clipboardMode || pending || services.preview || services.safeMode) return false;
        error = ''; clipboardRecovery = ''; search(); return true;
    }
    function recoverClipboard() {
        if (!visible || !clipboardMode || pending || services.preview || services.safeMode) return false;
        if (clipboardRecoveryAction === 'setup') {
            if (!services.settings) return false;
            close(); services.settings.openPage('setup'); return true;
        }
        if (clipboardRecoveryAction !== 'start') return retryClipboard();
        // Recheck before enabling: another desktop may have started its watcher meanwhile.
        const token = session.token();
        actionPending = true;
        request({operation: 'clipboard-list'}, reply => {
            if (!session.live(token)) return;
            actionPending = false;
            if (!session.current(token) || !clipboardMode || services.preview || services.safeMode) return;
            applyClipboardReply(reply);
            if (clipboardRecoveryAction !== 'start') { accept(token); return; }
            clipboardWatchWanted = true;
            clipboardWatch.running = true;
        });
        return true;
    }
    function stopClipboardWatch() {
        clipboardWatchWanted = false;
        clipboardWatch.running = false;
    }
    // Opt-in, session only: this process belongs to the shell, not the Spotlight window.
    // Ignore nil/clear/sensitive and unknown states, including old unsupported wl-paste versions.
    property Process clipboardWatch: Process {
        command: ['wl-paste', '--watch', 'sh', '-c', 'if [ "$CLIPBOARD_STATE" = data ]; then exec cliphist store; fi']
        stdout: SplitParser { onRead: line => {} }
        stderr: SplitParser { onRead: line => {} }
        onStarted: root.clipboardWatchRefresh.restart()
        onExited: function(code) {
            if (!root.clipboardWatchWanted) return;
            root.clipboardWatchWanted = false;
            root.clipboardWatchRefresh.stop();
            if (root.visible && root.clipboardMode) root.clipboardRecovery = 'watch-failed';
        }
    }
    property Timer clipboardWatchRefresh: Timer {
        interval: 450
        onTriggered: if (root.visible && root.clipboardMode && !root.pending) root.retryClipboard()
    }
    property Connections clipboardSafety: Connections {
        target: root.services
        ignoreUnknownSignals: true
        function onSafeModeChanged() {
            if (root.services.safeMode) {
                root.stopClipboardWatch();
                if (root.visible && root.clipboardMode) root.close();
                else root.releaseClipboard();
            }
        }
        function onPreviewChanged() {
            if (root.services.preview) {
                root.stopClipboardWatch();
                if (root.visible && root.clipboardMode) root.close();
                else root.releaseClipboard();
            }
        }
    }
    property var files: []
    // The text `files` answers; the live index ranks its files for exactly this text.
    property string filesQuery: ''
    readonly property bool askDraftAvailable: !services.preview && !services.safeMode && !!services.assistant?.active
        && services.assistant.loaded === true && services.assistant.storeReady === true && !!services.toolWorkspace
    // Metadata scan status is separate from launch/clipboard confirmations.
    property string fileSearchNotice: ''
    // Open windows, read from Hyprland when Spotlight opens.
    property var windows: []
    // Every open window, read on open too: an app result switches to its window instead of launching again.
    property var openWindows: []
    property var choosingWindowsFor: null
    // Result sources: the built-in ones and those widget manifests declare under "spotlight".
    readonly property string helpersDir: services.config.helperPath.replace(/\/[^/]*$/, '')
    readonly property var builtinSources: [
        { id: 'ssh', title: 'SSH hosts', keyword: 'ssh', icon: 'asset:tabler/plug-connected-symbolic.svg', cacheSeconds: 300 },
        { id: 'vscode', title: 'Projects', keyword: 'code', icon: 'asset:material/tools/code-symbolic.svg', cacheSeconds: 120 },
        { id: 'tmux', title: 'Terminal sessions', keyword: 'tmux', icon: 'asset:tabler/device-desktop-symbolic.svg', cacheSeconds: 0 },
        { id: 'obsidian', title: 'Notes', keyword: 'notes', icon: 'asset:material/planner-review-symbolic.svg', cacheSeconds: 120 },
        { id: 'captures', title: 'Captures', keyword: 'shot', icon: 'asset:material/screenshot-region-symbolic.svg', cacheSeconds: 0 },
        { id: 'games', title: 'Games', keyword: 'game', icon: 'asset:spotlight/game.svg', cacheSeconds: 120 }
    ].filter(source => (services.config.documents.spotlight?.sources || {})[source.id] !== false)
        .map(source => Object.assign(Sources.parseSourceDeclaration(Object.assign({}, source, {
            list: ['python3', helpersDir + '/pentad_sources.py', source.id] })), { title: tr(source.title), cwd: '' }))
    readonly property var pluginSources: {
        const found = [];
        const catalog = services.plugins?.catalog || {};
        for (const id of Object.keys(catalog)) {
            const entry = catalog[id], spotlight = entry?.manifest?.spotlight;
            if (!spotlight || !Array.isArray(spotlight.sources) || (services.config.documents.spotlight?.sources || {})[id] === false) continue;
            const folder = decodeURIComponent(String(entry.baseUrl || '').replace(/^file:\/\//, '')).replace(/\/[^/]*\.json$/, '').replace(/\/$/, '');
            for (const raw of spotlight.sources.slice(0, 8)) {
                const source = Sources.parseSourceDeclaration(raw, id);
                if (!source || !folder.startsWith('/')) continue;
                // "./list" names a program inside the widget's folder; icons may too.
                if (source.list[0].startsWith('./')) source.list[0] = folder + source.list[0].slice(1);
                if (source.icon.startsWith('./')) source.icon = folder + source.icon.slice(1);
                source.cwd = folder;
                found.push(source);
            }
        }
        return found;
    }
    // The person's text snippets, listed from their document rather than by a program.
    readonly property var snippetSource: ({ id: 'snippets', title: tr('Snippets'), keyword: 'snip', global: true, commands: false,
        query: false, icon: 'asset:material/tools/text-snippet-symbolic.svg' })
    readonly property var snippetItems: services.safeMode || (services.config.documents.spotlight?.sources || {}).snippets === false
        ? [] : Snippets.spotlightItems(services.config.documents.snippets, clipboardPastes)
    readonly property var sources: builtinSources.concat(pluginSources)
    // Items by source id, and when each was listed; a source is listed again after its cacheSeconds.
    property var sourceItems: ({})
    property var sourceListed: ({})
    // For query sources: the typed text their items in sourceItems answer.
    property var sourceAnswered: ({})
    readonly property var toolCommands: !services.preview && !services.safeMode && services.toolWorkspace && services.plugins
        ? ToolCommands.toolCommands(services.plugins.catalog, (source,args) => tr(source,args)) : []
    onToolCommandsChanged: if (visible && !choosingWindowsFor) queryTimer.restart()
    readonly property var commands: Sources.shellCommands({ pages: SettingsCatalog.pages, tools: BarTools.barTools,
        modes: services.modes ? services.modes.items.map(mode => Object.assign({}, mode, { name: services.modes.nameOf(mode) })) : [],
        text: (source, args) => tr(source, args) }).concat(toolCommands)
    readonly property bool windowsEnabled: services.config.documents.spotlight?.windows !== false
    // pentad-find, the live file index; false once it turned out not to be installed.
    property bool fileIndexAvailable: services.config.documents.spotlight?.fileIndex !== false
    // Clipboard image shown in the preview pane for the selected entry; decoded lazily.
    property string selectionImage: ''
    // Full text of the selected clipboard entry as { text, length, lines }, or null until decoded:
    // cliphist lists every entry folded into one 100-character line.
    property var selectionText: null
    property var textCache: new Map()
    // The window Spotlight opened over, { address, class }; a clipboard entry is pasted there.
    property var pasteTarget: null
    property var pendingPaste: null
    readonly property bool clipboardPastes: (services.config.documents.spotlight?.clipboardEnter || 'paste') === 'paste'
        && !!pasteTarget
    // Decoded clipboard images by cliphist id, oldest first; held in memory until Spotlight closes.
    property var imageCache: new Map()
    readonly property int imageCacheLimit: 8
    // Direction of the last arrow move, so the neighbour ahead is decoded before it is reached.
    property int moveDirection: 1
    property var emojiRecords: ({})
    property var emojiLayouts: []
    property bool layoutsLoaded: false
    // Steam game icons from its library cache (appid to file), read once on the first open.
    property var steamIcons: ({})
    property bool steamIconsRequested: false
    property string previewImage: ''
    property var session: new Dispatch.LauncherSession()
    property var dispatcher: Dispatch.createSearchDispatcher([])
    readonly property var emojiOptions: ({
        languages: services.config.documents.spotlight?.emoji?.languages,
        locales: [services.config.documents.interface.language, Qt.locale().name,
            Quickshell.env('LANGUAGE'), Quickshell.env('LANG')],
        layouts: emojiLayouts,
        displayLocale: services.config.documents.interface.language || Qt.locale().name
    })
    readonly property var launchLinks: services.networkSettings?.links || null
    readonly property bool launchProfilesEnabled: !services.preview && !services.safeMode
        && launchLinks?.routes?.ok === true && launchLinks.routes.experimental === true
    onLaunchProfilesEnabledChanged: if (!launchProfilesEnabled && page === 'launch-profiles') back()
    property string launchApp: ''
    property var launchRevision: null
    property string launchRefresh: ''
    readonly property bool launchProfilesLoading: launchRefresh !== ''
    onPageChanged: {
        if (page !== 'launch-profiles') launchRefresh = '';
        if (page !== 'actions') clearMenu();
    }
    property Connections launchRefreshConnection: Connections {
        target: root.launchLinks
        ignoreUnknownSignals: true
        function onSavingChanged() {
            if (!root.launchLinks?.saving && root.launchRefresh) Qt.callLater(root.finishLaunchRefresh);
        }
    }
    readonly property var launchRows: launchProfilesEnabled && !launchProfilesLoading && selectedResult?.id === launchApp
        ? LaunchProfiles.profileRows(launchLinks.routes, tr, {
            appsOnly: true, running: matchesFor(selectedResult, openWindows).length > 0
                || matchesFor(selectedResult, openWindows, true).length > 0,
            separateBrowser: launchLinks.browserSupported?.(selectedResult.actions[0].data.desktopId) === true
        }) : []
    readonly property SpotlightContributions contributions: SpotlightContributions { host: root; services: root.services }
    // A displayed menu is a snapshot: a refresh must not silently retarget pointer or keyboard activation.
    property var openMenuRows: []
    property string openMenuTarget: ''
    property int menuEpoch: 0
    property string menuFilterText: ''
    readonly property int menuFilterLimit: ContributionLogic.actionFilterLimit
    // The in-place action pane always has its own search field, including short menus.
    readonly property bool menuFilterEnabled: visible && page === 'actions' && openMenuRows.length > 0
    readonly property var menuFilterIndex: menuFilterEnabled
        ? ContributionLogic.compileActionFilter(Presentation.orderActions(openMenuRows, selectedResult?.category)) : null
    readonly property var actions: page === 'actions'
        ? (menuFilterIndex ? ContributionLogic.filterActionRows(menuFilterIndex, menuFilterText) : []) : resultActions
    function clearMenu() {
        menuEpoch++;
        menuFilterText = '';
        openMenuRows = [];
        openMenuTarget = '';
    }
    function setMenuFilter(text) {
        if (!menuFilterEnabled || pending || typeof text !== 'string') return false;
        const next = text.slice(0, menuFilterLimit);
        if (next === menuFilterText) return true;
        const id = actions[actionIndex]?.id;
        // A button captured before a filter edit cannot dispatch after rows have moved.
        menuEpoch++;
        menuFilterText = next;
        // Retain a selected action by identity if it still matches, otherwise choose the first.
        actionIndex = ContributionLogic.actionFilterSelection(actions, id);
        return true;
    }
    readonly property var resultActions: [ ...(!pending && selectedResult ? [
        { id: 'primary', label: primaryLabel(selectedResult), shortcut: 'Enter' },
        ...(appWindowFor(selectedResult) ? [{ id: 'new-window', label: tr('Open new window'), shortcut: 'Shift+Enter' }] : []),
        ...contributions.rowsFor(selectedResult),
        ...(selectedResult.category === 'app' ? [{ id: 'pin', label: history.pinned.includes(selectedResult.id)
            ? tr('Unpin') : tr('Pin'), shortcut: 'Ctrl+Shift+P' }] : []),
        ...(selectedResult.category === 'clipboard' ? [
            clipboardPastes ? { id: 'copy', label: tr('Copy'), shortcut: 'Ctrl+C' }
                : pasteTarget ? { id: 'paste', label: tr('Paste'), shortcut: 'Shift+Enter' } : null,
            { id: 'delete', label: tr('Delete'), shortcut: 'Ctrl+Delete' }].filter(item => item) : []),
        ...(selectedResult.category === 'source' ? selectedResult.actions.slice(1).map((item, index) => ({
            id: 'source-' + (index + 1), label: tr(item.label), shortcut: '' })) : []),
        ...(selectedResult.category === 'file' ? [
            { id: 'reveal', label: fileRevealLabel, shortcut: 'Shift+Enter' },
            { id: 'copy-path', label: tr('Copy path'), shortcut: 'Ctrl+C' }] : []),
        { id: 'details', label: Search.quickLookUri(selectedResult) ? tr('Preview') : tr('Show details'), shortcut: 'Ctrl+Space' },
        ...(selectedResult.category === 'web' && packageUrl
            ? [{ id: 'find-package', label: tr('Search Arch Packages'), shortcut: '' }] : [])
        ] : [])
    ]
    // What Enter, Shift+Enter and Tab do for the selection, for the hints at the foot of the preview.
    readonly property var hints: !selectedResult || pending ? [] : [
        { id: 'primary', label: primaryLabel(selectedResult), keys: '↵' },
        ...(appWindowFor(selectedResult) ? [{ id: 'new-window', label: tr('New window'), keys: '⇧↵' }]
            : selectedResult.category === 'clipboard' && clipboardPastes ? [{ id: 'copy', label: tr('Copy'), keys: '⇧↵' }]
            : selectedResult.category === 'clipboard' && pasteTarget ? [{ id: 'paste', label: tr('Paste'), keys: '⇧↵' }]
            : Search.quickLookUri(selectedResult) ? [{ id: 'details', label: tr('Preview'), keys: 'Ctrl+Space' }]
            : selectedResult.category === 'file' ? [{ id: 'reveal', label: fileRevealLabel, keys: '⇧↵' }] : []),
        { id: 'more', label: tr('More actions'), keys: 'Tab' }
    ]
    onQueryChanged: {
        choosingWindowsFor = null;
        page = 'results'; previewImage = ''; error = ''; status = ''; fileSearchNotice = ''; folderFallback = null; clipboardRecovery = '';
        if (visible) {
            session.revision++; dispatcher.cancel(); searchPending = true;
            const mode = Intent.detectIntent(query).mode;
            if (mode !== 'clipboard') releaseClipboard();
            if (mode === 'file' || mode === 'filter' || mode === 'assistant') { results = []; selectedIndex = 0; }
            queryTimer.restart();
        }
    }
    onCatalogChanged: if (visible) queryTimer.restart()
    // History still changes ranking and the Home contents even when the
    // preferred desktop ID set (and thus the catalog) stays the same.
    onHistoryChanged: if (visible) queryTimer.restart()
    onSelectedIndexChanged: session.selected = selectedIndex
    onSelectedResultChanged: {
        if (page === 'launch-profiles' && selectedResult?.id !== launchApp || page === 'actions' && selectedResult?.id !== openMenuTarget) back();
        if (!clipboardMode || services.preview || services.safeMode) {
            selectionTimer.stop(); selectionImage = ''; selectionText = null;
            return;
        }
        const id = imageId(selectedResult), textId = clipTextId(selectedResult);
        selectionImage = id ? imageCache.get(id) || '' : '';
        selectionText = textId ? textCache.get(textId) || null : null;
        if (selectionImage) { selectionTimer.stop(); prefetchImage(); }
        else if (id || (textId && !selectionText)) selectionTimer.restart();
    }
    property Timer selectionTimer: Timer {
        interval: 50
        onTriggered: {
            const result = root.selectedResult, id = root.imageId(result), textId = root.clipTextId(result);
            if (textId) root.loadText(textId, result.id);
            if (!root.visible || !root.clipboardMode || !id || root.services.preview || root.services.safeMode) return;
            root.loadImage(id, 'selection-image', reply => {
                if (root.selectedResult?.id !== result.id || !reply.ok) return;
                root.selectionImage = reply.image;
                root.prefetchImage();
            });
        }
    }
    property Timer queryTimer: Timer { interval: 80; onTriggered: root.search() }
    // The paste waits for the overlay to unmap, so the keys reach a window that has its focus back.
    property Timer pasteTimer: Timer {
        interval: 120
        onTriggered: {
            const paste = root.pendingPaste;
            root.pendingPaste = null;
            if (paste && !root.visible) root.services.hyprland.sendShortcut(paste.keys.mods, paste.keys.key, paste.address);
        }
    }
    property Connections popupConnections: Connections {
        target: root.services.popups
        function onChanged() { if (root.services.popups.surface) root.close(); }
        function onCapturePreparing() { root.close(); }
    }
    property Connections navigationConnections: Connections {
        target: root.services.navigation
        function onActiveChanged() { if (root.services.navigation.active) root.close(); }
    }
    property Connections screenConnections: Connections {
        target: Quickshell
        function onScreensChanged() {
            if (root.visible && !Quickshell.screens.some(screen => screen.name === root.outputName)) root.close();
        }
    }
    // Spotlight belongs to its output, not to the mouse. Crossing the panel should not
    // cancel a keyboard search. Only an observed focus move or desktop action closes it.
    // With follow_mouse, Hyprland may bounce focus back to the monitor under the cursor right after
    // the overlay maps. That is not the user leaving, so a monitor-focus change only counts once the
    // cursor has been over the overlay.
    property bool pointerSeen: false
    function pointerHover(hovered) {
        if (visible && hovered) pointerSeen = true;
    }
    readonly property var dismissEvents: ['workspace', 'workspacev2',
        'movewindow', 'movewindowv2', 'fullscreen', 'changefloatingmode', 'submap']
    property Connections hyprlandConnections: Connections {
        target: root.services.compositor
        function onFocusedMonitorChanged() {
            const monitor = root.services.compositor.focusedMonitor;
            if (root.visible && monitor && monitor.name !== root.outputName && root.pointerSeen) root.close();
        }
        function onRawEvent(event) {
            if (!root.visible || !event || !root.dismissEvents.includes(event.name)) return;
            root.close();
        }
    }
    property Connections localeConnections: Connections {
        target: root.services.config
        function onDocumentChanged(name) {
            if (root.visible && ['spotlight', 'interface'].includes(name) && /^\s*:/.test(root.query)) root.search();
        }
    }
    // The launch history starts the helper process, so it is read once the shell has settled,
    // or when Spotlight opens before that.
    property bool historyRequested: false
    readonly property bool settled: services.config.settled !== false
    onSettledChanged: if (settled) loadHistory()
    Component.onCompleted: if (settled) loadHistory()
    function loadHistory() {
        if (historyRequested || services.preview || services.safeMode) return;
        historyRequested = true;
        request({ operation: 'history' }, result => {
            if (result.ok) { history = Dispatch.parseHistory(JSON.stringify(result.history)); if (visible) { if (!query.trim()) search(); else rerank(); } }
            else error = tr('Launch history unavailable');
        });
    }
    function tr(source, args) { return services.text(source, args); }
    property SpotlightHelper helper: SpotlightHelper {
        helperPath: root.services.config.helperPath.replace(/pentad-files\.py$/, 'pentad_spotlight.py')
        stateRoot: root.services.config.stateRoot
        emojiPath: decodeURIComponent(Qt.resolvedUrl('../assets/spotlight/emoji.json').toString().replace(/^file:\/\//, ''))
        active: root.visible
    }
    property SpotlightHelper fileIndex: SpotlightHelper {
        helperPath: ''
        stateRoot: ''
        emojiPath: ''
        command: [root.helpersDir + '/pentad-find', 'serve', '--exclude', 'node_modules', '--exclude', '__pycache__', '--cache',
            (Quickshell.env('XDG_CACHE_HOME') || Quickshell.env('HOME') + '/.cache') + '/pentad/file-index']
        active: root.visible
        // Live updates need it running; after ten idle minutes it stops and reloads its saved index next time.
        idleInterval: 600000
    }
    function request(payload, done, key) {
        if (services.preview || services.safeMode) { Qt.callLater(() => done({ ok: false, reason: 'denied' })); return; }
        helper.request(payload, done, key);
    }
    // Other surfaces may also use this writer. The helper sends the text through stdin and
    // waits for wl-copy's parent process. It neither opens Spotlight nor records the text.
    function copyPlainText(value, done) {
        if (services.preview || services.safeMode || typeof value !== 'string' || !value) return false;
        request({ operation: 'copy-text', text: value }, done || function() {});
        return true;
    }
    // For requests made per keystroke or per selection: one runs at a time per key and only the
    // newest waits; a skipped one settles as { ok: false, reason: 'superseded' }.
    function requestLatest(key, payload, done) { request(payload, done, key); }
    // Called only when the person opens the Folder category. The returned names are
    // real visible local directories, not guesses about the language of XDG folders.
    function requestGuideFolders(done) {
        const token = session.token();
        requestLatest('guide-folders', { operation:'folder-choices' }, reply => {
            if (!session.live(token)) return;
            done(reply.ok && Array.isArray(reply.folders) ? reply.folders : []);
        });
    }

    function toggle(prefix) {
        const initialQuery = prefix || '';
        if (visible) {
            if (!prefix || query === initialQuery) close();
            else { page = 'results'; query = initialQuery; }
            return;
        }
        const focused = Workspaces.focusedOutput(services.hyprland.state);
        const screen = Quickshell.screens.find(screen => focused && screen.name === focused.name) || Quickshell.screens[0];
        if (!screen) return;
        services.navigation.cancel(); services.popups.close();
        if (resetTimer.running) reset();
        query = initialQuery; page = 'results'; selectedIndex = 0; actionIndex = 0;
        error = ''; status = ''; previewImage = ''; folderFallback = null;
        layoutsLoaded = false;
        outputName = screen.name;
        const active = typeof services.hyprland?.activeWindow === 'function' ? services.hyprland.activeWindow() : null;
        // The targeted paste shortcut is only available on Hyprland; copy still works elsewhere.
        pasteTarget = services.compositor?.hyprland === false ? null : active;
        pendingPaste = null; pasteTimer.stop();
        pointerSeen = false;
        choosingWindowsFor = null;
        openWindows = currentWindows() || [];
        windows = windowsEnabled ? openWindows.filter(row => row.available !== false && row.address !== active?.address) : [];
        session.open(); visible = true; search();
        loadHistory();
        loadSources();
        if (fileIndexAvailable && !services.preview && !services.safeMode)
            fileIndex.request({ operation: 'status' }, reply => { if (reply.reason === 'unavailable') fileIndexAvailable = false; });
        if (!steamIconsRequested) {
            steamIconsRequested = true;
            request({ operation: 'steam-icons' }, result => { if (result.ok) steamIcons = result.icons; });
        }
    }
    function currentWindows() {
        if (services.preview || services.safeMode) return null;
        return Activation.liveWindows(services.hyprland?.activationSnapshot?.());
    }
    function matchesFor(result, windows, ambiguousOnly) {
        const id = result?.category === 'app' ? result.actions[0]?.data?.desktopId : '';
        const app = id && catalog.find(entry => entry.id === id);
        return app ? Apps.appWindows(app, windows, catalog, !!ambiguousOnly) : [];
    }
    function appWindowsFor(result) {
        return matchesFor(result, openWindows).filter(w => w.available);
    }
    function appWindowFor(result) { return appWindowsFor(result)[0] || null; }
    function chooseWindows(result, matches) {
        dispatcher.cancel(); queryTimer.stop();
        const token = session.beginQuery();
        const rows = Sources.windowChoiceResults(matches, result, id => tr('Workspace {id}', { id: id }));
        session.accept(token, rows);
        choosingWindowsFor = result;
        page = 'results'; results = rows; session.selected = 0; selectedIndex = 0; searchPending = false;
        return true;
    }
    function handOff(action) {
        if (!visible || services.safeMode || services.preview) return false;
        const output = outputName;
        close();
        const generation = session.session;
        services.popups.afterHostHidden('spotlight', () => {
            if (!visible && session.session === generation && !services.safeMode && !services.preview
                    && Quickshell.screens.some(screen => screen.name === output)) action();
        });
        return true;
    }
    function focusWindow(ref) {
        if (!Activation.currentInstance(ref, currentWindows())) return false;
        return services.hyprland.activateWindow({ address: ref.address, instanceId: ref.instanceId });
    }
    function switchToWindow(result, ref) {
        if (pending || (result?.savedOrigin && currentSaved(result.savedOrigin)?.route.data.id !== result.actions[0].data.desktopId)
                || !Activation.currentInstance(ref, currentWindows())) return false;
        return handOff(() => {
            if (result?.savedOrigin && currentSaved(result.savedOrigin)?.route.data.id !== result.actions[0].data.desktopId) return;
            if (result && !Activation.currentInstance(ref, matchesFor(result, currentWindows()))) return;
            if (focusWindow(ref) && result) remember(result);
        });
    }
    function activateApp(result, newWindow) {
        const before = matchesFor(result, openWindows), live = currentWindows();
        const now = matchesFor(result, live);
        if (!newWindow && !now.length && matchesFor(result, live, true).length) {
            error = tr('Window cannot be identified'); return false;
        }
        if (!newWindow && (before.length || now.length)) {
            const available = now.filter(w => w.available);
            // Do not turn a closed/replaced/moved-offline window into a launch or a focus on
            // another instance. New arrivals can be offered as a fresh explicit choice.
            if (!available.length || (before.length && !before.some(old => Activation.currentInstance(old, available)))) {
                error = tr('Window no longer available'); return false;
            }
            if (available.length > 1) return chooseWindows(result, available);
            return switchToWindow(result, available[0]);
        }
        if (!newWindow && !live && services.compositor?.capabilities?.desktop) {
            error = tr('Window list unavailable'); return false;
        }
        const id = result.actions[0].data.desktopId;
        return handOff(() => {
            // A new instance may have appeared while the overlay faded. Never launch a duplicate
            // or silently pick it instead of the action the user saw.
            if (result.savedOrigin && currentSaved(result.savedOrigin)?.route.data.id !== result.actions[0].data.desktopId) return;
            const fresh = currentWindows();
            if (!newWindow && ((!fresh && services.compositor?.capabilities?.desktop) || matchesFor(result, fresh).length
                    || matchesFor(result, fresh, true).length)) return;
            const done = reply => {
                if (reply.ok) remember(result);
                else {
                    services.notifications?.reportAppRouteProblem(reply.reason);
                    reportFailure(reply);
                }
            };
            const standard = () => launchCommand(['sh', '-c', 'exec "$@" </dev/null >/dev/null 2>&1', 'sh', 'gtk-launch', '--', id], done);
            const links = services.networkSettings?.links;
            if (links) links.launch(id, reply => {
                if (reply.ok && reply.standard) standard();
                else done(reply);
            });
            else standard();
        });
    }
    function loadSources() {
        if (services.preview || services.safeMode) return;
        const now = Date.now();
        for (const source of sources) {
            if (source.query || now - (sourceListed[source.id] || 0) < source.cacheSeconds * 1000) continue;
            const id = source.id;
            const payload = { operation: 'source', list: source.list };
            if (source.cwd) payload.cwd = source.cwd;
            requestLatest('source-' + id, payload, reply => {
                if (!reply.ok) return;
                sourceItems = Object.assign({}, sourceItems, { [id]: Sources.parseSourceItems(reply.items, id) });
                sourceListed = Object.assign({}, sourceListed, { [id]: Date.now() });
                // Fresh items join the results on screen; clipboard and emoji modes do not show sources.
                // A late Games list can introduce a learned source-only game on Home or
                // a one-letter query. Restart its current ordinary request even if pending.
                if (visible && id === 'games' && Intent.detectIntent(query).mode === 'all') search();
                else if (visible && !searchPending && query.trim() && !/^(?::|cb(?: |$))/.test(query.trim())) search();
            });
        }
    }
    // A query source searches by itself: it is run with the text typed after its keyword, and its
    // answer joins the results if that text is still the one on screen.
    function askSources(text, token) {
        if (services.preview || services.safeMode) return;
        for (const source of sources) {
            if (!source.query) continue;
            const typed = Sources.sourceQueryText(text, source);
            if (!typed || sourceAnswered[source.id] === typed) continue;
            const id = source.id;
            const payload = { operation: 'source', list: source.list.concat([typed]) };
            if (source.cwd) payload.cwd = source.cwd;
            requestLatest('source-' + id, payload, reply => {
                if (!reply.ok || !session.current(token)) return;
                sourceItems = Object.assign({}, sourceItems, { [id]: Sources.parseSourceItems(reply.items, id) });
                sourceAnswered = Object.assign({}, sourceAnswered, { [id]: typed });
                accept(token);
            });
        }
    }
    // Normal results stay for the fade; clipboard data is retired immediately.
    property Timer resetTimer: Timer { interval: 250; onTriggered: if (!root.visible) root.reset() }
    function close() {
        if (!visible) return;
        visible = false; menuEpoch++; session.close(); dispatcher.cancel(); queryTimer.stop();
        searchPending = false; actionPending = false;
        releaseClipboard();
        resetTimer.restart();
    }
    function reset() {
        resetTimer.stop();
        query = ''; results = []; rankedQuery = ''; selectedIndex = 0; page = 'results';
        searchPending = false; actionPending = false; previewImage = ''; error = ''; status = '';
        files = []; filesQuery = ''; fileSearchNotice = ''; sourceAnswered = ({}); windows = []; openWindows = []; selectionImage = ''; imageCache.clear(); moveDirection = 1;
        selectionText = null; textCache.clear(); clipboard = []; clipboardFlight = null;
        folderFallback = null; clipboardRecovery = '';
    }
    function clipTextId(result) {
        return result?.category === 'clipboard' && result.preview?.type === 'text' ? result.preview.metadata.ID : '';
    }
    function imageId(result) {
        return result?.category === 'clipboard' && result.preview?.type === 'image' ? result.preview.metadata.ID : '';
    }
    function loadText(id, targetId) {
        if (!visible || !clipboardMode || services.preview || services.safeMode) return;
        const token = session.token(), epoch = clipboardPreviewEpoch;
        requestLatest('selection-text', { operation: 'text-clip', id: id }, reply => {
            if (!session.live(token) || epoch !== clipboardPreviewEpoch || !clipboardMode
                    || services.preview || services.safeMode || selectedResult?.id !== targetId || !reply.ok) return;
            textCache.set(id, reply);
            while (textCache.size > 32) textCache.delete(textCache.keys().next().value);
            selectionText = reply;
        });
    }
    function loadImage(id, key, done) {
        if (!visible || !clipboardMode || services.preview || services.safeMode) return;
        const token = session.token(), epoch = clipboardPreviewEpoch;
        requestLatest(key, { operation: 'preview-clip', id: id }, reply => {
            if (!session.live(token) || epoch !== clipboardPreviewEpoch || !clipboardMode
                    || services.preview || services.safeMode) return;
            if (reply.ok) {
                imageCache.delete(id); imageCache.set(id, reply.image);
                while (imageCache.size > imageCacheLimit) imageCache.delete(imageCache.keys().next().value);
            }
            done(reply);
        });
    }
    function prefetchImage() {
        const id = imageId(results[selectedIndex + moveDirection]);
        if (id && !imageCache.has(id)) loadImage(id, 'prefetch-image', () => {});
    }
    function accept(token) {
        if (choosingWindowsFor || !session.current(token)) return;
        dispatcher.cancel();
        const intent = Intent.detectIntent(query);
        // "game …" lists games only: the games source and the desktop entries that are games.
        if (intent.mode === 'all' && Sources.gamesQueryText(query) !== null && sources.some(source => source.id === 'games')) {
            const games = sources.find(source => source.id === 'games');
            const gameProviders = [Sources.createGameAppsProvider(Sources.gameApps(catalog, sourceItems.games || []), tr('Games'))];
            if (sourceItems.games?.length) gameProviders.push(Sources.createSourceProvider(games, sourceItems.games, sourceAnswered.games || ''));
            dispatcher = Dispatch.createSearchDispatcher(gameProviders);
            settleQuery(token);
            return;
        }
        const layoutQueries = services.config.documents.spotlight?.layoutFallback === true
            ? Sources.layoutSearchQueries(query, services.desktop?.keyboardLayoutValue, sources) : [];
        const ordinary = intent.mode === 'all' && !intent.isMathExpression
            && !sources.some(source => Sources.sourceQueryText(query, source) !== null);
        const aliasIds = ordinary ? Personalization.matchAliasIndex(query, aliasIndex, steamRoutes, commands) : new Map();
        const candidateApps = dedupCatalog || catalog;
        const included = candidateApps !== catalog && Array.from(aliasIds.keys()).some(id => id.startsWith('app-')) ? new Set(candidateApps.map(app => app.id)) : null;
        const retainedAliases = included ? catalog.filter(app => aliasIds.has('app-' + app.id) && !included.has(app.id)) : [];
        const retainedApps = retainedAliases.length ? candidateApps.concat(retainedAliases) : candidateApps;
        // The dispatcher trims the bounded query again. Keep the unscoped factory for
        // overlong input rather than relying on a possibly different truncated intent.
        const scope = query.trim().length > Intent.MAX_SPOTLIGHT_QUERY_LENGTH ? undefined
            : intent.mode === 'all' && !intent.cleanQuery ? 'home' : intent.mode;
        const providers = Search.createDefaultProviders({
            layoutQueries: layoutQueries,
            appSearchCache: appSearchCache,
            personalization: { history: rankingHistory, matches: aliasIds },
            // At rest and for one letter game sources do not answer, so keep their desktop apps.
            apps: retainedApps, clipboard: clipboard, emojiRecords: emojiRecords, emoji: emojiOptions, files: files, filesQuery: filesQuery,
            webTitle: text => tr('Search the web for {query}', { query: text }),
            options: services.config.documents.spotlight || {}
        }, scope);
        if (ordinary && services.config.documents.spotlight?.savedActions?.length && savedActionIndex?.rows.length)
            providers.push(Saved.createSavedActionsProvider(savedActionIndex, aliasIds, Search.fuzzyScore, tr('Saved actions')));
        providers.push(Search.createFilterProvider((source, args) => tr(source, args)));
        providers.push(Search.createAssistantDraftProvider(askDraftAvailable, (source, args) => tr(source, args)));
        providers.push(Sources.createCommandsProvider(commands, (source, args) => tr(source, args)));
        if (ordinary && Array.from(aliasIds.keys()).some(id => id.startsWith('cmd-'))) providers.push(Sources.createAliasCommandsProvider(commands, aliasIds));
        if (ordinary && toolCommands.length) providers.push(Sources.createGlobalToolCommandsProvider(toolCommands, aliasIds));
        if (windowsEnabled) providers.push(Sources.createWindowsProvider(windows, catalog, layoutQueries));
        for (const source of sources) if (sourceItems[source.id]?.length) {
            let items = sourceItems[source.id];
            if (source.id === 'games' && ordinary) {
                // In ordinary search, a verified desktop route is the visible game, retaining
                // normal focus/launch behavior. Game-only mode still exposes the source actions.
                items = items.filter(item => !GameIdentity.pairedDesktop(steamRoutes, item.id));
                const learned = Sources.learnedSteamItems(items, steamRoutes, rankingHistory, aliasIds);
                if (learned.length) {
                    const direct = learned.filter(item => aliasIds.has(item.id) || !query.trim() || Search.fuzzyScore(query, item.title) * 1.5 > 15);
                    if (direct.length) {
                        providers.push(Sources.createLearnedSteamProvider(source, direct, rankingHistory, aliasIds));
                        const directIds = new Set(direct.map(item => item.id));
                        items = items.filter(item => !directIds.has(item.id));
                    }
                }
            }
            // An explicit alias keeps its target's normal app activation, not a second game result.
            if (source.id === 'games' && retainedAliases.length)
                items = items.filter(item => Sources.withoutSourceDuplicates(retainedAliases, [[item]]).length === retainedAliases.length);
            providers.push(Sources.createSourceProvider(source, items, sourceAnswered[source.id] || ''));
        }
        if (snippetItems.length) providers.push(Sources.createSourceProvider(snippetSource, snippetItems));
        dispatcher = Dispatch.createSearchDispatcher(providers);
        settleQuery(token);
    }
    function settleQuery(token) {
        dispatcher.query(query, true).then(items => {
            if (!session.accept(token, items)) return;
            // A later wave for the same text (files, sources) keeps the selection; new text starts
            // at the best match, or the list would stay scrolled to what was selected before.
            const previous = rankedQuery === query ? results[selectedIndex]?.id : undefined;
            rankedQuery = query;
            results = Dispatch.rankResults(items, rankingHistory, !query.trim()).slice(0, 60);
            session.results = results; selectedIndex = Math.max(0, results.findIndex(item => item.id === previous));
            session.selected = selectedIndex;
            searchPending = false;
        }).catch(failure => {
            // A failed search must not leave Spotlight pending: Enter and clicks wait for it.
            console.warn('Spotlight: search failed (' + failure + ')');
            if (!session.current(token)) return;
            session.pending = false; searchPending = false;
            error = tr('Search failed.');
        });
    }
    function search() {
        if (!visible || choosingWindowsFor) return;
        const token = session.beginQuery(); searchPending = true;
        const clean = query.trim();
        const intent = Intent.detectIntent(clean);
        if (intent.mode === 'file') {
            // No other provider, no stale files, and no web/assistant handoff for a local filter.
            files = []; filesQuery = ''; fileSearchNotice = '';
            results = []; rankedQuery = query; selectedIndex = 0;
            const parsed = Filters.parseFileQuery(clean);
            requestLatest('files', { operation: 'files-advanced', filters: parsed.filters }, reply => {
                if (!session.current(token)) return;
                if (reply.ok) {
                    files = reply.files || []; filesQuery = clean;
                    if (reply.partial) fileSearchNotice = tr('Partial results · narrow the folder or add a filter');
                    else if (reply.total > files.length) fileSearchNotice = tr('Showing {shown} of {total} local results', { shown: files.length, total: reply.total });
                } else error = tr('Local file search unavailable');
                accept(token);
            });
        } else if (intent.mode === 'filter') {
            if (!Filters.filterMenu(clean)) fileSearchNotice = tr('Choose an example to complete the filter');
            accept(token);
        } else if (intent.mode === 'assistant') {
            if (!askDraftAvailable) error = tr('Pentad chat is unavailable');
            accept(token);
        } else if (clean === 'cb' || clean.startsWith('cb ')) {
            requestClipboardList(token);
        } else if (clean.startsWith(':')) {
            if (!layoutsLoaded && !Array.isArray(emojiOptions.languages)) {
                request({ operation: 'keyboard-layouts' }, reply => {
                    if (!session.current(token)) return;
                    layoutsLoaded = true;
                    if (reply.ok) emojiLayouts = reply.layouts;
                    search();
                });
                return;
            }
            const languages = Search.resolveEmojiLanguages(emojiOptions);
            if (languages.every(language => emojiRecords[language])) { accept(token); return; }
            request({ operation: 'emoji', languages: languages }, result => {
                // The records do not depend on the query: keep them even when typing moved on,
                // so the next keystroke does not ask the helper again.
                if (result.ok) emojiRecords = result.records;
                if (!session.current(token)) return;
                if (!result.ok) error = tr('Could not load emoji.');
                accept(token);
            });
        } else {
            accept(token);
            // Files arrive as a second wave so applications never wait for the file search.
            if (intent.mode === 'all' && clean.length >= 2) findFiles(clean, token);
            if (intent.mode === 'all') askSources(clean, token);
        }
    }
    // The live index answers when installed; plocate and fd (through the Python helper) otherwise.
    function findFiles(text, token) {
        const liveIndex = fileIndexAvailable && !services.preview && !services.safeMode;
        const done = reply => {
            if (!session.current(token)) return;
            if (reply.reason === 'unavailable' && liveIndex) {
                fileIndexAvailable = false;
                findFiles(text, token);
                return;
            }
            if (!reply.ok) return;
            files = reply.files;
            filesQuery = text;
            accept(token);
        };
        if (liveIndex)
            fileIndex.request({ operation: 'files', query: text }, done, 'files');
        else requestLatest('files', { operation: 'files', query: text }, done);
    }
    function rerank() {
        if (choosingWindowsFor) return;
        const id = selectedResult?.id;
        results = Dispatch.rankResults(results, rankingHistory, !query.trim());
        session.results = results; selectedIndex = Math.max(0, results.findIndex(item => item.id === id));
    }
    function move(delta) {
        if (page === 'details') return;
        if (page === 'launch-profiles') {
            actionIndex = Math.max(0, Math.min(launchRows.length, actionIndex + delta));
            return;
        }
        if (page === 'actions') {
            if (actions.length) actionIndex = (actionIndex + delta + actions.length) % actions.length;
            return;
        }
        if (!pending) { moveDirection = delta < 0 ? -1 : 1; session.move(delta); selectedIndex = session.selected; }
    }
    function back() {
        if (page !== 'results') { page = 'results'; previewImage = ''; return true; }
        if (!choosingWindowsFor) return false;
        choosingWindowsFor = null; search(); return true;
    }
    function showLaunchProfiles() {
        if (!visible || pending || !launchProfilesEnabled || selectedResult?.category !== 'app' || choosingWindowsFor) return false;
        launchApp = selectedResult.id;
        launchRevision = launchLinks.routes.revision;
        page = 'launch-profiles'; actionIndex = 0; error = ''; status = '';
        refreshLaunchProfiles();
        return true;
    }
    // Read only when the picker is opened, not on normal Spotlight opens or every keystroke.
    // Wait for any configuration write already in flight before issuing the fresh read.
    function refreshLaunchProfiles() {
        if (page !== 'launch-profiles' || !launchLinks || !launchProfilesEnabled) return;
        if (launchLinks.saving) { launchRefresh = 'waiting'; return; }
        launchRefresh = 'reading';
        launchLinks.load();
        if (!launchLinks.saving) finishLaunchRefresh();
    }
    function finishLaunchRefresh() {
        if (page !== 'launch-profiles' || !launchRefresh || launchLinks?.saving) return;
        if (launchRefresh === 'waiting') { refreshLaunchProfiles(); return; }
        launchRefresh = '';
        if (!launchProfilesEnabled) { back(); return; }
        launchRevision = launchLinks.routes.revision;
        actionIndex = 0;
    }
    function chooseLaunchProfile(profileId) {
        if (page !== 'launch-profiles' || launchProfilesLoading || pending || !launchProfilesEnabled || selectedResult?.id !== launchApp) return false;
        const row = launchRows.find(item => item.id === profileId);
        if (!row?.ready || launchRevision !== launchLinks.routes.revision) {
            error = launchRevision !== launchLinks.routes.revision ? tr('Profile changed. Open the menu again.')
                : row?.detail || tr('Launch profile unavailable.');
            return false;
        }
        const result = selectedResult, id = result.actions[0].data.desktopId, revision = launchRevision;
        const freshBrowser = row.freshBrowser === true;
        if (freshBrowser && launchLinks.browserSupported?.(id) !== true) {
            error = tr('A separate browser profile is unavailable for this app.');
            return false;
        }
        const live = currentWindows();
        if (!freshBrowser && ((!live && services.compositor?.capabilities?.desktop)
                || matchesFor(result, live).length || matchesFor(result, live, true).length)) {
            error = !live ? tr('Window list unavailable') : tr('Quit this app before changing its launch profile.');
            return false;
        }
        return handOff(() => {
            const fresh = currentWindows();
            if (freshBrowser && launchLinks.browserSupported?.(id) !== true) {
                services.notifications?.reportAppRouteProblem('browser-unavailable', true);
                return;
            }
            if (!freshBrowser && ((!fresh && services.compositor?.capabilities?.desktop) || matchesFor(result, fresh).length
                    || matchesFor(result, fresh, true).length)) {
                services.notifications?.reportAppRouteProblem(!fresh ? 'process-list-unavailable' : 'app-running', true);
                return;
            }
            // Never execute the ordinary app launcher on this path, even if a stale profile
            // was removed or the helper fails. The backend checks the saved profile revision.
            launchLinks.launch(id, reply => {
                if (reply.ok && !reply.standard) remember(result);
                else {
                    if (['profile-stale','profile-missing','experimental-disabled'].includes(reply.reason)) launchLinks.load();
                    services.notifications?.reportAppRouteProblem(reply.reason, true);
                    reportFailure(reply);
                }
            }, profileId, revision, freshBrowser);
        });
    }
    function launchProfileSettings() {
        if (page !== 'launch-profiles' || !services.settings) return false;
        const needsSetup = LaunchProfiles.needsTailscaleSetup(launchRows);
        return handOff(() => needsSetup
            ? services.settings.openField('network', 'appRoutes')
            : services.settings.openField('system', 'launchProfiles'));
    }
    function showActions() {
        if (page === 'actions') { back(); return; }
        if (!visible || pending || !selectedResult || !resultActions.length) return;
        clearMenu();
        openMenuTarget = selectedResult.id;
        openMenuRows = resultActions.slice();
        page = 'actions'; actionIndex = 0;
    }
    function armMenuAction(row) {
        if (!visible || pending || page !== 'actions' || !row || openMenuTarget !== selectedResult?.id
                || !actions.some(item => item.id === row.id)) return null;
        const offered = actions.find(item => item.id === row.id);
        const choice = { id: offered.id, target: openMenuTarget, token: session.token(), menuEpoch };
        if (offered.stamp) {
            // Validate the originally captured contribution, not a replacement with the same ID.
            const receipt = contributions.arm(row, selectedIndex, false);
            return receipt ? Object.assign(choice, { contribution: receipt }) : null;
        }
        return row.stamp ? null : choice;
    }
    function invokeMenuAction(choice) {
        if (!choice || !visible || pending || page !== 'actions' || choice.menuEpoch !== menuEpoch
                || !session.current(choice.token) || choice.target !== openMenuTarget || choice.target !== selectedResult?.id
                || !actions.some(row => row.id === choice.id)
                || !resultActions.some(row => row.id === choice.id)) return false;
        const offered = actions.find(row => row.id === choice.id);
        if (offered.stamp)
            return choice.contribution?.row?.id === choice.id && contributions.invoke(choice.contribution);
        return choice.contribution ? false : runAction(choice.id);
    }
    function chooseMenuAction(row) { return invokeMenuAction(armMenuAction(row)); }
    // Avoid reordering the menu beneath a held pointer or a keyboard selection.
    onResultActionsChanged: if (page === 'actions' && (pending
        || JSON.stringify(resultActions) !== JSON.stringify(openMenuRows))) back()
    function showDetails() {
        if (!selectedResult || pending) return;
        if (page === 'details') { back(); return; }
        page = 'details'; previewImage = '';
        const result = selectedResult, token = session.token();
        const id = imageId(result);
        if (id && imageCache.has(id)) previewImage = imageCache.get(id);
        else if (id) loadImage(id, 'details-image', reply => {
            if (!session.current(token) || selectedResult?.id !== result.id || page !== 'details') return;
            if (reply.ok) previewImage = reply.image;
            else error = tr('Preview unavailable');
        });
    }
    function pin() {
        if (selectedResult?.category !== 'app' || pending || services.preview || services.safeMode) return;
        const id = selectedResult.id, token = session.beginAction();
        if (!token) return;
        actionPending = session.actionPending;
        request({ operation: 'pin', id: id }, reply => {
            if (reply.ok) history = Dispatch.parseHistory(JSON.stringify(reply.history));
            if (!session.live(token)) return;
            const current = session.endAction(token);
            actionPending = session.actionPending;
            if (!current) return;
            if (reply.ok) { page = 'results'; rerank(); }
            else error = tr('Could not save pin.');
        });
    }
    function primaryLabel(result) {
        if (result?.category === 'app' && appWindowsFor(result).length > 1) return tr('Choose a window');
        if (result?.category === 'window' || appWindowFor(result)) return tr('Switch to');
        if (result?.category === 'command') return tr(result.run?.kind === 'tool-setup' ? 'Open' : 'Run');
        if (result?.category === 'filter' || result?.category === 'assistant') return result.actions[0].label;
        if (result?.category === 'source') return tr(result.actions[0]?.label || 'Open');
        return result?.category === 'app' || result?.category === 'file' ? tr('Open')
            : result?.category === 'web' ? tr('Search')
            : result?.category === 'clipboard' && clipboardPastes ? tr('Paste') : tr('Copy');
    }
    function group(result) {
        if (!result) return '';
        if (result.layoutQuery) return tr('Other layout: {query}', { query: result.layoutQuery });
        if (!query.trim() && (result.category === 'app' || GameIdentity.verifiedSteamResult(result))) {
            if (history.pinned.includes(result.id)) return tr('Pinned');
            if (rankingHistory.gameActivity?.[result.id] > 0) return tr('Recently played');
            const used = rankingHistory.recent.find(item => item.id === result.id);
            if (used) return tr(used.count > 1 ? 'Frequently used' : 'Recent');
        }
        return ({ app: tr('Apps'), calc: tr('Calculator'),
            clipboard: tr('Clipboard'), emoji: 'Emoji', file: tr('Files'),
            web: tr('Web search'), window: tr('Windows'), command: tr('Commands'), filter: tr('Search filters'), assistant: tr('Assistant'),
            source: result.group || '' })[result.category] || '';
    }
    // External search is deliberately outside ranking, launch history and default Enter.
    readonly property string packageUrl: visible && !pending && query === rankedQuery && page !== 'details'
        && !services.safeMode && !services.preview && !sources.some(source => Sources.sourceQueryText(query, source) !== null)
        ? Search.packageSearchUrl(query, results, services.config.documents.spotlight) : ''
    function findPackage(expectedUrl) {
        if (!expectedUrl || expectedUrl !== packageUrl) return false;
        page = 'results';
        const token = session.token();
        actionPending = true;
        error = ''; status = '';
        request({ operation: 'spawn', argv: ['xdg-open', expectedUrl] }, reply => {
            if (!session.live(token)) return;
            actionPending = false;
            if (!session.current(token)) return;
            if (reply.ok) close();
            else error = tr('Could not open Arch Packages.');
        });
        return true;
    }
    function runAction(id) {
        if (id === 'mode-app' || id === 'mode-clipboard' || id === 'mode-emoji' || id === 'mode-command') {
            const nextQuery = id === 'mode-app' ? '' : id === 'mode-clipboard' ? 'cb ' : id === 'mode-command' ? '> ' : ':';
            page = 'results';
            if (query === nextQuery && pending) {
                session.revision++; dispatcher.cancel(); searchPending = true; queryTimer.restart();
            } else query = nextQuery;
        } else if (pending) {
            return;
        } else if (id === 'pin') pin();
        else if (id === 'find-package') {
            if (page === 'actions' && selectedResult?.category === 'web') findPackage(packageUrl);
        } else if (id === 'details') showDetails();
        else if (id === 'copy-path') activate(selectedIndex, false, true);
        else if (id === 'copy') activate(selectedIndex, false, false, false, false);
        else if (id === 'paste') activate(selectedIndex, false, false, false, true);
        else if (id === 'reveal') activate(selectedIndex, false, false, true);
        else if (id === 'new-window') activate(selectedIndex, false, false, false, undefined, true);
        else if (typeof id === 'string' && /^source-[1-9][0-9]*$/.test(id)) runResult(selectedResult, Number(id.slice(7)));
        else if (id === 'primary' || id === 'delete') activate(selectedIndex, id === 'delete');
    }
    function launchCommand(argv, done) {
        const component = Qt.createComponent('SpotlightCommand.qml');
        if (component.status !== Component.Ready) { done({ ok: false }); return false; }
        const worker = component.createObject(root, { argv: argv });
        if (!worker) { done({ ok: false }); return false; }
        worker.finished.connect(done);
        worker.running = true;
        return true;
    }
    // Re-resolve the exact selected action against current local config and targets.
    // The result never carries an executable payload. This also invalidates stale
    // selections after a config edit, a provider change, or a target removal.
    function currentSaved(result) {
        if (services.preview || services.safeMode || services.config.documentStates.spotlight?.kind !== 'ready') return null;
        return Saved.currentSavedAction(result, services.config.documents.spotlight?.savedActions || [],
            catalog, gamesDedupEnabled ? sourceItems.games || [] : [], commands);
    }
    function revealSavedLocation(result) {
        if (!visible || pending || query !== rankedQuery || selectedResult?.id !== result?.id) return false;
        const row = currentSaved(result);
        if (!row || !Saved.isLocationKind(row.route.kind)) return false;
        const route = row.route;
        // Like an ordinary file reveal, keep the overlay on a failed request so it can be repaired.
        // No launch history, no shell fallback, and no work if there was no explicit selection.
        const token = session.beginAction();
        if (!token) return false;
        actionPending = session.actionPending; error = ''; status = '';
        request({ operation:'reveal-saved-location', kind:route.kind, uri:route.data }, reply => {
            const current = session.endAction(token);
            if (!session.live(token)) return;
            actionPending = session.actionPending;
            if (!current) return;
            if (reply.ok) close();
            else error = tr(reply.reason === 'file-manager-unavailable'
                ? 'File manager selection is unavailable.' : 'Saved location is unavailable. Choose it again in Settings.');
        });
        return true;
    }
    function activateSaved(result) {
        if (!visible || pending || query !== rankedQuery) return false;
        const row = currentSaved(result);
        if (!row) { error = tr('Saved action changed or is unavailable.'); search(); return false; }
        const route = row.route;
        if (Saved.isLocationKind(route.kind)) return revealSavedLocation(result);
        if (route.kind === 'app') {
            const app = Search.searchIndexedApps('', [route.data])[0];
            if (!app) return false;
            app.savedOrigin = result;
            return activateApp(app, false);
        }
        const output = outputName;
        if (route.kind === 'command' && route.data.run?.kind === 'tool-setup' && !canToolSetup(route.data)) return false;
        return handOff(() => {
            const fresh = currentSaved(result);
            if (!fresh || fresh.route.kind !== route.kind) return;
            if (route.kind === 'url') {
                // Use the existing Qt desktop URI handler, not a shell or a new process.
                if (!Qt.openUrlExternally(fresh.route.data)) reportFailure({ok:false,reason:'unavailable'});
            } else if (route.kind === 'command') {
                if (fresh.route.data.run?.kind === 'tool-setup') runToolSetup(fresh.route.data, output);
                else runCommand(fresh.route.data.run, output);
            }
            else if (route.kind === 'game') {
                const source = sources.find(item => item.id === 'games');
                if (!source) return;
                const game = Sources.sourceResult(source, fresh.route.data, 0);
                if (!GameIdentity.verifiedSteamResult(game)) return;
                request({operation:'spawn',argv:['xdg-open',game.actions[0].data.target]}, reply => {
                    if (reply.ok) remember(game);
                    reportFailure(reply);
                });
            }
        });
    }
    // paste: undefined follows the Enter setting, false only copies, true pastes into pasteTarget.
    // An app that already has a window switches to it (on any workspace); newWindow launches it again.
    function activate(index, remove, keepOpen, reveal, paste, newWindow) {
        if (services.preview || services.safeMode || pending) return false;
        if (index !== undefined) selectedIndex = index;
        const result = selectedResult;
        if (!result) return false;
        if (result.category === 'filter' || result.category === 'assistant') {
            const chosen = result.actions[0];
            if (chosen.id === 'fill-filter' || chosen.id === 'fill-ask') { page = 'results'; query = chosen.data.query; return true; }
            if (chosen.id === 'ask-draft') return openAssistantDraft(chosen.data.text);
            return false;
        }
        if (result.category === 'source' && result.source === 'saved-actions' && result.savedAction) return activateSaved(result);
        if (['window', 'command', 'source'].includes(result.category)) return runResult(result, 0);
        const revealPlan = reveal && result.category === 'file' ? Search.fileRevealCommands(result) : null;
        if (reveal && result.category === 'file' && !revealPlan) {
            error = tr('Could not reveal this file.');
            return false;
        }
        const openFolder = !!revealPlan && canOpenContainingFolder;
        if (result.category === 'app') return activateApp(result, !!newWindow);
        const target = pasteTarget;
        const pasting = result.category === 'clipboard' && !remove && !keepOpen && !!target
            && (paste === undefined ? clipboardPastes : paste);
        const token = session.beginAction();
        if (!token) return false;
        actionPending = session.actionPending; error = ''; status = '';
        const done = reply => {
            const current = session.endAction(token);
            if (reply.ok && Dispatch.remembered(result.id)) {
                history = Dispatch.recordLaunch(history, result.id);
                request({ operation: 'record', id: result.id }, saved => {
                    if (saved.ok) history = Dispatch.parseHistory(JSON.stringify(saved.history));
                    else if (session.current(token)) error = tr('Could not save launch history.');
                });
            }
            if (!session.live(token)) return;
            actionPending = session.actionPending;
            if (!current) return;
            if (!reply.ok) { error = tr(openFolder ? 'Could not open the folder.' : 'Could not complete this action.'); return; }
            if (remove) { if (result.category === 'clipboard') clearClipboardPreviews(); page = 'results'; search(); }
            else if (keepOpen) { page = 'results'; status = tr('Copied'); }
            else {
                close();
                if (pasting) {
                    pendingPaste = { address: target.address,
                        keys: Search.pasteKeys(services.config.documents.spotlight?.pasteShortcut, target.class) };
                    pasteTimer.restart();
                }
            }
        };
        if (revealPlan) {
            if (openFolder) return launchCommand(revealPlan.openFolder, done);
            return launchCommand(revealPlan.showItems, reply => {
                if (reply.ok) { done(reply); return; }
                const current = session.endAction(token);
                if (!session.live(token)) return;
                actionPending = session.actionPending;
                if (!current || selectedResult?.id !== result.id) return;
                // A failed request did not select anything. Offer the distinct folder-only
                // action rather than silently presenting it as a successful reveal.
                folderFallback = { id: result.id, path: result.preview.path };
                page = 'results';
            });
        } else if (result.category === 'web' || (result.category === 'file' && !keepOpen)) {
            // The launched app inherits stdio; point it at /dev/null so it never writes
            // into a pipe Quickshell closes with the worker (Electron apps die with EPIPE).
            const path = result.preview?.path || '';
            const argv = ['sh', '-c', 'exec "$@" </dev/null >/dev/null 2>&1', 'sh', 'xdg-open',
                    result.category === 'web' ? result.actions[0].data.url : path];
            return launchCommand(argv, done);
        } else if (result.category === 'clipboard') {
            request({ operation: remove ? 'delete-clip' : 'copy-clip', id: result.preview.metadata.ID }, done);
        } else request({ operation: 'copy-text', text: result.category === 'file' ? result.preview.path : result.actions[0].data.text }, done);
        return true;
    }
    // A selected file opens an existing tool with an explicit, non-running preset.
    // The usual sidebar reader confirms the guessed type before any options change.
    function openFileTool(result, id, revision) {
        const workspace = services.toolWorkspace;
        if (!visible || pending || choosingWindowsFor || !workspace || workspace.picked || workspace.pendingInput
                || !services.fileInput || !services.popups || selectedResult?.id !== result?.id
                || (services.plugins?.revision ?? 0) !== revision) return false;
        const output = outputName;
        if (!FileActions.fileToolInput(result, id, services.plugins?.catalog, output)) return false;
        return handOff(() => {
            if (workspace.picked || workspace.pendingInput || !services.fileInput
                    || (services.plugins?.revision ?? 0) !== revision) return;
            const input = FileActions.fileToolInput(result, id, services.plugins?.catalog, output);
            if (input && services.popups.open('left', output)) workspace.picked = input;
        });
    }
    // A clipboard action stages only the selected entry in a local tool. Enter
    // and Copy still use the ordinary clipboard path; neither is invoked here.
    function openClipboardTool(result, id, revision) {
        const workspace = services.toolWorkspace;
        const output = outputName;
        const fresh = () => !services.preview && !services.safeMode && !!services.popups
            && services.toolWorkspace === workspace && workspace?.canRequestToolSetup('', '')
            && (services.plugins?.revision ?? 0) === revision;
        if (!visible || pending || choosingWindowsFor || !output || query !== rankedQuery
                || selectedResult?.id !== result?.id || !fresh()) return false;
        const payload = TextActions.textToolRequest(result, id, services.plugins?.catalog);
        if (!payload) return false;
        const token = session.beginAction();
        if (!token) return false;
        actionPending = session.actionPending; error = ''; status = '';
        request(payload, reply => {
            const current = session.endAction(token);
            if (!session.live(token)) return;
            actionPending = session.actionPending;
            if (!current || selectedResult?.id !== result.id || outputName !== output
                    || query !== rankedQuery || !fresh()) return;
            const input = TextActions.textToolInput(result, id, services.plugins?.catalog, output, revision, reply);
            if (!input) { error = tr('Could not open this clipboard text in the tool.'); return; }
            handOff(() => {
                if (fresh() && TextActions.localTextTool(services.plugins?.catalog, input.targetId)
                        && services.popups.open('left', output)) workspace.picked = input;
            });
        });
        return true;
    }
    // Only the selected row calls this. The left panel opens a new, unsent draft on this
    // output; the ordinary composer still owns the Send button, model selection and policy.
    function openAssistantDraft(words) {
        if (!askDraftAvailable || !visible || pending || choosingWindowsFor || !words || query !== rankedQuery
            || !outputName || !services.popups || typeof services.toolWorkspace.requestAssistantThread !== 'function') return false;
        if (!Quickshell.screens.some(screen => screen.name === outputName)) return false;
        const output = outputName;
        // Wait until Spotlight releases its exclusive layer. This also invalidates a
        // handoff if Spotlight reopens or the target output is disconnected.
        return handOff(() => {
            if (!askDraftAvailable) return;
            const assistant = services.assistant;
            const thread = assistant.start();
            if (!thread) return;
            assistant.rememberReply(thread, words, false);
            if (!services.toolWorkspace.requestAssistantThread(thread, output)) {
                assistant.forget(thread); return;
            }
            services.popups.open('left', output);
        });
    }
    function remember(result) {
        if (!Dispatch.remembered(result.id) || services.preview || services.safeMode) return;
        history = Dispatch.recordLaunch(history, result.id);
        request({ operation: 'record', id: result.id }, saved => {
            if (saved.ok) history = Dispatch.parseHistory(JSON.stringify(saved.history));
        });
    }
    // Windows, commands and source items: Spotlight closes first, so what they open gets the focus
    // (and a screenshot does not catch the overlay).
    function runResult(result, actionIndex) {
        if (services.preview || services.safeMode || pending || !result) return false;
        if (result.category === 'source' && result.source === 'saved-actions' && result.savedAction)
            return actionIndex === 0 && activateSaved(result);
        if (result.category === 'window') {
            return switchToWindow(choosingWindowsFor, result.actions[0].data);
        }
        const entry = result.actions[actionIndex]?.data;
        if (!entry) return false;
        const output = outputName;
        if (result.category === 'command' && (entry.kind === 'tool-setup' || String(result.id || '').startsWith('cmd-tool-'))) {
            if (actionIndex !== 0 || !visible || query !== rankedQuery || selectedResult?.id !== result.id
                    || !canToolSetup({id:result.id,run:entry})) return false;
            const candidate = {id:result.id,run:entry};
            return handOff(() => { if (runToolSetup(candidate, output)) remember(result); });
        }
        const steam = result.category === 'source' && GameIdentity.verifiedSteamResult(result);
        // Only a successful primary Steam source launch contributes to its ranking signal.
        // Old counts remain unchanged; secondary actions (folder/store) are not game launches.
        if (!steam) remember(result);
        close();
        if (result.category === 'command') runCommand(entry, output);
        else if (entry.kind === 'run' || entry.kind === 'terminal')
            request({ operation: 'spawn', argv: entry.argv, terminal: entry.kind === 'terminal' }, reportFailure);
        else if (entry.kind === 'open')
            request({ operation: 'spawn', argv: ['xdg-open', entry.target] }, reply => {
                if (steam && actionIndex === 0 && reply.ok) remember(result);
                reportFailure(reply);
            });
        else if (entry.kind === 'snippet') {
            const target = pasteTarget;
            request({ operation: 'copy-text', text: entry.text }, reply => {
                reportFailure(reply);
                if (!reply.ok || !entry.paste || !target) return;
                pendingPaste = { address: target.address,
                    keys: Search.pasteKeys(services.config.documents.spotlight?.pasteShortcut, target.class) };
                pasteTimer.restart();
            });
        } else if (entry.kind === 'copy') request({ operation: 'copy-text', text: entry.text }, reportFailure);
        return true;
    }
    function canToolSetup(command) {
        const run = ToolCommands.resolveToolCommand(services.plugins?.catalog, command);
        if (!run || !services.toolWorkspace || !services.popups
                || !services.toolWorkspace.canRequestToolSetup(run.toolId, run.actionId)) {
            error = tr('Tool setup is unavailable. Open the tool to keep your current draft.');
            return false;
        }
        return true;
    }
    function runToolSetup(command, output) {
        if (services.preview || services.safeMode) return false;
        const run = ToolCommands.resolveToolCommand(services.plugins?.catalog, command);
        if (!run || !services.toolWorkspace || !services.popups
                || !services.toolWorkspace.canRequestToolSetup(run.toolId, run.actionId)) return false;
        return services.popups.open('left', output) && services.toolWorkspace.requestToolSetup(run.toolId, run.actionId, output);
    }
    function reportFailure(reply) {
        if (!reply.ok) console.warn('Spotlight: the action did not start (' + (reply.message || reply.reason) + ')');
    }
    function runCommand(run, output) {
        if (run.kind === 'settings') services.settings.openPage(run.page || undefined);
        else if (run.kind === 'mode') {
            const accepted = run.id ? services.modes.turnOn(run.id) : services.modes.turnOff();
            if (!accepted) services.modes.lastError = services.text('Modes unavailable');
        }
        else if (run.kind === 'session') services.session.request(run.action);
        else if (run.kind === 'shell') request({ operation: 'spawn', argv: run.argv, terminal: run.terminal === true }, reportFailure);
        else if (run.kind === 'bar') runBarAction(run.action, output);
    }
    // Spotlight closes before dispatch. Its screenshot command opens the editor, not the bar's capture chooser.
    function runBarAction(action, output) {
        if (BarEffects.dispatchSharedToggle(action, services)) return;
        if (action === 'screenshot') services.screenshot.open('edit', output);
        else services.desktop.command(action);
    }
}
