import QtQuick
import qs.theme
import qs.components
import "../../logic/gamepad.mjs" as Pad

// A gamepad button and what it does in the game hub: a disc with the button as it is named on the pad
// in use (A, B, X, Y on an Xbox pad; the cross, circle, square and triangle shapes on a PlayStation
// pad; B, A, X, Y on a Nintendo pad) or a capsule (LB, RB / L1, R1 / L, R), then the label. The tints
// come from the theme: the accent for the button that confirms, the error colour for the one that
// goes back, plain ink for the rest.
Item {
    id: hint
    property string button: 'a'
    property string label: ''
    // The pad family whose names to show (services/Gamepad.qml `family`).
    property string family: 'xbox'
    // A pointer can press the hint too: it does what the button would.
    signal clicked
    readonly property bool bumper: button === 'lb' || button === 'rb'
    readonly property color hue: button === 'a' ? Theme.tokens.accent : button === 'b' ? Theme.tokens.error : Theme.tokens.textStrong
    readonly property string shape: Pad.buttonShape(family, button)
    readonly property bool labelled: label !== ''
    implicitWidth: line.implicitWidth + (labelled ? Metrics.space1 + Metrics.space3 : 0)
    implicitHeight: Metrics.controlSmall + (labelled ? Metrics.space1 * 2 : 0)
    Accessible.role: Accessible.Button
    Accessible.name: labelled ? label : Pad.buttonGlyph(family, button)
    Accessible.onPressAction: hint.clicked()

    // The capsule a labelled hint sits in; it lights under the pointer.
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        visible: hint.labelled
        color: tap.pressed ? Theme.tokens.layerPressed : hover.hovered ? Theme.tokens.layerHover : Theme.tokens.layerWell
        Behavior on color {
            enabled: !Theme.tokens.reducedMotion
            ColorAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
        }
    }
    Row {
        id: line
        x: hint.labelled ? Metrics.space1 : 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.space2
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: hint.bumper ? Metrics.controlSmall + Metrics.space4 : Metrics.controlSmall
            height: Metrics.controlSmall
            radius: height / 2
            color: hint.bumper ? (hover.hovered && !hint.labelled ? Theme.tokens.layerHover : Theme.tokens.layerWell) : Qt.alpha(hint.hue, hover.hovered && !hint.labelled ? 0.28 : 0.18)
            PentadIcon {
                anchors.centerIn: parent
                visible: hint.shape !== ''
                source: hint.shape !== '' ? Qt.resolvedUrl('../../assets/icons/pentad/' + hint.shape + '-symbolic.svg') : ''
                pixelSize: Metrics.space4
                color: hint.hue
            }
            PentadText {
                anchors.centerIn: parent
                visible: hint.shape === ''
                role: 'caption'
                solid: true
                font.weight: Font.Bold
                color: hint.bumper ? Theme.tokens.textStrong : hint.hue
                text: Pad.buttonGlyph(hint.family, hint.button)
            }
        }
        PentadText {
            anchors.verticalCenter: parent.verticalCenter
            visible: hint.labelled
            role: 'body'
            solid: true
            color: Theme.tokens.textStrong
            text: hint.label
        }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: hint.clicked() }
}
