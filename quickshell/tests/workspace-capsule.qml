import QtQuick
import Quickshell
import qs.theme
import qs.features.bar

ShellRoot {
    id: root
    property string activeId: "1"
    property var state: ({ kind: "ready", value: {
        outputs: [{ id: "preview", name: "preview", activeWorkspaceId: root.activeId }],
        workspaces: Array.from({ length: 24 }, function(_, index) {
            const id = String(index + 1);
            return { id: id, name: id, monitor: "preview", special: false, active: id === root.activeId, occupied: id === "2" };
        }),
        focusedOutputId: "preview", activeTitle: "Fixture", activeClass: "fixture"
    } })
    property QtObject services: QtObject {
        readonly property QtObject hyprland: QtObject {
            readonly property var state: root.state
            function focusWorkspace(id) {}
        }
    }
    property var checks: []
    property int phase: 0
    property int settleTicks: 0

    function check(name, passed, detail) {
        checks.push({ name: name, passed: passed === true, detail: detail || "" });
    }
    function findNamedItem(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        const children = item.children || [];
        for (let index = 0; index < children.length; index++) {
            const found = findNamedItem(children[index], name);
            if (found) return found;
        }
        return null;
    }
    function finish() {
        const passed = checks.every(function(item) { return item.passed; });
        console.log("PENTAD_TEST " + JSON.stringify({ status: passed ? "pass" : "fail", checks: checks }));
        Qt.quit();
    }

    Component.onCompleted: Theme.resolve({ appearance: "dark", accent: "#869677", fontFamily: "Geist", reducedMotion: false });

    FloatingWindow {
        visible: true
        implicitWidth: 500
        implicitHeight: 60
        color: Theme.tokens.surface
        WorkspaceSwitcher {
            id: switcher
            objectName: "workspace-switcher"
            x: 8
            y: 10
            services: root.services
            outputId: "preview"
            barRegionHovered: false
        }
    }

    Timer {
        interval: 25
        repeat: true
        running: true
        onTriggered: {
            phase++;
            if (phase === 1) {
                switcher.barRegionHovered = true;
            } else if (phase === 2) {
                check("expansion-samples-intermediate-layout-width", switcher.width > 36 && switcher.width < 300, String(switcher.width));
                const strip = root.findNamedItem(switcher, "workspace-strip");
                check("face-crossfade-samples-intermediate-opacity", strip && strip.opacity > 0 && strip.opacity < 1,
                    strip ? String(strip.opacity) : "strip missing");
                root.activeId = "24";
            } else if (phase === 3) {
                const indicator = root.findNamedItem(switcher, "active-workspace-indicator");
                check("selection-indicator-reverses-from-current-position", indicator && indicator.x > 0 && indicator.x < 23 * switcher.slotStride,
                    indicator ? String(indicator.x) : "indicator missing");
                root.activeId = "2";
            } else if (phase === 4) {
                const indicator = root.findNamedItem(switcher, "active-workspace-indicator");
                check("selection-reversal-starts-from-current-position", indicator && indicator.x > switcher.slotStride + switcher.circleInset && indicator.x < 23 * switcher.slotStride,
                    indicator ? String(indicator.x) : "indicator missing");
            } else if (phase === 34) {
                const indicator = root.findNamedItem(switcher, "active-workspace-indicator");
                check("selection-reversal-settles-at-confirmed-workspace", indicator && indicator.x === switcher.slotStride + switcher.circleInset,
                    indicator ? String(indicator.x) : "indicator missing");
                root.activeId = "24";
            } else if (phase === 65) {
                const indicator = root.findNamedItem(switcher, "active-workspace-indicator");
                // The circle travels on springs stepped per frame: wait for it to come to rest.
                if (indicator && indicator.x !== indicator.restX && root.settleTicks++ < 120) {
                    phase--;
                    return;
                }
                const strip = root.findNamedItem(switcher, "workspace-strip");
                check("confirmed-active-slot-settles-and-remains-visible", indicator && indicator.x === 23 * switcher.slotStride + switcher.circleInset && strip
                    && indicator.x - switcher.circleInset - strip.contentX >= 0 && indicator.x - switcher.circleInset - strip.contentX + switcher.slotSize <= strip.width,
                    indicator && strip ? JSON.stringify({ x: indicator.x, contentX: strip.contentX, width: strip.width }) : "indicator or strip missing");
                const activeSlot = root.findNamedItem(switcher, "workspace-focus-target-24");
                const slotCentre = activeSlot && indicator ? activeSlot.mapToItem(indicator.parent, activeSlot.width / 2, 0).x : NaN;
                check("active-circle-centres-on-its-digit", !!indicator && Math.abs(indicator.x + indicator.width / 2 - slotCentre) < 0.5,
                    indicator ? JSON.stringify({ circle: indicator.x + indicator.width / 2, slot: slotCentre }) : "indicator missing");
                switcher.barRegionHovered = false;
            } else if (phase === 66) {
                check("reversal-samples-intermediate-width", switcher.width > 36 && switcher.width < 300, String(switcher.width));
                switcher.barRegionHovered = true;
            } else if (phase === 67) {
                check("layout-reversal-samples-intermediate-width", switcher.width > 36 && switcher.width < 300, String(switcher.width));
                switcher.presentationSuppressed = true;
            } else if (phase === 68) {
                check("suppression-overrides-hover-expansion", !switcher.expanded && switcher.width < 300);
                Theme.resolve(Object.assign({}, Theme.config, { reducedMotion: true }));
                switcher.presentationSuppressed = false;
                switcher.barRegionHovered = true;
            } else if (phase === 69) {
                const full = root.findNamedItem(switcher, "workspace-apps-mark-2");
                const blank = root.findNamedItem(switcher, "expanded-workspace-fallback-3");
                check("occupied-without-art-and-empty-are-distinct", full && full.visible && full.opacity > 0
                    && blank && blank.visible && blank.text === "•" && blank.opacity > 0);
                check("reduced-motion-snaps-geometry-and-opacity", switcher.width === 300
                    && root.findNamedItem(switcher, "workspace-strip").opacity === 1
                    && root.findNamedItem(switcher, "collapsed-face").opacity === 0,
                    JSON.stringify({ width: switcher.width,
                        expandedOpacity: root.findNamedItem(switcher, "workspace-strip").opacity,
                        collapsedOpacity: root.findNamedItem(switcher, "collapsed-face").opacity }));
                switcher.barRegionHovered = false;
                root.findNamedItem(switcher, "workspace-capsule").forceActiveFocus();
            } else if (phase === 70) {
                check("keyboard-focus-on-capsule-expands-strip", switcher.expanded
                    && root.findNamedItem(switcher, "workspace-capsule").activeFocus
                    && root.findNamedItem(switcher, "workspace-capsule").color.toString().toLowerCase() === Theme.tokens.surfaceOverlay.toString().toLowerCase(),
                    JSON.stringify({ expanded: switcher.expanded,
                        activeFocus: root.findNamedItem(switcher, "workspace-capsule").activeFocus,
                        color: root.findNamedItem(switcher, "workspace-capsule").color.toString(),
                        expected: Theme.tokens.surfaceOverlay.toString() }));
                root.findNamedItem(switcher, "workspace-focus-target-24").forceActiveFocus();
                switcher.held = true;
            } else if (phase === 72) {
                const full = root.findNamedItem(switcher, "workspace-apps-mark-2");
                const number = root.findNamedItem(switcher, "expanded-workspace-fallback-2");
                check("held-numbers-replace-generic-app-mark", full && full.opacity === 0
                    && number && number.text === "2" && number.opacity === 1);
                switcher.grabToImage(function(result) {
                    check("held-workspace-capsule-capture", result.saveToFile(Quickshell.env("PENTAD_ARTIFACT_PATH")));
                    finish();
                });
            }
        }
    }
}
