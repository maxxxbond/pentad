pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.plugins
import qs.theme

// A widget as it looks in one section, for the layout editor: the widget's own view, drawn with the
// section's context and size, so a place shows the real thing before the widget lands there. A
// widget already in the layout lends its instance (its controller and state); one that is not gets
// a preview instance of its own. When the view draws nothing (or cannot load), a face with the
// widget's icon and name stands in, shaped by the section. It takes no input: the editor's covers
// above it carry and choose.
Item {
    id: root
    required property var services
    required property string moduleId
    // The placed instance to show, or "" for a widget that is not placed yet.
    property string instanceId: ""
    property var settings: ({})
    // The section it is shown in and the slot it takes there.
    required property string zone
    required property string slot
    property string size: ""
    property string outputId: ""
    // The state to show ("ready", "unavailable" or "error"), or "" for the widget's own. A view that
    // draws the states says so with `previewStates: true`; the stand-in face draws them always.
    property string previewState: ""
    // For the stand-in face.
    property string name: ""
    property url iconSource: ""
    // The stand-in face's size; "" keeps the editor's row in a menu and label on the bar.
    property string faceSize: ""

    readonly property bool menu: zone === "left-menu" || zone === "right-menu"
    // The view has something to show; otherwise the face stands in.
    readonly property bool drawn: host.view !== null && host.diagnostic === "" && host.implicitWidth > 0 && host.implicitHeight > 0
    // A view is any widget's own type, so it is read as a plain value.
    readonly property var view: host.view
    readonly property bool showsStates: !drawn || view.previewStates === true
    implicitWidth: menu ? 0 : drawn ? host.implicitWidth + Metrics.space2 : face.implicitWidth
    implicitHeight: drawn ? host.implicitHeight : face.implicitHeight

    PluginHost {
        id: host
        width: root.menu ? root.width : implicitWidth
        height: implicitHeight
        anchors.verticalCenter: root.menu ? undefined : parent.verticalCenter
        x: root.menu ? 0 : Metrics.space1
        visible: root.drawn
        instanceId: root.instanceId !== "" ? root.instanceId : "layout-preview." + root.moduleId
        moduleId: root.moduleId
        settings: root.settings
        context: ({
                slot: root.slot,
                outputId: root.outputId,
                compact: false,
                preview: true,
                placementZone: root.zone,
                placementSize: root.size,
                previewState: root.previewState
            })
        services: root.services
        registry: root.services.plugins
    }
    PentadWidgetFace {
        id: face
        visible: !root.drawn
        width: root.menu ? root.width : implicitWidth
        anchors.verticalCenter: parent.verticalCenter
        menu: root.menu
        size: root.faceSize !== "" ? root.faceSize : root.menu ? "row" : "label"
        iconSource: root.iconSource
        title: root.name
        value: root.menu ? "" : root.name
        status: root.previewState !== "" ? root.previewState : "ready"
    }
    // The widget underneath stays still: no hover, press or wheel reaches it. The editor lays its
    // own covers above this one.
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onWheel: function (wheel) {
            wheel.accepted = false;
        }
    }
}
