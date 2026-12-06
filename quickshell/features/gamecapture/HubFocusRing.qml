import QtQuick
import qs.theme

// What a gamepad or the arrow keys would press in the game hub, marked without an outline (the shell
// is borderless): the item grows a little and comes forward, and a control also lights with the hover
// layer, as if the pointer were on it. A picture (`lift`) only grows. Put it inside the item.
Item {
    id: mark
    property bool shown: false
    property bool lift: false
    property real cornerRadius: Metrics.radiusPill
    // How much the item grows while marked; a large picture grows less.
    property real grow: lift ? 1.05 : 1.08
    anchors.fill: parent
    z: 10

    Rectangle {
        anchors.fill: parent
        radius: mark.cornerRadius >= Metrics.radiusPill ? height / 2 : mark.cornerRadius
        color: Theme.tokens.layerHover
        visible: !mark.lift
        opacity: mark.shown ? 1 : 0
        Behavior on opacity {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
        }
    }
    Binding {
        target: mark.parent
        property: 'scale'
        value: mark.shown ? mark.grow : 1
        when: !!mark.parent
    }
    Binding {
        target: mark.parent
        property: 'z'
        value: mark.shown ? 1 : 0
        when: !!mark.parent
    }
}
