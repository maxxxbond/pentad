pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// The address stays readable while this button acknowledges its own copy, even if another row
// happens to contain the same address.
PentadButton {
    id: button
    required property var services
    required property string value
    width: 36
    controlHeight: 36
    restFill: "transparent"
    iconSource: Qt.resolvedUrl("../../assets/icons/material/screenshot/content-copy-symbolic.svg")
    iconSize: Metrics.panelIcon
    ink: Theme.tokens.textMuted
    actionFeedback: true
    requestedEnabled: !!value && !!services.privateNetworks && !services.privateNetworks.preview && !services.privateNetworks.safeMode
    pending: receipt.phase === "pending"
    confirmed: receipt.phase === "success"
    error: receipt.phase === "error"
    feedbackDescription: pending ? services.text("Copying…") : error ? services.text("Error") : confirmed ? services.text("Copied") : ""
    onClicked: receipt.copy()
    TextCopyFeedback {
        id: receipt
        value: button.value
        writeText: function(text, done) { return button.services.privateNetworks.copyText(text, done); }
    }
}
