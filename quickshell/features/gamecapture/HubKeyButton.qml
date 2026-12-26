import QtQuick
import qs.theme
import qs.components

// An action on the game hub's Now tab: a capsule with an icon, its words, and at the end the key that
// does the same without the hub (or the pad's button while a pad is in use). The primary one carries the hub's
// accent; there is one on the tab. The others are a pane of ink over the game's picture.
Item {
    id: action
    property string text: ''
    property string accessibleName: text
    property url icon: ''
    property bool primary: false
    // The icon in the error colour: a recording runs.
    property bool live: false
    // 'Alt+F9', as services/Hotkeys.qml keyFor() writes it; '' for no key.
    property string keys: ''
    // False while the key would press something else: Enter with the focus on another button.
    property bool keysLive: true
    property string padButton: ''
    property string padFamily: 'xbox'
    property bool compact: false
    property bool focused: false
    property real zoom: 1
    property var tokens: Theme.tokens
    // What A does here for the hub's button hints ('' for its usual word).
    property string hint: ''
    signal clicked
    readonly property color ink: primary && enabled ? tokens.onAccent : tokens.text
    readonly property int inset: compact ? Metrics.space3 : Metrics.space5
    readonly property int chip: compact ? Metrics.space5 : Metrics.controlSmall
    implicitHeight: compact ? Metrics.controlLarge : 2 * Metrics.space6
    implicitWidth: row.implicitWidth + 2 * inset
    opacity: enabled ? 1 : 0.5
    Accessible.role: Accessible.Button
    Accessible.name: accessibleName
    Accessible.onPressAction: if (action.enabled) action.clicked()

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: action.primary && action.enabled ? action.tokens.accent : Qt.alpha(action.tokens.text, 0.12)
        // Pressed or under the pointer, the usual state layer in the ink's colour.
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Qt.alpha(action.ink, tap.pressed ? 0.12 : hover.hovered && action.enabled ? 0.06 : 0)
        }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: action.compact ? Metrics.space2 : Metrics.space3
        PentadIcon {
            anchors.verticalCenter: parent.verticalCenter
            visible: action.icon.toString() !== ''
            source: action.icon
            pixelSize: action.compact ? Metrics.statusIcon : Metrics.space5
            rasterScale: action.zoom
            color: action.live ? action.tokens.error : action.ink
        }
        HubCentredText {
            anchors.verticalCenter: parent.verticalCenter
            height: action.chip
            font.pixelSize: action.compact ? Metrics.textBody : action.primary ? Metrics.textTitle + 2 : Metrics.textTitle - 1
            font.weight: action.primary ? Font.DemiBold : Font.Medium
            font.features: { 'tnum': 1 }
            color: action.ink
            text: action.text
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            visible: action.keys !== '' && action.padButton === ''
            width: legend.implicitWidth + 2 * Metrics.space2
            height: action.chip
            radius: Metrics.radiusMedium
            color: Qt.alpha(action.ink, 0.14)
            opacity: action.keysLive ? 1 : 0.4
            HubCentredText {
                id: legend
                anchors.centerIn: parent
                font.pixelSize: action.compact ? Metrics.textCaption : Metrics.textBody + 1
                font.weight: Font.Medium
                color: action.ink
                text: action.keys.split('+').join(' ')
            }
        }
        HubButtonHint {
            anchors.verticalCenter: parent.verticalCenter
            visible: action.padButton !== ''
            button: action.padButton || 'x'
            family: action.padFamily
            disc: action.chip
            zoom: action.zoom
            hue: action.ink
            wellColor: Qt.alpha(action.ink, 0.14)
            enabled: false
        }
    }
    // The primary one keeps its size: it is where the focus starts, so it must not stand out of line at rest.
    HubFocusRing { shown: action.focused; grow: action.primary ? 1 : 1.04 }
    HoverHandler { id: hover; cursorShape: action.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    TapHandler { id: tap; enabled: action.enabled; onTapped: action.clicked() }
}
