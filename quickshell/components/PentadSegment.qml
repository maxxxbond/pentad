pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// One target for both tab strips and discrete choices. The host owns focus,
// selection and motion. The ink can follow a dragged pill before it commits.
Item {
    id: segment
    required property int index
    required property var modelData
    required property bool selected
    required property bool activateOnPress
    required property bool rtl
    property bool highlighted: selected
    property bool tabList: false
    // Opt-in from navigation strips only; value/radio controls retain their existing look and click policy.
    property bool navigationFeedback: false
    property color selectedInk: Theme.tokens.text
    property real rasterScale: 1
    property real markSize: Metrics.space1
    readonly property string iconSource: modelData.icon !== undefined ? String(modelData.icon) : ""
    readonly property bool iconOnly: iconSource !== "" && modelData.iconOnly === true
    readonly property bool marked: modelData.marked === true && !iconOnly
    property color foreground: highlighted ? selectedInk : hover.hovered || (navigationFeedback && tap.pressed) ? Theme.tokens.text : Theme.tokens.textMuted
    signal activated()

    Accessible.name: modelData.label
    Accessible.description: modelData.description !== undefined ? String(modelData.description) : ""
    Accessible.role: tabList ? Accessible.PageTab : Accessible.RadioButton
    Accessible.selected: tabList && selected
    Accessible.checked: !tabList && selected
    Behavior on foreground {
        enabled: segment.visible && !Theme.tokens.reducedMotion
        PentadColorAnimation { speed: "fast" }
    }

    // No extra shape or effect is instantiated in the radio/value path.
    Loader {
        anchors.fill: parent
        active: segment.navigationFeedback
        visible: tap.pressed || hover.hovered
        sourceComponent: ContinuousSurface {
            capsule: true
            clipContent: false
            rasterScale: segment.rasterScale
            fill: tap.pressed ? Theme.tokens.layerPressed : Theme.tokens.layerHover
        }
    }
    Row {
        id: content
        anchors.centerIn: parent
        spacing: Metrics.space2
        layoutDirection: segment.rtl ? Qt.RightToLeft : Qt.LeftToRight
        PentadIcon {
            visible: segment.iconSource !== "" && segment.width >= pixelSize
            source: segment.iconSource
            pixelSize: Metrics.statusIcon
            rasterScale: segment.rasterScale
            color: segment.foreground
            anchors.verticalCenter: parent.verticalCenter
        }
        Row {
            visible: !segment.iconOnly
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space1
            layoutDirection: content.layoutDirection
            PentadText {
                width: Math.min(implicitWidth, Math.max(0, segment.width - 2 * Metrics.space2
                    - (segment.iconSource !== "" ? Metrics.statusIcon + content.spacing : 0)
                    - (segment.marked ? segment.markSize + Metrics.space1 : 0)))
                text: segment.modelData.label
                color: segment.foreground
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
                Accessible.ignored: true
            }
            Rectangle {
                visible: segment.marked && segment.width >= width + (segment.iconSource !== "" ? Metrics.statusIcon + content.spacing : 0)
                anchors.verticalCenter: parent.verticalCenter
                width: segment.markSize
                height: width
                radius: width / 2
                color: Theme.tokens.accent
            }
        }
    }
    Loader {
        anchors.fill: parent
        active: segment.iconOnly
        sourceComponent: Item {
            PentadHint {
                text: segment.modelData.label
                shown: hover.hovered
            }
        }
    }
    HoverHandler { id: hover; enabled: segment.enabled; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        id: tap
        enabled: segment.enabled
        onPressedChanged: if (pressed && segment.activateOnPress) segment.activated()
        onTapped: if (!segment.activateOnPress) segment.activated()
    }
}
