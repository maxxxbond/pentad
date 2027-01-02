import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.components
import qs.features.settings
import qs.theme

ShellRoot {
    id: root

    property TestEvent pointer: TestEvent {}
    property var checks: []
    property var activations: []
    property var tabActivations: []
    property var navigationActivations: []
    property var organizerActivations: []
    property int organizerIndex: 0
    property bool organizerAccept: true
    property bool organizerMirrored: false
    property int navClicks: 0
    property var shortcutCommits: []

    function check(name, passed, detail) {
        checks.push({ name: name, passed: passed === true, detail: detail || "" });
    }

    function findNamed(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const child of item.children || []) {
            const found = findNamed(child, name);
            if (found) return found;
        }
        return null;
    }

    function finish() {
        console.log("PENTAD_TEST " + JSON.stringify({
            status: checks.length > 0 && checks.every(function(item) { return item.passed; }) ? "pass" : "fail",
            checks: checks,
        }));
        Qt.quit();
    }

    FloatingWindow {
        id: fixtureWindow
        visible: true
        implicitWidth: 720
        implicitHeight: 720
        color: Theme.tokens.surface

        Column {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            SettingsSection {
                id: plainSection
                width: 680
                title: "Plain"
                SettingsRow {
                    id: plainRow
                    width: parent.width
                    label: "Plain row"
                }
                SettingsRow {
                    id: secondRow
                    width: parent.width
                    label: "Second row"
                }
            }
            SettingsSection {
                id: helpSection
                width: 680
                title: "Helped"
                helpText: "Explanation"
            }
            SettingsSection {
                id: narrowSection
                width: 400
                title: "Narrow"
                SettingsRow { width: parent.width; label: "Narrow row" }
            }
            SettingsRow {
                id: okRow
                width: 400
                label: "No error"
                error: false
                errorText: "Should stay hidden"
            }
            SettingsRow {
                id: failedRow
                width: 400
                label: "Failed"
                error: true
                errorText: "Save failed"
                helpText: "Row help"
            }
            PentadSegmented {
                id: segmented
                width: 240
                accessibleName: "Mode"
                options: [
                    { value: "a", label: "Alpha" },
                    { value: "b", label: "Beta" },
                    { value: "c", label: "Gamma" },
                ]
                value: "a"
                onActivated: function(value) { root.activations = root.activations.concat([value]); }
            }
            Row {
                spacing: Metrics.space2
                PentadSegmented {
                    id: tabsControl
                    width: 240
                    accessibleName: "Tabs"
                    tabList: true
                    activateOnPress: true
                    segmentObjectName: "seg-tab-"
                    options: [
                        { value: 0, label: "One" },
                        { value: 1, label: "Two" },
                    ]
                    value: 0
                    onActivated: function(value) { root.tabActivations = root.tabActivations.concat([value]); }
                }
                PentadSmoothTabs {
                    id: navigationAuto
                    width: 200
                    panelHeight: 0
                    accessibleName: "Navigation"
                    fill: Theme.tokens.surfaceRaised
                    navigationFeedback: true
                    activateOnPress: true
                    options: [{value: "a", label: "One"}, {value: "b", label: "Two"}]
                    onActivated: function(index) { root.navigationActivations = root.navigationActivations.concat([index]); }
                }
                PentadSmoothTabs {
                    id: navigationManual
                    width: 200
                    panelHeight: 0
                    accessibleName: "Organizer"
                    fill: Theme.tokens.surfaceRaised
                    navigationFeedback: true
                    manualActivation: true
                    controlled: true
                    LayoutMirroring.enabled: root.organizerMirrored
                    activateOnPress: true
                    options: [{value: "a", label: "One"}, {value: "b", label: "Two"}]
                    currentIndex: root.organizerIndex
                    onActivated: function(index) {
                        root.organizerActivations = root.organizerActivations.concat([index]);
                        if (root.organizerAccept) root.organizerIndex = index;
                    }
                }
            }
            PentadSegmented {
                id: longLabels
                accessibleName: "Long labels"
                options: [{ value: 0, label: "Placement and layout" }, { value: 1, label: "Tools" }]
                value: 0
            }
            FontMetrics {
                id: longMetrics
                font.family: Theme.tokens.fontFamily
                font.pixelSize: Metrics.textBody
            }
            SettingsNavItem {
                id: navItem
                width: 200
                label: "Appearance"
                active: true
                onClicked: root.navClicks += 1
            }
            SettingsNavItem {
                id: collapsedNav
                label: "Bar"
                collapsed: true
            }
            SettingsShortcutField {
                id: shortcutField
                accessibleName: "Spotlight"
                compact: true
                value: "Super+Space"
                onCommitted: function(shortcut) { root.shortcutCommits = root.shortcutCommits.concat([shortcut]); }
            }
        }

        Loader {
            id: portFixture
            active: false
            width: 376
            sourceComponent: SettingsFirewallPanel {
                adding: true
                services: QtObject {
                    readonly property bool safeMode: true
                    readonly property QtObject firewall: QtObject {
                        readonly property var state: ({ kind: "running", rules: true, zone: "home",
                            interface: "", available: [], ports: [], services: [] })
                        signal commandFinished(string requestId, var result)
                        function acquire(owner) {}
                        function release(owner) {}
                    }
                    function text(source) { return "[" + source + "]"; }
                    function plural(count, one, many) { return many; }
                }
            }
        }

        TestCase {
            id: testCase
            name: "SettingsPrimitives"
            when: false

            function test_primitives() {
                wait(0);
                root.check("section-without-help-has-no-info-button",
                    !root.findNamed(plainSection, "settings-section-info").visible);
                root.check("section-with-help-shows-info-button",
                    root.findNamed(helpSection, "settings-section-info").visible);
                // Section: rows lie flat on one card, separated by inset lines.
                root.check("embedded-row-has-no-own-card", !root.findNamed(plainRow, "settings-row-card").visible);
                root.check("first-row-has-no-separator", !root.findNamed(plainRow, "settings-row-separator").visible);
                root.check("second-row-draws-separator", root.findNamed(secondRow, "settings-row-separator").visible);
                root.check("standalone-row-draws-its-card", root.findNamed(okRow, "settings-row-card").visible);
                root.check("section-narrow-keeps-card-below-caption",
                    root.findNamed(narrowSection, "settings-section-card").y > 0);
                root.check("row-without-help-has-no-info-button", !root.findNamed(plainRow, "settings-row-info").visible);
                root.check("row-with-help-shows-info-button", root.findNamed(failedRow, "settings-row-info").visible);
                // A standalone row in error wears the softened status edge on its card.
                const failedCard = root.findNamed(failedRow, "settings-row-card");
                root.check("error-row-outlines-in-soft-status-red", failedCard !== null && failedCard.visible
                    && String(failedCard.edge) !== "#00000000" && failedCard.edge.a < 1, failedCard ? String(failedCard.edge) : "no card");
                root.check("row-hides-error-text-when-not-error", !root.findNamed(okRow, "settings-row-error").visible);
                root.check("row-shows-error-text-when-error", root.findNamed(failedRow, "settings-row-error").visible
                    && root.findNamed(failedRow, "settings-row-error").text === "Save failed");
                failedRow.error = false;
                root.check("row-error-text-hides-after-error-clears", !root.findNamed(failedRow, "settings-row-error").visible);
                failedRow.pending = true;
                root.check("row-pending-shows-indicator", root.findNamed(failedRow, "settings-row-pending").visible);
                failedRow.pending = false;

                const segmentWidth = segmented.segmentWidth;
                root.pointer.mouseClick(segmented, segmented.inset + segmentWidth * 1.5, segmented.height / 2,
                    Qt.LeftButton, Qt.NoModifier, 0);
                root.check("segmented-click-emits-activated", root.activations.length === 1 && root.activations[0] === "b",
                    JSON.stringify(root.activations));
                root.check("segmented-click-does-not-change-value", segmented.value === "a" && segmented.selectedIndex === 0);
                const clickX = segmented.inset + segmentWidth * 1.5;
                root.pointer.mousePress(segmented, clickX, segmented.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                root.check("segmented-default-waits-for-release", root.activations.length === 1);
                root.pointer.mouseRelease(segmented, clickX, segmented.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                root.check("segmented-default-activates-on-release", root.activations.length === 2 && root.activations[1] === "b");
                // Pointer focus never draws the ring; a key press does.
                root.check("pointer-focus-draws-no-ring", segmented.activeFocus && !root.findNamed(segmented, "segmentedFocusRing").visible);

                segmented.forceActiveFocus();
                wait(0);
                const before = root.activations.length;
                root.pointer.keyClick(Qt.Key_Right, Qt.NoModifier, 0);
                root.check("segmented-arrow-does-not-activate", root.activations.length === before && segmented.value === "a");
                root.check("keyboard-draws-ring", root.findNamed(segmented, "segmentedFocusRing").visible);
                root.pointer.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                // The earlier click left keyboard focus on "b", so Right moves it to "c".
                root.check("segmented-arrow-enter-emits-activated", root.activations.length === before + 1
                    && root.activations[root.activations.length - 1] === "c",
                    JSON.stringify(root.activations));
                root.check("segmented-keyboard-does-not-change-value", segmented.value === "a");
                root.pointer.keyClick(Qt.Key_End, Qt.NoModifier, 0);
                root.pointer.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                root.check("segmented-end-space-emits-last", root.activations[root.activations.length - 1] === "c");
                segmented.value = "b";
                root.check("segmented-follows-parent-value", segmented.selectedIndex === 1);

                root.check("tabs-segment-object-names", !!root.findNamed(tabsControl, "seg-tab-0") && !!root.findNamed(tabsControl, "seg-tab-1")
                    && tabsControl.segments.itemAt(1) === root.findNamed(tabsControl, "seg-tab-1"));
                longLabels.width = longLabels.implicitWidth;
                const longAdvance = longMetrics.advanceWidth("Placement and layout");
                root.check("segmented-implicit-width-fits-long-labels", longLabels.implicitWidth > 2 * 96 + 2 * longLabels.inset
                    && longLabels.segmentWidth >= longAdvance + 16, longLabels.implicitWidth + "/" + longLabels.segmentWidth + "/" + longAdvance);
                root.pointer.mousePress(tabsControl, tabsControl.inset + tabsControl.segmentWidth * 1.5, tabsControl.height / 2,
                    Qt.LeftButton, Qt.NoModifier, 0);
                root.check("tabs-activate-on-press", root.tabActivations.length === 1 && root.tabActivations[0] === 1,
                    JSON.stringify(root.tabActivations));
                root.pointer.mouseRelease(tabsControl, tabsControl.inset + tabsControl.segmentWidth * 1.5, tabsControl.height / 2,
                    Qt.LeftButton, Qt.NoModifier, 0);
                root.check("tabs-release-does-not-repeat", root.tabActivations.length === 1);

                // The two navigation hosts share the same A capsule without converting radio controls.
                root.check("navigation-shared-capsule-geometry", navigationAuto.inset === Metrics.space1
                    && navigationManual.inset === navigationAuto.inset && navigationAuto.height === Metrics.controlMedium
                    && navigationManual.height === navigationAuto.height && navigationAuto.fill === navigationManual.fill);
                const autoX = navigationAuto.inset + navigationAuto.segmentWidth * 1.5;
                root.pointer.mousePress(navigationAuto, autoX, navigationAuto.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                root.check("navigation-auto-press-activates", navigationAuto.currentIndex === 1
                    && root.navigationActivations.length === 1 && !navigationAuto.ringVisible);
                root.pointer.mouseRelease(navigationAuto, autoX, navigationAuto.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                root.check("navigation-auto-release-does-not-repeat", root.navigationActivations.length === 1);
                root.pointer.keyClick(Qt.Key_Left, Qt.NoModifier, 0);
                root.check("navigation-auto-keyboard-activates-and-shows-ring-after-pointer", navigationAuto.currentIndex === 0
                    && root.navigationActivations.length === 2 && navigationAuto.ringVisible);
                const manualX = navigationManual.inset + navigationManual.segmentWidth * 1.5;
                root.pointer.mouseClick(navigationManual, manualX, navigationManual.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                root.check("navigation-manual-pointer-commits-and-follows-owner", navigationManual.currentIndex === 1
                    && root.organizerActivations.length === 1 && !navigationManual.ringVisible);
                root.pointer.keyClick(Qt.Key_Left, Qt.NoModifier, 0);
                root.check("navigation-manual-arrow-focus-only", navigationManual.currentIndex === 1 && navigationManual.focusIndex === 0
                    && root.organizerActivations.length === 1 && navigationManual.ringVisible);
                root.organizerAccept = false;
                root.pointer.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check("navigation-manual-rejected-route-leaves-selection", navigationManual.currentIndex === 1
                    && root.organizerActivations.length === 2 && navigationManual.focusIndex === 0);
                root.organizerAccept = true;
                root.pointer.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                root.check("navigation-manual-enter-space-commit", navigationManual.currentIndex === 0
                    && root.organizerActivations.length === 3);
                root.organizerIndex = 1;
                root.check("navigation-manual-external-owner-update", navigationManual.currentIndex === 1);
                root.organizerMirrored = true;
                navigationManual.focusIndex = 1;
                root.pointer.keyClick(Qt.Key_Right, Qt.NoModifier, 0);
                root.check("navigation-manual-rtl-right-moves-backward", navigationManual.focusIndex === 0
                    && navigationManual.currentIndex === 1);
                root.organizerMirrored = false;
                navigationManual.width = 96;
                root.check("navigation-narrow-stays-within-container", navigationManual.segmentWidth > 0
                    && navigationManual.indicator.x >= navigationManual.inset
                    && navigationManual.indicator.x + navigationManual.indicator.width <= navigationManual.width - navigationManual.inset + 0.01);
                navigationManual.width = 200;
                const oldTheme = Theme.document;
                Theme.resolve(Object.assign({}, oldTheme, { reducedMotion: true }));
                navigationAuto.select(1);
                wait(0);
                root.check("navigation-reduced-motion-snaps-pill", Theme.tokens.reducedMotion && navigationAuto.position === 1);
                Theme.resolve(oldTheme);

                root.pointer.mouseClick(navItem, navItem.width / 2, navItem.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                root.check("nav-item-click-emits-clicked", root.navClicks === 1);

                // Recording a key asks the compositor to stop running its own binds, or Hyprland
                // would eat every Super combo before the field sees it.
                const inhibitor = shortcutField.shortcutInhibitor;
                const caps = root.findNamed(shortcutField, "shortcutCaps");
                root.check("shortcut-idle-leaves-compositor-binds", inhibitor !== null && inhibitor.enabled === false
                    && inhibitor.window !== null);
                root.pointer.mouseClick(caps, caps.width / 2, caps.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                wait(0);
                root.check("shortcut-recording-inhibits-compositor-binds", shortcutField.recording && inhibitor.enabled === true,
                    JSON.stringify({ recording: shortcutField.recording, y: caps.mapToItem(null, 0, 0).y, w: caps.width, h: caps.height, win: fixtureWindow.height }));
                root.pointer.keyClick(Qt.Key_K, Qt.MetaModifier | Qt.ShiftModifier, 0);
                wait(0);
                root.check("shortcut-recording-captures-super-combo", root.shortcutCommits.length === 1
                    && root.shortcutCommits[0].indexOf("K") >= 0 && !shortcutField.recording, JSON.stringify(root.shortcutCommits));
                root.check("shortcut-recorded-restores-compositor-binds", inhibitor.enabled === false);
                portFixture.active = true;
                wait(100);
                const panel = portFixture.item;
                const port = root.findNamed(panel, "firewall-port-field");
                const protocol = root.findNamed(panel, "firewall-port-protocol");
                const confirm = root.findNamed(panel, "firewall-port-confirm");
                const cancel = root.findNamed(panel, "firewall-port-cancel");
                root.check("port-editor-wraps-within-card", panel && port && protocol && confirm && cancel
                    && port.mapToItem(panel, 0, port.height).y <= protocol.mapToItem(panel, 0, 0).y
                    && protocol.mapToItem(panel, 0, protocol.height).y <= confirm.mapToItem(panel, 0, 0).y
                    && cancel.mapToItem(panel, cancel.width, 0).x <= panel.width - Metrics.space4
                    && cancel.mapToItem(panel, 0, cancel.height).y <= panel.height);
                portFixture.width = 960;
                wait(100);
                root.check("wide-port-editor-on-one-line", port && cancel
                    && port.mapToItem(panel, 0, 0).y === cancel.mapToItem(panel, 0, 0).y);
                portFixture.active = false;
                root.finish();
            }
        }

        Timer {
            interval: 300
            running: true
            repeat: false
            onTriggered: testCase.test_primitives()
        }
    }
}
