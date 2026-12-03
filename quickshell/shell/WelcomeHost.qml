import QtQuick
import "../logic/welcome.mjs" as Welcome

// Opens the welcome tour once, when the shell's own files have been read and none existed yet.
// Never in preview or safe mode.
QtObject {
    id: host
    required property var services
    property bool decided: false
    // `decided` stays out of this binding: setting it from the change handler below would
    // re-evaluate `fresh` while it is being notified, which Qt reports as a binding loop.
    readonly property bool fresh: !services.preview && !services.safeMode && Welcome.shouldWelcome(services.config)
    function welcome() {
        if (!fresh || decided) return;
        decided = true;
        Qt.callLater(() => host.services.settings.openWelcome());
    }
    onFreshChanged: welcome()
    Component.onCompleted: welcome()
}
