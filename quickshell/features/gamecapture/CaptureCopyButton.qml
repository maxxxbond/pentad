pragma ComponentBehavior: Bound
import QtQuick
import qs.components

// Each control owns its receipt, even when two rows copy the same file.
PentadButton {
    id: button
    required property var services
    required property string capturePath
    property bool allowed: true
    readonly property var replay: services.instantReplay
    requestedEnabled: allowed && !!capturePath && !!replay && typeof replay.copyCapture === "function" && !replay.safeMode && !replay.preview
    leadingIcon: Qt.resolvedUrl("../../assets/icons/material/screenshot/content-copy-symbolic.svg")
    text: tr("Copy")
    actionFeedback: true
    pending: receipt.phase === "pending"
    confirmed: receipt.phase === "success"
    error: receipt.phase === "error"
    feedbackDescription: pending ? tr("Copying…") : error ? tr("Error") : confirmed ? tr("Copied") : ""
    function tr(source) { return typeof services.text === "function" ? services.text(source) : source; }
    function copy() { return visible && enabled && receipt.copy(); }
    onClicked: copy()
    onVisibleChanged: if (!visible && receipt) receipt.reset()
    onRequestedEnabledChanged: if (!requestedEnabled && receipt) receipt.reset()
    onReplayChanged: if (receipt) receipt.reset()
    TextCopyFeedback {
        id: receipt
        value: button.capturePath
        writeText: function(path, done) { return button.replay.copyCapture(path, done); }
    }
}
