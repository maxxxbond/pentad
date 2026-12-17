import QtQuick
import qs.components
import qs.theme

// One small widget of the center panel: a header line (icon, name, a trailing note) and its content, on
// the card that logic/center-panel.mjs gives it (the panel draws the card under it). A widget that
// does one thing on a press says so with `pressable`; the whole cell is then its button and lights up
// under the pointer.
Item {
    id: card
    // The widget's box from logic/center-panel.mjs, or null while it has nothing to show.
    property var box: null
    property bool pressable: false
    // Lit without the pointer: a file is held over the widget, a drop just landed.
    property bool highlighted: false
    property string accessibleName: ""
    property url icon: ""
    property color iconColor: Theme.tokens.textMuted
    property string title: ""
    property string trailing: ""
    // Folded with others into one cell, the widget is one line: its icon, its name and this value.
    property string lineValue: ""
    // The corner of the card the panel draws under it; its focus edge and hover wash follow it.
    property real cornerRadius: Metrics.radiusBlock
    readonly property bool line: !!box && box.height < 60
    // The sheet's side inset and the room its header takes.
    readonly property int padding: Metrics.space4 + Metrics.space1
    readonly property int topPadding: Metrics.space4
    readonly property int headerHeight: Metrics.space5
    readonly property int contentY: topPadding + (title !== "" ? headerHeight + 2 : 0)
    // A value's line and a caption's line, so every widget's words stand on the same lines.
    readonly property int valueLine: 26
    readonly property int captionLine: Metrics.space4
    readonly property bool hovered: hover.hovered
    signal activated
    visible: !!box
    x: box ? box.x : 0
    y: box ? box.y : 0
    width: box ? box.width : 0
    height: box ? box.height : 0
    Accessible.role: pressable ? Accessible.Button : Accessible.Grouping
    Accessible.name: accessibleName
    Accessible.onPressAction: if (pressable)
        card.activated()
    // A pressable card is a button for the keyboard too: Tab reaches it, Enter or Space presses it. Only
    // the keyboard gives an Item focus, so its edge shows for keyboard focus only.
    activeFocusOnTab: pressable && visible
    Keys.onPressed: function (event) {
        if (!card.pressable || (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space))
            return;
        card.activated();
        event.accepted = true;
    }
    Rectangle {
        objectName: "center-card-focus-edge"
        anchors.fill: parent
        visible: card.activeFocus
        z: 2
        radius: card.cornerRadius
        color: "transparent"
        border.width: Metrics.focusRing
        border.color: Theme.tokens.accent
    }

    Rectangle {
        anchors.fill: parent
        radius: card.cornerRadius
        color: Theme.tokens.text
        opacity: card.highlighted || card.pressable && hover.hovered ? Metrics.stateHover : 0
        Behavior on opacity {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation {
                duration: Motion.stateDuration
            }
        }
    }
    Item {
        objectName: "center-card-header"
        visible: card.title !== ""
        x: card.padding
        y: card.line ? Math.round((card.height - height) / 2) : card.topPadding
        width: card.width - 2 * card.padding
        height: card.headerHeight
        PentadIcon {
            id: headerIcon
            anchors.verticalCenter: parent.verticalCenter
            visible: String(card.icon) !== ""
            source: card.icon
            pixelSize: Metrics.exposedIcon
            color: card.iconColor
        }
        PentadText {
            anchors.verticalCenter: parent.verticalCenter
            x: headerIcon.visible ? headerIcon.width + Metrics.space2 : 0
            width: parent.width - x - (trailingText.visible ? trailingText.implicitWidth + Metrics.space2 : 0)
            text: card.title
            font.weight: Font.Medium
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }
        PentadText {
            id: trailingText
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ""
            text: card.line ? card.lineValue : card.trailing
            role: card.line ? "body" : "caption"
            color: card.line ? Theme.tokens.text : Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            font.features: {
                "tnum": 1
            }
            renderType: Text.NativeRendering
        }
    }
    HoverHandler {
        id: hover
        enabled: card.pressable
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        enabled: card.pressable
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: card.activated()
    }
}
