import QtQuick
import QtTest
import Quickshell
import qs.theme
import "../services" as Native
import "../features/overview" as Overview
import "../features/windowswitcher" as Switcher
import "../logic/i18n.mjs" as I18nLogic

ShellRoot {
    id: root
    property var checks: []
    property int phase: 0
    property bool waiting: false
    property var calls: []
    property var moves: []
    property TestEvent pointer: TestEvent {}
    property QtObject source: QtObject {
        property var overviewSnapshot: ({ kind: 'ready', value: {
            revision: 1, desktop: { focusedOutputId: 'fixture', outputs: [
                { id: 'fixture', name: 'fixture', x: 0, y: 0, width: 1920, height: 1080,
                    reserved: [0, 40, 0, 0], activeWorkspaceId: '1' },
                { id: 'second', name: 'second', x: 1920, y: 0, width: 1080, height: 1920,
                    reserved: [0, 40, 0, 0], activeWorkspaceId: '6' }
            ], workspaces: [
                { id: '1', name: '1', monitor: 'fixture', active: true },
                { id: '2', name: '2', monitor: 'fixture' },
                { id: '6', name: '6', monitor: 'second', active: true },
                { id: '9000', name: '9000', monitor: 'fixture' },
                { id: 'named:dev', name: 'dev', monitor: 'fixture' }
            ] }, activeAddress: '0xa', mru: ['a:1', 'b:1', 'c:1'], clients: [
                { address: '0xa', instanceId: 'a:1', appClass: 'editor', appId: 'editor',
                    title: 'Editor — a long name of the current project', workspaceId: '1',
                    monitorId: 'fixture', x: 0, y: 40, width: 960, height: 1040, mapped: true, hidden: false, pinned: false, grouped: [] },
                { address: '0xb', instanceId: 'b:1', appClass: 'browser', appId: 'browser',
                    title: 'Documentation', workspaceId: '1', monitorId: 'fixture', x: 960, y: 40,
                    width: 960, height: 1040, mapped: true, hidden: false, pinned: false, grouped: [] },
                { address: '0xd', instanceId: 'd:1', appClass: 'terminal', appId: 'terminal',
                    title: 'Terminal', workspaceId: '2', monitorId: 'fixture', x: 0, y: 40,
                    width: 1920, height: 1040, mapped: true, hidden: false, pinned: false, grouped: [] },
                { address: '0xg', instanceId: 'g:1', appClass: 'steam_app_361420', appId: 'steam_app_361420',
                    title: 'Astroneer', workspaceId: '9000', monitorId: 'fixture', x: 0, y: 0, fullscreen: true,
                    width: 1920, height: 1080, mapped: true, hidden: false, pinned: false, grouped: [] },
                { address: '0xc', instanceId: 'c:1', appClass: 'editor', appId: 'editor',
                    title: 'Another editor', workspaceId: '6', monitorId: 'second', x: 2000, y: 100,
                    width: 800, height: 600, mapped: true, hidden: false, pinned: false, grouped: [] }
            ]
        } })
        signal commandFinished(string requestId, var result)
        function currentOverviewSnapshot() { return overviewSnapshot; }
        function captureSourceFor(ref) { return null; }
        function focusWindow(ref) { root.calls = root.calls.concat([ref]); return 'focus-' + root.calls.length; }
        function moveWindow(ref, destination) {
            root.moves = root.moves.concat([{ ref: ref, destination: destination }]);
            return 'move-fixture-' + root.moves.length;
        }
        function activateOverviewWorkspace(id) { return 'workspace-fixture'; }
    }
    property QtObject popups: QtObject {
        property string surface: ''
        signal changed()
        function close() { surface = ''; changed(); }
    }
    property QtObject services: QtObject {
        property bool preview: false
        property bool safeMode: false
        property bool workspaceHeld: false
        property var hyprland: root.source
        property var popups: root.popups
        property var config: ({ documents: { interface: { language: 'auto' }, layout: { barHeight: 40 } } })
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }
    property Native.WindowNavigation navigation: Native.WindowNavigation { services: root.services }
    PanelWindow {
        id: window
        visible: true
        implicitWidth: 1240
        implicitHeight: 900
        color: '#364335'
        Item {
            id: frame
            anchors.fill: parent
            Overview.OverviewWindow {
                id: overview
                x: 24; y: 52; width: parent.width - 48; height: parent.height - 76
                services: root.services; navigation: root.navigation
                visible: root.navigation.mode === 'overview'
            }
            Switcher.WindowSwitcher {
                id: switcher
                x: 24; y: (parent.height - 240) / 2
                width: parent.width - 48; height: 240
                services: root.services; navigation: root.navigation
                visible: root.navigation.mode === 'all' || root.navigation.mode === 'application'
            }
        }
    }
    function check(name, passed, detail) { checks = checks.concat([{ name: name, passed: !!passed, detail: passed ? '' : String(detail || '') }]); }
    function find(item, name) {
        if (item.objectName === name) return item;
        for (let child of item.children || []) { let result = find(child, name); if (result) return result; }
        return null;
    }
    // Rebuilding a card also discards its captured frame, flashing its fallback icon each time.
    // Drive the same navigation and compositor notifications as Alt+Tab; compare live Qt items,
    // not equal client values. No video capture protocol is needed to catch delegate replacement.
    function checkSwitcherRefresh() {
        const adapter = root.navigation.services.hyprland;
        const original = adapter.overviewSnapshot;
        const game = original.value.clients.find(c => c.instanceId === 'g:1');
        const clients = original.value.clients.concat([Object.assign({}, game, { address: '0xfeed', instanceId: 'old-game:1' })]);
        const publish = rows => {
            adapter.overviewSnapshot = { kind: 'ready', value: Object.assign({}, original.value, { clients: rows }) };
        };
        publish(clients);
        navigation.beginSwitcher('all', 1);
        const first = find(switcher, 'window-switcher-card-0');
        const second = find(switcher, 'window-switcher-card-1');
        const stack = find(switcher, 'window-switcher-stack-0');
        const preview = first && find(first, 'navigation-window-preview');
        let stayed = !!first && !!preview && !!stack;
        for (let i = 0; i < 8; ++i) {
            navigation.stepSwitcher(i % 2 ? -1 : 1);
            // One window changes its title; all other window data is unchanged.
            publish(clients.map(c => Object.assign({}, c, { title: c.instanceId === 'b:1' ? c.title + i : c.title })));
            const current = find(switcher, 'window-switcher-card-0');
            stayed = stayed && current === first && find(current, 'navigation-window-preview') === preview
                && find(switcher, 'window-switcher-card-1') === second && second.client.title.endsWith(String(i))
                && find(switcher, 'window-switcher-stack-0') === stack;
        }
        check('alt-tab-refresh-keeps-window-cards-and-previews', stayed);
        navigation.selectWindow({ instanceId: 'g:1' });
        navigation.openSwitcherStack();
        check('opening-stack-reveals-member-without-replacing-front',
            !!find(switcher, 'window-switcher-stack-1') && stack === find(switcher, 'window-switcher-stack-0'));
        navigation.foldSwitcherStack();
        check('folding-stack-keeps-front-and-removes-member',
            !find(switcher, 'window-switcher-stack-1') && stack === find(switcher, 'window-switcher-stack-0'));
        // A recycled address is not the same window. Removing row zero must move row one intact.
        publish(clients.map(c => c.instanceId === 'a:1' ? Object.assign({}, c, { instanceId: 'a:2' }) : c));
        const survivor = find(switcher, 'window-switcher-card-0');
        check('closing-first-window-keeps-survivor-and-excludes-recycled-address',
            !!survivor && survivor === second && survivor.client.instanceId === 'b:1'
            && !navigation.session.candidates.some(c => c.address === '0xa'));
        navigation.cancel();

        // Without captured pixels, four windows of one app must have four different visible
        // identities. Do not use the already-correct accessible names as a proxy for the ink.
        const savedSafeMode = root.services.safeMode;
        root.services.safeMode = true;
        const docs = ['Release notes', 'Calendar mockups', 'Window switcher issue', 'Design checklist']
            .map((title, index) => Object.assign({}, original.value.clients[0], {
                title: title, appId: 'FixtureWeb', appClass: 'FixtureWeb',
                address: '0xdoc' + index, instanceId: 'doc:' + index,
            }));
        publish(docs);
        navigation.beginSwitcher('all', 1);
        check('no-capture-same-app-shows-each-visible-document-name', switcher.documentStrip
            && docs.every((doc, index) => {
                const card = find(switcher, 'window-switcher-card-' + index);
                const caption = card && find(card, 'window-switcher-caption');
                return caption && caption.text === card.client.title && caption.width > 0;
            }));
        navigation.cancel();

        const chats = [0, 1].map(index => Object.assign({}, docs[0], { appId: 'FxChat', appClass: 'FxChat',
            title: 'Chat ' + index, width: 300, height: 900, address: '0xchat' + index, instanceId: 'chat:' + index }));
        publish(docs.concat(chats));
        navigation.beginSwitcher('all', 1);
        navigation.selectWindow({ instanceId: 'chat:0' });
        const group = find(switcher, 'window-switcher-stack-0');
        const caption = group && find(group, 'window-switcher-caption');
        check('portrait-folded-group-keeps-its-count-and-readable-app-name',
            group && group.count === 2 && group.selected && caption && caption.text === group.app.name
            && caption.width >= caption.implicitWidth);
        navigation.cancel();
        root.services.safeMode = savedSafeMode;
        adapter.overviewSnapshot = original;
    }

    function capture(suffix) {
        waiting = true;
        frame.grabToImage(function(result) {
            check('capture-' + (suffix || 'overview'), result.saveToFile(Quickshell.env('PENTAD_ARTIFACT_PATH') + suffix));
            waiting = false;
            phase++;
        });
    }
    Component.onCompleted: {
        Theme.resolve({ appearance: Quickshell.env('PENTAD_GALLERY_APPEARANCE') || 'dark',
            reducedMotion: Quickshell.env('PENTAD_GALLERY_REDUCED_MOTION') === '1',
            accent: Quickshell.env('PENTAD_GALLERY_ACCENT') || '#869677', fontFamily: 'Geist' });
        navigation.openOverview();
    }
    Timer {
        interval: 120; running: true; repeat: true
        onTriggered: {
            if (root.waiting) return;
            if (root.phase === 0) {
                let first = root.find(overview, 'overview-workspace-1');
                let sixth = root.find(overview, 'overview-workspace-6');
                root.check('board-shows-only-workspaces-in-use', first && root.find(overview, 'overview-workspace-2')
                    && !root.find(overview, 'overview-workspace-3') && !root.find(overview, 'overview-workspace-named:dev')
                    && overview.board.newId === '3');
                let game = root.find(overview, 'overview-workspace-9000');
                root.check('game-stands-in-the-play-column', game && game.play && first && game.x >= first.x + first.width
                    && root.find(overview, 'overview-play-heading').visible
                    && root.find(overview, 'overview-game-tag-9000').visible);
                let header = root.find(overview, 'overview-workspace-header-1');
                let screen = root.find(overview, 'overview-workspace-screen-1');
                root.check('card-header-stands-above-the-miniature', header && screen && header.visible
                    && header.y + header.height <= screen.y);
                root.check('cross-output-workspace-appears-once', sixth && sixth.workspace.monitor === 'second');
                let grid = root.find(overview, 'overview-grid');
                root.check('grid-stays-inside-the-overview-viewport', grid && grid.x >= 0 && grid.y >= 0
                    && grid.x + grid.width <= overview.width && grid.y + grid.height <= overview.height);
                let sixthScreen = root.find(overview, 'overview-workspace-screen-6');
                root.check('portrait-workspace-preserves-its-own-output-aspect', sixthScreen
                    && Math.abs(sixthScreen.height / sixthScreen.width - 1880 / 1080) < 0.02
                    && sixthScreen.height <= sixth.height && sixthScreen.width < sixth.width);
                root.check('hyprland-reserved-order-left-top-right-bottom', first && first.workarea.x === 0
                    && first.workarea.y === 40 && first.workarea.height === 1040);
                root.navigation.setQuery('Documentation');
                root.check('search-selects-matching-window-without-reordering', root.navigation.selectedWindow
                    && root.navigation.selectedWindow.instanceId === 'b:1' && overview.pageIds[0] === '1');
                root.navigation.setQuery('');
                root.capture('');
            } else if (root.phase === 1) {
                root.navigation.cancel(); root.navigation.beginSwitcher('all', 1);
                root.check('switcher-first-chord-selects-previous', root.navigation.selectedWindow.instanceId === 'b:1');
                root.phase++;
            } else if (root.phase === 2) root.capture('.all.png');
            else if (root.phase === 3) {
                root.navigation.beginSwitcher('application', 1);
                root.check('application-switcher-preserves-original-anchor', root.navigation.session.candidates.length === 2
                    && root.navigation.session.candidates.every(function(client) { return client.appClass === 'editor'; }));
                root.phase++;
            } else if (root.phase === 4) root.capture('.application.png');
            else if (root.phase === 5) {
                root.navigation.commit();
                root.check('commit-dispatches-once-and-releases-session', root.calls.length === 1 && !root.navigation.active);
                root.navigation.openOverview();
                root.phase++;
            } else if (root.phase === 6) {
                const hit = root.find(overview, 'overview-hit-a:1');
                root.pointer.mousePress(hit, hit.width / 2, hit.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                root.pointer.mouseMove(hit, hit.width / 2 + 24, hit.height / 2, 0, Qt.LeftButton, Qt.NoModifier);
                root.phase++;
            } else if (root.phase === 7) {
                const target = root.find(overview, 'overview-workspace-2');
                const point = target.mapToItem(overview, target.width / 2, target.height / 2);
                root.pointer.mouseMove(overview, point.x, point.y, 0, Qt.LeftButton, Qt.NoModifier);
                root.phase++;
            } else if (root.phase === 8) {
                const target = root.find(overview, 'overview-workspace-2');
                root.check('native-drag-reaches-other-workspace-outside-source-clip', target.dropHover);
                const point = target.mapToItem(overview, target.width / 2, target.height / 2);
                root.pointer.mouseRelease(overview, point.x, point.y, Qt.LeftButton, Qt.NoModifier, 0);
                root.phase++;
            } else if (root.phase === 9) {
                root.check('native-drop-moves-once-without-focus-or-dismiss', root.moves.length === 1
                    && root.moves[0].destination === '2' && root.moves[0].ref.instanceId === 'a:1'
                    && root.calls.length === 1 && root.navigation.active);
                root.source.commandFinished(root.navigation.moveState.requestId, { ok: true });
                const hit = root.find(overview, 'overview-hit-a:1');
                root.pointer.mousePress(hit, hit.width / 2, hit.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                root.pointer.mouseMove(hit, hit.width / 2 + 24, hit.height / 2, 0, Qt.LeftButton, Qt.NoModifier);
                root.phase++;
            } else if (root.phase === 10) {
                root.navigation.dismissTop();
                const target = root.find(overview, 'overview-workspace-6');
                const point = target.mapToItem(overview, target.width / 2, target.height / 2);
                root.pointer.mouseMove(overview, point.x, point.y, 0, Qt.LeftButton, Qt.NoModifier);
                root.pointer.mouseRelease(overview, point.x, point.y, Qt.LeftButton, Qt.NoModifier, 0);
                root.phase++;
            } else {
                root.check('escape-then-release-neither-moves-nor-activates', root.moves.length === 1
                    && root.calls.length === 1 && root.navigation.active && !root.navigation.dragToken
                    && root.navigation.moveState.kind === 'idle');
                const remote = root.find(overview, 'overview-hit-c:1');
                const here = root.find(overview, 'overview-move-here');
                root.check('no-remote-selection-no-move-here', here && !here.visible);
                if (remote) root.pointer.mouseClick(remote, remote.width / 2, remote.height / 2,
                    Qt.RightButton, Qt.NoModifier, 0);
                root.check('right-click-selects-a-remote-window-without-opening-it', here && here.visible
                    && root.navigation.selectedWindow?.instanceId === 'c:1' && root.calls.length === 1
                    && root.moves.length === 1 && root.navigation.active);
                if (here && here.visible) root.pointer.mouseClick(here, here.width / 2, here.height / 2,
                    Qt.LeftButton, Qt.NoModifier, 0);
                root.check('move-here-only-moves-the-selection-once-and-keeps-the-board-open',
                    root.moves.length === 2 && root.moves[1].ref.instanceId === 'c:1'
                    && root.moves[1].destination === '1' && root.navigation.active && root.calls.length === 1
                    && !here.visible && !root.navigation.moveHere());
                root.navigation.cancel();
                root.checkSwitcherRefresh();
                console.log('PENTAD_TEST ' + JSON.stringify({ status: root.checks.every(function(check) { return check.passed; })
                    ? 'pass' : 'fail', checks: root.checks }));
                Qt.quit();
            }
        }
    }
    Timer { interval: 10000; running: true; onTriggered: {
        console.log('PENTAD_TEST ' + JSON.stringify({ status: 'fail', checks: [{ name: 'gallery-deadline', passed: false }] })); Qt.quit();
    } }
}
