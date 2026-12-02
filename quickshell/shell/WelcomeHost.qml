import QtQuick
import "../logic/welcome.mjs" as Welcome

// Opens the welcome tour once, when the shell's own files have been read and none existed yet.
// Never in preview or safe mode.
QtObject {
    id: host
    required property var services
    property bool decided: false
    readonly property bool fresh: !decided && !services.preview && !services.safeMode && Welcome.shouldWelcome(services.config)
    onFreshChanged: if (fresh) {
        decided = true;
        Qt.callLater(() => host.services.settings.openWelcome());
    }
    Component.onCompleted: if (fresh) {
        decided = true;
        Qt.callLater(() => host.services.settings.openWelcome());
    }
}
