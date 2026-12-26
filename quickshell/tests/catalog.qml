pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.features.settings
import qs.services
import qs.theme
import "../logic/catalog.mjs" as Rules
import "../logic/config.mjs" as Config
import "../logic/i18n.mjs" as I18n

// Pure fake services. The reviewer runs this only in the isolated headless harness.
ShellRoot {
    id: root
    property var checks: []
    property int step: 0
    property TestEvent pointer: TestEvent {}
    readonly property var widget: ({
            id: "example.clock",
            kind: "widget",
            name: "Clock",
            author: "Example",
            summary: "A small clock",
            url: "https://example.org/clock",
            path: "",
            commit: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            license: "MIT",
            spotlight: true
        })
    readonly property var themeEntry: Object.assign({}, widget, {
        id: "example.look",
        kind: "theme",
        name: "Look",
        spotlight: false
    })
    readonly property var translationEntry: Object.assign({}, widget, {
        id: "xx",
        kind: "translation",
        name: "Test language",
        spotlight: false
    })
    readonly property var manifest: ({
            id: "example.clock",
            name: "Clock",
            version: "1.0.0",
            apiVersion: 1,
            entry: "View.qml",
            allowedSlots: ["system"],
            requires: [
                {
                    command: "example-program"
                }
            ]
        })
    function check(name, passed) {
        checks.push({
            name: name,
            passed: passed === true
        });
    }
    function find(item, name) {
        if (!item)
            return null;
        if (item.objectName === name)
            return item;
        for (const child of item.children || []) {
            const match = find(child, name);
            if (match)
                return match;
        }
        return null;
    }
    function finish() {
        console.log("PENTAD_TEST " + JSON.stringify({
            status: checks.every(item => item.passed) ? "pass" : "fail",
            checks: checks
        }));
        Qt.quit();
    }
    QtObject {
        id: fakeConfig
        property var documents: Config.defaults
        property string helperPath: ""
        property int serial: 0
        signal commandFinished(string requestId, var result)
        function save(name, value, revision, meta) {
            const requestId = "fixture-" + (++serial);
            const parsed = Config.parseDocument(name, JSON.stringify(value));
            Qt.callLater(function () {
                if (parsed.ok)
                    fakeConfig.documents = Object.assign({}, fakeConfig.documents, {
                        [name]: parsed.value
                    });
                fakeConfig.commandFinished(requestId, parsed);
            });
            return requestId;
        }
    }
    QtObject {
        id: fakeSettings
        property string pageId: ""
        property string flow: ""
        function openPage(page, tab) {
            pageId = page;
        }
        function runAction(action) {
            if (action === "widgets.add")
                flow = "add-widget";
        }
    }
    QtObject {
        id: fakeServices
        property bool preview: false
        property bool safeMode: false
        property var config: fakeConfig
        property var settings: fakeSettings
        function text(source, args) {
            return I18n.format(source, args);
        }
    }
    Catalog {
        id: themeController
        services: fakeServices
        active: false
    }
    QtObject {
        id: fake
        property var entries: [root.widget, root.themeEntry, root.translationEntry]
        property var installed: []
        property bool loading: false
        property bool busy: false
        property bool offline: false
        property string problem: ""
        property string pendingSave: themeController.pendingSave
        property var undoLook: themeController.undoLook
        property bool failNext: false
        property string language: ""
        function refresh() {
            offline = false;
        }
        function inspect(entry, done) {
            if (failNext) {
                failNext = false;
                problem = "offline";
                done({
                    ok: false
                });
                return;
            }
            problem = "";
            done({
                ok: true,
                entry: entry,
                token: "fixture",
                consent: "fixture",
                manifest: root.manifest,
                lines: Rules.widgetPermissions(root.manifest)
            });
        }
        function install(candidate, done) {
            const entry = candidate.entry;
            installed = installed.filter(item => item.id !== entry.id).concat([Object.assign({}, entry, {
                    document: entry.kind === "theme" ? {
                        schemaVersion: 1,
                        id: entry.id,
                        name: entry.name,
                        theme: {
                            appearance: "light"
                        }
                    } : null
                })]);
            done({
                ok: true
            });
        }
        function remove(entry, done) {
            installed = installed.filter(item => item.id !== entry.id);
            done({
                ok: true
            });
        }
        function applyTheme(document) {
            themeController.applyTheme(document);
        }
        function undo() {
            themeController.undo();
        }
        function switchLanguage(code) {
            language = code;
            themeController.switchLanguage(code);
        }
    }
    property var captured: []
    // Pictures for the reviewer: the cards, then the sheet with the permissions it asks for.
    function capture(step) {
        const suffix = ({
                0: "",
                4: ".details.png"
            })[step];
        const base = Quickshell.env("PENTAD_ARTIFACT_PATH") || "";
        if (suffix === undefined || base === "" || captured.includes(step))
            return false;
        captured = captured.concat([step]);
        return window.contentItem.grabToImage(result => root.check("capture" + suffix, result.saveToFile(base + suffix)));
    }
    Window {
        id: window
        width: 720
        height: 800
        visible: true
        color: Theme.tokens.surface
        SettingsCatalog {
            id: page
            x: 24
            y: 24
            width: window.width - 48
            services: fakeServices
            backend: fake
        }
    }
    Timer {
        interval: 250
        running: true
        repeat: true
        onTriggered: {
            if (root.capture(root.step))
                return;
            if (root.step === 0) {
                root.check("cards show human names", !!root.find(page, "catalog-card-example.clock"));
                const card = root.find(page, "catalog-card-example.clock");
                card.forceActiveFocus(Qt.TabFocusReason);
                root.check("keyboard focus ring", card.visualFocus);
                page.forceActiveFocus(Qt.MouseFocusReason);
                card.forceActiveFocus(Qt.MouseFocusReason);
                root.check("pointer focus has no ring", !card.visualFocus);
                root.find(page, "catalog-search").text = "nothing matches";
            } else if (root.step === 1) {
                root.check("nothing found", page.shown.length === 0);
                root.find(page, "catalog-search").text = "";
                page.filter = "spotlight";
            } else if (root.step === 2) {
                root.check("Spotlight is a widget filter", page.shown.length === 1 && page.shown[0].id === root.widget.id);
                window.width = 360;
                page.show(root.widget);
            } else if (root.step === 3) {
                root.check("details open at narrow width", page.detailSheet.opened && page.detailSheet.width <= window.width);
                root.check("narrow grid has one column", root.find(page, "catalog-grid").columns === 1);
                page.inspect();
            } else if (root.step === 4) {
                root.check("permissions from actual manifest", !!page.candidate && page.candidate.lines.some(item => item.name === "example-program"));
                page.install();
            } else if (root.step === 5) {
                root.check("install leaves widget unplaced", fake.installed.length === 1 && fakeSettings.pageId === "");
                const add = root.find(page.detailSheet.contentItem, "catalog-add-to-bar");
                add.clicked();
            } else if (root.step === 6) {
                root.check("add to bar uses existing flow", fakeSettings.pageId === "widgets" && fakeSettings.flow === "add-widget" && !page.detailSheet.opened);
                fake.installed = [Object.assign({}, root.widget, {
                        commit: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
                    })];
                root.check("changed commit offers update", Rules.entryState(root.widget, fake.installed) === "Update");
                page.show(root.widget);
            } else if (root.step === 7) {
                fake.failNext = true;
                page.inspect();
                root.check("failed inspection has no install consent", page.candidate === null && fake.problem === "offline");
                page.inspect();
            } else if (root.step === 8) {
                root.check("retry reviews permissions again", !!page.candidate);
                page.detailSheet.close();
                page.show(root.themeEntry);
            } else if (root.step === 9) {
                page.inspect();
            } else if (root.step === 10) {
                page.install();
                fake.applyTheme(fake.installed.find(item => item.kind === "theme").document);
            } else if (root.step === 11) {
                root.check("theme applies through Config and offers undo", fakeConfig.documents.theme.appearance === "light" && !!fake.undoLook);
                root.find(page.detailSheet.contentItem, "catalog-theme-undo").clicked();
            } else if (root.step === 12) {
                root.check("undo restores the previous look", fake.undoLook === null && fakeConfig.documents.theme.appearance === "dark");
                page.detailSheet.close();
                page.show(root.translationEntry);
            } else if (root.step === 13) {
                page.inspect();
            } else if (root.step === 14) {
                page.install();
                root.check("translation never switches itself", fake.language === "" && fakeConfig.documents.interface.language === Config.defaults.interface.language);
                root.find(page.detailSheet.contentItem, "catalog-language").clicked();
            } else if (root.step === 15) {
                root.check("explicit language switch uses Config", fake.language === "xx" && fakeConfig.documents.interface.language === "xx");
                page.detailSheet.close();
                page.show(root.widget);
            } else if (root.step === 16) {
                root.pointer.keyClick(Qt.Key_Escape, Qt.NoModifier, 0);
            } else if (root.step === 17) {
                root.check("Escape closes details", !page.detailSheet.opened);
                page.show(root.widget);
            } else if (root.step === 18) {
                root.pointer.mouseClick(window.contentItem, 2, 2, Qt.LeftButton, Qt.NoModifier, 0);
            } else if (root.step === 19) {
                root.check("outside press closes details", !page.detailSheet.opened);
                fakeServices.safeMode = true;
                page.show(root.widget);
            } else if (root.step === 20) {
                root.check("safe mode blocks install", !root.find(page.detailSheet.contentItem, "catalog-install").enabled);
                page.detailSheet.close();
                fake.entries = [];
                fake.installed = [];
                page.filter = "all";
            } else if (root.step === 21) {
                root.check("empty catalog", page.shown.length === 0 && root.find(page, "catalog-empty").visible);
                fakeServices.safeMode = false;
                fake.loading = true;
            } else if (root.step === 22) {
                root.check("loading state", root.find(page, "catalog-status").text === "Loading…");
                fake.loading = false;
                fake.offline = true;
            } else if (root.step === 23) {
                root.check("offline state", root.find(page, "catalog-status").text === "Offline · saved catalog");
                running = false;
                root.finish();
            }
            root.step++;
        }
    }
    Timer {
        interval: 15000
        running: true
        onTriggered: {
            root.check("fixture deadline", false);
            root.finish();
        }
    }
}
