import QtQuick
import qs.components
import qs.theme
import "../../logic/signal-path.mjs" as Rules

// What the output device gets from this player, such as "96 kHz · 24 bit". Empty when that is not
// certain. Shown only while Pentad follows the track's sample rate (Settings → Sound).
PentadText {
    id: root
    required property var services
    property string player: ""
    property string consumerId: "sound-format"
    readonly property var source: services.soundPath || null
    readonly property string format: wanted && source.known ? Rules.deviceText(Rules.pathOfPlayer(source.paths, player)) : ""
    property var held: null
    readonly property bool wanted: !!source && source.following && !!root.parent && root.parent.visible
    onWantedChanged: hold()
    Component.onCompleted: hold()
    Component.onDestruction: if (held)
        held.release(consumerId)
    function hold() {
        if (wanted && !held) {
            held = source;
            held.acquire(consumerId);
        } else if (!wanted && held) {
            held.release(consumerId);
            held = null;
        }
    }
    objectName: "music-player-format"
    visible: format !== ""
    role: "body"
    text: "· " + format
    color: Theme.tokens.textMuted
    font.features: ({
            "tnum": 1
        })
}
