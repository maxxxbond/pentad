import QtQuick
import qs.theme
import qs.components
import "../../logic/gamepad.mjs" as Pad

// A gamepad button and what it does in the game hub: a disc with the button as it is named on the pad
// in use (A, B, X, Y on an Xbox pad; the cross, circle, square and triangle shapes on a PlayStation
// pad; B, A, X, Y on a Nintendo pad) or a capsule (LB, RB / L1, R1 / L, R), then the label. The tints
// come from the theme: the accent for the button that confirms, the error colour for the one that
// goes back, plain ink for the rest. A button that shows its pad button inside (HubActionButton)
// passes its own `hue` and `wellColor`.
Item {
    id: hint
    property string button: 'a'
    property string label: ''
    property bool showLabel: true
    // The pad family whose names to show (services/Gamepad.qml `family`).
    property string family: 'xbox'
    // The hub's zoom (GameHubView.qml stage), so the glyph is drawn sharp at its real size.
    property real zoom: 1
    // The disc: as large as a hub control, the glyph about half of it.
    property int disc: Metrics.space6 + Metrics.space2
    // A pointer can press the hint too: it does what the button would.
    signal clicked
    // Bumpers and the small View and Menu buttons are capsules with a short word.
    readonly property bool bumper: button === 'lb' || button === 'rb' || button === 'view' || button === 'menu'
    readonly property bool word: button === 'view' || button === 'menu'
    property color hue: button === 'a' ? Theme.tokens.accent : button === 'b' ? Theme.tokens.error : Theme.tokens.textStrong
    property color wellColor: bumper ? (hover.hovered && !labelled ? Theme.tokens.layerHover : Theme.tokens.layerWell) : Qt.alpha(hue, hover.hovered && !labelled ? 0.28 : 0.18)
    readonly property string shape: Pad.buttonShape(family, button)
    readonly property bool labelled: showLabel && label !== ''
    readonly property real labelledWidth: well.width + (label === '' ? 0
        : labelText.implicitWidth + line.spacing + Metrics.space1 + Metrics.space4)
    implicitWidth: labelled ? labelledWidth : well.width
    implicitHeight: disc + (labelled ? Metrics.space1 * 2 : 0)
    Accessible.role: Accessible.Button
    Accessible.name: label || Pad.buttonGlyph(family, button)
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
        spacing: Metrics.space3
        Rectangle {
            id: well
            anchors.verticalCenter: parent.verticalCenter
            width: hint.word ? Math.max(hint.disc + Metrics.space4, glyphText.implicitWidth + 2 * Metrics.space3) : hint.bumper ? hint.disc + Metrics.space4 : hint.disc
            height: hint.disc
            radius: height / 2
            color: hint.wellColor
            // The pad shapes take about 12.5 of their 20 px box; drawn this size, the shape covers just under
            // half the disc, like a letter does, and its middle is the disc's middle.
            PentadIcon {
                anchors.centerIn: parent
                visible: hint.shape !== ''
                source: hint.shape !== '' ? Qt.resolvedUrl('../../assets/icons/pentad/' + hint.shape + '-symbolic.svg') : ''
                pixelSize: Math.round(hint.disc * 0.46 * 20 / 12.5)
                rasterScale: hint.zoom
                color: hint.hue
            }
            HubCentredText {
                id: glyphText
                anchors.fill: parent
                visible: hint.shape === ''
                byInk: true
                // As on the pads themselves, the face letters are big and heavy: about half the disc.
                font.pixelSize: hint.bumper ? Math.round(hint.disc * 0.35) : Math.round(hint.disc * 0.55)
                font.weight: hint.bumper ? Font.DemiBold : Font.Bold
                color: hint.bumper ? Theme.tokens.textStrong : hint.hue
                text: Pad.buttonGlyph(hint.family, hint.button)
            }
        }
        // The label stands level with the disc: the middle of its capitals on the disc's middle.
        HubCentredText {
            id: labelText
            visible: hint.labelled
            height: hint.disc
            font.pixelSize: Metrics.textSection + Metrics.space1
            color: Theme.tokens.textStrong
            text: hint.label
        }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: hint.clicked() }
}
