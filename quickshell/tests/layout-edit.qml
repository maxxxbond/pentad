pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import QtTest
import Quickshell
import qs.services
import qs.plugins
import qs.features.layout
import qs.theme
import "../logic/i18n.mjs" as I18nLogic
import "../logic/pentads.mjs" as Pentads
import "../logic/layout-presets.mjs" as Presets

// The layout editor with a real pointer: the right menu shows its widgets as they look, a carried
// widget shows itself in the place it is pointed at, and a drop saves a layout every widget can
// still draw from (a stored _zones must never turn into a settings error).
ShellRoot {
    id: root
    property TestEvent pointer: TestEvent {}
    property var checks: []
    function check(name, passed, detail) {
        checks.push({ name: name, passed: passed === true, detail: detail === undefined ? "" : String(detail) });
    }
    function findNamed(item, name) {
        if (!item)
            return null;
        if (item.objectName === name)
            return item;
        const children = item.children || [];
        for (let i = 0; i < children.length; i++) {
            const found = findNamed(children[i], name);
            if (found)
                return found;
        }
        return null;
    }
    function center(item) {
        return item.mapToItem(view, item.width / 2, item.height / 2);
    }
    function placement(id) {
        const widgets = fake.config.documents.layout.widgets;
        for (let i = 0; i < widgets.length; i++)
            if (widgets[i].instanceId === id)
                return widgets[i];
        return null;
    }
    function settingsValid() {
        const widgets = fake.config.documents.layout.widgets;
        return widgets.every(function (widget) {
            return Pentads.validatePlacementSettings(widget.settings).ok;
        });
    }

    property var media: ({ id: "fixture.media", name: "Media fixture", version: "1.0.0", apiVersion: 1,
        entry: "FixtureWidget.qml", allowedSlots: ["sidebar-right", "center", "system"],
        pentads: ["center", "right", "right-menu"], defaults: {}, settingsFields: [] })
    property var plain: ({ id: "fixture.plain", name: "Plain fixture", version: "1.0.0", apiVersion: 1,
        entry: "FixtureWidget.qml", allowedSlots: ["sidebar-right", "system"],
        pentads: ["right", "right-menu"], defaults: {}, settingsFields: [] })

    property var fakeServices: QtObject {
        id: fake
        property QtObject worker: QtObject {
            readonly property string state: "ready"
            function accepts(op) { return false; }
            function request(op, payload, callbacks) { return 0; }
            function cancel(id) {}
        }
        property Capabilities capabilities: Capabilities { worker: fake.worker }
        property bool preview: false
        property bool safeMode: false
        // Only the two fixture widgets: the built-in views need the shell's whole service set.
        property QtObject plugins: QtObject {
            readonly property int revision: root.registry.revision
            readonly property var controllers: root.registry.controllers
            readonly property var catalog: {
                const all = root.registry.catalog;
                const result = {};
                for (const id of ["fixture.media", "fixture.plain"])
                    if (all[id])
                        result[id] = all[id];
                return result;
            }
            function entryFor(id, slot) { return id === "fixture.media" || id === "fixture.plain" ? root.registry.entryFor(id, slot) : null; }
        }
        property SettingsController settings: SettingsController {
            services: fake
        }
        property QtObject config: QtObject {
            property var documents: ({
                    layout: {
                        barHeight: 40,
                        presets: [],
                        widgets: [
                            { instanceId: "a", moduleId: "fixture.media", slot: "sidebar-right", enabled: true, settings: { "_zones": ["right-menu"], "_order_right-menu": 1 } },
                            { instanceId: "b", moduleId: "fixture.plain", slot: "sidebar-right", enabled: true, settings: { "_zones": ["right-menu"], "_order_right-menu": 2 } }
                        ]
                    }
                })
            property int saves: 0
            property bool delayed: false
            property var queued: []
            property string revision: ""
            signal commandFinished(string requestId, var result)
            function confirm(request) {
                if (request.expected !== undefined && request.expected !== revision) {
                    commandFinished(request.id, { ok: false, reason: "conflict" });
                    return;
                }
                documents = { layout: JSON.parse(JSON.stringify(request.value)) };
                revision = request.id;
                commandFinished(request.id, { ok: true, revision: revision });
            }
            function confirmNext() {
                const request = queued[0];
                if (!request) return;
                queued = queued.slice(1);
                confirm(request);
            }
            function save(name, value, expectedRevision) {
                const request = { id: "save-" + (++saves), value: value, expected: expectedRevision };
                if (delayed)
                    queued = queued.concat([request]);
                else
                    Qt.callLater(function() { confirm(request); });
                return request.id;
            }
        }
        property QtObject media: QtObject {
            readonly property var state: ({ kind: "ready", value: { playback: "paused" } })
        }
        property QtObject audio: QtObject {
            readonly property var state: ({ kind: "ready", value: { streams: [] } })
        }
        property QtObject toolWorkspace: QtObject {
            function draftFor(id) { return ""; }
        }
        property QtObject fileTools: QtObject {}
        property QtObject desktop: QtObject {}
        property QtObject chat: QtObject {}
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }
    property Plugins registry: Plugins { safeMode: false; services: root.fakeServices }

    FloatingWindow {
        id: fixtureWindow
        visible: true
        implicitWidth: 1280
        implicitHeight: 800
        color: Theme.tokens.surfaceRaised
        Loader {
            id: editor
            active: fake.settings.layoutEditOpen
            anchors.fill: parent
            focus: true
            sourceComponent: LayoutEditView {
                services: root.fakeServices
                focus: true
                onDone: fake.settings.closeLayoutEdit()
            }
        }
    }
    readonly property var view: editor.item

    // A pointer press on one item's middle that moves, in small steps as a hand does, to a height on another's.
    property point dragEnd: Qt.point(0, 0)
    function carry(fromItem, toItem, toY) {
        const from = center(fromItem);
        const to = toItem.mapToItem(view, toItem.width / 2, toY);
        dragEnd = to;
        pointer.mousePress(view, from.x, from.y, Qt.LeftButton, Qt.NoModifier, 0);
        for (let i = 1; i <= 12; i++)
            pointer.mouseMove(view, from.x + (to.x - from.x) * i / 12, from.y + (to.y - from.y) * i / 12, 16, Qt.LeftButton, Qt.NoModifier);
    }
    function drop() {
        pointer.mouseRelease(view, dragEnd.x, dragEnd.y, Qt.LeftButton, Qt.NoModifier, 16);
    }

    property int step: 0
    Timer {
        interval: 400
        running: true
        repeat: true
        onTriggered: {
            root.step++;
            if (root.step === 1) {
                root.check("layout-session-waits-for-first-open", fake.settings.layoutEditSession === null);
                root.registry.registerManifest(root.media, Qt.resolvedUrl("tests/"), true);
                root.registry.registerManifest(root.plain, Qt.resolvedUrl("tests/"), true);
                root.check("first-open-has-a-layout-session", fake.settings.openLayoutEdit() && !!fake.settings.layoutEditSession);
            } else if (root.step === 3) {
                const a = root.findNamed(view, "layout-edit-preview-a");
                const b = root.findNamed(view, "layout-edit-preview-b");
                root.check("menu-shows-each-widget-as-it-looks", !!a && a.drawn && !!b && b.drawn,
                    [a ? a.drawn : "none", b ? b.drawn : "none"].join(" "));
                const tile = root.findNamed(view, "layout-edit-tile-fixture.plain");
                const tilePreview = tile ? tile.children.length : 0;
                root.check("tray-has-a-preview-per-widget", !!root.findNamed(view, "layout-edit-tile-fixture.media") && !!tile && view.tray.length === 2, view.tray.length);

                // The left menu is fixed: the editor has no place for it.
                root.check("no-place-for-the-left-menu", !root.findNamed(view, "layout-edit-menu-left-menu"));
                // Carry b over a, to the top of the right menu.
                const first = root.findNamed(view, "layout-edit-entry-a");
                root.carry(root.findNamed(view, "layout-edit-entry-b"), first, first.height / 4);
            } else if (root.step === 4) {
                // While it is over the right menu, the free place there shows b itself.
                const ghost = root.findNamed(view, "layout-edit-ghost-right-menu");
                const ghostShown = !!ghost && ghost.visible && !!ghost.item && ghost.item.drawn;
                root.check("carried-widget-shows-itself-where-it-would-land", ghostShown && view.hoverZone === "right-menu",
                    view.hoverZone + " " + (ghost ? [ghost.visible, !!ghost.item, ghost.item ? ghost.item.drawn : ""].join(" ") : "no ghost"));
                view.grabToImage(function (result) {
                    const artifact = Quickshell.env("PENTAD_ARTIFACT_PATH");
                    if (artifact)
                        result.saveToFile(artifact);
                });
            } else if (root.step === 5) {
                root.drop();
            } else if (root.step === 6) {
                const b = root.placement("b");
                root.check("drop-moves-the-widget", !!b && JSON.stringify(b.settings._zones) === "[\"right-menu\"]" && b.slot === "sidebar-right"
                    && b.settings["_order_right-menu"] < root.placement("a").settings["_order_right-menu"],
                    JSON.stringify(fake.config.documents.layout.widgets));
                root.check("saved-layout-validates", root.settingsValid(), JSON.stringify(fake.config.documents.layout.widgets));
                const moved = root.findNamed(view, "layout-edit-preview-b");
                root.check("moved-widget-still-draws", !!moved && moved.drawn, moved ? "drawn " + moved.drawn : "none");

                // Pick a up and put it back where it stood.
                const a = root.findNamed(view, "layout-edit-entry-a");
                const before = fake.config.saves;
                const start = root.center(a);
                pointer.mousePress(view, start.x, start.y, Qt.LeftButton, Qt.NoModifier, 0);
                for (let i = 1; i <= 6; i++)
                    pointer.mouseMove(view, start.x + i * 4, start.y + (i % 2) * 3, 16, Qt.LeftButton, Qt.NoModifier);
                pointer.mouseMove(view, start.x, start.y, 16, Qt.LeftButton, Qt.NoModifier);
                pointer.mouseRelease(view, start.x, start.y, Qt.LeftButton, Qt.NoModifier, 16);
                root.check("back-in-place-keeps-a-valid-layout", root.settingsValid() && JSON.stringify(root.placement("a").settings._zones) === "[\"right-menu\"]",
                    (fake.config.saves - before) + " " + JSON.stringify(root.placement("a")));
            } else if (root.step === 8) {
                const a = root.findNamed(view, "layout-edit-preview-a");
                root.check("widget-put-back-still-draws", !!a && a.drawn, a ? a.drawn : "none");
                // A press without a move chooses the widget.
                const entry = root.findNamed(view, "layout-edit-entry-a");
                const at = root.center(entry);
                pointer.mouseClick(view, at.x, at.y, Qt.LeftButton, Qt.NoModifier, 0);
                root.check("tap-chooses-the-widget", !!view.selected && view.selected.instanceId === "a", JSON.stringify(view.selected));
                const card = root.findNamed(view, "layout-edit-card");
                root.check("chosen-widget-shows-its-card", !!card && card.visible && card.instanceId === "a", card ? card.instanceId : "none");
                // Keep one save in flight, then queue a second edit and destroy the view with Done.
                fake.config.delayed = true;
                view.store(Presets.savePreset(view.layout, view.catalog, "First"));
                view.store(Presets.savePreset(view.layout, view.catalog, "Second"));
                view.done();
            } else if (root.step === 9) {
                root.check("done-releases-layout-editor", !editor.item);
                fake.config.confirmNext();
                root.check("queued-layout-is-written-after-done", fake.config.queued.length === 1
                    && fake.config.queued[0].value.presets.length === 2
                    && fake.config.queued[0].expected === fake.config.revision);
                fake.settings.openLayoutEdit();
            } else if (root.step === 10) {
                // Undo belongs to the session, so the moves made before Done can still be walked back.
                root.check("reopened-editor-follows-pending-layout", !!view && view.layout.presets.length === 2
                    && view.history.length > 0);
                fake.config.confirmNext();
                root.check("last-edit-is-confirmed", fake.config.documents.layout.presets.length === 2
                    && fake.config.queued.length === 0);
                console.log("PENTAD_TEST " + JSON.stringify({
                    status: root.checks.length > 0 && root.checks.every(function (item) { return item.passed; }) ? "pass" : "fail",
                    checks: root.checks
                }));
                Qt.quit();
            }
        }
    }
}
