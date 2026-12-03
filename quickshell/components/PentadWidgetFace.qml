pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// A widget's face in one of the five sections. The section decides the shape, the widget only
// names its parts: an icon, a short reading (`value`), a longer line (`detail`) and its `title`.
//   On the bar (`menu: false`): a 28 px capsule. "icon" shows the icon, "label" adds the reading,
//   "full" adds the detail line.
//   In a menu (`menu: true`): no fill of its own, the menu frames it. "icon" is one line with the
//   title and the reading, "row" adds the detail under the title, "tile" sets the reading large.
// A widget that draws its faces with this looks at home in every section it is dropped into.
Item {
    id: root
    property bool menu: false
    property string size: menu ? "row" : "label"
    property url iconSource: ""
    property string title: ""
    property string value: ""
    property string detail: ""
    // Whether a press does something; a face that only shows a reading stays still under the pointer.
    property bool interactive: false
    property bool active: false
    signal activated

    readonly property bool hasIcon: iconSource.toString() !== ""
    readonly property bool showValue: value !== "" && (menu || size !== "icon" || !hasIcon)
    readonly property bool showDetail: detail !== "" && (menu ? size !== "icon" : size === "full")
    readonly property bool tile: menu && size === "tile"
    readonly property alias capsuleItem: capsule
    readonly property int well: 32

    implicitWidth: menu ? 240 : capsule.width
    implicitHeight: menu ? (tile ? tileFace.implicitHeight : rowFace.implicitHeight) : Metrics.panelControl

    Accessible.role: interactive ? Accessible.Button : Accessible.StaticText
    Accessible.name: [title, value, detail].filter(function (part) {
        return part !== "";
    }).join(", ")
    Accessible.onPressAction: if (interactive)
        root.activated()
    activeFocusOnTab: interactive
    Keys.onPressed: function (event) {
        if (!root.interactive || (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space))
            return;
        root.activated();
        event.accepted = true;
    }

    HoverHandler {
        id: hover
        enabled: root.interactive
    }
    TapHandler {
        id: tap
        enabled: root.interactive
        acceptedButtons: Qt.LeftButton
        onTapped: root.activated()
    }

    // The bar capsule.
    Rectangle {
        id: capsule
        visible: !root.menu
        anchors.verticalCenter: parent.verticalCenter
        height: Metrics.panelControl
        width: Math.max(height, barRow.implicitWidth + 2 * (root.showValue || root.showDetail ? Metrics.space3 - 2 : Metrics.space1))
        radius: Metrics.radiusPill
        color: root.active ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: tap.pressed ? Theme.tokens.layerPressed : hover.hovered ? Theme.tokens.layerHover : "transparent"
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -Metrics.focusRing
            radius: height / 2
            color: "transparent"
            border.width: Metrics.focusRing
            border.color: Theme.tokens.accent
            visible: root.activeFocus && root.interactive
        }
        Row {
            id: barRow
            anchors.centerIn: parent
            spacing: Metrics.space2 - 2
            PentadIcon {
                visible: root.hasIcon
                anchors.verticalCenter: parent.verticalCenter
                source: root.iconSource
                pixelSize: Metrics.panelIcon + 2
                color: Theme.tokens.textStrong
            }
            PentadText {
                visible: root.showValue
                anchors.verticalCenter: parent.verticalCenter
                text: root.value
                color: Theme.tokens.textStrong
                font.pixelSize: Metrics.panelFont
                font.features: ({
                        tnum: 1
                    })
                wrapMode: Text.NoWrap
            }
            PentadText {
                visible: root.showDetail
                anchors.verticalCenter: parent.verticalCenter
                text: root.detail
                color: Theme.tokens.textMuted
                font.pixelSize: Metrics.panelFont
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                width: Math.min(implicitWidth, 180)
            }
        }
    }

    // The menu row: icon well, title over detail, reading at the far end.
    Item {
        id: rowFace
        visible: root.menu && !root.tile
        width: root.width
        implicitHeight: Math.max(root.well, stack.height)
        height: implicitHeight
        Rectangle {
            id: rowWell
            visible: root.hasIcon
            width: root.well
            height: root.well
            radius: Metrics.radiusMedium
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.tokens.layerWell
            PentadIcon {
                anchors.centerIn: parent
                source: root.iconSource
                pixelSize: Metrics.statusIcon
            }
        }
        Column {
            id: stack
            anchors.left: parent.left
            anchors.leftMargin: root.hasIcon ? root.well + Metrics.space3 : 0
            anchors.right: rowValue.left
            anchors.rightMargin: Metrics.space3
            anchors.verticalCenter: parent.verticalCenter
            PentadText {
                width: parent.width
                text: root.title
                solid: root.showDetail
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
            PentadText {
                visible: root.showDetail
                width: parent.width
                text: root.detail
                role: "caption"
                color: Theme.tokens.textMuted
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
        }
        PentadText {
            id: rowValue
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: root.value
            role: "section"
            color: Theme.tokens.textStrong
            font.features: ({
                    tnum: 1
                })
            wrapMode: Text.NoWrap
        }
    }

    // The menu tile: the same well and title on the first line, the reading set large under it.
    Column {
        id: tileFace
        visible: root.tile
        width: root.width
        spacing: Metrics.space2
        Item {
            width: parent.width
            height: root.well
            Rectangle {
                id: tileWell
                visible: root.hasIcon
                width: root.well
                height: root.well
                radius: Metrics.radiusMedium
                color: Theme.tokens.layerWell
                PentadIcon {
                    anchors.centerIn: parent
                    source: root.iconSource
                    pixelSize: Metrics.statusIcon
                }
            }
            PentadText {
                anchors.left: parent.left
                anchors.leftMargin: root.hasIcon ? root.well + Metrics.space3 : 0
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.title
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
        }
        PentadText {
            width: parent.width
            text: root.value
            role: "display"
            solid: true
            color: Theme.tokens.textStrong
            font.features: ({
                    tnum: 1
                })
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
        PentadText {
            visible: root.detail !== ""
            width: parent.width
            text: root.detail
            role: "caption"
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
    }
}
