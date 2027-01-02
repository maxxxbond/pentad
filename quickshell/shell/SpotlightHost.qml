pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.components
import qs.features.sidebar as Sidebar
import '../logic/spotlight-providers.mjs' as Search
import '../logic/spotlight-intent.mjs' as Intent
import '../logic/spotlight-filters.mjs' as Filters
import '../logic/quick-look.mjs' as Preview
import '../logic/spotlight-apps.mjs' as Apps
import '../logic/spotlight-dispatch.mjs' as Dispatch
import '../logic/spotlight-sources.mjs' as Sources
import '../logic/spotlight-presentation.mjs' as Presentation
import '../logic/spotlight-layout.mjs' as Layout

PanelWindow {
    id: window
    required property var services
    readonly property var spotlight: services.spotlight
    readonly property bool emojiMode: ['results', 'actions'].includes(spotlight.page) && /^\s*:/.test(spotlight.query)
    readonly property string clipboardRecovery: !spotlight.searchPending && spotlight.results.length === 0
        ? String(spotlight.clipboardRecovery || '') : ''
    readonly property string clipboardAction: clipboardRecovery ? String(spotlight.clipboardRecoveryAction || '') : ''
    property int focusGeneration: 0
    // Hit-test once per position change in the window, not per delegate hover-enter.
    // Scrolling/rebuilding delegates under a resting pointer is not pointer input.
    readonly property point pointerPosition: pointer.point.scenePosition
    property bool pointerPicking: false
    onPointerPositionChanged: if (shown && pointer.hovered && !dragOut && !spotlight.pending)
        activeContent?.pickAt(pointerPosition)
    // The full apps button changes presentation. Moving through home never changes modes.
    property bool browseAll: false
    property string guideStage: ''
    readonly property bool guideOpen: guideStage !== ''
    property var guideTokens: []
    property string guideText: ''
    property string guideExpected: ''
    property var guidePending: ({ text:'', filters:[] })
    property string guideValidation: ''
    property var guideFolders: []
    property int guideGeneration: 0
    readonly property var guideRows: Filters.guideChoices(guideStage, guidePending.filters,
        (source, args) => services.text(source,args), guideFolders)
    readonly property var activeGuide: activeContent?.filterGuide || null
    function filterLabel(raw) {
        return Filters.localFilterLabel(raw, (source,args) => services.text(source,args));
    }
    function clearGuidedFilters() {
        guideTokens = []; guideText = ''; guideExpected = '';
    }
    function editSearch(text) {
        if (guideOpen) closeGuide();
        if (!guideTokens.length) { spotlight.query = text; return; }
        guideText = text;
        guideExpected = Filters.composeGuidedQuery(guideText, guideTokens);
        spotlight.query = guideExpected;
    }
    function openGuide() {
        if (guideOpen) { closeGuide(); return; }
        if (spotlight.page !== 'results') spotlight.back();
        const mode = Intent.detectIntent(spotlight.query).mode;
        guidePending = guideTokens.length ? {text:guideText,filters:guideTokens.slice()}
            : mode === 'file' || mode === 'all' ? Filters.splitGuidedQuery(spotlight.query) : {text:'',filters:[]};
        guideValidation = '';
        guideStage = 'root';
        activeGuide?.reset();
        search?.forceActiveFocus();
    }
    function closeGuide() {
        guideStage = ''; guideValidation = ''; guideGeneration++;
        search?.forceActiveFocus();
    }
    function commitGuide(text, tokens, removing) {
        if (!removing && tokens.length && !Filters.validGuidedQuery(text,tokens)) {
            guideValidation = services.text('Shorten the search or remove a filter.');
            return;
        }
        guideTokens = tokens; guideText = text;
        guideExpected = Filters.composeGuidedQuery(text,tokens);
        const next = guideExpected;
        if (!tokens.length) clearGuidedFilters();
        closeGuide(); browseAll = false;
        spotlight.query = next;
        if (search) { search.cursorPosition = search.length; search.forceActiveFocus(); }
    }
    function removeGuided(index) {
        if (index < 0 || index >= guideTokens.length) return;
        commitGuide(guideText, guideTokens.filter((token, i) => i !== index), true);
    }
    function selectGuide(index) {
        const row = guideRows[index];
        if (!row) return;
        if (row.action === 'category' && row.key === 'in') {
            guideStage = 'loading-folders';
            const token = ++guideGeneration;
            const done = folders => {
                if (guideStage !== 'loading-folders' || token !== guideGeneration) return;
                guideFolders = folders; guideStage = 'in'; activeGuide?.reset();
            };
            if (typeof spotlight.requestGuideFolders === 'function') spotlight.requestGuideFolders(done);
            else done([]);
            return;
        }
        if (row.action === 'category' || row.action === 'back') {
            guideStage = row.action === 'category' ? row.key : 'root';
            activeGuide?.reset(); return;
        }
        if (row.action === 'custom') {
            guideStage = 'custom'; guideValidation = '';
            Qt.callLater(() => { if (guideStage === 'custom') activeGuide?.focusInput(); });
            return;
        }
        if (row.action === 'remove') {
            commitGuide(guidePending.text, guidePending.filters.filter((token,i)=>i!==row.index), true); return;
        }
        if (row.action === 'value') {
            const filter = Filters.createGuidedFilter(row.key,row.value);
            if (filter) commitGuide(guidePending.text,Filters.replaceGuidedFilter(guidePending.filters,filter));
        }
    }
    function chooseFolder(folder) {
        const filter = Filters.createGuidedFilter('in',folder.trim());
        if (!filter) { guideValidation = services.text('Choose a relative folder inside Home.'); return; }
        commitGuide(guidePending.text,Filters.replaceGuidedFilter(guidePending.filters,filter));
    }
    readonly property bool home: !guideOpen && spotlight.page !== 'details' && !spotlight.choosingWindowsFor && !emojiMode && !browseAll
        && !spotlight.query.trim() && spotlight.results.length > 0
    // Appearance only: the result IDs, search session, actions and keyboard rules do not change.
    readonly property var appearanceKeys: Layout.presentationKeys(services.config?.documents?.spotlight?.presentation)
    readonly property string presentationKey: appearanceKeys.layout
    readonly property string styleKey: appearanceKeys.style
    readonly property var presentation: Layout.resolvePresentation(JSON.parse(presentationKey))
    readonly property var visualStyle: Layout.resolveStyle(JSON.parse(styleKey))
    readonly property int resultPad: 6
    readonly property real launcherWidth: Layout.dockWidth(presentation, window.width)
    readonly property int sheetHeight: presentation.sheetHeight
    readonly property int homeTileSlots: Layout.tileSlots(presentation, launcherWidth - 2 * resultPad)
    readonly property int homeTileCount: Math.min(homeTileSlots, spotlight.results.length)
    property var homeTileBookmark: ({ id: '', index: 0 })
    // A heading over the tiles describes them only if they all belong to that group.
    readonly property string homeTileGroup: {
        if (!homeTileCount) return '';
        const firstGroup = spotlight.group(spotlight.results[0]);
        for (let i = 1; i < homeTileCount; ++i)
            if (spotlight.group(spotlight.results[i]) !== firstGroup) return '';
        return firstGroup;
    }
    // Draw the themed fill and shadow in a single pass.
    readonly property color surfaceFill: visualStyle.opaqueSurface ? Theme.tokens.surfaceRaised : Theme.spotlightFill
    readonly property color selectionFill: visualStyle.markedSelection ? Theme.tokens.surfaceOverlay : Theme.tokens.layerSelected
    readonly property real panelExtent: visualStyle.compactCorners ? Metrics.radiusPopover : Metrics.attachedRadius
    readonly property real innerExtent: Math.max(0, panelExtent - resultPad)
    readonly property real rowExtent: Math.min(Metrics.radiusRow, Math.max(0, innerExtent - Metrics.space1))
    readonly property var activeContent: content.item
    readonly property var search: activeContent?.searchField || null
    readonly property var resultKeys: activeContent?.resultKeys || null
    readonly property var actionSearch: activeContent?.actionSearch || null
    property bool actionsOpen: spotlight.page === 'actions'
    property bool actionOriginRow: false
    property int actionsFocusGeneration: 0
    onActionsOpenChanged: {
        const generation = ++actionsFocusGeneration;
        if (actionsOpen) actionOriginRow = resultKeys?.activeFocus === true;
        Qt.callLater(() => {
            if (!shown || generation !== actionsFocusGeneration) return;
            if (actionsOpen) actionSearch?.forceActiveFocus(Qt.ShortcutFocusReason);
            else if (spotlight.page === 'results') {
                if (actionOriginRow) resultKeys?.forceActiveFocus(Qt.ShortcutFocusReason);
                else search?.forceActiveFocus(Qt.ShortcutFocusReason);
            } else if (spotlight.page === 'launch-profiles') search?.forceActiveFocus(Qt.ShortcutFocusReason);
        });
    }
    readonly property var quickLook: activeContent?.quickLook || null
    readonly property var emojiGrid: activeContent?.emojiPicker || null
    readonly property var fileSelection: activeContent?.fileSelection || null
    property var previewFile: null
    screen: Quickshell.screens.find(screen => screen.name === spotlight.outputName) || null
    // The first frame already contains the full launcher. Only closing fades, so a
    // second shortcut during that fade can reopen the same surface without remapping it.
    readonly property bool shown: spotlight.visible
    property real reveal: 0
    readonly property bool settled: shown && reveal === 1
    visible: shown || reveal > 0
    onShownChanged: {
        fadeOut.stop();
        if (shown) {
            reveal = 1;
            browseAll = false;
            clearGuidedFilters(); guideStage = '';
            homeTileBookmark = { id: '', index: 0 };
            // A fast reopen reuses the loaded field, possibly with focus still on a row.
            if (actionsOpen) actionSearch?.forceActiveFocus(Qt.ShortcutFocusReason);
            else search?.forceActiveFocus();
        } else {
            fileSelection?.reset();
            guideGeneration++;
            if (Motion.state > 0) fadeOut.start();
            else reveal = 0;
        }
    }
    Component.onCompleted: if (shown) reveal = 1
    NumberAnimation {
        id: fadeOut
        target: window; property: 'reveal'; to: 0
        duration: Motion.state
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.curveFastEffects
    }
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: 'transparent'
    WlrLayershell.namespace: 'pentad-spotlight'
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible && shown && !dragOut ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    // A file dragged out of a row: while the compositor holds the drag, the overlay lets the pointer
    // through to the window under it, and Spotlight closes once the file was handed over.
    property bool dragOut: false
    onDragOutChanged: if (!dragOut && shown) spotlight.close()
    mask: Region {
        width: window.dragOut ? 0 : window.width
        height: window.dragOut ? 0 : window.height
    }
    onVisibleChanged: {
        services.popups.hostVisibility('spotlight', visible);
        // Fallback for a layer focused only after mapping. Don't override row navigation.
        const generation = ++focusGeneration;
        if (visible) Qt.callLater(() => {
            if (window.visible && window.shown && generation === window.focusGeneration
                && !window.search?.activeFocus && !window.resultKeys?.activeFocus && !window.actionSearch?.activeFocus) {
                if (window.actionsOpen) window.actionSearch?.forceActiveFocus(Qt.ShortcutFocusReason);
                else window.search?.forceActiveFocus();
            }
        });
    }
    Component.onDestruction: services.popups.hostVisibility('spotlight', false)
    Connections {
        target: window.spotlight
        function onQueryChanged() {
            if (window.guideOpen) window.closeGuide();
            if (window.guideTokens.length && window.spotlight.query !== window.guideExpected) window.clearGuidedFilters();
            if (window.spotlight.query.trim()) {
                window.browseAll = false;
                window.homeTileBookmark = { id: '', index: 0 };
            }
        }
        function onPageChanged() {
            const result = window.spotlight.selectedResult;
            const wasPreviewing = !!window.previewFile;
            window.previewFile = window.spotlight.page === 'details' && Search.quickLookUri(result) ? result : null;
            if (window.previewFile || (wasPreviewing && window.spotlight.page === 'results'))
                window.resultKeys?.forceActiveFocus(Qt.ShortcutFocusReason);
        }
    }
    // Ordinary actions are an in-place pane. Coordinates still belong to the separate launch-profile picker.
    property point menuPoint: Qt.point(-1, -1)
    function openMenu(item, x, y) {
        if (!item) { menuPoint = Qt.point(-1, -1); spotlight.showActions(); return; }
        const point = item.mapToItem(content.item, x, y);
        menuPoint = point;
        if (spotlight.page !== 'actions') spotlight.showActions();
    }
    // Starts a typed mode from a chip: the field gets the prefix and keeps the focus.
    function typePrefix(prefix) {
        clearGuidedFilters(); closeGuide(); browseAll = false; spotlight.query = prefix;
        if (search) { search.cursorPosition = prefix.length; search.forceActiveFocus(); }
    }
    function showAllApps() {
        clearGuidedFilters(); closeGuide(); browseAll = true; spotlight.runAction('mode-app');
        if (search) search.forceActiveFocus();
    }

    readonly property string fallbackIcon: Qt.resolvedUrl('../assets/icons/spotlight/apps.svg')
    function iconSource(name, failed = []) {
        if (name?.startsWith('asset:')) return Qt.resolvedUrl('../assets/icons/' + name.slice(6));
        return Apps.resolveIcon(name, spotlight.steamIcons, icon => Quickshell.iconPath(icon, true),
            path => StandardPaths.locate(StandardPaths.GenericDataLocation, path).toString(), failed) || fallbackIcon;
    }

    component ResultIcon: PentadIcon {
        id: resultIcon
        required property var result
        property string otherSource: ''
        property bool tint: false
        property bool application: result?.category === 'app' || result?.category === 'window'
        property var failed: []
        onResultChanged: failed = []
        source: application ? window.iconSource(result.icon, failed) : otherSource
        symbolic: tint || resultIcon.source === window.fallbackIcon
        onImageStatusChanged: if (resultIcon.imageStatus === Image.Error && application)
            Qt.callLater(retry)
        function retry() {
            if (resultIcon.imageStatus === Image.Error && resultIcon.source !== window.fallbackIcon && !failed.includes(resultIcon.source))
                failed = failed.concat(resultIcon.source);
        }
    }
    function movePreview(step) {
        if (spotlight.pending) return;
        const results = spotlight.results;
        const current = results.findIndex(result => result.id === previewFile.id);
        const next = Preview.adjacentPreviewAt(results, current, step,
            (result, index) => ({ id: index, uri: Search.quickLookUri(result) }));
        if (!next) return;
        spotlight.selectedIndex = next.id;
        previewFile = spotlight.results[next.id];
        activeContent?.resultList.revealSelection();
    }
    function handleActionKey(event) {
        if (actionSearch?.inputMethodComposing || search?.inputMethodComposing) return;
        const ctrl = !!(event.modifiers & Qt.ControlModifier);
        const shift = !!(event.modifiers & Qt.ShiftModifier);
        const alt = !!(event.modifiers & Qt.AltModifier);
        const enter = [Qt.Key_Return, Qt.Key_Enter].includes(event.key);
        const actionRoom = !activeContent?.actionList || activeContent.actionList.height >= 34;
        if (event.key === Qt.Key_Escape || (ctrl && !shift && !alt && event.key === Qt.Key_K)) {
            if (!event.isAutoRepeat) spotlight.back();
        } else if (ctrl && !shift && !alt && event.key === Qt.Key_F) {
            actionSearch?.forceActiveFocus(Qt.ShortcutFocusReason);
        } else if (!alt && ([Qt.Key_Down, Qt.Key_Up, Qt.Key_Tab, Qt.Key_Backtab].includes(event.key)
                || (ctrl && !shift && [Qt.Key_N, Qt.Key_P].includes(event.key)))) {
            spotlight.move(event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || event.key === Qt.Key_P
                || (event.key === Qt.Key_Tab && shift) ? -1 : 1);
        } else if (enter) {
            if (actionRoom && !event.isAutoRepeat && event.modifiers === Qt.NoModifier)
                spotlight.chooseMenuAction(spotlight.actions[spotlight.actionIndex]);
            else if (actionRoom && !event.isAutoRepeat && !spotlight.menuFilterText && !actionSearch?.selectedText
                    && [Qt.ShiftModifier, Qt.ControlModifier | Qt.ShiftModifier].includes(event.modifiers)) {
                const chord = event.modifiers === Qt.ShiftModifier ? 'Shift+Enter' : 'Ctrl+Shift+Enter';
                spotlight.chooseMenuAction(spotlight.actions.find(row => row.shortcut === chord));
            }
        } else if (!alt && !spotlight.menuFilterText && !actionSearch?.selectedText
                && ((event.modifiers === Qt.ControlModifier && [Qt.Key_C, Qt.Key_Space, Qt.Key_Delete].includes(event.key))
                    || (event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier) && event.key === Qt.Key_P))) {
            const chord = ({ [Qt.Key_C]: 'Ctrl+C', [Qt.Key_Space]: 'Ctrl+Space',
                [Qt.Key_Delete]: 'Ctrl+Delete', [Qt.Key_P]: 'Ctrl+Shift+P' })[event.key];
            if (actionRoom && !event.isAutoRepeat) spotlight.chooseMenuAction(spotlight.actions.find(row => row.shortcut === chord));
        } else return; // Real editing: caret, selection, Ctrl+C with selected text, and IME.
        event.accepted = true;
    }
    function handleKey(event) {
        if (spotlight.page === 'actions') { handleActionKey(event); return; }
        const ctrl = !!(event.modifiers & Qt.ControlModifier);
        const shift = !!(event.modifiers & Qt.ShiftModifier);
        const alt = !!(event.modifiers & Qt.AltModifier);
        if (search?.inputMethodComposing) return;
        if (event.isAutoRepeat && [Qt.Key_Return, Qt.Key_Enter].includes(event.key)) { event.accepted = true; return; }
        if (spotlight.page === 'launch-profiles') {
            if (event.key === Qt.Key_Escape) spotlight.back();
            else if ([Qt.Key_Down, Qt.Key_Up, Qt.Key_Tab, Qt.Key_Backtab].includes(event.key)) {
                spotlight.move(event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && shift) ? -1 : 1);
            } else if ([Qt.Key_Return, Qt.Key_Enter].includes(event.key) && !event.isAutoRepeat) {
                if (spotlight.launchProfilesLoading) { event.accepted = true; return; }
                if (spotlight.actionIndex === spotlight.launchRows.length) spotlight.launchProfileSettings();
                else spotlight.chooseLaunchProfile(spotlight.launchRows[spotlight.actionIndex]?.id);
            }
            event.accepted = true; return;
        }
        if ([Qt.Key_Return, Qt.Key_Enter].includes(event.key)) {
            if (spotlight.page === 'results' && event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier))
                menuPoint = Qt.point(-1, -1);
            if (spotlight.contributions?.enterKey(event.modifiers, event.isAutoRepeat)) { event.accepted = true; return; }
        }
        if (ctrl && !shift && !alt && event.key === Qt.Key_F) {
            if (!event.isAutoRepeat) openGuide();
            event.accepted = true; return;
        }
        if (guideOpen) {
            if (event.key === Qt.Key_Escape) closeGuide();
            else if (guideStage !== 'custom' && [Qt.Key_Up,Qt.Key_Down,Qt.Key_Tab,Qt.Key_Backtab].includes(event.key))
                activeGuide?.move(event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && shift) ? -1 : 1);
            else if (guideStage !== 'custom' && [Qt.Key_Return,Qt.Key_Enter].includes(event.key)) {
                if (!event.isAutoRepeat) selectGuide(activeGuide?.selected ?? 0);
            } else return;
            event.accepted = true; return;
        }
        if (event.key === Qt.Key_Backspace && guideTokens.length && !guideText && search?.activeFocus && !ctrl && !alt) {
            if (!event.isAutoRepeat) removeGuided(guideTokens.length-1);
            event.accepted = true; return;
        }
        const rowFocus = resultKeys?.activeFocus;
        const space = event.key === Qt.Key_Space && event.modifiers === Qt.NoModifier;
        if (event.key === Qt.Key_Escape) {
            if (spotlight.back()) menuPoint = Qt.point(-1, -1);
            else if (browseAll && !spotlight.query.trim()) browseAll = false;
            else spotlight.close();
        }
        else if (ctrl && shift && event.key === Qt.Key_H && spotlight.clipboardWatching === true) {
            if (!event.isAutoRepeat) spotlight.stopClipboardWatch();
        } else if (event.key === Qt.Key_F5 && (spotlight.query.trim() === 'cb' || spotlight.query.trim().startsWith('cb ')) && !spotlight.pending) {
            if (!event.isAutoRepeat) spotlight.retryClipboard?.();
        }
        // The text field owns Space until the user actually navigates to a result.
        else if (space && rowFocus && (previewFile || (spotlight.page === 'results' && Search.quickLookUri(spotlight.selectedResult)))) {
            if (!event.isAutoRepeat) {
                if (previewFile) spotlight.back();
                else spotlight.showDetails();
            }
        } else if (previewFile && event.modifiers === Qt.NoModifier && quickLook?.scrollKey(event.key)) {
            event.accepted = true;
            return;
        } else if (previewFile && event.modifiers === Qt.NoModifier && [Qt.Key_Up, Qt.Key_Down].includes(event.key)) {
            movePreview(event.key === Qt.Key_Down ? 1 : -1);
        } else if (spotlight.page === 'results' && ctrl && !alt && event.key === Qt.Key_M) {
            if (!event.isAutoRepeat) {
                if (shift) fileSelection?.clear();
                else fileSelection?.toggle(spotlight.selectedResult);
            }
        } else if (spotlight.page === 'results' && event.modifiers === Qt.ControlModifier && event.key === Qt.Key_S && fileSelection?.visible) {
            if (!event.isAutoRepeat) fileSelection.stash();
        } else if (previewFile && ctrl && event.key === Qt.Key_S) {
            if (!event.isAutoRepeat) quickLook?.stash();
        } else if (previewFile && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
            if (shift && !event.isAutoRepeat) quickLook?.reveal();
        }
        // Tab opens the selected result's actions, as in Raycast; Ctrl+K stays for muscle memory.
        else if ((ctrl && event.key === Qt.Key_K) || ((event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) && !ctrl && !alt))
            openMenu(null);
        else if (ctrl && event.key === Qt.Key_Space) spotlight.showDetails();
        else if (ctrl && shift && event.key === Qt.Key_P) spotlight.pin();
        else if (ctrl && event.key === Qt.Key_Delete && spotlight.selectedResult?.category === 'clipboard') spotlight.activate(undefined, true);
        else if (ctrl && event.key === Qt.Key_C && !search.selectedText
            && ['calc', 'emoji', 'clipboard', 'file'].includes(spotlight.selectedResult?.category)) spotlight.activate(undefined, false, true);
        else if (alt && event.key >= Qt.Key_1 && event.key <= Qt.Key_9
            && !spotlight.pending && event.key - Qt.Key_1 < spotlight.results.length) spotlight.activate(event.key - Qt.Key_1);
        else if (emojiMode && !ctrl && !shift && !alt
            && [Qt.Key_Down, Qt.Key_Up].includes(event.key))
            emojiGrid.move(event.key === Qt.Key_Down ? 'down' : 'up');
        else if (emojiMode && !ctrl && !shift && !alt && !search.selectedText
            && search.cursorPosition === search.length
            && [Qt.Key_Left, Qt.Key_Right].includes(event.key))
            emojiGrid.move(event.key === Qt.Key_Left ? 'left' : 'right');
        // The tiles and rows are in one scrollable sheet. Stop at its ends instead of wrapping.
        else if (home && spotlight.page === 'results' && !ctrl && !shift && !alt && spotlight.selectedIndex < homeTileCount
            && [Qt.Key_Left, Qt.Key_Right].includes(event.key)) {
            if (!spotlight.pending) {
                spotlight.selectedIndex = Math.max(0, Math.min(homeTileCount - 1,
                    spotlight.selectedIndex + (event.key === Qt.Key_Left ? -1 : 1)));
                activeContent?.resultList.positionViewAtBeginning();
            }
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up || (ctrl && [Qt.Key_N, Qt.Key_P].includes(event.key))) {
            const delta = event.key === Qt.Key_Down || event.key === Qt.Key_N ? 1 : -1;
            if (spotlight.page !== 'results') spotlight.move(delta);
            else if (!spotlight.pending) {
                if (home && spotlight.selectedIndex < homeTileCount && delta > 0 && homeTileCount < spotlight.results.length) {
                    homeTileBookmark = { id: spotlight.selectedResult?.id || '', index: spotlight.selectedIndex };
                    spotlight.selectedIndex = homeTileCount;
                } else if (home && spotlight.selectedIndex === homeTileCount && delta < 0 && homeTileCount > 0)
                    spotlight.selectedIndex = Dispatch.restoreHomeTile(spotlight.results, homeTileCount, homeTileBookmark);
                else if (!(home && spotlight.selectedIndex < homeTileCount && spotlight.results.length > homeTileCount)
                    && spotlight.selectedIndex + delta >= 0 && spotlight.selectedIndex + delta < spotlight.results.length)
                    spotlight.move(delta);
                if (home && spotlight.selectedIndex < homeTileCount)
                    activeContent?.resultList.positionViewAtBeginning();
                else activeContent?.resultList.revealSelection();
                if (Search.quickLookUri(spotlight.selectedResult)) resultKeys.forceActiveFocus(Qt.TabFocusReason);
            }
        }
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            // Shift+Enter runs the clipboard's other choice: copy when Enter pastes, paste when it copies.
            if (shift && spotlight.page === 'results' && spotlight.selectedResult?.category === 'clipboard')
                spotlight.runAction(spotlight.clipboardPastes ? 'copy' : 'paste');
            // Shift+Enter on an app that already has a window opens a new one instead of switching.
            else if (shift && spotlight.page === 'results' && spotlight.selectedResult?.category === 'app')
                spotlight.activate(undefined, false, false, false, undefined, true);
            // Shift+Enter on a file shows it in its folder.
            else if (shift && spotlight.page === 'results' && spotlight.selectedResult?.category === 'file')
                spotlight.runAction('reveal');
            else if (clipboardAction && !ctrl && !shift && !alt) {
                if (!event.isAutoRepeat) spotlight.recoverClipboard?.();
            } else spotlight.activate();
        } else {
            // A printable key, caret movement, paste or selection returns to ordinary editing.
            if (rowFocus && ![Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta].includes(event.key))
                search.forceActiveFocus();
            return;
        }
        event.accepted = true;
    }
    // A shape as well as a colour marks selection, with no keyboard stop or action of its own.
    component SelectionMark: Rectangle {
        required property bool markerEnabled
        property bool vertical: true
        width: vertical ? Metrics.space1 : Metrics.space4
        height: vertical ? Metrics.space4 : Metrics.space1
        radius: Math.min(width, height) / 2
        color: Theme.tokens.text
        visible: markerEnabled && !!parent && parent.width >= width && parent.height >= height
        Accessible.ignored: true
    }
    // A circular icon button inside the search capsule; a state layer instead of an accent fill.
    component ModeButton: ToolButton {
        id: modeButton
        property url iconSource
        property bool selected: false
        property string label: ''
        width: 36; height: 36
        focusPolicy: Qt.NoFocus
        Accessible.name: label
        PentadHint {
            text: modeButton.label
            shown: modeButton.hovered
        }
        background: ContinuousSurface {
            extent: height / 2; clipContent: false
            fill: Qt.alpha(Theme.tokens.text, modeButton.selected || modeButton.down ? 0.1 : modeButton.hovered ? 0.06 : 0)
        }
        contentItem: Item {
            PentadIcon {
                anchors.centerIn: parent; pixelSize: 20
                source: modeButton.iconSource
                color: modeButton.selected ? Theme.tokens.accent : modeButton.hovered ? Theme.tokens.text : Theme.tokens.textMuted
            }
        }
    }
    // A small ghost button at the end of the row under the pointer.
    component RowButton: ToolButton {
        id: rowButton
        property url iconSource
        property string label: ''
        property bool active: false
        width: 28; height: 28
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        focusPolicy: Qt.NoFocus
        Accessible.name: label
        PentadHint { text: rowButton.label; shown: rowButton.hovered }
        background: ContinuousSurface {
            extent: height / 2; clipContent: false
            fill: rowButton.down ? Theme.tokens.layerPressed : rowButton.hovered ? Theme.tokens.layerSelected : 'transparent'
        }
        contentItem: Item {
            PentadIcon {
                anchors.centerIn: parent; pixelSize: Metrics.panelIcon + 2
                source: rowButton.iconSource
                color: rowButton.active ? Theme.tokens.accent : rowButton.hovered ? Theme.tokens.text : Theme.tokens.textMuted
            }
        }
    }
    // A key or chord as a quiet capsule: ↵, ⇧↵, Tab, Ctrl C.
    component Keycap: Rectangle {
        id: keycap
        property string keys: ''
        width: Math.max(22, label.implicitWidth + 12); height: 20; radius: height / 2
        color: Theme.tokens.layerWell
        PentadText {
            id: label
            anchors.centerIn: parent
            text: keycap.keys
            role: 'caption'; font.weight: Font.Medium
            color: Theme.tokens.textMuted
            textFormat: Text.PlainText; wrapMode: Text.NoWrap
        }
    }
    // A shortcut as the keycaps show it: Enter → ↵, Shift → ⇧, the rest spaced instead of joined by +.
    function keyLabel(shortcut) {
        return String(shortcut || '').split('+').map(key => ({ Enter: '↵', Shift: '⇧', Delete: 'Del' })[key] || key).join(' ')
            .replace('⇧ ↵', '⇧↵');
    }
    function windowsFact(windows) { return Presentation.windowsFact(services, windows); }
    function kind(result) { return Presentation.kind(services, result); }
    function clipKind(result) { return Presentation.clipKind(services, result); }
    function clipGlyph(kind) {
        return Qt.resolvedUrl('../assets/icons/' + (({ image: 'spotlight/image.svg', link: 'material/stash/link-symbolic.svg',
            path: 'spotlight/folder.svg' })[kind] || 'material/screenshot/text-fields-symbolic.svg'));
    }
    function clipFacts(result, text) { return Presentation.clipFacts(services, result, text); }
    // The theme's full-colour mime icon, or '' when the theme has none and a bundled glyph stands in.
    function fileIcon(name) { return name ? Quickshell.iconPath(name, true) : ''; }
    function kindGlyph(kind) {
        return Qt.resolvedUrl('../assets/icons/spotlight/' + (kind === 'folder' ? 'folder' : kind === 'image' ? 'image' : 'file') + '.svg');
    }
    // A file:// URL for an absolute path; each segment is encoded so '#' or '?' in names stay literal.
    function modifiedText(ms) {
        if (!(ms > 0)) return '';
        const language = services.config.documents.interface?.language;
        return new Date(ms).toLocaleDateString(language ? Qt.locale(language) : Qt.locale(), Locale.ShortFormat);
    }
    function toplevelFor(address) {
        if (services.preview || services.safeMode) return null;
        const key = String(address || '').toLowerCase().replace(/^0x/, '');
        const found = window.services.compositor.toplevels.values.find(item => String(item.address || '').toLowerCase().replace(/^0x/, '') === key);
        return found ? found.wayland : null;
    }
    HoverHandler { id: pointer; onHoveredChanged: if (!window.dragOut) window.spotlight.pointerHover(hovered) }
    // The search UI exists only while Spotlight is shown; its query and results live in the service.
    Loader {
        id: content
        anchors.fill: parent
        active: window.visible
        onLoaded: if (window.shown) item.searchField.forceActiveFocus()
        sourceComponent: Component {
            Item {
                id: root
                readonly property alias searchField: search
                readonly property alias resultKeys: rowKeys
                readonly property alias quickLook: look.item
                readonly property alias fileSelection: selectionBar
                readonly property alias emojiPicker: emojiGrid
                readonly property alias resultList: list
                readonly property alias filterGuide: filterGuide
                readonly property alias actionSearch: actionPane.searchField
                readonly property alias actionList: actionPane.actionList
                function childAtScene(item, point) {
                    const local = item.mapFromItem(null, point);
                    return item.contains(local) ? item.childAt(local.x, local.y) : null;
                }
                function rowIndexAt(item, point) { return item?.resultAtScene?.(point) ?? -1; }
                function tileIndexAt(item, point) { return item?.tileAt?.(point); }
                function pickAt(point) {
                    if (window.spotlight.page === 'actions') {
                        const index = actionPane.actionList.indexAtScenePoint(point);
                        if (index >= 0) window.spotlight.actionIndex = index;
                        return;
                    }
                    if (window.spotlight.page !== 'results' || window.guideOpen) return;
                    let index = -1;
                    if (window.emojiMode) {
                        index = emojiGrid.indexAtScene(point);
                    } else if (list.visible && !list.moving) {
                        const local = list.mapFromItem(null, point);
                        if (!list.contains(local) || (listScrollBar.visible
                            && listScrollBar.contains(listScrollBar.mapFromItem(null, point)))) return;
                        const pos = list.contentItem.mapFromItem(null, point);
                        index = (window.home ? tileIndexAt(list.headerItem, point) : undefined)
                            ?? rowIndexAt(list.itemAt(pos.x, pos.y), point);
                    }
                    if (index < 0 || index >= window.spotlight.results.length) return;
                    if (index === window.spotlight.selectedIndex) return;
                    // Hovering a partly visible row never scrolls it into view and moves the next
                    // row under the pointer. Keyboard navigation still reveals the entire row.
                    window.pointerPicking = true;
                    window.spotlight.selectedIndex = index;
                    window.pointerPicking = false;
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: window.actionsOpen || window.previewFile ? window.spotlight.back() : window.spotlight.close()
                }
                // The home tiles are a header; row indices start after those tiles in home mode.
                Component {
                    id: resultRow
                    Item {
                        id: entry
                        required property var modelData
                        readonly property int at: modelData + list.tileOffset
                        function resultAtScene(point) { return row.contains(row.mapFromItem(null, point)) ? at : -1; }
                        readonly property var result: window.spotlight.results[at] || ({})
                        readonly property string group: window.spotlight.group(result)
                        readonly property bool section: group.length > 0 && (at === 0
                            || (list.tileOffset > 0 && at === list.tileOffset && group !== window.homeTileGroup)
                            || group !== window.spotlight.group(window.spotlight.results[at - 1]))
                        readonly property bool selected: at === window.spotlight.selectedIndex
                        readonly property string fileUri: Search.selectionUri(result)
                        readonly property bool marked: !!fileUri && selectionBar.uris.includes(fileUri)
                        readonly property bool pinned: window.spotlight.history.pinned.includes(result.id)
                        readonly property string themedIcon: result.category === 'file' ? window.fileIcon(result.icon) : ''
                        readonly property bool appIcon: result.category === 'app' || result.category === 'window' || themedIcon.length > 0
                        // Source items with a picture for an icon (game art) show it in colour, cropped to a tile.
                        readonly property bool picture: result.category === 'source' && Sources.pictureIcon(result.icon)
                        // A copied colour shows itself instead of a glyph.
                        readonly property bool swatch: result.category === 'clipboard' && result.preview?.kind === 'color'
                        width: ListView.view ? ListView.view.width : parent ? parent.width : 0
                        height: window.presentation.rowHeight + (section ? header.height : 0)
                        PentadText {
                            id: header
                            objectName: 'spotlight-section-' + entry.at
                            x: 12; width: parent.width - 24
                            height: visible ? (entry.at === 0 ? 24 : 32) : 0
                            visible: entry.section
                            verticalAlignment: Text.AlignVCenter
                            topPadding: entry.at === 0 ? 0 : 8
                            text: entry.group; role: 'caption'; font.weight: Font.Medium
                            color: Theme.tokens.textMuted
                            textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                        }
                        ItemDelegate {
                            id: row
                            objectName: 'spotlight-row-' + entry.at
                            y: header.height; width: parent.width; height: window.presentation.rowHeight
                            hoverEnabled: true; focusPolicy: Qt.NoFocus
                            Accessible.name: entry.result.title || ''
                            Accessible.selectable: true
                            Accessible.selected: entry.selected
                            Accessible.description: (entry.pinned ? window.services.text('Pinned. ') : '')
                                + (entry.result.matchedAlias ? window.services.text('Alias: {alias}', { alias: entry.result.matchedAlias }) + '. ' : '')
                                + (entry.result.subtitle || '')
                            leftPadding: Metrics.space2; rightPadding: Metrics.space2; topPadding: 0; bottomPadding: 0
                            onClicked: { window.spotlight.activate(entry.at); if (entry.result.category === 'filter' || entry.result.actions?.[0]?.id === 'fill-ask') search.forceActiveFocus(); }
                            // A file drags out into any app; a click without movement still opens it.
                            Loader {
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: parent.right; rightMargin: 72 }
                                active: entry.result.category === 'file' && !!entry.result.preview?.path
                                    && !window.services.preview && !window.services.safeMode
                                sourceComponent: Sidebar.FileDragSource {
                                    services: window.services
                                    uris: [Search.fileUrl(entry.result.preview.path)]
                                    onActivated: window.spotlight.activate(entry.at)
                                    onDraggingChanged: window.dragOut = dragging
                                }
                            }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: (point) => {
                                    window.spotlight.selectedIndex = entry.at;
                                    window.openMenu(row, point.position.x, point.position.y);
                                }
                            }
                            contentItem: Item {
                                // Application icons keep their colours; other kinds sit in a tonal circle.
                                ContinuousSurface {
                                    id: glyph
                                    width: 28; height: 28; anchors.verticalCenter: parent.verticalCenter
                                    extent: entry.picture ? Metrics.radiusMedium : height / 2; clipContent: entry.picture
                                    fill: entry.swatch ? entry.result.preview.content.trim()
                                        : entry.appIcon ? 'transparent' : entry.selected ? Theme.tokens.layerSelected : Theme.tokens.layerHover
                                    Image {
                                        anchors.fill: parent
                                        visible: entry.picture
                                        source: entry.picture ? Search.fileUrl(entry.result.icon) : ''
                                        sourceSize: Qt.size(64, 64)
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                    }
                                    ResultIcon {
                                        anchors.centerIn: parent
                                        pixelSize: entry.appIcon ? 28 : 16
                                        visible: entry.result.category !== 'emoji' && entry.result.category !== 'calc' && !entry.swatch && !entry.picture
                                        result: entry.result
                                        otherSource: application ? '' : entry.result.category === 'clipboard' ? window.clipGlyph(entry.result.preview?.kind)
                                            : entry.result.category === 'web' ? Qt.resolvedUrl('../assets/icons/material/media/search-symbolic.svg')
                                            : entry.result.category === 'file' ? entry.themedIcon || window.kindGlyph(entry.result.preview?.kind)
                                            : window.iconSource(entry.result.icon)
                                        tint: !entry.appIcon
                                        color: entry.selected ? Theme.tokens.text : Theme.tokens.textMuted
                                    }
                                    PentadText {
                                        anchors.centerIn: parent
                                        visible: entry.result.category === 'emoji' || entry.result.category === 'calc'
                                        text: entry.result.category === 'emoji' ? entry.result.preview.content : '='
                                        font.pixelSize: entry.result.category === 'emoji' ? Metrics.textSection : Metrics.textBody
                                        font.weight: Font.Medium
                                        color: entry.selected ? Theme.tokens.text : Theme.tokens.textMuted
                                    }
                                }
                                SpotlightWindowLabel {
                                    visible: !!window.spotlight.choosingWindowsFor
                                    x: glyph.width + 12; anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(0, accessory.x - x - 12)
                                    title: entry.result.title || ''; location: entry.result.subtitle || ''
                                    selected: entry.selected
                                }
                                Row {
                                    visible: !window.spotlight.choosingWindowsFor
                                    x: glyph.width + 12; anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(0, accessory.x - x - 12)
                                    spacing: Metrics.space2
                                    PentadText {
                                        id: title
                                        width: Math.min(implicitWidth, parent.width)
                                        text: entry.result.title || ''
                                        font.weight: entry.selected ? Font.Medium : Font.Normal
                                        color: entry.selected ? Theme.tokens.text : Qt.alpha(Theme.tokens.text, 0.86)
                                        textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                    }
                                    PentadText {
                                        width: Math.max(0, parent.width - title.width - parent.spacing)
                                        // The description belongs to the selected row only, and only without the preview.
                                        visible: width > 24 && text.length > 0
                                        text: entry.result.matchedAlias ? window.services.text('Alias: {alias}', { alias: entry.result.matchedAlias })
                                            : entry.result.category === 'filter' || (entry.selected && !body.previewing && ['app', 'calc', 'emoji', 'window', 'command', 'source', 'assistant'].includes(entry.result.category))
                                                ? entry.result.subtitle || '' : ''
                                        color: Theme.tokens.textMuted
                                        role: entry.result.category === 'filter' ? 'caption' : 'body'
                                        textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                    }
                                }
                                Row {
                                    id: accessory
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    spacing: Metrics.space1
                                    readonly property bool quick: row.hovered && !window.spotlight.pending
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 4; height: 4; radius: 2
                                        visible: entry.pinned && !entry.selected && !accessory.quick
                                        color: Theme.tokens.accent
                                    }
                                    // Without the preview, the selected row says what Enter does; the kind shows
                                    // only where the section title does not already say it.
                                    PentadText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: text.length > 0 && !body.previewing && !window.home && !accessory.quick && !(extras.visible && row.width < 520) && (!dock.narrow || entry.selected)
                                        text: entry.selected ? window.spotlight.primaryLabel(entry.result)
                                            : entry.group !== window.spotlight.group({ category: entry.result.category })
                                            ? window.kind(entry.result) : ''
                                        role: 'caption'; color: Theme.tokens.textMuted
                                        textFormat: Text.PlainText; wrapMode: Text.NoWrap
                                    }
                                    PentadIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: entry.selected && !body.previewing && !window.home && !accessory.quick && !(extras.visible && row.width < 520)
                                        pixelSize: 18
                                        source: Qt.resolvedUrl('../assets/icons/spotlight/return.svg')
                                        color: Theme.tokens.textMuted
                                    }
                                    SpotlightContributionStrip {
                                        id: extras
                                        anchors.verticalCenter: parent.verticalCenter
                                        controller: window.spotlight.contributions || null
                                        result: entry.result; resultIndex: entry.at
                                        // A wide list can show one native and one extension action. Narrow rows keep the title.
                                        capacity: row.width >= 396 ? 2 : 1
                                        revealed: !window.spotlight.pending && (entry.selected || accessory.quick)
                                        onTriggering: button => {
                                            window.menuPoint = button.mapToItem(root, button.width, button.height);
                                            search.forceActiveFocus();
                                        }
                                    }
                                    // The pointer's row offers Pin (apps) and its actions menu.
                                    RowButton {
                                        visible: accessory.quick && entry.result.category === 'app' && !extras.visible
                                        label: entry.pinned ? window.services.text('Unpin') : window.services.text('Pin')
                                        iconSource: Qt.resolvedUrl('../assets/icons/material/stash/push-pin-symbolic.svg')
                                        active: entry.pinned
                                        onClicked: { window.spotlight.selectedIndex = entry.at; window.spotlight.pin(); search.forceActiveFocus(); }
                                    }
                                    RowButton {
                                        id: more
                                        visible: accessory.quick || (entry.selected && extras.visible)
                                        label: window.services.text('More actions')
                                        iconSource: Qt.resolvedUrl('../assets/icons/material/stash/more-horiz-symbolic.svg')
                                        onClicked: {
                                            window.spotlight.selectedIndex = entry.at;
                                            window.openMenu(more, more.width, more.height);
                                        }
                                    }
                                    RowButton {
                                        objectName: 'spotlight-mark-' + entry.at
                                        visible: !!entry.fileUri && selectionBar.writable && (entry.marked || entry.selected || accessory.quick)
                                        enabled: !selectionBar.busy && !window.spotlight.pending
                                        active: entry.marked
                                        label: (entry.marked ? window.services.text('Deselect file') : window.services.text('Select file')) + ' · Ctrl+M'
                                        iconSource: Qt.resolvedUrl(entry.marked ? '../assets/icons/material/activity/check-circle-symbolic.svg'
                                            : '../assets/icons/material/controls/add-symbolic.svg')
                                        onClicked: {
                                            window.spotlight.selectedIndex = entry.at;
                                            selectionBar.toggle(entry.result);
                                            rowKeys.forceActiveFocus(Qt.MouseFocusReason);
                                        }
                                    }
                                }
                            }
                            background: ContinuousSurface {
                                objectName: 'spotlight-selected-fill-' + entry.at
                                x: Metrics.space1; y: x; width: row.width - 2 * x; height: row.height - 2 * y
                                extent: window.rowExtent; clipContent: false
                                visible: entry.selected
                                fill: window.selectionFill
                                SelectionMark {
                                    markerEnabled: window.visualStyle.markedSelection
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }
                    }
                }
                Item {
                    id: dock
                    readonly property bool narrow: width < 400
                    width: window.launcherWidth
                    height: card.y + card.height
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Math.min(window.height / 8, Math.max(12, BarPlace.insets.top + 24))
                    Keys.onPressed: event => window.handleKey(event)
                    // This stays alive when the list is hidden. Forwarding to the same field preserves
                    // its cursor, selection, editing shortcuts and IME handling across Escape.
                    Item {
                        id: rowKeys
                        objectName: 'spotlight-result-keys'
                        Keys.forwardTo: [search]
                    }
                    opacity: window.reveal * dragFade
                    property real dragFade: window.dragOut ? 0.15 : 1
                    Behavior on dragFade { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
                    MouseArea { anchors.fill: parent; onClicked: search.forceActiveFocus() }
                    // The search capsule: the field, then the mode buttons at its end.
                    ContinuousSurface {
                        id: capsule
                        objectName: 'spotlight-capsule'
                        width: parent.width; height: 56
                        fill: window.surfaceFill
                        extent: height / 2; clipContent: false
                        castsShadow: true; singlePassShadow: true
                        ToolButton {
                            id: home
                            x: 10; anchors.verticalCenter: parent.verticalCenter; width: 36; height: 36
                            focusPolicy: Qt.NoFocus
                            readonly property bool nested: window.guideOpen || window.spotlight.page === 'details' || window.browseAll
                            Accessible.name: nested ? window.services.text('Back') : window.services.text('Search')
                            onClicked: {
                                if (window.guideOpen) window.closeGuide();
                                else if (!window.spotlight.back()) window.browseAll = false;
                                search.forceActiveFocus();
                            }
                            background: ContinuousSurface {
                                extent: height / 2; clipContent: false
                                fill: home.down ? Theme.tokens.layerSelected : home.hovered && home.nested ? Theme.tokens.layerHover : 'transparent'
                            }
                            contentItem: Item {
                                PentadIcon {
                                    anchors.centerIn: parent; pixelSize: 20
                                    source: Qt.resolvedUrl(home.nested ? '../assets/icons/material/media/arrow-back-symbolic.svg'
                                        : '../assets/icons/material/media/search-symbolic.svg')
                                    // The search glyph turns accent while results are on their way.
                                    color: window.spotlight.pending && !home.nested ? Theme.tokens.accent
                                        : home.hovered && home.nested ? Theme.tokens.text : Theme.tokens.textMuted
                                    Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                                }
                            }
                        }
                        PentadTextField {
                            id: search
                            x: home.x + home.width + 6; anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, modes.x - x - 8); height: 44
                            leftPadding: 0; rightPadding: 0
                            font.pixelSize: dock.narrow ? Metrics.textSection : Metrics.textTitle
                            placeholderText: window.guideTokens.length ? window.services.text('Search files')
                                : dock.narrow ? window.services.text('Search') : window.services.text('Search apps, files and windows')
                            text: window.guideTokens.length ? window.guideText : window.spotlight.query; maximumLength: Math.max(0, 256 - (window.guideTokens.length ? window.guideTokens.map(token=>token.raw.length+1).reduce((a,b)=>a+b,0) : 0))
                            // A snippet keyword typed here is a search, so it is not expanded (tools/pentad_snippets.py).
                            inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData
                            background: Item {}
                            readOnly: window.spotlight.menuFilterEnabled === true
                            onTextEdited: if (window.spotlight.menuFilterEnabled !== true) window.editSearch(text)
                            Keys.priority: Keys.BeforeItem
                            Keys.onPressed: event => window.handleKey(event)
                        }
                        Row {
                            id: modes
                            objectName: 'spotlight-categories'
                            anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                            spacing: Metrics.space1
                            ToolButton {
                                id: filterButton
                                objectName: 'spotlight-filter-control'
                                readonly property bool showText: dock.width >= 520
                                width: showText ? filterButtonContent.implicitWidth + 18 : 36
                                height: 36; focusPolicy: Qt.NoFocus
                                Accessible.name: window.services.text('Filters (Ctrl+F)')
                                onClicked: window.openGuide()
                                PentadHint { text: filterButton.Accessible.name; shown: filterButton.hovered }
                                background: ContinuousSurface {
                                    extent: height / 2; clipContent: false
                                    fill: window.guideOpen || window.guideTokens.length || filterButton.down
                                        ? Theme.tokens.layerSelected : filterButton.hovered ? Theme.tokens.layerHover : 'transparent'
                                }
                                contentItem: Row {
                                    id: filterButtonContent
                                    spacing: 6
                                    PentadIcon {
                                        anchors.verticalCenter: parent.verticalCenter; pixelSize: Metrics.statusIcon
                                        source: Qt.resolvedUrl('../assets/icons/material/tools/filter-list-symbolic.svg')
                                        color: window.guideOpen || window.guideTokens.length ? Theme.tokens.accent : Theme.tokens.textMuted
                                    }
                                    PentadText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: filterButton.showText
                                        text: window.services.text('Filters'); role: 'caption'
                                        color: Theme.tokens.textStrong
                                    }
                                }
                            }
                            ModeButton {
                                label: window.services.text('All apps')
                                iconSource: Qt.resolvedUrl('../assets/icons/spotlight/apps.svg')
                                selected: window.browseAll && !window.spotlight.query.trim()
                                onClicked: {
                                    if (!window.browseAll) { window.showAllApps(); return; }
                                    window.browseAll = false;
                                    search.forceActiveFocus();
                                }
                            }
                            ModeButton {
                                label: window.services.text('Clipboard')
                                iconSource: Qt.resolvedUrl('../assets/icons/spotlight/clipboard.svg')
                                selected: window.spotlight.query.trim() === 'cb' || window.spotlight.query.trim().startsWith('cb ')
                                onClicked: { window.spotlight.runAction('mode-clipboard'); search.forceActiveFocus(); }
                            }
                            ModeButton {
                                objectName: 'spotlight-stop-clipboard-watch'
                                visible: window.spotlight.clipboardWatching === true
                                    && (window.spotlight.query.trim() === 'cb' || window.spotlight.query.trim().startsWith('cb '))
                                label: window.services.text('Stop saving clipboard history (Ctrl+Shift+H)')
                                iconSource: Qt.resolvedUrl('../assets/icons/material/activity/stop-circle-symbolic.svg')
                                onClicked: { window.spotlight.stopClipboardWatch(); search.forceActiveFocus(); }
                            }
                            ModeButton {
                                label: window.services.text('Emoji')
                                iconSource: Qt.resolvedUrl('../assets/icons/spotlight/emoji.svg')
                                selected: window.spotlight.query.trim().startsWith(':')
                                onClicked: { window.spotlight.runAction('mode-emoji'); search.forceActiveFocus(); }
                            }
                        }
                    }
                    // The drop-down: results on the left, the preview on the right; it hugs its rows.
                    ContinuousSurface {
                        id: card
                        objectName: 'spotlight-card'
                        readonly property int pad: window.resultPad
                        y: capsule.height + 8
                        width: parent.width
                        height: body.height + filterBar.height + 2 * pad
                        fill: window.surfaceFill
                        extent: window.panelExtent; clipContent: false
                        castsShadow: true; singlePassShadow: true
                        Behavior on height { enabled: window.settled; PentadEffectsAnimation { speed: 'default' } }
                        Flickable {
                            id: filterBar
                            objectName: 'spotlight-active-filters'
                            x: card.pad + 6; y: card.pad
                            width: card.width - 2 * x; height: window.guideTokens.length ? 40 : 0
                            visible: height > 0
                            clip: true
                            contentWidth: filterChips.implicitWidth; contentHeight: height
                            boundsBehavior: Flickable.StopAtBounds
                            Row {
                                id: filterChips
                                spacing: 6; y: 4
                                Repeater {
                                    model: window.guideTokens
                                    delegate: ToolButton {
                                        id: filterChip
                                        required property int index
                                        required property var modelData
                                        objectName: 'spotlight-active-filter-' + index
                                        height: 30; width: Math.min(filterBar.width, filterChipContent.implicitWidth + 18)
                                        focusPolicy: Qt.NoFocus
                                        Accessible.name: window.services.text('Remove {filter}', {filter:window.filterLabel(modelData.raw)})
                                        onClicked: window.removeGuided(index)
                                        background: ContinuousSurface {
                                            extent: height / 2; clipContent: false
                                            fill: filterChip.down ? Theme.tokens.layerPressed : filterChip.hovered ? Theme.tokens.layerSelected : Theme.tokens.layerHover
                                        }
                                        contentItem: Row {
                                            id: filterChipContent; spacing: 8
                                            PentadText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: window.filterLabel(filterChip.modelData.raw); role: 'caption'
                                                width: Math.min(implicitWidth, Math.max(10,filterBar.width - 44))
                                                wrapMode: Text.NoWrap; elide: Text.ElideRight
                                            }
                                            PentadIcon {
                                                anchors.verticalCenter: parent.verticalCenter; pixelSize: Metrics.panelIcon - Metrics.space1
                                                source: Qt.resolvedUrl('../assets/icons/material/window/close-symbolic.svg')
                                                color: Theme.tokens.textMuted
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Item {
                            id: body
                            clip: true
                            // The preview pane follows the selected result, as in macOS Spotlight; narrow outputs drop it.
                            readonly property bool previewing: !window.guideOpen && window.spotlight.page !== 'details' && !window.emojiMode && !window.home
                                && !!window.spotlight.selectedResult && Layout.hasSidePreview(window.presentation, width)
                            readonly property int paneWidth: 288
                            readonly property var actionLayout: Presentation.actionsLayout(width, height)
                            readonly property bool actionsSplit: window.actionsOpen && actionLayout.split
                            readonly property real resultWidth: window.actionsOpen ? actionLayout.resultsWidth
                                : previewing ? Math.max(0, width - paneWidth - 13) : width
                            readonly property real resultHeight: window.actionsOpen ? actionLayout.resultsHeight
                                : Math.max(0, height - footerHeight)
                            x: card.pad; y: card.pad + filterBar.height; width: Math.max(0, parent.width - 2 * x)
                            height: Math.max(0, Math.min(window.height - dock.y - card.y - 2 * card.pad - 16 - filterBar.height,
                                window.sheetHeight - filterBar.height))
                            SpotlightFilterGuide {
                                id: filterGuide
                                anchors.fill: parent
                                visible: window.guideOpen
                                services: window.services; choices: window.guideRows
                                title: window.guideStage === 'root' ? window.services.text('Filter files')
                                    : window.guideStage === 'custom' ? window.services.text('Other folder…')
                                    : window.guideStage === 'loading-folders' ? window.services.text('Loading folders…')
                                    : window.services.text(Filters.guidedCategories.find(item=>item.key===window.guideStage)?.label || 'Filter files')
                                custom: window.guideStage === 'custom'
                                validation: window.guideValidation
                                onChosen: index => window.selectGuide(index)
                                onSubmitted: folder => window.chooseFolder(folder)
                                onCanceled: window.closeGuide()
                            }
                            SpotlightEmojiGrid {
                                id: emojiGrid
                                width: body.resultWidth; height: window.actionsOpen ? body.resultHeight : parent.height
                                visible: !window.guideOpen && window.emojiMode && window.spotlight.page !== 'details' && height > 0
                                suppressPreview: window.actionsOpen
                                spotlight: window.spotlight
                                services: window.services
                                pointerPicking: window.pointerPicking
                            }
                            // The tile header scrolls with the recent and installed app rows.
                            Component {
                                id: tileHeader
                                Column {
                                    id: homeView
                                    objectName: 'spotlight-home'
                                    width: list.width
                                    function tileAt(point) { return root.childAtScene(tiles, point)?.index; }
                                    PentadText {
                                        objectName: 'spotlight-tile-heading'
                                        x: 12; width: parent.width - 24; height: visible ? 24 : 0
                                        visible: text.length > 0
                                        verticalAlignment: Text.AlignVCenter
                                        text: window.homeTileGroup
                                        role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                                        textFormat: Text.PlainText; elide: Text.ElideRight
                                    }
                                    Row {
                                        id: tiles
                                        width: parent.width
                                        Repeater {
                                            model: window.homeTileCount
                                            delegate: ItemDelegate {
                                                id: tile
                                                required property int index
                                                readonly property var result: window.spotlight.results[index] || ({})
                                                readonly property bool selected: index === window.spotlight.selectedIndex
                                                objectName: 'spotlight-tile-' + index
                                                width: tiles.width / Math.max(1, window.homeTileSlots); height: window.presentation.tileHeight
                                                hoverEnabled: true; focusPolicy: Qt.NoFocus
                                                Accessible.name: result.title || ''
                                                Accessible.selectable: true
                                                Accessible.selected: tile.selected
                                                padding: 0
                                                onClicked: window.spotlight.activate(index)
                                                RowButton {
                                                    id: tileActions
                                                    objectName: 'spotlight-tile-more-' + tile.index
                                                    anchors.right: parent.right; anchors.top: parent.top
                                                    anchors.verticalCenter: undefined
                                                    width: 24; height: 24; z: 1
                                                    visible: (tile.selected || tile.hovered) && !window.spotlight.pending
                                                        && (window.spotlight.contributions?.rowsFor(tile.result).length || 0) > 0
                                                    label: window.services.text('More actions')
                                                    iconSource: Qt.resolvedUrl('../assets/icons/material/stash/more-horiz-symbolic.svg')
                                                    onClicked: {
                                                        window.spotlight.selectedIndex = tile.index;
                                                        window.openMenu(tileActions, width, height);
                                                    }
                                                }
                                                TapHandler {
                                                    acceptedButtons: Qt.RightButton
                                                    onTapped: (point) => {
                                                        window.spotlight.selectedIndex = tile.index;
                                                        window.openMenu(tile, point.position.x, point.position.y);
                                                    }
                                                }
                                                background: ContinuousSurface {
                                                    x: Metrics.space1; y: x; width: tile.width - 2 * x; height: tile.height - 2 * y
                                                    extent: window.innerExtent; clipContent: false
                                                    visible: tile.selected
                                                    fill: window.selectionFill
                                                    SelectionMark {
                                                        markerEnabled: window.visualStyle.markedSelection
                                                        vertical: false
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                    }
                                                }
                                                contentItem: Item {
                                                    ResultIcon {
                                                        id: tileIcon
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        y: 14; pixelSize: window.presentation.tileIcon
                                                        result: tile.result
                                                        application: true
                                                    }
                                                    PentadText {
                                                        x: 6; width: parent.width - 12; y: tileIcon.y + tileIcon.pixelSize + 8
                                                        horizontalAlignment: Text.AlignHCenter
                                                        text: tile.result.title || ''
                                                        role: 'caption'
                                                        font.weight: tile.selected ? Font.Medium : Font.Normal
                                                        color: tile.selected ? Theme.tokens.text : Theme.tokens.textStrong
                                                        textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            // What can be typed: a click starts that mode. It rests at the foot of the sheet.
                            Flow {
                                    id: chips
                                    visible: window.home && !window.actionsOpen
                                    x: 6; width: parent.width - 12
                                    y: parent.height - height - Metrics.space2
                                    spacing: 6
                                    Repeater {
                                        model: [
                                            { prefix: '', label: window.services.text('All apps'), icon: 'spotlight/apps.svg' },
                                            { prefix: '=', label: '= ' + window.services.text('Calculate'), icon: '' },
                                            { prefix: '> ', label: '> ' + window.services.text('Commands'), icon: '' },
                                            { prefix: 'game ', label: window.services.text('Games'), icon: 'spotlight/game.svg' },
                                            { prefix: ':', label: ': ' + window.services.text('Emoji'), icon: '' },
                                            { prefix: '? ', label: '? ' + window.services.text('Search the web'), icon: '' }
                                        ]
                                        delegate: ToolButton {
                                            id: chip
                                            required property var modelData
                                            objectName: 'spotlight-chip-' + modelData.prefix.trim()
                                            height: 28; focusPolicy: Qt.NoFocus
                                            leftPadding: chip.modelData.icon ? 10 : 12; rightPadding: 12
                                            Accessible.name: modelData.label
                                            onClicked: chip.modelData.prefix ? window.typePrefix(chip.modelData.prefix) : window.showAllApps()
                                            background: ContinuousSurface {
                                                extent: height / 2; clipContent: false
                                                fill: chip.down ? Theme.tokens.layerPressed : chip.hovered ? Theme.tokens.layerSelected : Theme.tokens.layerHover
                                            }
                                            contentItem: Row {
                                                spacing: 6
                                                PentadIcon {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    visible: chip.modelData.icon.length > 0
                                                    pixelSize: Metrics.panelIcon
                                                    source: chip.modelData.icon ? Qt.resolvedUrl('../assets/icons/' + chip.modelData.icon) : ''
                                                    color: chip.hovered ? Theme.tokens.text : Theme.tokens.textMuted
                                                }
                                                PentadText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: chip.modelData.label; role: 'caption'
                                                    color: chip.hovered ? Theme.tokens.text : Theme.tokens.textStrong
                                                    textFormat: Text.PlainText; wrapMode: Text.NoWrap
                                                }
                                            }
                                        }
                                    }
                            }
                            // This action never displaces a ranked result or competes with a batch.
                            readonly property int footerHeight: chips.visible ? chips.height + 2 * Metrics.space2
                                : selectionBar.visible ? selectionBar.height
                                : packages.visible ? packages.height + Metrics.space2 : 0
                            PentadButton {
                                id: packages
                                objectName: 'spotlight-find-package'
                                property string pressedUrl: ''
                                x: Metrics.space1
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: Metrics.space1
                                visible: list.visible && !window.actionsOpen && !window.home && !selectionBar.count && !!window.spotlight.packageUrl
                                focusPolicy: Qt.NoFocus
                                variant: 'quiet'
                                width: Math.min(implicitWidth, Math.max(0, list.width - 2 * Metrics.space1))
                                text: window.services.text('Search Arch Packages')
                                onPressed: pressedUrl = window.spotlight.packageUrl
                                onClicked: window.spotlight.findPackage(pressedUrl)
                            }
                            SpotlightSelectionBar {
                                id: selectionBar
                                services: window.services
                                width: list.width
                                anchors.bottom: parent.bottom
                                visible: count > 0 && list.visible && window.spotlight.page === 'results'
                            }
                            ListView {
                                id: list
                                objectName: 'spotlight-result-list'
                                width: body.resultWidth
                                height: body.resultHeight
                                clip: true
                                readonly property int tileOffset: window.home ? window.homeTileCount : 0
                                function revealSelection() {
                                    if (currentIndex >= 0 && currentIndex < count)
                                        positionViewAtIndex(currentIndex, ListView.Contain);
                                }
                                onHeightChanged: revealSelection()
                                // The same callback is coalesced by Qt.callLater across rapid resizes.
                                function revealLayoutSelection() {
                                    if (!window.shown || !list.visible || !window.home || window.spotlight.pending) return;
                                    if (window.spotlight.selectedIndex < list.tileOffset) list.positionViewAtBeginning();
                                    else list.revealSelection();
                                }
                                onTileOffsetChanged: if (window.home && !window.spotlight.pending)
                                    Qt.callLater(list.revealLayoutSelection)
                                // Keep the list under Quick Look so Escape restores its scroll.
                                visible: !window.guideOpen && !window.emojiMode && window.spotlight.page !== 'details' && height > 0
                                header: window.home && window.homeTileCount > 0 ? tileHeader : null
                                // The first keystroke must not inflate the old home results as rows.
                                model: !window.emojiMode && (window.home
                                    || !(window.spotlight.searchPending && window.spotlight.rankedQuery === ''))
                                    ? window.spotlight.results.length - tileOffset : 0
                                currentIndex: window.emojiMode ? -1 : Math.max(-1, window.spotlight.selectedIndex - tileOffset)
                                highlightFollowsCurrentItem: false
                                boundsBehavior: Flickable.StopAtBounds
                                onCurrentIndexChanged: if (!window.pointerPicking && !moving) revealSelection()
                                ScrollBar.vertical: ScrollBar { id: listScrollBar; policy: ScrollBar.AsNeeded }
                                delegate: resultRow
                                // An empty answer, or a first search still running, says so in the middle of the sheet.
                                SpotlightEmptyState {
                                    anchors.centerIn: parent; width: Math.max(0, parent.width - 48)
                                    visible: list.count === 0 && !window.home
                                    services: window.services
                                    recovery: window.clipboardRecovery
                                    action: window.clipboardAction
                                    searching: window.spotlight.searchPending
                                    localFiles: Intent.detectIntent(window.spotlight.query).mode === 'file'
                                    failed: !!window.spotlight.error
                                    pending: window.spotlight.pending
                                    onTriggered: { window.spotlight.recoverClipboard(); search.forceActiveFocus(); }
                                }
                            }
                            Rectangle {
                                objectName: 'spotlight-pane-divider'
                                x: body.resultWidth + 6; y: 6; width: 1; height: Math.max(0, parent.height - 12)
                                visible: window.actionsOpen ? body.actionsSplit : body.previewing
                                color: Theme.tokens.text
                                opacity: 0.07
                            }
                            Item {
                                id: pane
                                objectName: 'spotlight-preview'
                                readonly property var result: body.previewing ? window.spotlight.selectedResult : null
                                readonly property string category: result?.category || ''
                                readonly property var preview: result?.preview || ({})
                                readonly property bool fileImage: category === 'file' && preview.kind === 'image' && preview.size >= 0 && preview.size < 64000000
                                readonly property string themedIcon: category === 'file' ? window.fileIcon(result.icon) : ''
                                readonly property bool fileIconShown: category === 'file' && (!fileImage || picture.status === Image.Error)
                                // Art a source item brings (a game's header) fills the hero like a picture file does.
                                readonly property bool sourceImage: category === 'source' && (preview.image || '').length > 0
                                readonly property string imageSource: fileImage ? Search.fileUrl(preview.path)
                                    : sourceImage ? Search.fileUrl(preview.image)
                                    : category === 'clipboard' ? window.spotlight.selectionImage : ''
                                readonly property bool clipText: category === 'clipboard' && preview.type !== 'image'
                                readonly property bool clipColor: category === 'clipboard' && preview.kind === 'color'
                                // An app's open windows, shown as pictures to pick one from.
                                readonly property var appWindows: body.previewing && !window.actionsOpen && category === 'app' && typeof window.spotlight.appWindowsFor === 'function'
                                    ? window.spotlight.appWindowsFor(result) : []
                                readonly property int thumbRows: appWindows.length > 2 ? 2 : 1
                                // One window fills the width as a wide picture; two to four share it two by two.
                                readonly property int shotHeight: appWindows.length === 1 ? 164 : 90
                                // The height the pane needs: its facts at the top, the key hints at the foot.
                                readonly property int need: facts.y + facts.height + Metrics.space4 + hints.height + Metrics.space2
                                x: list.width + 13; width: body.paneWidth; height: parent.height
                                visible: body.previewing && !window.actionsOpen
                                // A new selection eases in instead of swapping in place.
                                readonly property string resultId: result?.id || ''
                                onResultIdChanged: if (window.settled && body.previewing) paneIn.restart()
                                ParallelAnimation {
                                    id: paneIn
                                    PentadEffectsAnimation { target: facts; property: 'opacity'; from: 0.3; to: 1; speed: 'fast' }
                                    PentadSpatialAnimation { target: factsShift; property: 'y'; from: Metrics.space1; to: 0; speed: 'fast' }
                                }
                                Column {
                                    id: facts
                                    transform: Translate { id: factsShift }
                                    x: 8; y: 8; width: parent.width - 16
                                    spacing: 0
                                    Item {
                                        id: hero
                                        width: parent.width
                                        height: pane.appWindows.length ? pane.thumbRows * pane.shotHeight + (pane.thumbRows - 1) * 8
                                            : pane.category === 'calc' ? 72 : pane.category === 'file' ? (window.guideTokens.length ? 88 : 120)
                                            : ['app', 'window', 'filter', 'assistant'].includes(pane.category) ? 80
                                            : pane.clipText && !pane.clipColor ? Math.min(200, Math.max(72, clipBody.implicitHeight + 24)) : 136
                                        ContinuousSurface {
                                            id: thumbnail
                                            anchors.fill: parent
                                            visible: pane.imageSource.length > 0
                                            extent: window.innerExtent
                                            fill: Qt.alpha(Theme.tokens.text, 0.06)
                                            Image {
                                                id: picture
                                                anchors.fill: parent
                                                source: pane.imageSource
                                                sourceSize: Qt.size(576, 272)
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true; cache: false
                                            }
                                        }
                                        ContinuousSurface {
                                            anchors.fill: parent
                                            visible: pane.clipText
                                            extent: window.innerExtent
                                            fill: pane.clipColor ? pane.preview.content.trim() : Qt.alpha(Theme.tokens.text, 0.06)
                                            PentadText {
                                                id: clipBody
                                                // No height: maximumLineCount bounds it and the card follows its implicit height.
                                                x: 12; y: 12; width: parent.width - 24
                                                visible: !pane.clipColor
                                                // The decoded entry keeps its line breaks; the listed one stands in until it arrives.
                                                text: body.previewing ? window.spotlight.selectionText?.text ?? pane.preview.content ?? '' : ''
                                                textFormat: Text.PlainText; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                                elide: Text.ElideRight; maximumLineCount: 8
                                                color: pane.preview.kind === 'link' ? Theme.tokens.accent : Qt.alpha(Theme.tokens.text, 0.86)
                                            }
                                        }
                                        PentadText {
                                            anchors.centerIn: parent; width: parent.width
                                            visible: pane.category === 'calc'
                                            horizontalAlignment: Text.AlignHCenter
                                            text: pane.category === 'calc' ? pane.result.title : ''
                                            role: 'title'; font.weight: Font.DemiBold
                                            textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                                        }
                                        ContinuousSurface {
                                            anchors.centerIn: parent; width: 64; height: 64
                                            visible: pane.category === 'web' || pane.category === 'command' || pane.category === 'filter' || pane.category === 'assistant'
                                                || (pane.category === 'source' && (!pane.sourceImage || picture.status === Image.Error))
                                                || (pane.fileIconShown && !pane.themedIcon)
                                                || (pane.category === 'clipboard' && pane.preview.type === 'image' && picture.status !== Image.Ready)
                                            extent: height / 2
                                            fill: Qt.alpha(Theme.tokens.text, 0.06)
                                            PentadIcon {
                                                anchors.centerIn: parent; pixelSize: 28
                                                source: pane.category === 'web' ? Qt.resolvedUrl('../assets/icons/material/media/search-symbolic.svg')
                                                    : ['command', 'source', 'filter', 'assistant'].includes(pane.category) ? window.iconSource(pane.result.icon)
                                                    : pane.category === 'file' ? window.kindGlyph(pane.preview.kind)
                                                    : Qt.resolvedUrl('../assets/icons/spotlight/clipboard.svg')
                                                color: Theme.tokens.textMuted
                                            }
                                        }
                                        ResultIcon {
                                            anchors.centerIn: parent; pixelSize: 64
                                            visible: !pane.appWindows.length && (pane.category === 'app' || pane.category === 'window'
                                                || (pane.fileIconShown && pane.themedIcon.length > 0))
                                            result: pane.result
                                            otherSource: pane.themedIcon
                                        }
                                        // Each open window as a picture; a click goes to exactly that window.
                                        Grid {
                                            objectName: 'spotlight-app-windows'
                                            anchors.fill: parent
                                            visible: pane.appWindows.length > 0
                                            columns: pane.appWindows.length === 1 ? 1 : 2; spacing: 8
                                            Repeater {
                                                model: body.previewing && !window.actionsOpen ? pane.appWindows.slice(0, 4) : []
                                                delegate: ItemDelegate {
                                                    id: shot
                                                    required property var modelData
                                                    width: pane.appWindows.length === 1 ? hero.width : (hero.width - 8) / 2
                                                    height: pane.shotHeight
                                                    hoverEnabled: true; focusPolicy: Qt.NoFocus; padding: 0
                                                    Accessible.name: modelData.title || ''
                                                    onClicked: window.spotlight.switchToWindow(pane.result, shot.modelData)
                                                    background: Item {}
                                                    contentItem: Item {
                                                        ContinuousSurface {
                                                            id: frame
                                                            width: parent.width; height: parent.height - 20
                                                            extent: Metrics.radiusMedium
                                                            fill: shot.hovered ? Theme.tokens.layerPressed : Theme.tokens.layerHover
                                                            clip: true
                                                            // Fitted inside the frame at the window's own shape, never stretched.
                                                            ScreencopyView {
                                                                anchors.centerIn: parent
                                                                width: implicitWidth; height: implicitHeight
                                                                captureSource: window.toplevelFor(shot.modelData.address)
                                                                live: false; paintCursor: false
                                                                constraintSize: Qt.size(frame.width, frame.height)
                                                            }
                                                            Rectangle {
                                                                anchors.fill: parent
                                                                color: Theme.tokens.text
                                                                opacity: shot.down ? 0.14 : shot.hovered ? 0.08 : 0
                                                            }
                                                        }
                                                        PentadText {
                                                            y: frame.height + 2; width: parent.width; height: 18
                                                            verticalAlignment: Text.AlignVCenter
                                                            horizontalAlignment: pane.appWindows.length === 1 ? Text.AlignHCenter : Text.AlignLeft
                                                            text: shot.modelData.title || ''
                                                            role: 'caption'
                                                            color: shot.hovered ? Theme.tokens.text : Theme.tokens.textMuted
                                                            textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    Item { width: 1; height: 12 }
                                    PentadText {
                                        width: parent.width
                                        visible: pane.category !== 'calc' && (pane.category !== 'clipboard' || pane.clipColor)
                                        horizontalAlignment: Text.AlignHCenter
                                        text: pane.result?.title || ''
                                        role: 'section'; font.weight: Font.Medium; solid: true
                                        textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                                        maximumLineCount: 2; elide: Text.ElideRight
                                    }
                                    Item { width: 1; height: 2 }
                                    PentadText {
                                        width: parent.width
                                        visible: pane.category !== 'clipboard' && text.length > 0
                                        horizontalAlignment: Text.AlignHCenter
                                        // An app with windows says where they are; others keep their description.
                                        text: pane.appWindows.length ? window.windowsFact(pane.appWindows)
                                            : pane.category === 'web' ? pane.preview.metadata?.Query || '' : pane.result?.subtitle || ''
                                        role: 'caption'; color: Theme.tokens.textMuted
                                        textFormat: Text.PlainText; wrapMode: Text.Wrap
                                        maximumLineCount: 3; elide: Text.ElideRight
                                    }
                                    PentadText {
                                        width: parent.width; topPadding: Metrics.space3
                                        visible: pane.category === 'filter' || pane.category === 'assistant'
                                        horizontalAlignment: Text.AlignHCenter
                                        text: pane.preview.content || ''
                                        role: 'body'; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                        textFormat: Text.PlainText
                                        maximumLineCount: 4; elide: Text.ElideRight
                                    }
                                    PentadText {
                                        width: parent.width; topPadding: Metrics.space2
                                        visible: pane.category === 'assistant'
                                        horizontalAlignment: Text.AlignHCenter
                                        text: window.services.text('Nothing is sent until you press Send in chat.')
                                        role: 'caption'; color: Theme.tokens.textMuted
                                        wrapMode: Text.WordWrap
                                    }
                                    Column {
                                        id: factRows
                                        readonly property var rows: pane.category === 'clipboard'
                                            ? window.clipFacts(pane.result, window.spotlight.selectionText)
                                            : pane.category === 'window' ? [[window.services.text('Workspace'), String(pane.result.workspace ?? '')]]
                                                .filter(row => row[1].length > 0)
                                            : pane.category === 'source' ? [[window.services.text('Source'), pane.result.group || '']]
                                            : pane.category !== 'file' ? [] : [
                                            [window.services.text('Kind'), window.kind(pane.result)],
                                            [window.services.text('Size'), Search.formatFileSize(pane.preview.size,
                                                window.services.text('B,KB,MB,GB,TB').split(','))],
                                            [window.services.text('Modified'), window.modifiedText(pane.preview.modified)]
                                        ].filter(row => row[1].length > 0)
                                        width: parent.width; topPadding: Metrics.space2
                                        visible: rows.length > 0
                                        Repeater {
                                            model: factRows.rows
                                            delegate: Item {
                                                required property var modelData
                                                width: factRows.width; height: 24
                                                PentadText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: parent.modelData[0]; role: 'caption'; color: Theme.tokens.textMuted
                                                    textFormat: Text.PlainText
                                                }
                                                PentadText {
                                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                                    width: Math.min(implicitWidth, parent.width - 80)
                                                    horizontalAlignment: Text.AlignRight
                                                    text: parent.modelData[1]; role: 'caption'
                                                    textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideLeft
                                                }
                                            }
                                        }
                                    }
                                }
                                // What the keys do, as buttons: the mouse can do all of it too.
                                Column {
                                    id: hints
                                    objectName: 'spotlight-pane-actions'
                                    x: 8; width: parent.width - 16
                                    anchors.bottom: parent.bottom; anchors.bottomMargin: Metrics.space1
                                    spacing: 2
                                    Repeater {
                                        model: body.previewing ? window.spotlight.hints || [] : []
                                        delegate: ToolButton {
                                            id: hint
                                            required property var modelData
                                            required property int index
                                            width: hints.width; height: 30
                                            focusPolicy: Qt.NoFocus
                                            enabled: !window.spotlight.pending
                                            Accessible.name: modelData.label
                                            leftPadding: 8; rightPadding: 6
                                            onClicked: {
                                                if (hint.modelData.id === 'more') window.openMenu(hint, 0, 0);
                                                else { window.spotlight.runAction(hint.modelData.id); search.forceActiveFocus(); }
                                            }
                                            background: ContinuousSurface {
                                                extent: height / 2; clipContent: false
                                                fill: hint.down ? Theme.tokens.layerPressed : hint.hovered ? Theme.tokens.layerWell : 'transparent'
                                            }
                                            contentItem: Item {
                                                PentadText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: Math.max(0, parent.width - keycap.width - 8)
                                                    text: hint.modelData.label
                                                    role: 'caption'
                                                    font.weight: hint.index === 0 ? Font.Medium : Font.Normal
                                                    color: hint.index === 0 || hint.hovered ? Theme.tokens.text : Theme.tokens.textMuted
                                                    textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                                }
                                                Keycap {
                                                    id: keycap
                                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                                    keys: hint.modelData.id === 'details' && rowKeys.activeFocus ? 'Space' : hint.modelData.keys
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            Loader {
                                id: look
                                anchors.fill: parent
                                active: window.shown && !!window.previewFile
                                sourceComponent: SpotlightQuickLook {
                                    services: window.services
                                    result: window.previewFile
                                }
                            }
                            Flickable {
                                id: details
                                anchors.fill: parent; clip: true
                                visible: window.spotlight.page === 'details' && !look.active
                                contentWidth: width; contentHeight: detailContent.implicitHeight + 24
                                boundsBehavior: Flickable.StopAtBounds
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                Column {
                                    id: detailContent
                                    x: 12; y: 12; width: parent.width - 24; spacing: Metrics.space3
                                    PentadText {
                                        width: parent.width; text: window.spotlight.selectedResult?.title || ''
                                        role: 'title'; textFormat: Text.PlainText
                                    }
                                    Image {
                                        width: parent.width; height: 200; visible: source.toString().length > 0
                                        source: window.spotlight.previewImage
                                        fillMode: Image.PreserveAspectFit; cache: false
                                        // A photo is decoded off the UI thread and only at the size shown.
                                        asynchronous: true
                                        sourceSize.width: width * Screen.devicePixelRatio
                                        sourceSize.height: height * Screen.devicePixelRatio
                                    }
                                    PentadText {
                                        width: parent.width; text: window.spotlight.selectedResult?.preview?.content || ''
                                        textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                                        font.pixelSize: window.spotlight.selectedResult?.category === 'calc' ? Metrics.textTitle : Metrics.textBody
                                    }
                                    Repeater {
                                        model: Object.entries(window.spotlight.selectedResult?.preview?.metadata || {})
                                        delegate: Row {
                                            required property var modelData
                                            width: detailContent.width; spacing: Metrics.space3
                                            PentadText { width: 100; text: parent.modelData[0]; role: 'caption'; color: Theme.tokens.textMuted; textFormat: Text.PlainText }
                                            PentadText { width: parent.width - 112; text: parent.modelData[1]; role: 'caption'; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere }
                                        }
                                    }
                                }
                            }
                        }
                        // An error or a confirmation floats at the foot of the sheet as a small notice,
                        // over the list, so the sheet keeps its size.
                        ContinuousSurface {
                            id: message
                            objectName: 'spotlight-notice'
                            readonly property bool folderOnly: !!window.spotlight.canOpenContainingFolder
                            readonly property string text: window.spotlight.error || window.spotlight.status || (window.spotlight.fileSearchNotice || '')
                                || (folderOnly ? window.services.text('Could not select the item.') : '')
                            readonly property bool failed: !!window.spotlight.error
                            readonly property real maxWidth: Math.max(0, (list.visible ? list.width : body.width) - 32)
                            visible: !window.guideOpen && text.length > 0
                            width: Math.min(maxWidth, noticeRow.implicitWidth + 2 * Metrics.space4)
                            height: 36
                            // Under the list, clear of the preview's key hints.
                            x: body.x + ((list.visible ? list.width : body.width) - width) / 2; y: body.y + body.height - height - Metrics.space2 - body.footerHeight
                            extent: height / 2; clipContent: false
                            fill: Theme.tokens.surfaceOverlay
                            castsShadow: true; singlePassShadow: true
                            Row {
                                id: noticeRow
                                anchors.centerIn: parent
                                spacing: Metrics.space2
                                PentadIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: message.failed
                                    pixelSize: Metrics.panelIcon
                                    source: Qt.resolvedUrl('../assets/icons/material/activity/error-symbolic.svg')
                                    color: Theme.tokens.error
                                }
                                PentadText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, Math.max(0, message.maxWidth - 2 * Metrics.space4
                                        - (message.failed ? Metrics.panelIcon + noticeRow.spacing : 0)
                                        - (folderAction.visible ? folderAction.width + noticeRow.spacing : 0)))
                                    text: message.text
                                    role: 'caption'; color: Theme.tokens.text
                                    textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                }
                                PentadButton {
                                    id: folderAction
                                    objectName: 'spotlight-open-containing-folder'
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: message.folderOnly
                                    controlHeight: Metrics.controlSmall
                                    focusPolicy: Qt.NoFocus
                                    variant: 'quiet'
                                    text: window.services.text('Open folder')
                                    accessibleName: window.services.text('Open containing folder')
                                    onClicked: window.spotlight.runAction('reveal')
                                }
                            }
                        }
                    }
                    // The pane shares the card's silhouette. In the regular split layout it replaces
                    // only the right preview. Narrow outputs use the space beneath the selected list.
                    Item {
                        id: menuLayer
                        objectName: 'spotlight-actions-layer'
                        anchors.fill: parent
                        visible: window.actionsOpen
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.AllButtons
                            onPressed: window.spotlight.back()
                        }
                        Rectangle {
                            visible: !body.actionsSplit && body.actionLayout.resultsHeight > 0
                            x: actionPane.x + Metrics.space2; y: actionPane.y - Metrics.space1
                            width: Math.max(0, actionPane.width - 2 * Metrics.space2); height: 1
                            color: Theme.tokens.layerTrack
                        }
                        SpotlightActionPane {
                            id: actionPane
                            services: window.services
                            result: window.spotlight.selectedResult
                            // A real dock child, not a separately mapped root overlay. Focus and
                            // geometry then belong to the same launcher surface as the result list.
                            x: card.x + body.x + body.actionLayout.x
                            y: card.y + body.y + body.actionLayout.y
                            width: body.actionLayout.width; height: body.actionLayout.height
                            rows: menuLayer.visible ? window.spotlight.actions : []
                            query: window.spotlight.menuFilterText || ''
                            selection: window.spotlight.actionIndex
                            busy: window.spotlight.pending
                            keyLabel: window.keyLabel
                            capture: row => window.spotlight.armMenuAction(row)
                            targetImage: pane.fileImage ? pane.imageSource : ''
                            targetIcon: {
                                const result = window.spotlight.selectedResult;
                                return result?.category === 'file' ? window.fileIcon(result.icon) || window.kindGlyph(result.preview?.kind)
                                    : result?.category === 'clipboard' ? window.clipGlyph(result.preview?.kind)
                                    : window.iconSource(result?.icon || '');
                            }
                            symbolicIcon: !['app', 'window'].includes(window.spotlight.selectedResult?.category)
                                && !(window.spotlight.selectedResult?.category === 'file' && pane.themedIcon)
                            onEdited: text => window.spotlight.setMenuFilter(text)
                            onKeyPressed: event => window.handleActionKey(event)
                            onChosen: choice => window.spotlight.invokeMenuAction(choice)
                            onBackRequested: window.spotlight.back()
                            // Clicking blank pane space must not click a result or dismiss the pane.
                            MouseArea { anchors.fill: parent; z: -1; acceptedButtons: Qt.AllButtons }
                        }
                    }
                }
                // A distinct, bounded picker. It never doubles as the ordinary launcher.
                Item {
                    id: launchLayer
                    anchors.fill: parent
                    visible: window.spotlight.page === 'launch-profiles'
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.AllButtons
                        onPressed: { window.spotlight.back(); search.forceActiveFocus(); }
                    }
                    SpotlightLaunchMenu {
                        id: launchMenu
                        services: window.services
                        appTitle: window.spotlight.selectedResult?.title || ''
                        rows: launchLayer.visible ? window.spotlight.launchRows || [] : []
                        selection: window.spotlight.actionIndex
                        pending: window.spotlight.pending
                        loading: window.spotlight.launchProfilesLoading === true
                        error: window.spotlight.error
                        availableHeight: Math.max(0, root.height - 16)
                        readonly property point at: window.menuPoint.x >= 0 ? window.menuPoint
                            : body.mapToItem(root, Math.max(0, body.width - width - 8), 0)
                        width: Math.min(356, root.width - 16, dock.width - 16)
                        height: implicitHeight
                        x: Math.max(8, Math.min(root.width - width - 8, at.x))
                        y: Math.max(8, Math.min(root.height - height - 8, at.y))
                        onChosen: profileId => window.spotlight.chooseLaunchProfile(profileId)
                        onManage: window.spotlight.launchProfileSettings()
                    }
                }
            }
        }
    }
    OutsideGrab {
        // Only once the window is mapped: a grab taken before its surface exists is cleared at once,
        // and onCleared would close Spotlight the moment it opened.
        active: window.visible && window.shown && !window.dragOut; windows: [window]
        onCleared: if (window.visible && window.shown) window.spotlight.close()
    }
}
