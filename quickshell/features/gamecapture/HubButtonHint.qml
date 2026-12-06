import QtQuick
import qs.theme
import qs.components
import "../../logic/gamepad.mjs" as Pad

// A gamepad button and what it does in the game hub: a disc with the button's name on the pad in use
// (A, B, X, Y on an Xbox pad; ✕, ○, □, △ on a PlayStation pad; B, A, X, Y on a Nintendo pad) or a
// capsule (LB, RB / L1, R1 / L, R), then the label. The face buttons take their pad's colours as tints.
Row {
    id: hint
    property string button: 'a'
    property string label: ''
    // The pad family whose names to show (services/Gamepad.qml `family`).
    property string family: 'xbox'
    readonly property bool bumper: button === 'lb' || button === 'rb'
    readonly property var hues: family === 'playstation'
        ? { a: Theme.tokens.accent, b: Theme.tokens.error, x: Theme.tokens.warning, y: Theme.tokens.success }
        : family === 'nintendo' ? { a: Theme.tokens.textMuted, b: Theme.tokens.textMuted, x: Theme.tokens.textMuted, y: Theme.tokens.textMuted }
        : { a: Theme.tokens.success, b: Theme.tokens.error, x: Theme.tokens.accent, y: Theme.tokens.warning }
    readonly property color hue: hues[button] || Theme.tokens.textMuted
    spacing: Metrics.space2
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: hint.bumper ? Metrics.controlSmall + Metrics.space3 : Metrics.controlSmall
        height: Metrics.controlSmall
        radius: height / 2
        color: hint.bumper ? Theme.tokens.surfaceRaised : Qt.alpha(hint.hue, 0.22)
        PentadText {
            anchors.centerIn: parent
            role: 'caption'
            solid: true
            font.weight: Font.Bold
            color: hint.bumper ? Theme.tokens.textMuted : hint.hue
            text: Pad.buttonGlyph(hint.family, hint.button)
        }
    }
    PentadText {
        anchors.verticalCenter: parent.verticalCenter
        visible: hint.label !== ''
        role: 'body'
        solid: true
        color: Theme.tokens.textMuted
        text: hint.label
    }
}
