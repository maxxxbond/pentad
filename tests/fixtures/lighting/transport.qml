// Replaces only the one-shot process launcher in this fixture. Cannot spawn a process/socket.
import QtQuick
QtObject {
    required property string helperPath
    required property var payload
    property int timeout: 0
    property bool running: false
    signal finished(string reply)
    onRunningChanged: if (running) Qt.callLater(function() {
        finished(lightingFixtureTransport.call(JSON.stringify(payload)))
        destroy()
    })
}
