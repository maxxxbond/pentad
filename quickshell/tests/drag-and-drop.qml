import QtQuick
import Quickshell
import qs.shell
import qs.theme
import '../logic/shelf.mjs' as ShelfLogic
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
        readonly property var shelf: root.shelf
        readonly property QtObject toolWorkspace: QtObject { property int exports: 0 }
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }
    property QtObject shelf: QtObject {
        property bool ready: true
        property bool writable: true
        property var entries: []
        property var offers: []
        property var files: ({ metadata: ({}) })
        property string loadError: ''
        property int serial: 0
        signal commandFinished(string requestId, var result)
        // Web content goes to the content helper in the real service; here it becomes a link.
        function addOffer(offer) {
            const request = 'offer-' + (++serial);
            offers = offers.concat([offer]);
            entries = entries.concat([{ id: 'link-' + serial, kind: 'link', uri: offer.uris.trim(), label: offer.uris.trim(),
                addedAt: new Date().toISOString(), pinned: false }]);
            Qt.callLater(() => commandFinished(request, { ok: true }));
            return request;
        }
        function addUris(uris) {
            const request = 'add-' + (++serial);
            const mutation = ShelfLogic.addShelfUris({ schemaVersion: 2, entries: entries }, uris,
                () => 'file-' + serial);
            if (mutation.ok) entries = mutation.document.entries;
            Qt.callLater(() => commandFinished(request, mutation));
            return request;
        }
    }
    property QtObject host: QtObject {
        property bool dragHovered: false
        property bool pointerHovered: false
        property var leftContent: sidebar
        property var prepared: []
        function prepareSide(side) { prepared = prepared.concat([side]); }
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
        DragIngress { id: ingress; parent: barBackdrop; width: 500; height: 40; sidebarWidth: 100; centerRight: 400;
            services: root.services; surfaceHost: root.host; outputId: 'fixture' }
    }
    function find(item, name) {
        if (item.objectName === name) return item;
        for (const child of item.children || []) { const found = find(child, name); if (found) return found; }
        return null;
    }
    function check(name, passed) { checks = checks.concat([{ name: name, passed: !!passed }]); }
    function offer(mime, value) {
        return { formats: [mime], accepted: false, getDataAsString: () => value,
            accept: function(action) { this.accepted = action === Qt.CopyAction; } };
    }
    Timer {
        interval: 260; repeat: true; running: true
        onTriggered: {
            if (root.phase === 0) {
                const parsed = ShelfLogic.parseUriList('file:///tmp/Caf%C3%A9%20notes.txt\r\n');
                root.check('qml-uri-decoder-does-not-require-TextEncoder', parsed.ok);
                // The center of the bar no longer leads to a Stash of its own: like the left group,
                // it hands the drop to the left drawer, whose Stash and tools take it from there.
                ingress.destination = 'left';
                const file = root.offer('text/uri-list', 'file:///tmp/Caf%C3%A9%20notes.txt\r\n');
                ingress.receive(file);
                root.check('bar-file-drop-goes-to-the-drawer', file.accepted
                    && root.sidebar.text === 'file:///tmp/Caf%C3%A9%20notes.txt\r\n' && root.popups.surface === 'left');
                // A drop is a decision to use the drawer: it no longer closes on its own.
                root.check('dropped-on-drawer-stays-until-dismissed', ingress.openedSurface === '');
                root.popups.closeSurface('left', 'fixture');
                root.sidebar.text = '';
                root.services.preview = true;
                ingress.destination = 'left';
                const blocked = root.offer('text/uri-list', 'file:///tmp/ignored.txt');
                ingress.receive(blocked);
                root.check('preview-rejects-writes', !blocked.accepted && root.sidebar.text === '');
                root.services.preview = false;
                ingress.destination = 'left';
                const text = root.offer('text/plain;charset=utf-8', 'hello');
                ingress.receive(text);
                root.check('bar-text-drop-routes-to-sidebar', text.accepted && root.sidebar.text === 'hello'
                    && root.popups.surface === 'left');
                root.popups.closeSurface('left', 'fixture');
                ingress.openedSurface = '';
                root.sidebar.dragState = '';
            } else if (root.phase === 1) {
                ingress.enter(root.hover(300));
                root.check('center-hover-puts-drawer-in-drag-mode-early', root.sidebar.dragState === 'entered'
                    && ingress.destination === 'left' && root.host.prepared.indexOf('left') >= 0
                    && root.host.prepared.indexOf('activity') < 0);
            } else if (root.phase === 2) {
                // The dwell (150 ms) has passed within one 260 ms tick.
                root.check('center-hover-opens-only-the-drawer', root.popups.isOpen('left', 'fixture')
                    && !root.popups.isOpen('activity', 'fixture'));
                root.check('bar-zone-capsule-rises-over-the-left-group', ingress.zoneLift > 0.7);
                ingress.enter(root.hover(40));
                root.check('moving-to-the-left-group-keeps-the-drawer', root.popups.isOpen('left', 'fixture')
                    && ingress.destination === 'left');
                // Past the center group the bar owns no target. The drag-opened drawer gets the same
                // grace as leaving the bar, then closes.
                const dead = root.hover(460);
                ingress.enter(dead);
                root.check('right-side-is-not-a-drop-target', ingress.destination === '' && !dead.accepted
                    && ingress.offZone && root.popups.isOpen('left', 'fixture'));
                const deadEntry = root.hover(460);
                ingress.enter(deadEntry, true);
                root.check('drag-entering-on-the-right-is-still-tracked', deadEntry.accepted && ingress.destination === '');
                ingress.leave();
            } else if (root.phase === 3) {
                root.check('leaving-the-bar-closes-the-drag-opened-drawer', !root.popups.isOpen('left', 'fixture'));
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
                ingress.openedSurface = '';
                // Content the tools cannot use: the enter is accepted so the drag stays tracked, the
                // zone refuses it, and only a drag that rests there is told why.
                const html = { formats: ['text/html'], x: 40, accepted: false, getDataAsString: () => '<img src="a.png">',
                    accept: function(action) { this.accepted = action === Qt.CopyAction; } };
                ingress.enter(html, true);
                const moved = { formats: ['text/html'], x: 44, accepted: true, getDataAsString: () => '' };
                ingress.enter(moved);
                root.check('unusable-drag-is-tracked-but-refused', html.accepted && !moved.accepted && ingress.destination === ''
                    && ingress.refusing && !ingress.refused && !root.popups.isOpen('left', 'fixture'));
            } else if (root.phase === 4) {
                root.check('resting-unusable-drag-is-told-why', ingress.refused && !root.popups.isOpen('left', 'fixture'));
                ingress.enter(root.hover(40));
                root.check('usable-drag-clears-the-refusal', !ingress.refused && !ingress.refusing && ingress.destination === 'left');
            } else if (root.phase === 5) {
                // Straying onto the dead side and back within the grace keeps the drag-opened drawer.
                const opened = root.popups.isOpen('left', 'fixture') && ingress.openedSurface === 'left';
                ingress.enter(root.hover(460));
                const strayed = root.popups.isOpen('left', 'fixture');
                ingress.enter(root.hover(40));
                root.check('straying-right-does-not-close-at-once', opened && strayed);
            } else if (root.phase === 6) {
                root.check('coming-back-within-the-grace-keeps-the-drawer', root.popups.isOpen('left', 'fixture'));
                // A plain pointer in the drawer means it is in use: leaving no longer closes it.
                root.host.pointerHovered = true;
                root.check('drawer-in-use-is-no-longer-drag-owned', ingress.openedSurface === '');
                root.host.pointerHovered = false;
                ingress.leave();
            } else if (root.phase === 7) {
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
                    && ingress.pendingSidebarDrop === null && root.popups.isOpen('left', 'fixture'));
                root.popups.closeSurface('left', 'fixture');
                console.log('PENTAD_TEST ' + JSON.stringify({ status: root.checks.every(c => c.passed) ? 'pass' : 'fail', checks: root.checks }));
                Qt.quit();
            }
            root.phase++;
        }
    }
}
