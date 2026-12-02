pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

Column {
    id: root
    required property var services
    readonly property var session: services.session
    readonly property string action: session.state.action
    readonly property string actionLabel: action === "logout" ? services.text("Log out")
        : action === "reboot" ? services.text("Restart PC")
        : action === "poweroff" ? services.text("Power off PC")
        : services.text("Lock")
    spacing: Metrics.space3

    PentadText {
        width: parent.width
        text: root.actionLabel
        role: "title"
        wrapMode: Text.WordWrap
    }
    PentadText {
        width: parent.width
        visible: !!root.session.state.error
        text: root.errorText(root.session.state.error)
        role: "body"
        color: Theme.tokens.error
        wrapMode: Text.WordWrap
    }

    function errorText(reason) {
        if (reason === "read-only") return services.text("Session actions are disabled in this mode.");
        if (reason === "unavailable" || reason === "session-unavailable")
            return services.text("This action is currently unavailable.");
        if (reason === "timeout") return services.text("The system did not respond. Try again.");
        return services.text("Could not perform the action. Try again.");
    }
}
