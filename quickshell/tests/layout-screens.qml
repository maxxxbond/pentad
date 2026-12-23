pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import QtTest
import Quickshell
import qs.services
import qs.plugins
import qs.features.layout
import qs.features.settings
import qs.theme
import "../logic/i18n.mjs" as I18nLogic
import "../logic/pentads.mjs" as Pentads
import "../logic/layout-presets.mjs" as Presets

// The layout editor with a real pointer: both menus show their widgets as they look, a carried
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

    readonly property var manifests: {"pentad.weather": {"id": "pentad.weather", "name": "Weather", "version": "1.0.0", "apiVersion": 1, "entry": "FixtureWidget.qml", "allowedSlots": ["telemetry", "system", "sidebar-left", "sidebar-right"], "pentads": ["left-menu", "left", "right", "right-menu"], "defaults": {"city": "", "country": "", "region": "", "latitude": 0, "longitude": 0, "timezone": "", "units": "celsius"}, "settingsFields": [{"key": "city", "kind": "text", "label": "City"}, {"key": "country", "kind": "text", "label": "Country"}, {"key": "region", "kind": "text", "label": "Region"}, {"key": "latitude", "kind": "number", "label": "Latitude", "min": -90, "max": 90}, {"key": "longitude", "kind": "number", "label": "Longitude", "min": -180, "max": 180}, {"key": "timezone", "kind": "text", "label": "Time zone"}, {"key": "units", "kind": "select", "label": "Temperature units", "options": [{"value": "celsius", "label": "Celsius"}, {"value": "fahrenheit", "label": "Fahrenheit"}]}]}, "pentad.clock": {"id": "pentad.clock", "name": "Clock", "version": "1.0.0", "apiVersion": 1, "entry": "FixtureWidget.qml", "controller": "Controller.qml", "allowedSlots": ["navigation", "system", "sidebar-left", "sidebar-right"], "pentads": ["left-menu", "left", "right", "right-menu"], "defaults": {"defaultDurationSeconds": 1500}, "settingsFields": [{"key": "defaultDurationSeconds", "labelKey": "clock.defaultDuration", "kind": "integer", "min": 1, "max": 86400}]}, "pentad.focus": {"id": "pentad.focus", "name": "Focus and timer", "version": "1.0.0", "apiVersion": 1, "entry": "FixtureWidget.qml", "allowedSlots": ["telemetry", "tools", "system"], "pentads": ["left", "right"], "defaults": {}, "settingsFields": []}, "pentad.player": {"id": "pentad.player", "name": "Player", "version": "1.0.0", "apiVersion": 1, "entry": "FixtureWidget.qml", "allowedSlots": ["island-panel", "sidebar-left", "sidebar-right"], "pentads": ["left-menu", "center", "right-menu"], "cardSizes": ["XXL"]}, "pentad.telemetry": {"id": "pentad.telemetry", "name": "System telemetry", "version": "1.0.0", "apiVersion": 1, "entry": "FixtureWidget.qml", "allowedSlots": ["telemetry", "system", "sidebar-left", "sidebar-right"], "pentads": ["left-menu", "left", "right", "right-menu"], "defaults": {}, "settingsFields": []}, "pentad.timestamp": {"id": "pentad.timestamp", "name": "Timestamp converter", "version": "1.0.0", "apiVersion": 1, "entry": "FixtureWidget.qml", "allowedSlots": ["sidebar-left"], "pentads": ["left-menu"], "tool": {"protocolVersion": 1, "category": "Convert", "keywords": ["unix", "epoch", "date", "time", "iso"], "accepts": ["text/plain"], "produces": ["text/plain"], "execution": "local", "multiple": false, "maxItems": 1, "maxBytes": 4096}}, "pentad.tray": {"id": "pentad.tray", "name": "System tray", "version": "1.0.0", "apiVersion": 1, "entry": "FixtureWidget.qml", "allowedSlots": ["navigation", "system"], "pentads": ["left", "right"], "defaults": {}, "settingsFields": []}, "pentad.status": {"id": "pentad.status", "name": "Status icons", "version": "1.0.0", "apiVersion": 1, "entry": "FixtureWidget.qml", "allowedSlots": ["navigation", "system"], "pentads": ["left", "right"], "defaults": {}, "settingsFields": []}, "pentad.pinned-tiles": {"id": "pentad.pinned-tiles", "name": "Pinned controls", "version": "1.0.0", "apiVersion": 1, "entry": "FixtureWidget.qml", "allowedSlots": ["navigation", "system"], "pentads": ["left", "right"], "defaults": {}, "settingsFields": []}}
    readonly property var ids: Object.keys(manifests)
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
                for (const id of root.ids)
                    if (all[id])
                        result[id] = all[id];
                return result;
            }
            function entryFor(id, slot) { return root.ids.indexOf(id) >= 0 ? root.registry.entryFor(id, slot) : null; }
        }
        property SettingsController settings: SettingsController {
            services: fake
        }
        property QtObject config: QtObject {
            property var documents: ({
                    layout: {
                        barHeight: 40,
                        presets: [],
                        widgets: [{"instanceId": "weather-main", "moduleId": "pentad.weather", "slot": "sidebar-left", "enabled": true, "settings": {"_zones": ["left-menu"], "city": "Tübingen", "units": "celsius"}}, {"instanceId": "timestamp-main", "moduleId": "pentad.timestamp", "slot": "sidebar-left", "enabled": true, "settings": {"_zones": ["left-menu"]}}, {"instanceId": "telemetry-main", "moduleId": "pentad.telemetry", "slot": "telemetry", "enabled": true, "settings": {}}, {"instanceId": "player-main", "moduleId": "pentad.player", "slot": "island-panel", "enabled": true, "settings": {}}, {"instanceId": "pinned-tiles-main", "moduleId": "pentad.pinned-tiles", "slot": "system", "enabled": true, "settings": {}}, {"instanceId": "tray-main", "moduleId": "pentad.tray", "slot": "system", "enabled": true, "settings": {}}, {"instanceId": "status-main", "moduleId": "pentad.status", "slot": "system", "enabled": true, "settings": {}}, {"instanceId": "focus-main", "moduleId": "pentad.focus", "slot": "system", "enabled": true, "settings": {}}, {"instanceId": "clock-main", "moduleId": "pentad.clock", "slot": "system", "enabled": true, "settings": {}}]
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
        implicitHeight: 1000
        color: Theme.tokens.surface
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
        Rectangle {
            id: studioPane
            visible: studioLoader.active
            anchors.fill: parent
            color: Theme.tokens.surface
            Loader {
                id: studioLoader
                active: false
                x: 40
                y: 24
                width: 720
                height: item ? item.implicitHeight : 0
                sourceComponent: SettingsLayoutStudio { services: root.fakeServices }
            }
        }
    }
    readonly property var view: editor.item
    property int pending: 0
    function shoot(item, suffix) {
        const artifact = Quickshell.env("PENTAD_ARTIFACT_PATH");
        if (!artifact) return;
        pending++;
        fixtureWindow.contentItem.update();
        item.grabToImage(function (result) {
            root.check("capture" + suffix, result.saveToFile(artifact + suffix), artifact + suffix);
            pending--;
        });
    }
    property int step: 0
    Timer {
        interval: 500
        running: true
        repeat: true
        property int ticks: 0
        onTriggered: {
            if (++ticks > 200) {
                console.log("PENTAD_TEST " + JSON.stringify({ status: "fail", checks: root.checks.concat([{ name: "captures-finished", passed: false, detail: String(root.pending) }]) }));
                Qt.quit();
                return;
            }
            if (root.pending > 0)
                return;
            root.step++;
            if (root.step === 1) {
                for (const id of root.ids)
                    root.registry.registerManifest(root.manifests[id], Qt.resolvedUrl("tests/"), true);
                root.check("editor-opens", fake.settings.openLayoutEdit());
            } else if (root.step === 3) {
                root.shoot(view, ".editor.png");
            } else if (root.step === 4) {
                const entry = root.findNamed(view, "layout-edit-entry-weather-main");
                root.check("weather-entry", !!entry);
                if (entry) {
                    const at = entry.mapToItem(view, entry.width / 2, entry.height / 2);
                    root.pointer.mouseClick(view, at.x, at.y, Qt.LeftButton, Qt.NoModifier, 0);
                }
            } else if (root.step === 6) {
                const card = root.findNamed(view, "layout-edit-card");
                root.check("card-shown", !!card && card.visible);
                root.shoot(view, ".editor-card.png");
            } else if (root.step === 8) {
                fake.settings.closeLayoutEdit();
                studioLoader.active = true;
            } else if (root.step === 10) {
                root.shoot(studioLoader.item, ".studio.png");
                const entry = studioLoader.item ? root.findNamed(studioLoader.item, "layout-studio-entry-status-main") : null;
                root.check("studio-entry", !!entry);
                if (entry) entry.activated();
            } else if (root.step === 12) {
                root.check("studio-card", !!studioLoader.item && !!root.findNamed(studioLoader.item, "layout-studio-card"));
                root.shoot(studioLoader.item, ".studio-chosen.png");
            } else if (root.step >= 14 && root.pending === 0) {
                console.log("PENTAD_TEST " + JSON.stringify({
                    status: root.checks.length > 0 && root.checks.every(function (item) { return item.passed; }) ? "pass" : "fail",
                    checks: root.checks
                }));
                Qt.quit();
            } else if (root.step > 100) {
                console.log("PENTAD_TEST " + JSON.stringify({ status: "fail", checks: root.checks.concat([{ name: "captures-finished", passed: false, detail: String(root.pending) }]) }));
                Qt.quit();
            }
        }
    }
}
