import QtQuick
import qs.services
import qs.theme

Item {
    id: demo
    property bool safe: false
    property bool master: true
    property bool ratchet: true
    property bool muted: false
    property int level: 60
    property real volume: 0.5
    readonly property alias busy: host.dialPlayer.running
    readonly property bool allowed: host.ratchetEnabled
    function request() { return host.playRatchet(); }
    function finish() { host.dialPlayer.running = false; }
    function reduce(on) { Theme.resolve({appearance:"dark",accent:"#a8bf90",fontFamily:"Geist",reducedMotion:on}); }
    Sounds {
        id: host
        desktop: null; screenshot: null; jobs: null
        safeMode: demo.safe
        config: QtObject { property var documents: ({interface: {sounds:demo.master, soundRatchet:demo.ratchet, soundVolume:demo.level}}) }
        audio: QtObject {
            property double contextualFeedbackUntil: 0
            property var state: ({kind:"ready",value:{output:{id:"sink",muted:demo.muted,volume:demo.volume}}})
        }
        Component.onCompleted: ready = true
    }
}
