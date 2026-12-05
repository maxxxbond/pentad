import QtQuick
import qs.theme
import qs.components

// A gamepad button and what it does in the game hub: a disc with the button's letter (A, B, X,
// Y) or a capsule (LB, RB), then the label. The face buttons take Xbox's colours as tints.
Row {
    id: hint
    property string button: 'a'
    property string label: ''
    readonly property bool bumper: button === 'lb' || button === 'rb'
    readonly property color hue: button === 'a' ? Theme.tokens.success : button === 'b' ? Theme.tokens.error
        : button === 'x' ? Theme.tokens.accent : button === 'y' ? Theme.tokens.warning : Theme.tokens.textMuted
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
            text: hint.button.toUpperCase()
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
