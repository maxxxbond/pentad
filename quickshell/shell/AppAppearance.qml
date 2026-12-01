import QtQuick
import Quickshell
import qs.theme
import "../logic/appearance.mjs" as Appearance

// Tells apps (GTK, libadwaita, Qt through the desktop portal, browsers) whether Pentad is light or
// dark: once the saved theme is known, and whenever the appearance in effect changes, including an
// automatic switch. tools/pentad_appearance.py writes the GNOME interface settings; theme.appThemes
// = false (Settings → Appearance → Applications) leaves apps alone. Off in preview and safe mode.
QtObject {
    id: root
    required property var services
    readonly property string appearance: Theme.config.appearance
    readonly property var config: services.config
    readonly property var document: config && config.documents.theme ? config.documents.theme : ({})
    readonly property bool wanted: document.appThemes !== false
    readonly property bool ready: !services.preview && !services.safeMode && !!config && !!config.documentStates.theme && config.documentStates.theme.kind === "ready"
    readonly property string helperPath: decodeURIComponent(Qt.resolvedUrl("../helpers/pentad_appearance.py").toString().replace(/^file:\/\//, ""))
    // The appearance apps were last told, so a theme save that keeps it sends nothing.
    property string sent: ""

    function sync(): void {
        if (!ready || !wanted || sent === appearance)
            return;
        const command = Appearance.appCommand(document, appearance, helperPath);
        if (!command)
            return;
        sent = appearance;
        Quickshell.execDetached(command);
    }

    onAppearanceChanged: sync()
    onReadyChanged: sync()
    onWantedChanged: {
        sent = "";
        sync();
    }
}
