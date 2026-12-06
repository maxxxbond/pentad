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
    // The hub's zoom (GameHubView.qml stage), so the glyph is drawn sharp at its real size.
    property real zoom: 1
    // The disc: as large as a hub control, the glyph about two thirds of it.
    readonly property int disc: Metrics.space6 + Metrics.space2
    // A pointer can press the hint too: it does what the button would.
    signal clicked
    readonly property bool bumper: button === 'lb' || button === 'rb'
    readonly property color hue: button === 'a' ? Theme.tokens.accent : button === 'b' ? Theme.tokens.error : Theme.tokens.textStrong
    readonly property string shape: Pad.buttonShape(family, button)
    readonly property bool labelled: label !== ''
    implicitWidth: line.implicitWidth + (labelled ? Metrics.space1 + Metrics.space4 : 0)
    implicitHeight: disc + (labelled ? Metrics.space1 * 2 : 0)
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
            id: well
            anchors.verticalCenter: parent.verticalCenter
            width: hint.bumper ? hint.disc + Metrics.space4 : hint.disc
            height: hint.disc
            radius: height / 2
            color: hint.bumper ? (hover.hovered && !hint.labelled ? Theme.tokens.layerHover : Theme.tokens.layerWell) : Qt.alpha(hint.hue, hover.hovered && !hint.labelled ? 0.28 : 0.18)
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
            // A letter is centred by its ink, not by the font's line box: a capital's box has the
            // descender space under it, so a box-centred letter sits high.
            TextMetrics {
                id: ink
                font: glyph.font
                text: glyph.text
            }
            PentadText {
                id: glyph
                visible: hint.shape === ''
                wrapMode: Text.NoWrap
                font.pixelSize: hint.bumper ? Metrics.textBody : Metrics.textSection
                font.weight: Font.DemiBold
                color: hint.bumper ? Theme.tokens.textStrong : hint.hue
                text: Pad.buttonGlyph(hint.family, hint.button)
                x: Math.round((well.width - ink.tightBoundingRect.width) / 2 - ink.tightBoundingRect.x)
                y: Math.round((well.height - ink.tightBoundingRect.height) / 2 - ink.tightBoundingRect.y - baselineOffset)
            }
        }
        // The label stands level with the disc: the middle of its capitals on the disc's middle.
        Item {
            visible: hint.labelled
            width: words.implicitWidth
            height: hint.disc
            TextMetrics {
                id: capital
                font: words.font
                text: 'H'
            }
            PentadText {
                id: words
                role: 'section'
                color: Theme.tokens.textStrong
                wrapMode: Text.NoWrap
                text: hint.label
                y: Math.round((hint.disc - capital.tightBoundingRect.height) / 2 - capital.tightBoundingRect.y - baselineOffset)
            }
        }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: hint.clicked() }
}
