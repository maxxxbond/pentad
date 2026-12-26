import QtQuick
import QtTest
import Quickshell
import qs.theme
import "../shell" as Shell
import "../logic/i18n.mjs" as I18nLogic

ShellRoot {
    id: root
    property TestEvent keys: TestEvent {}
    property var checks: []
    property int previewWait: 0
    property int phase: 0
    readonly property string artifact: Quickshell.env('PENTAD_ARTIFACT_PATH')
    readonly property var apps: [
        { id: 'app-firefox.desktop', category: 'app', title: 'Firefox', subtitle: 'Web browser', icon: 'firefox' },
        { id: 'app-org.gnome.Nautilus.desktop', category: 'app', title: 'Files', subtitle: 'Access files and folders', icon: 'org.gnome.Nautilus' },
        { id: 'app-kitty.desktop', category: 'app', title: 'kitty', subtitle: 'Fast GPU terminal', icon: 'kitty' },
        { id: 'app-discord.desktop', category: 'app', title: 'Discord', subtitle: 'Voice and text chat', icon: 'discord' },
        { id: 'app-steam.desktop', category: 'app', title: 'Steam', subtitle: 'Game platform', icon: 'steam' },
        { id: 'app-org.kde.dolphin.desktop', category: 'app', title: 'Dolphin', subtitle: 'File manager', icon: 'org.kde.dolphin' }
    ]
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
        readonly property var actions: [
            { id: 'primary', label: primaryLabel(selectedResult), shortcut: 'Enter' },
            ...(selectedResult?.category === 'app' ? [{ id: 'pin', label: 'Unpin', shortcut: 'Ctrl+Shift+P' }] : []),
            ...(selectedResult?.category === 'clipboard' ? [{ id: 'copy', label: 'Copy', shortcut: 'Ctrl+C' },
                { id: 'delete', label: 'Delete', shortcut: 'Ctrl+Delete' }] : []),
            ...(selectedResult?.category === 'file' ? [{ id: 'reveal', label: 'Show in folder', shortcut: '' },
                { id: 'copy-path', label: 'Copy path', shortcut: 'Ctrl+C' }] : []),
            { id: 'details', label: 'Learn more', shortcut: 'Ctrl+Space' }
        ]
        readonly property var hints: !selectedResult ? [] : [
            { id: 'primary', label: primaryLabel(selectedResult), keys: '↵' },
            ...(selectedResult.category === 'clipboard' ? [{ id: 'copy', label: 'Copy', keys: '⇧↵' }] : []),
            ...(selectedResult.category === 'file' ? [{ id: 'reveal', label: 'Show in folder', keys: '⇧↵' }] : []),
            { id: 'more', label: 'More actions', keys: 'Tab' }
        ]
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
        function runAction(id) {}
        function showActions() { page = page === 'actions' ? 'results' : 'actions'; }
        function showDetails() { page = 'details'; }
        function activate(index) { return false; }
        function appWindowsFor(result) { return []; }
        function switchToWindow(result, address) { return false; }
        function move(delta) {
            if (page === 'actions') actionIndex = Math.max(0, Math.min(actions.length - 1, actionIndex + delta));
            else selectedIndex = Math.max(0, Math.min(results.length - 1, selectedIndex + delta));
        }
        function pin() {}
        function close() {}
        function pointerHover(hovered) {}
    }
    property QtObject services: QtObject {
        property var spotlight: root.spotlight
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
                root.spotlight.query = '';
                root.spotlight.results = root.apps;
                root.spotlight.page = 'actions';
                root.spotlight.actionIndex = 1;
                root.phase = 3; step.restart();
            } else if (root.phase === 3) {
                const menu = root.find(host.contentItem, 'spotlight-menu');
                root.check('actions-open-as-a-menu-over-the-list', !!menu && menu.visible && menu.width < 300, String(menu?.width));
                root.spotlight.page = 'results';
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
