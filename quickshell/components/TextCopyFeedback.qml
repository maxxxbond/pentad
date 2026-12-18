pragma ComponentBehavior: Bound
import QtQml
import "../logic/action-feedback.mjs" as Feedback

// The writer returns false on refusal; otherwise it signals actual wl-copy completion.
QtObject {
    id: receipt
    required property string value
    required property var writeText
    property string phase: "idle"
    readonly property var request: new Feedback.CopyReceipt()

    function reset() {
        request.reset();
        phase = "idle";
        if (clearAfter) clearAfter.stop();
    }
    function copy() {
        return request.copy(value, writeText, function(phase) {
            receipt.phase = phase;
            if (phase === "pending") clearAfter.stop();
            else clearAfter.restart();
        });
    }
    onValueChanged: reset()
    Component.onDestruction: request.reset()
    property Timer clearAfter: Timer {
        interval: receipt.phase === "error" ? 4200 : 1800
        onTriggered: receipt.reset()
    }
}
