import QtQuick
import QtQuick.Effects
import qs.theme
import qs.components

// A large action of the game hub (Play, Clips): a capsule with its icon in a round well, the label,
// and at the end either a count (how many clips) or the pad button that presses it. The primary one
// is the surface's one accent fill, lit from above and glowing in its own colour; the others are a
// pane of frosted ink over the game's picture. Everything sits on one middle line: the well, the
// capitals of the label and the end chip.
Item {
    id: action
    property string text: ''
    property url icon: ''
    property bool primary: false
    // At the end: a number, or the pad button (HubButtonHint `button`) of the pad in use.
    property string count: ''
    property string padButton: ''
    property string padFamily: 'xbox'
    property real zoom: 1
    signal clicked
    readonly property color ink: primary ? Theme.tokens.onAccent : Qt.alpha(Theme.tokens.textStrong, 1)
    readonly property int well: Metrics.controlLarge + Metrics.space1
    readonly property int chip: Metrics.space6 + Metrics.space1
    readonly property bool ending: count !== '' || padButton !== ''
    // The well and the end chip sit concentric in the capsule: the same inset all round.
    readonly property int inset: (height - well) / 2
    implicitHeight: well + 2 * Metrics.space2
    implicitWidth: row.implicitWidth + inset + (ending ? (height - chip) / 2 : Metrics.space6)
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: action.clicked()

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        visible: !action.primary
        color: Qt.alpha(Theme.tokens.textStrong, tap.pressed ? 0.2 : hover.hovered ? 0.16 : 0.12)
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        visible: action.primary
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.lighter(Theme.tokens.accent, 1.12) }
            GradientStop { position: 0.55; color: Theme.tokens.accent }
            GradientStop { position: 1; color: Qt.darker(Theme.tokens.accent, 1.06) }
        }
        layer.enabled: action.primary
        layer.effect: MultiEffect {
            autoPaddingEnabled: true
            shadowEnabled: true
            shadowColor: Theme.tokens.accent
            shadowOpacity: 0.45
            shadowBlur: 1
            blurMax: Metrics.space6
            shadowVerticalOffset: Metrics.space3
        }
        // Pressed or under the pointer, the fill takes the usual state layer.
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Qt.alpha(Theme.tokens.onAccent, tap.pressed ? 0.12 : hover.hovered ? 0.06 : 0)
        }
    }
    Row {
        id: row
        x: action.inset
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.space3
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: action.well
            height: action.well
            radius: width / 2
            color: Qt.alpha(action.ink, action.primary ? 0.14 : 0.1)
            PentadIcon {
                anchors.centerIn: parent
                source: action.icon
                pixelSize: Metrics.space6 - Metrics.space1
                rasterScale: action.zoom
                color: action.ink
            }
        }
        HubCentredText {
            anchors.verticalCenter: parent.verticalCenter
            height: action.well
            font.pixelSize: Metrics.textTitle + Metrics.space1 / 2
            font.weight: Font.DemiBold
            color: action.ink
            text: action.text
        }
        // A short gap before the end chip, so it reads as a tag of the button and not a second word.
        Item {
            visible: action.ending
            width: 1
            height: 1
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            visible: action.count !== ''
            width: Math.max(action.chip, number.implicitWidth + 2 * Metrics.space3)
            height: action.chip
            radius: height / 2
            color: Qt.alpha(action.ink, 0.14)
            HubCentredText {
                id: number
                anchors.fill: parent
                byInk: true
                font.pixelSize: Metrics.textSection + Metrics.space1 / 2
                font.weight: Font.Medium
                font.features: { 'tnum': 1 }
                color: action.ink
                text: action.count
            }
        }
        HubButtonHint {
            anchors.verticalCenter: parent.verticalCenter
            visible: action.count === '' && action.padButton !== ''
            button: action.padButton
            family: action.padFamily
            disc: action.chip
            zoom: action.zoom
            hue: action.ink
            wellColor: Qt.alpha(action.ink, 0.12)
            enabled: false
        }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: action.clicked() }
}
