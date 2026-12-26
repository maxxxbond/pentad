import QtQuick
import qs.features.resources

Item {
    id: harness
    width: 1000
    height: 650
    property int starts: 0
    property int stops: 0
    property var transport: null
    property alias feed: loader.item
    property string feedPath: ""
    Component {
        id: fake
        QtObject {
            required property string key
            required property string helperDir
            signal lineReady(string line)
            signal ended(int code)
            function begin() { harness.transport = this; ++harness.starts; }
            function halt() { ++harness.stops; }
        }
    }
    Loader {
        id: loader
        Component.onCompleted: setSource(harness.feedPath, { helperDir: "/fixture",
            streamFactory: fake, route: "cpu", shown: false })
    }
    QtObject {
        id: svc
        function text(s, args) {
            for (const k in (args || {})) s = s.split("{" + k + "}").join(args[k]);
            return s;
        }
    }
    ResourceInspector {
        id: monitor
        anchors.fill: parent
        services: svc
        resource: harness.feed ? harness.feed.route : "cpu"
        history: harness.feed ? harness.feed.history : []
        gpuDevices: [{id:"card3"},{id:"card8"}]
        gpuReport: harness.feed ? harness.feed.gpuReport : null
        streamState: harness.feed ? harness.feed.streamState : "inactive"
        paused: harness.feed ? harness.feed.paused : false
        problem: harness.feed ? harness.feed.error : ""
    }
    function setRoute(r) { feed.route = r; }
    function setShown(v) { feed.shown = v; }
    function setPaused(v) { feed.paused = v; }
    function setAllowed(v) { feed.samplingAllowed = v; }
    function report(line) { transport.lineReady(line); }
    function staleLineAfterSwitch(route, line) {
        const old = transport;
        feed.route = route;
        old.lineReady(line);
    }
    function finish(code) { transport.ended(code); }
    function errorMessage() { return feed.error; }
    function count() { return feed.history.length; }
    function card() { return feed.gpuReport ? feed.gpuReport.deviceId : ""; }
    function unload() { loader.active = false; }
}
