pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.features.bar
import qs.features.resources

Rectangle {
    id: root
    width: 1000
    height: 650
    color: Theme.tokens.surface
    property string route: ""
    property bool displayGauges: true
    property var reportRows: []
    property var cards: []
    property var drmReport: null
    property bool stopped: false
    property string deliveryState: "sampling"
    property string problem: ""
    property var messages: ({})
    property var metrics: ({ cpuPercent: 0.638, gpus: cards,
             memory: {total: 32*1024**3,used:13*1024**3},rxBytesPerSecond:2744,txBytesPerSecond:922 })
    QtObject {
        id: svc
        function text(s, args) {
            let text = root.messages[s] || s;
            for (const k in (args || {})) text = text.split("{" + k + "}").join(args[k]);
            return text;
        }
    }
    property var tints: []
    Component {
        id: tintOverride
        QtObject {
            required property var icon
            required property string raster
            property Binding plain: Binding { target: icon; property: "symbolic"; value: false }
            property Binding image: Binding { target: icon; property: "source"; value: raster }
        }
    }
    function tint(icon, raster) { tints.push(tintOverride.createObject(root,{icon:icon,raster:raster})); }
    function clearTints() { for (const b of tints) b.destroy(); tints = []; }
    function showGauges() { route = ""; displayGauges = true; }
    function showInspector(r) { route = r; displayGauges = false; }
    function theme(light) { Theme.resolve({appearance: light ? "light":"dark",accent:"#8DA276",fontFamily:"Geist",reducedMotion:true}); }
    TelemetryDetails {
        id: gauges
        objectName: "test-gauges"
        x: 16; y: 12
        width: implicitWidth; height: implicitHeight
        visible: root.displayGauges
        value: root.metrics
        services: svc
        animated: false
        onInspectRequested: function(r) { root.showInspector(r); }
    }
    ResourceInspector {
        id: monitor
        anchors.fill: parent
        visible: !root.displayGauges
        services: svc
        resource: root.route || "cpu"
        history: root.reportRows
        gpuDevices: root.cards
        gpuReport: root.drmReport
        paused: root.stopped
        streamState: root.deliveryState
        problem: root.problem
        onRouteRequested: function(r) { root.route=r; }
        onTogglePauseRequested: root.stopped = !root.stopped
        onCloseRequested: root.showGauges()
    }
}
