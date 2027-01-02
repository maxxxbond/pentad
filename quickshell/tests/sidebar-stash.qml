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
    // Set by a step that opens or closes a popup: the next one waits for the transition.
    property var settling: null
    property int settleTicks: 0
    property var before: []
    readonly property string draft: "Leave this unsent"
    function check(name, passed) { checks.push({ name, passed: !!passed }); }
    function sameBounds() {
        return JSON.stringify(before) === JSON.stringify(sidebar.threadBounds());
    }
    // The title and the tray must be centered by their visible ink inside the *drop strip*,
    // not the card including its separately reserved grip. Inspect actual rendered QML geometry.
    function centeredDropCue(quick) {
        const cue = sidebar.get('stash-strip-drop-cue');
        const icon = sidebar.get('stash-strip-drop-icon');
        const label = sidebar.get('stash-strip-drop-label');
        const ink = cue.labelInk, trayWidth = icon.pixelSize * 19.8 / 24;
        const left = icon.x + (icon.pixelSize - trayWidth) / 2;
        const right = left + trayWidth;
        const lo = Math.min(left, label.x + ink.x);
        const hi = Math.max(right, label.x + ink.x + ink.width);
        return cue.visible && cue.width === quick.width && cue.height === quick.height
            && ink.width > 0 && label.visible && icon.imageStatus === Image.Ready
            && Math.abs((lo + hi) / 2 - quick.width / 2) <= 0.5
            && Math.abs(label.y + label.baselineOffset + ink.y + ink.height / 2 - quick.height / 2) <= 0.5
            && Math.abs(icon.y + icon.pixelSize * 11.8 / 24 - quick.height / 2) <= 0.5;
    }
    function sameColor(a, b) { return String(a).toLowerCase() === String(b).toLowerCase(); }
    Component.onCompleted: Theme.resolve(Object.assign({}, Theme.config, { reducedMotion: true }))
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
            if (root.runningStep || (root.settling && !root.settling() && ++root.settleTicks < 20)) return;
            root.settling = null;
            root.settleTicks = 0;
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
                const start = handle.mapToItem(sidebar, handle.width / 2, curtain.gripReserve / 2);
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
                sidebar.services.shelf.entries = sidebar.services.shelf.entries.concat([
                    { id: 'preview-a', uri: 'file:///examples/first.txt', label: 'First file', addedAt: '' },
                    { id: 'preview-b', uri: 'file:///examples/second.txt', label: 'Second file', addedAt: '' }
                ]);
                root.step = 29;
            } else if (root.step === 30) {
                const view = sidebar.get('sidebar-stash-body').item;
                const focus = sidebar.get('stash-list-keys');
                const ids = view.navigationOrder.filter(id => id.startsWith('preview-'));
                stash.selectOnly(ids[0]);
                focus.forceActiveFocus(Qt.TabFocusReason);
                root.pointer.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                root.check('sidebar-space-opens-preview-in-place', view.filePreview.fileId === ids[0] && !stash.visible);
                root.settling = () => view.filePreview.opened;
            } else if (root.step === 31) {
                const view = sidebar.get('sidebar-stash-body').item;
                const first = view.filePreview.fileId;
                root.pointer.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.check('sidebar-preview-down-moves-to-next-file',
                    view.filePreview.opened && !!view.filePreview.fileId && view.filePreview.fileId !== first);
                root.pointer.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
                root.settling = () => !view.filePreview.visible;
            } else if (root.step === 32) {
                const view = sidebar.get('sidebar-stash-body').item;
                const focus = sidebar.get('stash-list-keys');
                root.check('sidebar-preview-escape-returns-to-selection',
                    !view.filePreview.visible && focus.activeFocus && curtain.level === 2);
                view.stash.query = 'note';
                sidebar.get('stash-composer').pickFiles();
                root.check('file-chooser-returns-to-this-output-not-a-window',
                    sidebar.services.filePicker.request.outputId === sidebar.outputId && !stash.visible);
                root.pointer.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
                root.step = 3;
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
                sidebar.services.assistant.active = false;
                sidebar.services.plugins.catalog = [
                    { manifest: { id: 'pentad.pdf', name: 'PDF tools', allowedSlots: ['sidebar-left'],
                        tool: { category: 'Documents', execution: 'local', keywords: ['pdf'] } } },
                    { manifest: { id: 'pentad.json', name: 'JSON formatter', allowedSlots: ['sidebar-left'],
                        tool: { category: 'Data', execution: 'local', keywords: ['json'] } } },
                    { manifest: { id: 'pentad.chat', name: 'Chat', allowedSlots: ['sidebar-left'],
                        tool: { category: 'AI', execution: 'ai', keywords: ['assistant'] } } }
                ];
                sidebar.services.plugins.revision++;
                catalog.searchField.text = 'Keep this draft';
                const trigger = sidebar.get('sidebar-feed-tool-all');
                root.check('tool-grid-is-available-with-a-draft-and-without-ai', trigger && trigger.visible);
                if (trigger) {
                    trigger.forceActiveFocus(Qt.TabFocusReason);
                    root.pointer.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                }
            } else if (root.step === 5) {
                const palette = catalog.toolsPanel;
                root.check('tool-grid-opens-the-full-grouped-drawer-without-ai-tools', palette.opened
                    && palette.height === catalog.height && palette.width === catalog.width
                    && palette.rows.length === 2 && palette.rows[0].section === 'Documents'
                    && palette.rows[1].section === 'Data');
                palette.searchField.text = 'json';
                root.check('palette-search-keeps-the-chat-draft', palette.rows.length === 1
                    && palette.rows[0].manifest.id === 'pentad.json' && catalog.searchField.text === 'Keep this draft');
                root.pointer.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
            } else if (root.step === 6) {
                root.check('enter-opens-the-matched-tool', sidebar.services.toolWorkspace.selectedTool === 'pentad.json'
                    && !catalog.toolsPanel.opened);
                const back = sidebar.get('sidebar-back-to-tools');
                if (back) root.pointer.mouseClick(back, back.width / 2, back.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                root.check('tool-back-restores-the-untouched-draft', !sidebar.services.toolWorkspace.selectedTool
                    && catalog.searchField.text === 'Keep this draft');
                const assistant = sidebar.services.assistant;
                assistant.active = true;
                assistant.conversations = Object.assign({}, assistant.conversations, {
                    second: { id: 'second', items: [{ id: 'second-1', kind: 'user', text: 'Second chat' }] }
                });
                catalog.openThread('second');
            } else if (root.step === 7) {
                root.check('second-thread-starts-with-its-own-empty-draft', field.text === '');
                field.text = 'Another unsent reply';
                sidebar.openConversation();
            } else if (root.step === 8) {
                root.check('returning-to-the-first-thread-restores-its-draft', field.text === root.draft);
                const now = Date.now();
                sidebar.services.jobs.jobs = [
                    { id: 'preview-job', state: 'done', label: 'Format', actionId: 'format',
                        finishedAt: now, inputs: [], outputs: [
                            { kind: 'file', uri: 'file:///examples/result-a.txt', name: 'Result A' },
                            { kind: 'file', uri: 'file:///examples/result-b.txt', name: 'Result B' }
                        ] }
                ];
                catalog.searchField.text = '';
                catalog.showFeed();
            } else if (root.step === 9) {
                const row = sidebar.get('activity-file-job:preview-job');
                if (row) row.forceActiveFocus(Qt.TabFocusReason);
                root.pointer.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                root.settling = () => sidebar.get('sidebar-activity').filePreview.opened;
            } else if (root.step === 10) {
                const popup = sidebar.get('sidebar-activity').filePreview;
                root.check('activity-space-opens-focused-job-result', popup.opened && popup.file?.title === 'Result A');
                root.pointer.keyClick(Qt.Key_Down, Qt.NoModifier, 0);
                root.check('activity-down-previews-next-output', popup.file?.title === 'Result B');
                root.pointer.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                root.settling = () => !popup.visible;
            } else if (root.step === 11) {
                const row = sidebar.get('activity-file-job:preview-job');
                root.check('activity-space-closes-and-restores-job-row-focus',
                    !sidebar.get('sidebar-activity').filePreview.visible && !!row?.activeFocus);
                root.step = 39;
            } else if (root.step === 40) {
                // Exercise the existing tab-targeted / drag-awake presentation inputs with no
                // external processes or files. Real Wayland drops remain a separate native gate.
                const quick = sidebar.get('sidebar-stash-quick'), cue = sidebar.get('stash-strip-drop-cue');
                root.check('stash-strip-idle-empty-keeps-original-height', quick.height === Metrics.controlSmall && !cue.visible
                    && sidebar.get('stash-shelf').visible);
                quick.dragAwake = true;
            } else if (root.step === 41) {
                const quick = sidebar.get('sidebar-stash-quick'), cue = sidebar.get('stash-strip-drop-cue');
                root.check('stash-strip-awake-is-neutral-not-accepted', cue.visible && cue.title === 'Keep in Stash'
                    && !quick.stripDropActive && root.sameColor(sidebar.get('sidebar-stash-card').fill, Theme.tokens.surfaceRaised)
                    && !sidebar.get('stash-shelf').visible && !sidebar.get('stash-shelf-open-all').visible);
                quick.tabTargeted = true;
            } else if (root.step === 42) {
                const quick = sidebar.get('sidebar-stash-quick'), cue = sidebar.get('stash-strip-drop-cue');
                const card = sidebar.get('sidebar-stash-card');
                root.check('stash-strip-accepted-empty-one-centered-cue', quick.stripDropActive && cue.title === 'Release to Stash'
                    && quick.height === Metrics.controlSmall && root.centeredDropCue(quick)
                    && !sidebar.get('stash-shelf').visible && !sidebar.get('stash-shelf-open-all').visible
                    && card.extent === curtain.radius && card.edge.a === 0 && root.sameColor(card.fill, quick.stripDropStyle.fill));
                quick.tabTargeted = false;
                quick.dragAwake = false;
                sidebar.services.shelf.entries = [{ id: 'existing', kind: 'text', text: 'Keep this', label: 'Keep this', addedAt: '' }];
            } else if (root.step === 43) {
                const quick = sidebar.get('sidebar-stash-quick');
                root.check('stash-strip-cancel-restores-populated-content', quick.height === Metrics.controlLarge
                    && !sidebar.get('stash-strip-drop-cue').visible && sidebar.get('stash-shelf').visible
                    && sidebar.get('stash-shelf-open-all').visible && sidebar.services.shelf.entries[0].id === 'existing');
                quick.tabTargeted = true;
            } else if (root.step === 44) {
                const quick = sidebar.get('sidebar-stash-quick');
                root.check('stash-strip-accepted-populated-centers-without-resize', quick.height === Metrics.controlLarge && root.centeredDropCue(quick)
                    && !sidebar.get('stash-shelf').visible && !sidebar.get('stash-shelf-open-all').visible);
                sidebar.services.safeMode = true;
            } else if (root.step === 45) {
                const quick = sidebar.get('sidebar-stash-quick');
                root.check('stash-strip-read-only-never-invites-drop', !quick.stripDropActive && !sidebar.get('stash-strip-drop-cue').visible
                    && root.sameColor(sidebar.get('sidebar-stash-card').fill, Theme.tokens.surfaceRaised));
                sidebar.services.safeMode = false;
                stash.exporting = true;
            } else if (root.step === 46) {
                const quick = sidebar.get('sidebar-stash-quick');
                root.check('stash-strip-export-never-invites-drop-back', !quick.stripDropActive && !sidebar.get('stash-strip-drop-cue').visible);
                stash.exporting = false;
                Theme.resolve(Object.assign({}, Theme.config, { appearance: 'light', reducedMotion: true }));
            } else if (root.step === 47) {
                const quick = sidebar.get('sidebar-stash-quick');
                root.check('stash-strip-light-keeps-actual-centered-ink-and-opaque-fill', Theme.config.appearance === 'light'
                    && quick.stripDropActive && root.centeredDropCue(quick)
                    && root.sameColor(sidebar.get('sidebar-stash-card').fill, quick.stripDropStyle.fill));
                curtain.settle(1, Qt.OtherFocusReason, false);
            } else if (root.step === 48) {
                const quick = sidebar.get('sidebar-stash-quick');
                root.check('stash-strip-expanded-does-not-recolor-the-list', curtain.extent > 0 && quick.stripDropActive
                    && sidebar.get('sidebar-stash-expanded-drop-fill').visible
                    && root.sameColor(sidebar.get('sidebar-stash-card').fill, Theme.tokens.surfaceRaised));
                quick.tabTargeted = false;
                curtain.settle(0, Qt.OtherFocusReason, false);
            } else if (root.step === 49) {
                root.check('stash-strip-exit-restores-original-card-and-content', !sidebar.get('stash-strip-drop-cue').visible
                    && sidebar.get('stash-shelf').visible && sidebar.get('stash-shelf-open-all').visible
                    && root.sameColor(sidebar.get('sidebar-stash-card').fill, Theme.tokens.surfaceRaised));
                console.log('PENTAD_TEST ' + JSON.stringify({ status: root.checks.every(c => c.passed) ? 'pass' : 'fail', checks: root.checks }));
                stop();
                Qt.quit();
            }
            root.step++;
            root.runningStep = false;
        }
    }
}
