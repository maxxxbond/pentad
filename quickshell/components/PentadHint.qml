import QtQuick
import QtQuick.Controls.Basic
import qs.theme
import "../logic/hint-warmth.mjs" as HintWarmth

// A passive hint never takes keyboard focus. A short grace lets the pointer cross the gap
// from the trigger to its text; Escape dismisses it until the trigger is entered anew.
PentadBubble {
    id: hint
    property bool shown: false
    property int delay: Metrics.tooltipDelay
    property bool dismissed: false
    focus: false
    closePolicy: Popup.NoAutoClose
    onShownChanged: {
        if (shown) dismissed = false;
        sync();
    }
    onTextChanged: sync()
    onHoveredChanged: sync()
    onVisibleChanged: visible ? HintWarmth.hintShown() : HintWarmth.hintHidden()
    Component.onCompleted: sync()
    Component.onDestruction: if (visible) HintWarmth.hintHidden()

    function dismiss() {
        dismissed = true;
        wait.stop();
        leaveGrace.stop();
        close();
    }
    function sync() {
        if (dismissed || text === "") {
            wait.stop();
            leaveGrace.stop();
            close();
        } else if (shown || (visible && hovered)) {
            leaveGrace.stop();
            if (shown && !visible && !wait.running) {
                if (delay <= 0 || HintWarmth.hintsWarm()) open();
                else wait.restart();
            }
        } else {
            wait.stop();
            if (visible && !leaveGrace.running) leaveGrace.start();
        }
    }

    Timer {
        id: wait
        interval: hint.delay
        onTriggered: if (hint.shown && !hint.dismissed && hint.text !== "") hint.open()
    }
    Timer {
        id: leaveGrace
        interval: Metrics.tooltipLeaveGrace
        onTriggered: if (!hint.shown && !hint.hovered) hint.close()
    }
    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: hint.visible
        onActivated: hint.dismiss()
        onActivatedAmbiguously: hint.dismiss()
    }
}
