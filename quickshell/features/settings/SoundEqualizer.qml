pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/sound-filters.mjs" as Rules

// Ten bands to drag up and down over the curve they make together. A band moves by a drag anywhere
// in its column, the wheel or the arrow keys; a double click or Home sets it back to 0.
Item {
    id: root
    property var services: null
    property var gains: []
    property var bands: []
    property bool requestedEnabled: true
    signal moved(int index, real gain)
    implicitWidth: 10 * Metrics.controlLarge
    implicitHeight: 220
    opacity: requestedEnabled ? 1 : Metrics.stateDisabled

    readonly property real handle: Metrics.space4
    readonly property real plotTop: caption.height + Metrics.space2 + handle / 2
    readonly property real plotHeight: height - 2 * plotTop
    readonly property real columnWidth: width / Rules.EQ_FREQUENCIES.length

    function t(source, args) {
        return services ? services.text(source, args) : source;
    }
    function snapped(gain) {
        return Math.max(-Rules.EQ_RANGE, Math.min(Rules.EQ_RANGE, Math.round(gain * 2) / 2));
    }
    // Sizes the rows of numbers above and below the bands.
    PentadText {
        id: caption
        visible: false
        role: "caption"
        text: "0"
    }

    SoundCurve {
        y: root.plotTop
        width: root.width
        height: root.plotHeight
        bands: root.bands
        color: Theme.tokens.textMuted
    }
    Row {
        Repeater {
            model: Rules.EQ_FREQUENCIES
            delegate: Item {
                id: band
                required property int index
                required property int modelData
                readonly property real gain: Number(root.gains[index]) || 0
                readonly property real level: 0.5 - gain / (2 * Rules.EQ_RANGE)
                readonly property bool engaged: drag.pressed || hover.hovered || activeFocus
                objectName: "settings-equalizer-band-" + modelData
                width: root.columnWidth
                height: root.height
                activeFocusOnTab: root.requestedEnabled
                Accessible.role: Accessible.Slider
                Accessible.name: root.t("{frequency} Hz", {
                    frequency: modelData
                })
                Accessible.description: gainText.text
                Accessible.focusable: true
                Accessible.onIncreaseAction: move(gain + 1)
                Accessible.onDecreaseAction: move(gain - 1)
                Keys.onUpPressed: move(gain + 1)
                Keys.onDownPressed: move(gain - 1)
                Keys.onPressed: function (event) {
                    if (event.key !== Qt.Key_Home)
                        return;
                    move(0);
                    event.accepted = true;
                }
                function move(value) {
                    const next = root.snapped(value);
                    if (root.requestedEnabled && next !== gain)
                        root.moved(index, next);
                }
                PentadText {
                    id: gainText
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    role: "caption"
                    text: Rules.gainText(band.gain)
                    color: band.gain !== 0 || band.engaged ? Theme.tokens.text : Theme.tokens.textMuted
                    font.features: ({
                            "tnum": 1
                        })
                }
                Rectangle {
                    id: track
                    x: Math.round((parent.width - width) / 2)
                    y: root.plotTop
                    width: Metrics.space1
                    height: root.plotHeight
                    radius: width / 2
                    color: Qt.alpha(Theme.tokens.text, Metrics.trackRest)
                    Rectangle {
                        y: Math.min(band.level, 0.5) * parent.height
                        width: parent.width
                        height: Math.abs(band.level - 0.5) * parent.height
                        color: Theme.tokens.accent
                    }
                }
                Rectangle {
                    anchors.centerIn: knob
                    visible: band.activeFocus && !drag.pressed
                    width: knob.width + 2 * (Metrics.focusRing + 2)
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: Metrics.focusRing
                    border.color: Theme.tokens.accent
                }
                Rectangle {
                    id: knob
                    x: Math.round((parent.width - width) / 2)
                    y: root.plotTop + band.level * root.plotHeight - height / 2
                    width: root.handle
                    height: width
                    radius: width / 2
                    color: Theme.tokens.accent
                }
                PentadText {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    role: "caption"
                    text: Rules.frequencyText(band.modelData)
                    color: Theme.tokens.textMuted
                }
                HoverHandler {
                    id: hover
                    enabled: root.requestedEnabled
                    cursorShape: Qt.SizeVerCursor
                }
                MouseArea {
                    id: drag
                    anchors.fill: parent
                    enabled: root.requestedEnabled
                    // The page scrolls by the wheel and the touchpad; a drag here belongs to the band.
                    preventStealing: true
                    // Where the hand took the knob, so it does not jump to the pointer.
                    property real grab: 0
                    function gainAt(y) {
                        return Rules.EQ_RANGE * (1 - 2 * (y - root.plotTop) / root.plotHeight);
                    }
                    onPressed: function (mouse) {
                        const onKnob = Math.abs(mouse.y - (knob.y + knob.height / 2)) <= knob.height;
                        grab = onKnob ? band.gain - gainAt(mouse.y) : 0;
                        band.move(gainAt(mouse.y) + grab);
                    }
                    onPositionChanged: function (mouse) {
                        if (pressed)
                            band.move(gainAt(mouse.y) + grab);
                    }
                    onDoubleClicked: band.move(0)
                }
            }
        }
    }
}
