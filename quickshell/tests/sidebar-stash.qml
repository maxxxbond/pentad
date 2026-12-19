import QtQuick
import QtTest
import Quickshell
import qs.theme
import "fixtures"

// Run only in the repository's private compositor harness.
ShellRoot {
    id: root
    property TestEvent pointer: TestEvent {}
    property var checks: []
    property int step: 0
    property bool runningStep: false
    property var before: []
    readonly property string draft: "Leave this unsent"
    function check(name, passed) { checks.push({ name, passed: !!passed }); }
    function sameBounds() {
        return JSON.stringify(before) === JSON.stringify(sidebar.threadBounds());
    }
    Component.onCompleted: Theme.resolve({ appearance: 'dark', reducedMotion: true })
    FloatingWindow {
        visible: true
        implicitWidth: 390
        implicitHeight: 760
        StashCurtainCase { id: sidebar; anchors.fill: parent }
    }
    Timer {
        repeat: true
        running: true
        interval: 100
        onTriggered: {
            if (root.runningStep) return;
            root.runningStep = true;
            const curtain = sidebar.get('sidebar-stash'), handle = sidebar.get('sidebar-stash-grip');
            const catalog = sidebar.get('sidebar-catalog'), field = sidebar.get('thread-reply');
            const messages = sidebar.get('thread-messages'), stash = sidebar.services.stash;
            if (root.step === 0) {
                const label = sidebar.get('stash-shelf-label');
                const title = sidebar.get('stash-shelf-title');
                root.check('inline-shelf-uses-icon-without-visible-title',
                    label.visible && label.children[0].visible && !title.visible);
                sidebar.openConversation();
            }
            else if (root.step === 1) {
                field.text = root.draft;
                field.cursorPosition = 4;
                field.forceActiveFocus();
                messages.contentY = messages.originY + 45;
            } else if (root.step === 2) {
                root.before = sidebar.threadBounds();
                const pt = handle.mapToItem(sidebar, handle.width / 2, handle.height / 2);
                const mid = Math.round(curtain.travel / 2);
                root.pointer.mousePress(sidebar, pt.x, pt.y, Qt.LeftButton, Qt.NoModifier, 0);
                root.pointer.mouseMove(sidebar, pt.x, pt.y + mid, 5, Qt.LeftButton, Qt.NoModifier);
                root.pointer.mouseRelease(sidebar, pt.x, pt.y + mid, Qt.LeftButton, Qt.NoModifier, 0);
                root.check('drag-to-half-covers-instead-of-moving-chat', curtain.level === 1
                    && Math.abs(curtain.extent - mid) <= 1 && root.sameBounds() && !stash.visible);
                root.pointer.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.check('focused-grip-arrows-to-full', curtain.level === 2 && curtain.extent === curtain.travel && root.sameBounds());
                const start = handle.mapToItem(sidebar, handle.width / 2, handle.height / 2);
                root.pointer.mousePress(sidebar, start.x, start.y, Qt.LeftButton, Qt.NoModifier, 0);
                root.pointer.mouseMove(sidebar, start.x, start.y - mid, 5, Qt.LeftButton, Qt.NoModifier);
                root.pointer.mouseRelease(sidebar, start.x, start.y - mid, Qt.LeftButton, Qt.NoModifier, 0);
                root.check('handle-drags-back-up', curtain.level === 1 && root.sameBounds());
                root.pointer.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
            } else if (root.step === 3) {
                root.check('escape-returns-to-the-same-draft-and-focus', !curtain.level && field.activeFocus && field.text === root.draft
                    && field.cursorPosition === 4 && catalog.page === 'thread' && catalog.threadId === 'demo' && root.sameBounds());
                sidebar.get('sidebar-stash-quick').openEntry('one');
                root.check('strip-note-selects-inline-not-a-window', curtain.level === 2 && stash.selectedIds[0] === 'one' && !stash.visible);
                const view = sidebar.get('sidebar-stash-body').item;
                view.stash.query = 'note';
                sidebar.get('stash-composer').pickFiles();
                root.check('file-chooser-returns-to-this-output-not-a-window',
                    sidebar.services.filePicker.request.outputId === sidebar.outputId && !stash.visible);
                root.pointer.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
            } else if (root.step === 4) {
                root.check('inline-close-preserves-stash-query-and-chat', curtain.level === 0 && stash.query === 'note' && root.sameBounds());
                sidebar.services.shelf.entries = [];
                root.pointer.mouseClick(handle, handle.width / 2, handle.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                const empty = sidebar.get('stash-drop-zone');
                root.check('empty-shelf-opens-from-grip', curtain.level === 1 && empty && empty.shown);
                root.pointer.keyClick(Qt.Key_Home, Qt.NoModifier, 0);
                stash.toggle();
                root.check('global-shortcut-still-opens-standalone', !curtain.level && stash.visible);
                stash.hide();
                console.log('PENTAD_TEST ' + JSON.stringify({ status: root.checks.every(c => c.passed) ? 'pass' : 'fail', checks: root.checks }));
                stop();
                Qt.quit();
            }
            root.step++;
            root.runningStep = false;
        }
    }
}
