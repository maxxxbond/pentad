import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.features.settings
import qs.services
import qs.theme
import "../logic/config.mjs" as ConfigLogic
import "../logic/settings-catalog.mjs" as Catalog

// Temporary: renders every Settings page at several window sizes, for a design review. Not for merging.
ShellRoot {
    id: root
    property var checks: []
    function check(name, passed, detail) { checks.push({ name: name, passed: passed === true, detail: detail || "" }); }
    property string captureBase: Quickshell.env("PENTAD_ARTIFACT_PATH") || "/tmp/settings-screens"
    property Services svc: Services { preview: true; safeMode: true }
    property bool full: false

    FloatingWindow {
        id: win
        width: 1200
        height: 780
        visible: true
        color: Theme.windowFill
        Item {
            id: scene
            width: win.width
            height: win.height
            Rectangle { anchors.fill: parent; color: Theme.windowFill }
            SettingsSidebar {
                id: sidebar
                x: 0
                y: 0
                z: 5
                width: preferredWidth
                height: parent.height
                services: root.svc
                collapsed: scene.width - Metrics.settingsNavWidth < Metrics.settingsPageMinWithNavigation
            }
            SettingsPage {
                id: page
                x: sidebar.width
                width: parent.width - x
                height: parent.height
                services: root.svc
            }
        }
        TestCase {
            name: "settings-screens"
            when: false
            function flick() {
                function find(node) {
                    if (!node) return null;
                    if (node.contentY !== undefined && node.contentHeight !== undefined && node.contentItem !== undefined) return node;
                    for (const child of node.children || []) { const f = find(child); if (f) return f; }
                    return null;
                }
                return find(page);
            }
            function shoot(name, w, h, tall, half) {
                win.width = w; win.height = h; scene.width = w; scene.height = h;
                wait(700);
                if (tall) {
                    const f = flick();
                    const extra = f ? Math.max(0, f.contentHeight - f.height) : 0;
                    scene.height = Math.min(9000, h + extra);
                    win.height = scene.height;
                    wait(500);
                }
                let done = false;
                const target = root.captureBase + "." + name + ".jpg";
                const size = half ? Qt.size(Math.round(scene.width / 2), Math.round(scene.height / 2)) : Qt.size(scene.width, scene.height);
                scene.grabToImage(function(result) { done = true; root.check("capture " + name, result.saveToFile(target), target); }, size);
                for (let i = 0; i < 60 && !done; i++) wait(50);
                if (!done) root.check("capture " + name, false, "timeout");
            }
            function test_all() {
                Theme.resolve(Object.assign({}, ConfigLogic.defaults.theme, { appearance: Quickshell.env("PENTAD_GALLERY_APPEARANCE") || "dark" }));
                wait(500);
                const sizes = (Quickshell.env("PENTAD_SCREEN_SIZES") || "960x640,1200x780,1728x972,2304x1296").split(",");
                const only = (Quickshell.env("PENTAD_SCREEN_PAGES") || "").split(",").filter(function(p) { return p !== ""; });
                for (const page of Catalog.pages) {
                    if (only.length && only.indexOf(page.id) < 0) continue;
                    const tabs = page.tabs && page.tabs.length ? page.tabs.map(function(t) { return t.id; }) : [""];
                    for (const tab of tabs) {
                        root.svc.settings.openPage(page.id, tab || undefined);
                        for (const s of sizes) {
                            const parts = s.split("x");
                            const w = Number(parts[0]), h = Number(parts[1]);
                            const name = page.id + (tab ? "-" + tab : "") + "." + s;
                            shoot(name + ".view", w, h, false, w > 1700);
                            if (w === 1200 || w === 2304 || w === 1728) shoot(name + ".full", w, h, true, true);
                        }
                    }
                }
                console.log("PENTAD_TEST " + JSON.stringify({ status: "pass", checks: root.checks }));
                Qt.quit();
            }
        }
    }
}
