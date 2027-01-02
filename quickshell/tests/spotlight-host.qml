pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import Quickshell
import qs.theme
import "../shell" as Shell
import "../services" as Services
import "../logic/i18n.mjs" as I18nLogic
import "../logic/spotlight-contributions.mjs" as ContributionLogic
import "../logic/spotlight-presentation.mjs" as Presentation

ShellRoot {
    id: root
    property TestEvent keys: TestEvent {}
    property var checks: []
    property int previewWait: 0
    property int phase: 0
    property real actionResultWidth: 0
    readonly property string artifact: Quickshell.env('PENTAD_ARTIFACT_PATH')
    readonly property var apps: [
        { id: 'app-firefox.desktop', category: 'app', title: 'Firefox', subtitle: 'Web browser', icon: 'firefox' },
        { id: 'app-org.gnome.Nautilus.desktop', category: 'app', title: 'Files', subtitle: 'Access files and folders', icon: 'org.gnome.Nautilus' },
        { id: 'app-kitty.desktop', category: 'app', title: 'kitty', subtitle: 'Fast GPU terminal', icon: 'kitty' },
        { id: 'app-discord.desktop', category: 'app', title: 'Discord', subtitle: 'Voice and text chat', icon: 'discord' },
        { id: 'app-steam.desktop', category: 'app', title: 'Steam', subtitle: 'Game platform', icon: 'steam' },
        { id: 'app-org.kde.dolphin.desktop', category: 'app', title: 'Dolphin', subtitle: 'File manager', icon: 'org.kde.dolphin' }
    ].map(app => Object.assign({}, app, { actions: [{ id: 'launch-app', data: { desktopId: app.id.slice(4) } }] }))
    property QtObject spotlight: QtObject {
        id: fixtureSpotlight
        property bool visible: true
        property string outputName: ''
        property string query: ''
        property string page: 'results'
        property int selectedIndex: 0
        property int actionIndex: 0
        property string error: ''
        property string status: ''
        property bool searchPending: false
        readonly property bool pending: searchPending
        property var results: root.apps
        readonly property var selectedResult: results[selectedIndex] || null
        property var history: ({ pinned: ['app-firefox.desktop'], recent: [{ id: 'app-org.gnome.Nautilus.desktop' }] })
        property string previewImage: ''
        property string selectionImage: ''
        property var selectionText: null
        property bool clipboardPastes: true
        property bool manyActions: false
        property string actionChosen: ''
        property string actionRun: ''
        property string menuFilterText: ''
        readonly property int menuFilterLimit: ContributionLogic.actionFilterLimit
        readonly property bool menuFilterEnabled: page === 'actions' && resultActions.length > 0
        onPageChanged: if (page !== 'actions') menuFilterText = ''
        readonly property var menuIndex: menuFilterEnabled
            ? ContributionLogic.compileActionFilter(Presentation.orderActions(resultActions, selectedResult?.category)) : null
        function setMenuFilter(text) {
            if (!menuFilterEnabled || pending) return false;
            const id = actions[actionIndex]?.id;
            menuFilterText = text.slice(0, menuFilterLimit);
            actionIndex = ContributionLogic.actionFilterSelection(actions, id);
            return true;
        }
        readonly property var resultActions: [
            { id: 'primary', label: primaryLabel(selectedResult), shortcut: 'Enter' },
            ...contributions.rowsFor(selectedResult),
            ...(selectedResult?.category === 'app' ? [{ id: 'pin', label: 'Unpin', shortcut: 'Ctrl+Shift+P' }] : []),
            ...(selectedResult?.category === 'clipboard' ? [{ id: 'copy', label: 'Copy', shortcut: 'Ctrl+C' },
                { id: 'delete', label: 'Delete', shortcut: 'Ctrl+Delete' }] : []),
            ...(selectedResult?.category === 'file' ? [{ id: 'reveal', label: 'Show in folder', shortcut: 'Shift+Enter' },
                { id: 'copy-path', label: 'Copy path', shortcut: 'Ctrl+C' }] : []),
            { id: 'details', label: 'Preview', shortcut: 'Ctrl+Space' },
            ...(manyActions ? Array.from({length: 10}, (_, i) => ({id:'fixture-' + i, label:i === 9 ? 'Zeta' : 'Action ' + i, shortcut:''})) : [])
        ]
        readonly property var actions: menuIndex ? ContributionLogic.filterActionRows(menuIndex, menuFilterText) : resultActions
        readonly property var hints: !selectedResult ? [] : [
            { id: 'primary', label: primaryLabel(selectedResult), keys: '↵' },
            ...(selectedResult.category === 'clipboard' ? [{ id: 'copy', label: 'Copy', keys: '⇧↵' }] : []),
            ...(selectedResult.category === 'file' ? [{ id: 'reveal', label: 'Show in folder', keys: '⇧↵' }] : []),
            { id: 'more', label: 'More actions', keys: 'Tab' }
        ]
        property bool launchProfilesEnabled: false
        property bool launchProfilesLoading: false
        readonly property var launchLinks: ({routes: {revision: 'fixture'}})
        readonly property bool choosingWindowsFor: false
        readonly property var session: ({token: () => ({session: 1, revision: 1}), current: () => true})
        readonly property Services.SpotlightContributions contributions: Services.SpotlightContributions {
            host: fixtureSpotlight; services: root.services
        }
        function chooseMenuAction(row) { if (row?.stamp) return contributions.choose(row); if (row) runAction(row.id); }
        function armMenuAction(row) { return row?.stamp ? {contribution: contributions.arm(row, selectedIndex, false)} : row; }
        function invokeMenuAction(row) { if (row?.contribution) return contributions.invoke(row.contribution); if (row) runAction(row.id); }
        property int profileLaunches: 0
        property string launchedProfile: ''
        readonly property var launchRows: [
            {id:'private', name:'Private network',label:'WireGuard VPN',detail:'WireGuard route unavailable.',ready:false},
            {id:'offline', name:'Offline workspace',label:'Offline sandbox',detail:'',ready:true}
        ]
        function showLaunchProfiles() { if (launchProfilesEnabled && selectedResult?.category === 'app') { page='launch-profiles'; actionIndex=0; } }
        function chooseLaunchProfile(id) {
            if (!launchRows.some(row => row.id === id && row.ready)) return;
            profileLaunches++; launchedProfile=id; page='results';
        }
        function launchProfileSettings() { page='results'; }
        function group(result) {
            if (!result) return '';
            if (!query.trim() && result.category === 'app') {
                if (history.pinned.includes(result.id)) return 'Pinned';
                if (history.recent.some(item => item.id === result.id)) return 'Recent';
            }
            return ({ app: 'Apps', calc: 'Calculator', clipboard: 'Clipboard', emoji: 'Emoji', file: 'Files', web: 'Web search' })[result.category] || '';
        }
        function primaryLabel(result) { return result?.category === 'app' || result?.category === 'file' ? 'Open' : result?.category === 'web' ? 'Search'
            : result?.category === 'clipboard' ? 'Paste' : 'Copy'; }
        function back() { if (page === 'results') return false; page = 'results'; return true; }
        function runAction(id) { actionRun = id; if (manyActions) actionChosen = id; page = 'results'; }
        function showActions() { if (page === 'actions') back(); else { page = 'actions'; actionIndex = 0; } }
        function showDetails() { page = 'details'; }
        function activate(index) { return false; }
        function requestGuideFolders(done) { done(['Dokumente','My Projects','Pictures']); }
        function appWindowsFor(result) { return []; }
        function switchToWindow(result, address) { return false; }
        function move(delta) {
            if (page === 'launch-profiles') actionIndex = Math.max(0, Math.min(launchRows.length, actionIndex + delta));
            else if (page === 'actions' && actions.length) actionIndex = Math.max(0, Math.min(actions.length - 1, actionIndex + delta));
            else if (page === 'actions') return;
            else selectedIndex = Math.max(0, Math.min(results.length - 1, selectedIndex + delta));
        }
        function pin() {}
        function close() {}
        function pointerHover(hovered) {}
    }
    property QtObject services: QtObject {
        property var spotlight: root.spotlight
        property var plugins: null

        property var shelf: QtObject {
            signal commandFinished(string id, var reply)
            readonly property var files: ({
                helperPath: decodeURIComponent(Qt.resolvedUrl('helpers/pentad_shelf_preview.py').toString().replace(/^file:\/\//, ''))
            })
        }
        property var popups: QtObject { function hostVisibility(name, visible) {} }
        property var config: ({ documents: { interface: { language: 'auto' }, layout: { barHeight: 40 } } })
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }
    Component.onCompleted: Theme.resolve({ appearance: Quickshell.env('PENTAD_GALLERY_APPEARANCE') || 'dark',
        accent: Quickshell.env('PENTAD_GALLERY_ACCENT') || '#869677', fontFamily: 'Geist',
        reducedMotion: Quickshell.env('PENTAD_GALLERY_REDUCED_MOTION') === '1' })
    function check(name, passed, detail) { checks.push({ name: name, passed: passed === true, detail: detail || '' }); }
    function find(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const child of item.children || []) { const found = find(child, name); if (found) return found; }
        return null;
    }
    Shell.SpotlightHost {
        id: host
        services: root.services
        // The layer-shell content item cannot be grabbed, so the dock is moved onto this backdrop.
        Rectangle { id: backdrop; z: -1; anchors.fill: parent; color: Qt.darker(Theme.tokens.surface, Theme.tokens.surface.hslLightness > 0.5 ? 1.08 : 0.7) }
    }
    function capture(suffix, next) {
        if (!artifact) { check('capture' + suffix, false, 'no artifact path'); next(); return; }
        backdrop.grabToImage(result => {
            // saveToFile picks the format from the extension: a bare suffix saves nothing.
            check('capture' + (suffix || '.home'), result.saveToFile(artifact + (suffix ? suffix + '.png' : '')));
            next();
        });
    }
    function finish() {
        console.log('PENTAD_TEST ' + JSON.stringify({ status: checks.length > 0 && checks.every(c => c.passed) ? 'pass' : 'fail', checks: checks }));
        Qt.quit();
    }
    Timer {
        id: step
        interval: 400; running: true
        onTriggered: {
            const capsule = root.find(host.contentItem, 'spotlight-capsule');
            const card = root.find(host.contentItem, 'spotlight-card');
            if (root.phase === 0) {
                if (capsule) capsule.parent.parent = backdrop;
                root.check('capsule-and-card-exist', !!capsule && !!card);
                root.check('spotlight-surfaces-draw-one-borderless-silhouette', [capsule, card].every(surface =>
                    surface && surface.fill.a === 1 && surface.edge.a === 0 && surface.castsShadow && surface.singlePassShadow
                    && !surface.contains(Qt.point(0, 0)) && surface.contains(Qt.point(surface.width / 2, surface.height / 2))));
                const homeView = root.find(host.contentItem, 'spotlight-home');
                root.check('home-shows-tiles-and-chips', !!homeView && homeView.visible && !!root.find(host.contentItem, 'spotlight-tile-5')
                    && !!root.find(host.contentItem, 'spotlight-chip-='));
                root.check('home-has-no-preview', !root.find(host.contentItem, 'spotlight-preview').visible);
                root.capture('', () => {
                    host.browseAll = true;
                    root.phase = 7; step.restart();
                });
            } else if (root.phase === 7) {
                const card = root.find(host.contentItem, 'spotlight-card');
                root.check('all-apps-list-shows-all-rows', !!card && card.height >= 6 * 44, String(card?.height));
                const actions = root.find(host.contentItem, 'spotlight-pane-actions');
                root.check('preview-pane-lists-the-key-hints', !!actions && actions.visible && actions.children.length >= 3,
                    String(actions?.children.length));
                const pane = root.find(host.contentItem, 'spotlight-preview');
                root.check('preview-pane-follows-selection', !!pane && pane.visible);
                root.capture('.all-apps', () => {
                    host.browseAll = false;
                    root.spotlight.query = '24*7';
                    root.spotlight.results = [
                        { id: 'math-24*7', category: 'calc', title: '168', subtitle: '24*7 = 168', preview: { content: '168' } },
                        root.apps[2],
                        { id: 'web-24*7', category: 'web', title: 'Search the web for 24*7', subtitle: 'https://duckduckgo.com/?q=24*7', icon: 'world-search' }
                    ];
                    root.spotlight.selectedIndex = 0;
                    root.phase = 1; step.restart();
                });
            } else if (root.phase === 1) {
                const home = Quickshell.env('HOME');
                root.spotlight.query = 'sunset';
                root.spotlight.results = [
                    { id: 'file-1', category: 'file', title: 'Sea Sunset.png', subtitle: '~/Pictures', icon: 'image-x-generic',
                        preview: { type: 'file', kind: 'image', path: home + '/Pictures/Sea Sunset.png', size: 192345, modified: 1792400000000 } },
                    { id: 'file-2', category: 'file', title: 'Sunset notes.pdf', subtitle: '~/Documents', icon: 'application-pdf',
                        preview: { type: 'file', kind: 'pdf', path: home + '/Documents/Sunset notes.pdf', size: 48000, modified: 1792400000000 } },
                    { id: 'file-3', category: 'file', title: 'Sunsets', subtitle: '~/Music', icon: 'folder',
                        preview: { type: 'file', kind: 'folder', path: home + '/Music/Sunsets', size: -1, modified: 1792400000000 } },
                    { id: 'web-sunset', category: 'web', title: 'Search the web for sunset', subtitle: 'https://duckduckgo.com/?q=sunset',
                        icon: 'world-search', preview: { metadata: { Query: 'sunset' } } }
                ];
                root.spotlight.selectedIndex = 0;
                root.phase = 2; step.restart();
            } else if (root.phase === 2) {
                const picture = root.find(host.contentItem, 'spotlight-preview');
                root.check('file-preview-pane-visible', !!picture && picture.visible && picture.imageSource.startsWith('file://'),
                    picture?.imageSource);
                const row = root.find(host.contentItem, 'spotlight-row-1');
                const first = root.find(host.contentItem, 'spotlight-row-0');
                if (row && first) {
                    const point = row.mapToItem(null, row.width / 2, row.height / 2);
                    const outside = first.mapToItem(null, row.width / 2, -2);
                    const list = root.find(host.contentItem, 'spotlight-result-list');
                    const scroll = list.contentY;
                    host.activeContent.pickAt(point);
                    root.check('spotlight-pointer-picks-row-without-scrolling', root.spotlight.selectedIndex === 1 && list.contentY === scroll);
                    host.activeContent.pickAt(outside);
                    root.check('spotlight-section-label-is-not-a-result', root.spotlight.selectedIndex === 1);
                    const up = { key: Qt.Key_Up, modifiers: Qt.NoModifier, accepted: false };
                    host.handleKey(up);
                    const one = root.find(host.contentItem, 'spotlight-selected-fill-0');
                    const two = root.find(host.contentItem, 'spotlight-selected-fill-1');
                    root.check('spotlight-up-fills-only-current-row-without-a-border',
                        up.accepted && root.spotlight.selectedIndex === 0 && !!one?.visible && one.edge.a === 0 && !two?.visible);
                } else {
                    root.check('spotlight-fixture-has-result-rows', false);
                }
                root.spotlight.selectedIndex = 0;
                root.actionResultWidth = root.find(host.contentItem, 'spotlight-result-list').width;
                host.resultKeys.forceActiveFocus(Qt.ShortcutFocusReason);
                root.keys.keyClick(Qt.Key_Tab, Qt.NoModifier, 0);
                root.phase = 3; step.restart();
            } else if (root.phase === 3) {
                const menu = root.find(host.contentItem, 'spotlight-menu');
                const list = root.find(host.contentItem, 'spotlight-result-list');
                const selected = root.find(host.contentItem, 'spotlight-row-0');
                const preview = root.find(host.contentItem, 'spotlight-preview');
                root.check('actions-replace-preview-only', !!menu?.visible && list?.visible && !preview?.visible
                    && Math.abs(list.width - root.actionResultWidth) < 1 && menu.width === 288);
                root.check('action-pane-does-not-overlap-selected-row', selected
                    && menu.mapToItem(null, 0, 0).x >= selected.mapToItem(null, selected.width, 0).x);
                root.check('action-field-owns-keyboard-focus', host.actionSearch?.activeFocus && root.spotlight.selectedIndex === 0);
                root.check('same-capability-actions-in-approved-file-group-order', fixtureSpotlight.actions.map(row=>row.id).join(',') === 'primary,details,reveal,copy-path');
                step.stop();
                root.capture('.actions', () => { root.phase = 31; step.restart(); });
            } else if (root.phase === 31) {
                root.check('action-field-keeps-focus-through-capture', host.actionSearch?.activeFocus && fixtureSpotlight.page === 'actions',
                    JSON.stringify({page:fixtureSpotlight.page, actionFocus:host.actionSearch?.activeFocus,
                        resultFocus:host.resultKeys?.activeFocus, searchFocus:host.search?.activeFocus}));
                for (const key of [Qt.Key_P, Qt.Key_A, Qt.Key_T, Qt.Key_H]) root.keys.keyClick(key, Qt.NoModifier, 0);
                root.check('action-search-is-local-and-typed', fixtureSpotlight.menuFilterText.toLowerCase() === 'path'
                    && fixtureSpotlight.query === 'sunset' && fixtureSpotlight.actions.length === 1
                    && fixtureSpotlight.actions[0].id === 'copy-path' && fixtureSpotlight.selectedIndex === 0,
                    JSON.stringify({query:fixtureSpotlight.query, actionQuery:fixtureSpotlight.menuFilterText,
                        editor:host.actionSearch?.text, actionFocus:host.actionSearch?.activeFocus,
                        rowFocus:host.resultKeys?.activeFocus, page:fixtureSpotlight.page, actions:fixtureSpotlight.actions.map(row=>row.id)}));
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('enter-selects-filtered-action-only', fixtureSpotlight.actionRun === 'copy-path'
                    && fixtureSpotlight.page === 'results' && fixtureSpotlight.query === 'sunset',
                    JSON.stringify({page:fixtureSpotlight.page, invoked:fixtureSpotlight.actionRun, query:fixtureSpotlight.query}));
                root.phase = 32; step.restart();
            } else if (root.phase === 32) {
                root.check('action-invoke-restores-preview-and-row-focus', root.find(host.contentItem, 'spotlight-preview')?.visible
                    && host.resultKeys.activeFocus && fixtureSpotlight.selectedIndex === 0,
                    JSON.stringify({page:fixtureSpotlight.page, rowFocus:host.resultKeys?.activeFocus, origin:host.actionOriginRow, selected:fixtureSpotlight.selectedIndex}));
                root.keys.keyClick(Qt.Key_K, Qt.ControlModifier, 0);
                root.phase = 33; step.restart();
            } else if (root.phase === 33) {
                fixtureSpotlight.setMenuFilter('nomatch');
                const before = fixtureSpotlight.actionRun;
                root.keys.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('empty-action-results-never-move-or-dispatch', fixtureSpotlight.page === 'actions'
                    && fixtureSpotlight.selectedIndex === 0 && fixtureSpotlight.actionRun === before
                    && root.find(host.contentItem, 'spotlight-action-empty')?.visible);
                root.keys.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
                root.phase = 34; step.restart();
            } else if (root.phase === 34) {
                root.check('action-escape-restores-preview-and-original-focus', fixtureSpotlight.page === 'results'
                    && fixtureSpotlight.menuFilterText === '' && host.resultKeys.activeFocus
                    && root.find(host.contentItem, 'spotlight-preview')?.visible,
                    JSON.stringify({page:fixtureSpotlight.page, actionQuery:fixtureSpotlight.menuFilterText,
                        origin:host.actionOriginRow, rowFocus:host.resultKeys?.activeFocus}));
                // Test the actual selected-result context opener as well as keyboard entry.
                if (fixtureSpotlight.page !== 'results') fixtureSpotlight.back();
                const target = root.find(host.contentItem, 'spotlight-row-0');
                root.check('selected-row-right-click-dispatched', !!target && root.keys.mouseClick(target,
                    target.width / 2, target.height / 2, Qt.RightButton, Qt.NoModifier, 0));
                root.phase = 35; step.restart();
            } else if (root.phase === 35) {
                root.check('right-click-opens-same-pane-with-local-focus', fixtureSpotlight.page === 'actions'
                    && fixtureSpotlight.selectedIndex === 0 && fixtureSpotlight.query === 'sunset'
                    && host.actionSearch?.activeFocus && root.find(host.contentItem, 'spotlight-menu')?.visible);
                root.keys.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
                root.phase = 36; step.restart();
            } else if (root.phase === 36) {
                root.check('right-click-pane-escape-keeps-launcher-result', fixtureSpotlight.page === 'results'
                    && fixtureSpotlight.selectedIndex === 0 && fixtureSpotlight.query === 'sunset'
                    && !root.find(host.contentItem, 'spotlight-menu')?.visible);
                // The remaining clipboard/home/Quick Look fixture is independent of the action test.
                // Keep all action failures above; start the next scenario in its explicit result state.
                if (fixtureSpotlight.page !== 'results') fixtureSpotlight.back();
                root.spotlight.query = 'cb ';
                const clip = (id, title, kind, extra) => Object.assign({ id: 'clip-' + id, category: 'clipboard', title: title,
                    preview: { type: kind === 'image' ? 'image' : 'text', kind: kind, host: '', content: title, metadata: { ID: id } } }, extra || {});
                const link = clip('4', 'https://www.example.org/news/today', 'link');
                link.preview.host = 'example.org';
                root.spotlight.results = [
                    clip('5', 'when we add someone to the register, or unsubscribes across channels in general', 'text'),
                    link, clip('3', '#1e88e5', 'color'), clip('2', 'PNG image (1920x1080, 245 KB)', 'image'),
                    clip('1', '~/Documents/report.pdf', 'path')
                ];
                root.spotlight.selectedIndex = 0;
                root.spotlight.selectionText = { text: 'when we add someone to the register,\nor unsubscribes across channels in general,\nwe write it here', length: 96, lines: 3 };
                root.phase = 4; step.restart();
            } else if (root.phase === 4) {
                const pane = root.find(host.contentItem, 'spotlight-preview');
                const actions = root.find(host.contentItem, 'spotlight-pane-actions');
                root.check('clipboard-pane-lists-paste-copy-delete', !!actions && actions.children.length >= 3, String(actions?.children.length));
                root.check('clipboard-pane-shows-the-decoded-text', !!pane && pane.visible && pane.clipText, String(pane?.clipText));
                root.spotlight.selectionText = null;
                root.spotlight.selectedIndex = 2;
                root.phase = 5; step.restart();
            } else if (root.phase === 5) {
                const pane = root.find(host.contentItem, 'spotlight-preview');
                root.check('clipboard-colour-gets-a-swatch', !!pane && pane.clipColor, String(pane?.clipColor));
                root.spotlight.query = ':fire';
                root.spotlight.results = [
                    { id: 'emoji-1f525', category: 'emoji', title: '🔥 :fire:', subtitle: 'fire', preview: { content: '🔥' } },
                    { id: 'emoji-2764', category: 'emoji', title: '❤️‍🔥 :heart_on_fire:', subtitle: 'heart on fire', preview: { content: '❤️‍🔥' } },
                    { id: 'emoji-1f9ef', category: 'emoji', title: '🧯 :fire_extinguisher:', subtitle: 'fire extinguisher', preview: { content: '🧯' } },
                    { id: 'emoji-1f692', category: 'emoji', title: '🚒 :fire_engine:', subtitle: 'fire engine', preview: { content: '🚒' } }
                ];
                root.spotlight.selectedIndex = 0;
                root.phase = 6; step.restart();
            } else if (root.phase === 6) {
                const pane = root.find(host.contentItem, 'spotlight-preview');
                root.check('emoji-grid-keeps-its-own-preview', !!pane && !pane.visible);
                root.spotlight.query = '';
                root.spotlight.results = Array.from({ length: 28 }, (_, index) =>
                    ({ id: 'app-' + index, category: 'app', title: 'App ' + index, icon: 'folder' }));
                root.spotlight.history = { pinned: [], recent: root.spotlight.results.slice(0, 15) };
                root.spotlight.selectedIndex = 0;
                root.phase = 8; step.restart();
            } else if (root.phase === 9) {
                host.search.forceActiveFocus();
                host.search.cursorPosition = host.search.length;
                root.keys.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                root.check('spotlight-search-keeps-space', host.search.text.endsWith(' ') && fixtureSpotlight.page === 'results');
                fixtureSpotlight.query = 'sunset';
                host.resultKeys.forceActiveFocus(Qt.TabFocusReason);
                root.keys.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                root.check('spotlight-space-opens-quick-look', fixtureSpotlight.page === 'details');
                root.phase = 10; step.restart();
            } else if (root.phase === 10) {
                const content = root.find(host.contentItem, 'quick-look-content');
                if (!content?.reply && ++root.previewWait < 12) { step.restart(); return; }
                const body = root.find(content, 'quick-look-text-body');
                root.check('spotlight-text-preview-is-plain-and-bounded', content?.kind === 'text'
                    && content.reply.truncated && body?.text.startsWith('<b>') && body.textFormat === Text.PlainText);
                const view = root.find(content, 'quick-look-text');
                root.keys.keyClick(Qt.Key_PageDown, Qt.NoModifier, 0);
                root.check('spotlight-page-down-scrolls-text', view?.contentY > 0);
                root.keys.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.check('spotlight-preview-navigation-skips-folders',
                    fixtureSpotlight.selectedIndex === 2 && host.previewFile?.id === 'picture');
                root.keys.keyClick(Qt.Key_Up, Qt.NoModifier, 0);
                root.check('spotlight-preview-navigates-back', fixtureSpotlight.selectedIndex === 0);
                root.keys.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
                root.check('spotlight-escape-restores-result-focus',
                    fixtureSpotlight.page === 'results' && host.resultKeys.activeFocus && fixtureSpotlight.selectedIndex === 0);
                root.keys.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                root.keys.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                root.check('spotlight-second-space-closes-preview', fixtureSpotlight.page === 'results');
                fixtureSpotlight.query = 'report';
                host.search.forceActiveFocus();
                root.phase = 11; step.restart();
            } else if (root.phase === 11) {
                const control = root.find(host.contentItem, 'spotlight-filter-control');
                root.check('guided-filter-control-discoverable', !!control && control.visible);
                root.keys.keyClick(Qt.Key_F, Qt.ControlModifier, 0);
                root.check('guided-filter-open-keeps-text', host.guideStage === 'root' && fixtureSpotlight.query === 'report');
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('guided-file-types', host.guideStage === 'kind');
                root.keys.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('guided-file-filter-plain-text', fixtureSpotlight.query === 'kind:image report' && host.search.text === 'report'
                    && host.guideTokens.length === 1 && host.guideTokens[0].raw === 'kind:image');
                root.phase = 12; step.restart();
            } else if (root.phase === 12) {
                root.keys.keyClick(Qt.Key_F, Qt.ControlModifier, 0);
                root.keys.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.keys.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.keys.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('guided-filters-combine', fixtureSpotlight.query === 'kind:image modified:week report' && host.guideTokens.length === 2);
                root.keys.keyClick(Qt.Key_F, Qt.ControlModifier, 0);
                root.keys.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
                root.check('guide-escape-keeps-spotlight-and-filters', !host.guideOpen && fixtureSpotlight.visible && host.guideTokens.length === 2);
                // The active chips are independently removable. Keyboard users can remove any filter
                // from the guide root; Backspace with an empty search removes the last one.
                root.keys.keyClick(Qt.Key_F, Qt.ControlModifier, 0);
                for (let i=0; i<4; i++) root.keys.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('guided-remove-single-filter', fixtureSpotlight.query === 'modified:week report' && host.guideTokens.length === 1);
                root.phase = 13; step.restart();
            } else if (root.phase === 13) {
                root.keys.keyClick(Qt.Key_A, Qt.ControlModifier, 0);
                root.keys.keyClick(Qt.Key_Backspace, Qt.NoModifier, 0);
                root.check('guided-clear-search-text-keeps-local-filter', fixtureSpotlight.query === 'modified:week');
                root.keys.keyClick(Qt.Key_Backspace, Qt.NoModifier, 0);
                root.check('guided-backspace-clears-last-filter', fixtureSpotlight.query === '' && host.guideTokens.length === 0);
                fixtureSpotlight.query = 'kind:pdf';
                root.check('expert-syntax-still-visible', host.search.text === 'kind:pdf');
                fixtureSpotlight.query = 'Firefox';
                fixtureSpotlight.results = [root.apps[0]];
                fixtureSpotlight.selectedIndex = 0;
                root.phase=14; step.restart();
            } else if (root.phase === 14) {
                const button = root.find(host.contentItem, 'spotlight-contribution-launch-profiles-0');
                root.check('launch-profile-action-hidden-until-opt-in', !button || !button.visible);
                fixtureSpotlight.launchProfilesEnabled=true;
                root.phase=15; step.restart();
            } else if (root.phase === 15) {
                const button = root.find(host.contentItem, 'spotlight-contribution-launch-profiles-0');
                root.check('launch-profile-action-discoverable', !!button && button.visible);
                host.search.forceActiveFocus();
                root.keys.keyClick(Qt.Key_Return, Qt.ControlModifier | Qt.ShiftModifier, 0);
                root.check('launch-profile-shortcut-opens-menu', fixtureSpotlight.page === 'launch-profiles');
                root.phase=16; step.restart();
            } else if (root.phase === 16) {
                const menu = root.find(host.contentItem, 'spotlight-launch-menu');
                const disabled = root.find(host.contentItem, 'spotlight-launch-profile-private');
                root.check('launch-profile-menu-visible-with-disabled-reason', !!menu?.visible && !disabled?.enabled);
                fixtureSpotlight.launchProfilesLoading = true;
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('loading-profile-picker-does-not-dispatch', fixtureSpotlight.profileLaunches === 0 && fixtureSpotlight.page === 'launch-profiles');
                fixtureSpotlight.launchProfilesLoading = false;
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('unavailable-profile-cannot-dispatch', fixtureSpotlight.profileLaunches === 0);
                root.keys.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('keyboard-dispatches-chosen-profile-only', fixtureSpotlight.profileLaunches === 1 && fixtureSpotlight.launchedProfile === 'offline');
                root.keys.keyClick(Qt.Key_Return, Qt.ControlModifier | Qt.ShiftModifier, 0);
                root.keys.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
                root.check('launch-profile-escape-returns-to-results', fixtureSpotlight.page === 'results' && fixtureSpotlight.profileLaunches === 1);
                // Presentation changes are independent of session result IDs. Exercise the
                // real host at the current isolated output scale; never launch a real app.
                fixtureSpotlight.query = '';
                fixtureSpotlight.results = root.apps.concat(root.apps.map(app => Object.assign({}, app, {id:app.id + '-extra'})));
                fixtureSpotlight.selectedIndex = 5;
                root.services.config = {documents:Object.assign({},root.services.config.documents,
                    {spotlight:{presentation:{profile:'minimal'}}})};
                host.search.forceActiveFocus();
                root.phase=17; step.restart();
            } else if (root.phase === 17) {
                const list = root.find(host.contentItem,'spotlight-result-list');
                root.check('minimal-profile-keeps-all-results', host.homeTileCount === 0 && list.count === fixtureSpotlight.results.length
                    && fixtureSpotlight.selectedIndex === 5 && host.presentation.rowHeight === 40);
                root.keys.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.check('minimal-profile-keyboard-linear', fixtureSpotlight.selectedIndex === 6);
                root.services.config = {documents:Object.assign({},root.services.config.documents,
                    {spotlight:{presentation:{profile:'gaming',width:'compact',preview:'hidden'}}})};
                root.phase=18; step.restart();
            } else if (root.phase === 18) {
                const list = root.find(host.contentItem,'spotlight-result-list');
                const tile = root.find(host.contentItem,'spotlight-tile-0');
                root.check('gaming-profile-respects-output-and-result-identity', host.homeTileCount <= 6
                    && list.count + host.homeTileCount === fixtureSpotlight.results.length
                    && fixtureSpotlight.selectedIndex === 6 && host.presentation.rowHeight === 52
                    && (!host.homeTileCount || (!!tile && tile.width >= 80)));
                fixtureSpotlight.query = 'picture';
                fixtureSpotlight.results = [{id:'picture',category:'file',title:'Sea Sunset.png',
                    preview:{type:'file',kind:'image',path:Quickshell.env('HOME') + '/Pictures/Sea Sunset.png',size:192345}}];
                fixtureSpotlight.selectedIndex = 0;
                root.phase=19; step.restart();
            } else if (root.phase === 19) {
                const pane = root.find(host.contentItem,'spotlight-preview');
                root.check('hidden-preview-clears-image-source', !!pane && !pane.visible && pane.imageSource === '');
                host.search.forceActiveFocus();
                root.keys.keyClick(Qt.Key_Space, Qt.ControlModifier, 0);
                root.check('hidden-preview-allows-explicit-details', fixtureSpotlight.page === 'details');
                fixtureSpotlight.back();
                host.search.forceActiveFocus(Qt.ShortcutFocusReason);
                root.keys.keyClick(Qt.Key_Tab, Qt.NoModifier, 0);
                root.phase=190; step.restart();
            } else if (root.phase === 190) {
                const pane = root.find(host.contentItem, 'spotlight-preview');
                const menu = root.find(host.contentItem, 'spotlight-menu');
                const selected = root.find(host.contentItem, 'spotlight-row-0');
                root.check('compact-profile-actions-stack-without-loading-hidden-preview',
                    !!menu?.visible && !!selected?.visible && fixtureSpotlight.selectedIndex === 0
                    && !pane?.visible && pane?.imageSource === '' && host.actionSearch?.activeFocus
                    && menu.width <= host.launcherWidth - 2*host.resultPad
                    && menu.mapToItem(null,0,0).y >= selected.mapToItem(null,0,selected.height).y);
                root.keys.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
                root.phase=191; step.restart();
            } else if (root.phase === 191) {
                root.check('compact-profile-action-escape-restores-hidden-preview-preference',
                    fixtureSpotlight.page === 'results' && host.search.activeFocus
                    && !root.find(host.contentItem,'spotlight-preview')?.visible
                    && host.presentation.rowHeight === 52);
                if (fixtureSpotlight.page !== 'results') fixtureSpotlight.back();
                root.services.config = {documents:Object.assign({},root.services.config.documents,
                    {spotlight:{presentation:{profile:'default'}}})};
                root.phase=20; step.restart();
            } else if (root.phase === 20) {
                const pane = root.find(host.contentItem,'spotlight-preview');
                root.check('default-profile-restores-preview-when-wide', host.presentation.rowHeight === 44
                    && host.presentation.homeTiles === 6 && !!pane
                    && pane.visible === (host.launcherWidth - 2*host.resultPad >= 600)
                    && (!pane.visible || pane.imageSource.startsWith('file://')));
                fixtureSpotlight.manyActions = true;
                fixtureSpotlight.query = 'original';
                fixtureSpotlight.results = root.apps;
                fixtureSpotlight.selectedIndex = 0;
                fixtureSpotlight.actionIndex = 0;
                host.search.forceActiveFocus(Qt.ShortcutFocusReason);
                fixtureSpotlight.page = 'actions';
                root.phase = 21; step.restart();
            } else if (root.phase === 21) {
                const field = root.find(host.contentItem, 'spotlight-action-search');
                root.check('large-actions-menu-focuses-filter', !!field?.visible && field.activeFocus);
                root.keys.keyClick(Qt.Key_Z, Qt.NoModifier, 0);
                root.check('action-filter-keeps-original-query-and-target',
                    fixtureSpotlight.menuFilterText.toLowerCase() === 'z' && fixtureSpotlight.query === 'original'
                    && fixtureSpotlight.actions.length === 1 && fixtureSpotlight.actions[0].id === 'fixture-9'
                    && fixtureSpotlight.actionChosen === '');
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('action-filter-enter-chooses-visible-row', fixtureSpotlight.actionChosen === 'fixture-9'
                    && fixtureSpotlight.page === 'results');
                root.phase = 23; step.restart();
            } else if (root.phase === 23) {
                root.check('action-filter-enter-restores-original-search-focus', host.search.activeFocus);
                fixtureSpotlight.actionChosen = '';
                fixtureSpotlight.page = 'actions';
                root.phase = 22; step.restart();
            } else if (root.phase === 22) {
                root.keys.keyClick(Qt.Key_X, Qt.NoModifier, 0);
                root.keys.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check('action-filter-no-match-enter-is-inert', !fixtureSpotlight.actions.length
                    && fixtureSpotlight.page === 'actions' && fixtureSpotlight.actionChosen === '');
                root.keys.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
                root.phase = 24; step.restart();
            } else if (root.phase === 24) {
                root.check('action-filter-escape-restores-search', fixtureSpotlight.page === 'results'
                    && fixtureSpotlight.query === 'original' && !fixtureSpotlight.menuFilterText && host.search.activeFocus);
                root.finish();
            } else {
                const heading = root.find(host.contentItem, 'spotlight-tile-heading');
                const repeated = root.find(host.contentItem, 'spotlight-section-6');
                root.check('spotlight-shows-one-recent-heading', heading?.visible && heading.text === 'Recent' && !repeated?.visible);
                for (const index of [6, 7, 8, 9, 10]) {
                    host.handleKey({ key: Qt.Key_Down, modifiers: Qt.NoModifier, accepted: false });
                    root.check('spotlight-stays-in-home-on-down-to-' + index,
                        root.spotlight.selectedIndex === index && !host.browseAll);
                }
                const home = Quickshell.env('HOME');
                fixtureSpotlight.query = 'sunset';
                fixtureSpotlight.results = [
                    { id: 'notes', category: 'file', title: 'Sunset notes.txt',
                        preview: { type: 'file', kind: 'text', path: home + '/Pictures/Sunset notes.txt' } },
                    { id: 'folder', category: 'file', title: 'Sunsets',
                        preview: { type: 'file', kind: 'folder', path: home + '/Pictures' } },
                    { id: 'picture', category: 'file', title: 'Sea Sunset.png',
                        preview: { type: 'file', kind: 'image', path: home + '/Pictures/Sea Sunset.png' } }
                ];
                fixtureSpotlight.selectedIndex = 0;
                root.phase = 9; step.restart();
            }
        }
    }
    Timer { interval: 20000; running: true; onTriggered: { root.check('fixture-timeout', false); root.finish(); } }
}
