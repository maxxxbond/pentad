pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/settings-bindings.mjs" as Bindings
import "../../logic/day-band.mjs" as Band

// A start and an end time as one band over the day: the part between them fills with the accent
// and each end is a handle that names its time. Each handle is its own setting and commits on
// release. Drag a handle, or focus it and use Left and Right (15 minutes; with Shift, an hour).
FocusScope {
    id: root
    required property var items
    required property var controller
    property var documents: ({})
    property var services: null
    readonly property bool blocked: controller.pendingId !== ""
    readonly property real track: Metrics.space2
    readonly property real handleSize: Metrics.space4 + Metrics.space1
    // Midnight's name starts and ends on the row's edges.
    readonly property real inset: Math.max(handleSize / 2, midnight.implicitWidth / 2)
    readonly property real timeWidth: Metrics.space6 + Metrics.space4
    readonly property real span: Math.max(1, width - 2 * inset)
    readonly property real bandY: Metrics.space4 + Metrics.space2 + handleSize / 2
    implicitWidth: 320
    implicitHeight: bandY + handleSize / 2 + Metrics.space1 + Metrics.space4

    function t(source, args) {
        return services && services.text ? services.text(source, args) : source;
    }
    function xFor(minutes) {
        const x = inset + span * minutes / Band.DAY;
        return LayoutMirroring.enabled ? width - x : x;
    }
    function fractionAt(x) {
        const local = LayoutMirroring.enabled ? width - x : x;
        return (local - inset) / span;
    }
    readonly property int fromMinutes: handles.count > 0 && handles.itemAt(0) ? handles.itemAt(0).minutes : 0
    readonly property int toMinutes: handles.count > 1 && handles.itemAt(1) ? handles.itemAt(1).minutes : 0

    PentadText {
        id: midnight
        visible: false
        role: "caption"
        text: Band.formatTime(0)
    }

    // The day, then the chosen part of it.
    Rectangle {
        x: root.inset
        y: root.bandY - height / 2
        width: root.span
        height: root.track
        radius: height / 2
        color: Theme.tokens.layerTrack
    }
    Repeater {
        model: Band.bandSegments(root.fromMinutes, root.toMinutes)
        delegate: Rectangle {
            required property var modelData
            readonly property real a: root.xFor(modelData[0] * Band.DAY)
            readonly property real b: root.xFor(modelData[1] * Band.DAY)
            x: Math.min(a, b)
            y: root.bandY - height / 2
            width: Math.abs(b - a)
            height: root.track
            radius: height / 2
            color: Theme.tokens.accent
        }
    }
    // Hours under the band: midnight, morning, noon, evening, midnight.
    Repeater {
        model: [0, 6, 12, 18, 24]
        delegate: PentadText {
            required property int modelData
            x: root.xFor(modelData * 60) - implicitWidth / 2
            y: root.bandY + root.handleSize / 2 + Metrics.space1
            text: Band.formatTime(modelData * 60 % Band.DAY)
            textFormat: Text.PlainText
            role: "caption"
            color: Theme.tokens.textMuted
        }
    }

    Repeater {
        id: handles
        model: root.items
        delegate: Item {
            id: handle
            required property int index
            required property var modelData
            readonly property int confirmed: Band.parseTime(Bindings.readValue(root.documents, modelData), Band.parseTime(modelData.default))
            property bool hasDesired: false
            property int desired: 0
            property bool dragging: false
            property int dragMinutes: 0
            property string requestId: ""
            readonly property int minutes: dragging ? dragMinutes : hasDesired ? desired : confirmed
            readonly property string label: root.t(modelData.label, modelData.labelArgs)
            objectName: "settings-band-" + String(modelData.key)
            x: root.xFor(minutes) - width / 2
            y: 0
            width: root.timeWidth
            height: root.bandY + root.handleSize / 2
            z: activeFocus || dragging ? 2 : 1
            activeFocusOnTab: true
            // An Item has no visualFocus of its own: focus shows the ring unless the pointer gave it.
            property bool pointerFocus: false
            readonly property bool visualFocus: activeFocus && !pointerFocus
            onActiveFocusChanged: if (!activeFocus) pointerFocus = false
            enabled: !root.blocked || requestId !== ""
            Accessible.role: Accessible.Slider
            Accessible.name: label
            Accessible.description: Band.formatTime(minutes)

            function commit(value) {
                if (root.blocked || value === confirmed) return;
                const id = root.controller.commit(modelData, Band.formatTime(value));
                if (id) {
                    requestId = id;
                    desired = value;
                    hasDesired = true;
                }
            }
            function increase() { commit(Band.stepTime(minutes, Band.STEP)); }
            function decrease() { commit(Band.stepTime(minutes, -Band.STEP)); }
            Connections {
                target: root.controller
                function onPendingIdChanged() {
                    if (handle.requestId !== "" && root.controller.pendingId !== handle.requestId) {
                        handle.hasDesired = false;
                        handle.requestId = "";
                    }
                }
            }
            Keys.onPressed: function(event) {
                const forward = LayoutMirroring.enabled ? Qt.Key_Left : Qt.Key_Right;
                const back = LayoutMirroring.enabled ? Qt.Key_Right : Qt.Key_Left;
                const size = (event.modifiers & Qt.ShiftModifier) ? 60 : Band.STEP;
                if (event.key === forward || event.key === Qt.Key_Up) { handle.commit(Band.stepTime(handle.minutes, size)); event.accepted = true; }
                else if (event.key === back || event.key === Qt.Key_Down) { handle.commit(Band.stepTime(handle.minutes, -size)); event.accepted = true; }
            }

            // The time it stands at, above the band.
            PentadText {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 0
                text: Band.formatTime(handle.minutes)
                textFormat: Text.PlainText
                role: "caption"
                font.weight: Font.Medium
                color: handle.activeFocus || handle.dragging || grab.hovered ? Theme.tokens.text : Theme.tokens.textMuted
            }
            Rectangle {
                id: knob
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.bandY - height / 2
                width: root.handleSize
                height: width
                radius: width / 2
                color: Theme.tokens.accent
                border.width: handle.visualFocus ? Metrics.focusRing : 0
                border.color: Theme.tokens.text
            }
            HoverHandler { id: grab; enabled: handle.enabled; cursorShape: Qt.SizeHorCursor }
            DragHandler {
                target: null
                enabled: handle.enabled
                xAxis.enabled: true
                yAxis.enabled: false
                onActiveChanged: {
                    if (active) {
                        handle.pointerFocus = true;
                        handle.forceActiveFocus();
                        handle.dragMinutes = handle.minutes;
                        handle.dragging = true;
                    } else {
                        handle.dragging = false;
                        handle.commit(handle.dragMinutes);
                    }
                }
                onCentroidChanged: {
                    if (!active) return;
                    const point = handle.mapToItem(root, centroid.position.x, 0);
                    handle.dragMinutes = Band.timeAt(root.fractionAt(point.x));
                }
            }
        }
    }
}
