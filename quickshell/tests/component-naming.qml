import QtQuick
import QtTest
import Quickshell
import qs.components
import qs.theme

// No real service, hardware, settings, or host mutations. Both public type names must resolve.
ShellRoot {
    id: root
    property TestEvent pointer: TestEvent {}
    property var checks: []
    property int oldSwitchSignals: 0
    property int newSwitchSignals: 0
    property int oldChipSignals: 0
    property int newChipSignals: 0
    function check(name, passed) { checks.push({ name: name, passed: passed === true }); }
    function click(item) { pointer.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 0); }
    function finish() {
        console.log("PENTAD_TEST " + JSON.stringify({ status: checks.every(c => c.passed) ? "pass" : "fail", checks: checks }));
        Qt.quit();
    }
    FloatingWindow {
        visible: true
        implicitWidth: 480
        implicitHeight: 420
        color: Theme.tokens.surface
        Column {
            anchors.centerIn: parent
            spacing: Metrics.space3
            PentadToggle { id: oldSwitch; text: "Switch"; onToggled: root.oldSwitchSignals++ }
            PentadSwitch { id: newSwitch; text: "Switch"; onToggled: root.newSwitchSignals++ }
            PentadChip { id: oldChip; text: "Choice"; count: 3; checked: true; onToggled: root.oldChipSignals++ }
            PentadSelectionChip { id: newChip; text: "Choice"; count: 3; checked: true; onToggled: root.newChipSignals++ }
        }
        Timer {
            interval: 400
            running: true
            repeat: false
            onTriggered: {
                root.check("switch-size-parity", oldSwitch.implicitWidth === newSwitch.implicitWidth && oldSwitch.implicitHeight === newSwitch.implicitHeight);
                root.check("switch-indicator-parity", oldSwitch.indicator.width === newSwitch.indicator.width && oldSwitch.indicator.height === newSwitch.indicator.height);
                root.check("chip-size-and-count-parity", oldChip.implicitWidth === newChip.implicitWidth && oldChip.implicitHeight === newChip.implicitHeight && newChip.count === 3 && newChip.hasCount);
                root.click(oldSwitch); root.click(newSwitch);
                root.check("switch-click-parity", oldSwitch.checked && newSwitch.checked && root.oldSwitchSignals === 1 && root.newSwitchSignals === 1);
                oldSwitch.forceActiveFocus(); root.pointer.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                newSwitch.forceActiveFocus(); root.pointer.keyClick(Qt.Key_Space, Qt.NoModifier, 0);
                root.check("switch-keyboard-parity", !oldSwitch.checked && !newSwitch.checked && root.oldSwitchSignals === 2 && root.newSwitchSignals === 2);
                oldSwitch.pending = true; newSwitch.pending = true;
                root.click(oldSwitch); root.click(newSwitch);
                root.check("pending-switch-locked-parity", !oldSwitch.enabled && !newSwitch.enabled && !oldSwitch.checked && !newSwitch.checked && root.oldSwitchSignals === 2 && root.newSwitchSignals === 2);
                oldSwitch.pending = false; newSwitch.pending = false;
                oldSwitch.requestedEnabled = false; newSwitch.requestedEnabled = false;
                root.check("disabled-switch-parity", !oldSwitch.enabled && !newSwitch.enabled);
                root.click(oldChip); root.click(newChip);
                root.check("host-owned-chip-checked-parity", oldChip.checked && newChip.checked && root.oldChipSignals === 1 && root.newChipSignals === 1);
                oldChip.removable = true; newChip.removable = true;
                root.check("removable-chip-parity", oldChip.selectedLook && newChip.selectedLook && oldChip.implicitWidth === newChip.implicitWidth);
                root.click(oldChip); root.click(newChip);
                root.check("removal-signal-parity", root.oldChipSignals === 2 && root.newChipSignals === 2);
                oldChip.forceActiveFocus(Qt.TabFocusReason); root.pointer.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                newChip.forceActiveFocus(Qt.TabFocusReason); root.pointer.keyClick(Qt.Key_Return, Qt.NoModifier, 0);
                root.check("chip-keyboard-parity", root.oldChipSignals === 3 && root.newChipSignals === 3 && oldChip.checked && newChip.checked);
                root.finish();
            }
        }
    }
}
