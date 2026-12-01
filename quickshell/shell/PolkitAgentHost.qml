import QtQuick
import Quickshell

// Pentad's polkit authentication agent: the password dialog for administrator actions (a time
// zone change, a mount, a system service started by an app). The agent itself lives in
// PolkitAgentSurface.qml, loaded by URL, so a Quickshell built without polkit support only turns
// this feature off: the Loader reports an error and the rest of the shell runs. Another agent that
// already serves the session keeps doing so, because polkit accepts one agent per session.
//
// Off with interface.polkitAgent = false (Settings → Session) and in preview.
Loader {
    id: host
    required property var services
    readonly property var documents: services.config ? services.config.documents : null
    readonly property bool wanted: !documents || !documents.interface || documents.interface.polkitAgent !== false
    // The surface reports these; Settings and tests read them.
    readonly property bool registered: status === Loader.Ready && !!item && item.registered
    readonly property bool unsupported: status === Loader.Error

    active: wanted && !services.preview
    asynchronous: false
    source: Qt.resolvedUrl("PolkitAgentSurface.qml")
    onLoaded: item.services = host.services
    onStatusChanged: if (status === Loader.Error)
        console.warn("pentad: this Quickshell has no polkit support; administrator password prompts need another agent")
}
