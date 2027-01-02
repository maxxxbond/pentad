import QtQuick
import Quickshell
import qs.shell
import qs.theme
import "../logic/i18n.mjs" as I18nLogic

ShellRoot {
    id: root
    property var checks: []
    property int phase: 0
    property PopupManager popups: PopupManager {}
    property QtObject services: QtObject {
        property bool preview: false
        property bool safeMode: false
        property var popups: root.popups
        readonly property QtObject toolWorkspace: QtObject { property int exports: 0 }
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }
    property QtObject host: QtObject {
        property bool dragHovered: false
        property bool pointerHovered: false
        property var leftContent: sidebar
        property var prepared: []
        property bool buildOnPrepare: false
        function prepareSide(side) {
            prepared = prepared.concat([side]);
            if (buildOnPrepare) leftContent = root.sidebar;
        }
    }
    property QtObject sidebar: QtObject {
        property string text: ''
        property string dragState: ''
        function handleDrop(drop, target) { text = drop.getDataAsString(drop.formats[0]); drop.accept(Qt.CopyAction); }
        function enterDrag(drag) { dragState = 'entered'; return { mime: 'text/uri-list' }; }
        function leaveDrag() { dragState = 'left'; }
        function clearDrag() { dragState = 'cleared'; }
    }
    // A bar hover at x; the bar is 500 wide and its left zone 100.
    function hover(x) {
        return { formats: ['text/uri-list'], x: x, accepted: false, getDataAsString: () => 'file:///tmp/a.png\r\n',
            accept: function(action) { this.accepted = action === Qt.CopyAction; } };
    }
    FloatingWindow {
        visible: true
        implicitWidth: 500; implicitHeight: 400
        color: Theme.tokens.surface
        Rectangle { id: barBackdrop; width: 500; height: 40; color: Theme.tokens.surface }
        DragIngress { id: ingress; parent: barBackdrop; width: 500; height: 40; sidebarWidth: 100;
            services: root.services; surfaceHost: root.host; outputId: 'fixture' }
    }
    function check(name, passed) { checks = checks.concat([{ name: name, passed: !!passed }]); }
    function offer(mime, value) {
        return { formats: [mime], accepted: false, getDataAsString: () => value,
            accept: function(action) { this.accepted = action === Qt.CopyAction; } };
    }
    function nothingOpen() { return !root.popups.isOpen('left', 'fixture') && !root.popups.isOpen('activity', 'fixture'); }
    Timer {
        interval: 260; repeat: true; running: true
        onTriggered: {
            if (root.phase === 0) {
                // The island is not a drop target: a drag over it is tracked but taken by nothing,
                // and a drop released there is refused without opening anything.
                const island = root.hover(300);
                ingress.enter(island, true);
                root.check('island-hover-is-not-a-target', island.accepted && ingress.destination === '' && ingress.offZone);
                const dropped = root.offer('text/uri-list', 'file:///tmp/a.png\r\n');
                ingress.receive(dropped);
                root.check('island-drop-is-refused', !dropped.accepted && root.sidebar.text === '' && root.nothingOpen());
            } else if (root.phase === 1) {
                root.check('island-hover-opens-nothing', root.nothingOpen());
                ingress.leave();
                ingress.destination = 'left';
                const text = root.offer('text/plain;charset=utf-8', 'hello');
                ingress.receive(text);
                root.check('bar-text-drop-routes-to-sidebar', text.accepted && root.sidebar.text === 'hello'
                    && root.popups.surface === 'left' && root.sidebar.dragState === 'cleared');
                // A drop is a decision to use the drawer: it no longer closes on its own.
                root.check('dropped-on-drawer-stays-until-dismissed', ingress.openedSurface === '');
                root.host.dragHovered = true;
            } else if (root.phase === 2) {
                root.check('drag-in-panel-keeps-the-drawer', root.popups.surface === 'left');
                root.host.dragHovered = false;
                root.popups.closeSurface('left', 'fixture');
                root.popups.open('left', 'fixture');
                ingress.destination = 'left'; ingress.reveal();
                root.host.dragHovered = true; root.host.dragHovered = false;
            } else if (root.phase === 3) {
                root.check('manual-panel-is-not-closed-by-drag-leave', root.popups.surface === 'left');
                root.services.preview = true;
                ingress.destination = 'left';
                const blocked = root.offer('text/plain', 'ignored');
                root.sidebar.text = '';
                ingress.receive(blocked);
                root.check('preview-rejects-writes', !blocked.accepted && root.sidebar.text === '');
                root.services.preview = false;
                root.popups.closeSurface('left', 'fixture');
                ingress.openedSurface = '';
            } else if (root.phase === 4) {
                // Crossing the island on the way to the left corner opens nothing.
                ingress.enter(root.hover(300));
                root.check('center-hover-does-not-open-the-drawer', root.nothingOpen());
                ingress.enter(root.hover(40));
                root.check('left-hover-puts-drawer-in-drag-mode-early', root.sidebar.dragState === 'entered');
            } else if (root.phase === 5) {
                // The left zone's 150 ms dwell has passed.
                root.check('left-dwell-opens-the-drawer', root.popups.isOpen('left', 'fixture'));
                let hasHighlight = false;
                for (let i = 0; i < ingress.children.length; i++) {
                    if (ingress.children[i].objectName === 'bar-drag-zone') hasHighlight = true;
                }
                root.check('bar-keeps-no-drag-highlight', !hasHighlight);
            } else if (root.phase === 6) {
                root.check('left-dwell-opens-only-the-drawer', root.popups.isOpen('left', 'fixture')
                    && !root.popups.isOpen('activity', 'fixture'));
                ingress.enter(root.hover(300));
                root.check('moving-to-the-island-leaves-drawer-drag-mode', root.sidebar.dragState === 'left'
                    && ingress.destination === '' && ingress.offZone);
            } else if (root.phase === 7) {
                root.check('island-closes-the-drag-opened-drawer-after-the-grace', root.nothingOpen());
                // Past the island the bar owns no target either.
                const dead = root.hover(460);
                ingress.enter(dead);
                root.check('right-side-is-not-a-drop-target', ingress.destination === '' && !dead.accepted && ingress.offZone);
                const deadEntry = root.hover(460);
                ingress.enter(deadEntry, true);
                root.check('drag-entering-on-the-right-is-still-tracked', deadEntry.accepted && ingress.destination === '');
                ingress.leave();
            } else if (root.phase === 8) {
                // The drawer is built on first use: one that does not exist yet enters drag mode
                // with a copy of the offer as soon as it is built.
                root.sidebar.dragState = '';
                root.host.leftContent = null;
                ingress.enter(root.hover(40));
                const offer = ingress.pendingSidebarOffer;
                const waiting = root.sidebar.dragState === '' && !!offer
                    && offer.getDataAsString('text/uri-list') === 'file:///tmp/a.png\r\n';
                root.host.leftContent = root.sidebar;
                root.check('unbuilt-drawer-enters-drag-mode-once-built', waiting && root.sidebar.dragState === 'entered'
                    && ingress.pendingSidebarOffer === null);
                ingress.leave();
                root.popups.closeSurface('left', 'fixture');
                // Content the tools cannot use: the enter is accepted so the drag stays tracked, the
                // zone refuses it, and only a drag that rests there is told why.
                const html = { formats: ['text/html'], x: 40, accepted: false, getDataAsString: () => '<img src="a.png">',
                    accept: function(action) { this.accepted = action === Qt.CopyAction; } };
                ingress.enter(html, true);
                const moved = { formats: ['text/html'], x: 44, accepted: true, getDataAsString: () => '' };
                ingress.enter(moved);
                root.check('unusable-drag-is-tracked-but-refused', html.accepted && !moved.accepted && ingress.destination === ''
                    && ingress.refusing && !ingress.refused && !root.popups.isOpen('left', 'fixture'));
            } else if (root.phase === 9) {
                root.check('resting-unusable-drag-is-told-why', ingress.refused && !root.popups.isOpen('left', 'fixture'));
                ingress.enter(root.hover(40));
                root.check('usable-drag-clears-the-refusal', !ingress.refused && !ingress.refusing && ingress.destination === 'left');
            } else if (root.phase === 10) {
                // Straying onto the dead side and back within the grace keeps the drag-opened drawer.
                const opened = root.popups.isOpen('left', 'fixture') && ingress.openedSurface === 'left';
                ingress.enter(root.hover(460));
                const strayed = root.popups.isOpen('left', 'fixture');
                ingress.enter(root.hover(40));
                root.check('straying-right-does-not-close-at-once', opened && strayed);
            } else if (root.phase === 11) {
                root.check('coming-back-within-the-grace-keeps-the-drawer', root.popups.isOpen('left', 'fixture'));
                // A plain pointer in the drawer means it is in use: leaving no longer closes it.
                root.host.pointerHovered = true;
                root.check('drawer-in-use-is-no-longer-drag-owned', ingress.openedSurface === '');
                root.host.pointerHovered = false;
                ingress.leave();
            } else if (root.phase === 12) {
                root.check('drawer-in-use-stays-open-after-the-drag-leaves', root.popups.isOpen('left', 'fixture'));
                root.popups.closeSurface('left', 'fixture');
                // A drop that beats the drawer's build is kept and handed over once the drawer exists.
                root.sidebar.text = '';
                root.host.leftContent = null;
                ingress.enter(root.hover(40));
                const early = root.offer('text/plain', 'queued');
                ingress.receive(early);
                const kept = early.accepted && !!ingress.pendingSidebarDrop && root.sidebar.text === '';
                root.host.leftContent = root.sidebar;
                root.check('drop-before-the-drawer-is-built-is-delivered', kept && root.sidebar.text === 'queued'
                    && ingress.pendingSidebarDrop === null && root.sidebar.dragState === 'cleared' && root.popups.isOpen('left', 'fixture'));
                root.popups.closeSurface('left', 'fixture');
                // The runtime's side loader can build synchronously before prepareSide returns.
                root.host.leftContent = null;
                root.host.buildOnPrepare = true;
                root.sidebar.dragState = '';
                const cold = root.hover(40);
                ingress.enter(cold);
                root.check('synchronous-first-build-enters-drag-mode', cold.accepted && root.sidebar.dragState === 'entered'
                    && ingress.pendingSidebarOffer === null && ingress.destination === 'left');
                const direct = root.offer('text/plain', 'cold drop');
                ingress.receive(direct);
                root.check('direct-bar-drop-retires-hover-plan', direct.accepted && root.sidebar.text === 'cold drop'
                    && root.sidebar.dragState === 'cleared' && ingress.destination === '');
                root.popups.closeSurface('left', 'fixture');
                console.log('PENTAD_TEST ' + JSON.stringify({ status: root.checks.every(c => c.passed) ? 'pass' : 'fail', checks: root.checks }));
                Qt.quit();
            }
            root.phase++;
        }
    }
}
