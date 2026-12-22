import QtQuick
import qs.theme
import qs.components

// A large action of the game hub (Play, Clips): a capsule with its icon in a round well, the label,
// and at the end either a count (how many clips) or the pad button that presses it. The primary one
// is the surface's one accent fill; the others are a pane of ink over the game's picture. Everything sits on one middle line: the well, the
// capitals of the label and the end chip.
Item {
    id: action
    property string text: ''
    property url icon: ''
    property bool primary: false
    // In a narrow library warning, keep the guide and secondary actions near their explanation.
    property bool compact: false
    // At the end: a number, or the pad button (HubButtonHint `button`) of the pad in use.
    property string count: ''
    property string padButton: ''
    property string padFamily: 'xbox'
    property real zoom: 1
    // The hub's colours (HubTab.tokens), so Play takes the game's colour.
    property var tokens: Theme.tokens
    signal clicked
    readonly property color ink: primary ? action.tokens.onAccent : Qt.alpha(Theme.tokens.textStrong, 1)
    readonly property int well: compact ? Metrics.space6 : Metrics.controlLarge + Metrics.space1
    readonly property int chip: compact ? Metrics.space4 : Metrics.space6 + Metrics.space1
    readonly property bool ending: count !== '' || padButton !== ''
    // The well and the end chip sit concentric in the capsule: the same inset all round.
    readonly property int inset: (height - well) / 2
    implicitHeight: compact ? Metrics.controlMedium + Metrics.space1 : well + 2 * Metrics.space2
    implicitWidth: row.implicitWidth + inset + (ending ? (height - chip) / 2 : compact ? Metrics.space3 : Metrics.space6)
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
        color: action.tokens.accent
        // Pressed or under the pointer, the fill takes the usual state layer.
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Qt.alpha(action.tokens.onAccent, tap.pressed ? 0.12 : hover.hovered ? 0.06 : 0)
        }
    }
    Row {
        id: row
        x: action.inset
        anchors.verticalCenter: parent.verticalCenter
        spacing: action.compact ? Metrics.space2 : Metrics.space3
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: action.well
            height: action.well
            radius: width / 2
            color: Qt.alpha(action.ink, action.primary ? 0.14 : 0.1)
            PentadIcon {
                anchors.centerIn: parent
                source: action.icon
                pixelSize: action.compact ? Metrics.panelIcon : Metrics.space6 - Metrics.space1
                rasterScale: action.zoom
                color: action.ink
            }
        }
        HubCentredText {
            anchors.verticalCenter: parent.verticalCenter
            height: action.well
            font.pixelSize: action.compact ? Metrics.textBody : Metrics.textTitle + Metrics.space1 / 2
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
