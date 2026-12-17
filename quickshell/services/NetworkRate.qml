import QtQuick
import Quickshell.Io
import "../logic/network-instrument.mjs" as Instrument

// Download and upload speed of the connection that carries the internet, with the last minute of
// readings, for the control centre's network instrument. Reads /proc/net/dev once a second, and only
// while a view holds it (acquire/release); preview reads nothing.
QtObject {
    id: root
    // The Network service: it names the connected device to measure.
    property var network: null
    property bool preview: false
    // Views that show the speeds right now.
    property var consumers: []
    readonly property bool live: !preview && consumers.length > 0 && interfaceName !== ""
    readonly property string interfaceName: Instrument.measuredInterface(network ? network.state : null)
    // Bytes per second, or null before two readings exist.
    property var download: null
    property var upload: null
    property var downloadHistory: []
    property var uploadHistory: []
    property var previous: null
    property real previousTime: 0

    function acquire(owner) {
        if (!owner || consumers.indexOf(owner) >= 0) return;
        consumers = consumers.concat([owner]);
    }
    function release(owner) {
        if (consumers.indexOf(owner) >= 0) consumers = consumers.filter(function(item) { return item !== owner; });
    }
    function reset() {
        previous = null;
        previousTime = 0;
        download = null;
        upload = null;
        downloadHistory = [];
        uploadHistory = [];
    }
    function sample(text) {
        if (!live) return;
        const now = Date.now();
        const bytes = Instrument.interfaceBytes(text, interfaceName);
        const elapsed = (now - previousTime) / 1000;
        if (bytes && previous && elapsed > 0 && bytes.received >= previous.received && bytes.sent >= previous.sent) {
            download = (bytes.received - previous.received) / elapsed;
            upload = (bytes.sent - previous.sent) / elapsed;
        } else {
            download = null;
            upload = null;
        }
        if (previous) {
            downloadHistory = Instrument.pushHistory(downloadHistory, download);
            uploadHistory = Instrument.pushHistory(uploadHistory, upload);
        }
        previous = bytes;
        previousTime = now;
    }
    onInterfaceNameChanged: reset()
    onLiveChanged: if (!live) reset()

    property FileView file: FileView {
        path: root.live ? "/proc/net/dev" : ""
        watchChanges: false
        printErrors: false
        onLoaded: root.sample(text())
        onLoadFailed: root.sample("")
    }
    property Timer ticker: Timer {
        interval: 1000
        repeat: true
        running: root.live
        onTriggered: root.file.reload()
    }
}
