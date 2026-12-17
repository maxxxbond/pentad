pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// An ordered choice, such as a length of time, as stops on one line: the track fills with the
// accent up to the chosen stop (a level, like a slider) and every stop names its value below.
// Left and Right step through the stops; the hub sheet steps with increase() and decrease().
FocusScope {
    id: root
    property var options: []
    property var value
    property string accessibleName: ""
    signal activated(var value)

    readonly property int count: options.length
    readonly property int currentIndex: indexOf(value)
    readonly property real dotZone: Metrics.controlSmall
    // The end stops sit far enough in that their names start and end on the row's edges.
    readonly property real inset: Math.max(Metrics.space2, firstName.implicitWidth / 2, lastName.implicitWidth / 2)
    readonly property real labelWidth: Metrics.space6 * 2
    readonly property real span: Math.max(0, width - 2 * inset)
    implicitWidth: Math.max(count * labelWidth, 280)
    implicitHeight: dotZone + Metrics.space1 + Metrics.space4
    activeFocusOnTab: true
    // An Item has no visualFocus of its own: focus shows the ring unless the pointer gave it.
    property bool pointerFocus: false
    readonly property bool visualFocus: activeFocus && !pointerFocus
    onActiveFocusChanged: if (!activeFocus) pointerFocus = false
    Accessible.role: Accessible.Slider
    Accessible.name: accessibleName
    Accessible.description: currentIndex >= 0 ? String(options[currentIndex].label) : ""

    function indexOf(candidate) {
        for (let i = 0; i < options.length; i++)
            if (String(options[i].value) === String(candidate)) return i;
        return -1;
    }
    function stopX(index) {
        return count < 2 ? width / 2 : inset + span * index / (count - 1);
    }
    function pick(index) {
        if (!enabled || index < 0 || index >= count || index === currentIndex) return;
        activated(options[index].value);
    }
    function increase() { pick(Math.max(0, currentIndex) + 1); }
    function decrease() { pick(currentIndex - 1); }

    Keys.onPressed: function(event) {
        const forward = LayoutMirroring.enabled ? Qt.Key_Left : Qt.Key_Right;
        const back = LayoutMirroring.enabled ? Qt.Key_Right : Qt.Key_Left;
        if (event.key === forward || event.key === Qt.Key_Up) { root.increase(); event.accepted = true; }
        else if (event.key === back || event.key === Qt.Key_Down) { root.decrease(); event.accepted = true; }
        else if (event.key === Qt.Key_Home) { root.pick(0); event.accepted = true; }
        else if (event.key === Qt.Key_End) { root.pick(root.count - 1); event.accepted = true; }
    }

    PentadText {
        id: firstName
        visible: false
        role: "caption"
        font.weight: Font.Medium
        text: root.count ? String(root.options[0].label) : ""
    }
    PentadText {
        id: lastName
        visible: false
        role: "caption"
        font.weight: Font.Medium
        text: root.count ? String(root.options[root.count - 1].label) : ""
    }

    // The track, then the part up to the chosen stop.
    Rectangle {
        x: root.inset
        y: root.dotZone / 2 - height / 2
        width: root.span
        height: Metrics.space1
        radius: height / 2
        color: Theme.tokens.layerTrack
    }
    Rectangle {
        readonly property real end: root.currentIndex < 0 ? root.inset : root.stopX(root.currentIndex)
        x: LayoutMirroring.enabled ? root.width - end : root.inset
        y: root.dotZone / 2 - height / 2
        width: Math.max(0, end - root.inset)
        height: Metrics.space1
        radius: height / 2
        color: Theme.tokens.accent
        Behavior on width { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
    }

    Repeater {
        model: root.count
        delegate: Item {
            id: stop
            required property int index
            readonly property bool chosen: index === root.currentIndex
            readonly property bool reached: root.currentIndex >= 0 && index <= root.currentIndex
            readonly property real centre: LayoutMirroring.enabled ? root.width - root.stopX(index) : root.stopX(index)
            x: centre - width / 2
            width: Math.min(root.labelWidth, root.count < 2 ? root.width : root.span / (root.count - 1))
            height: root.height
            objectName: "settings-step-" + index

            Rectangle {
                id: dot
                property real size: stop.chosen ? Metrics.space4 : Metrics.space2
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.dotZone / 2 - height / 2
                width: size
                height: size
                radius: size / 2
                color: stop.reached ? Theme.tokens.accent : stopHover.hovered ? Theme.tokens.text : Theme.tokens.textMuted
                border.width: stop.chosen && root.visualFocus ? Metrics.focusRing : 0
                border.color: Theme.tokens.text
                Behavior on size { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
            }
            PentadText {
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.dotZone + Metrics.space1
                text: String(root.options[stop.index].label)
                textFormat: Text.PlainText
                role: "caption"
                font.weight: stop.chosen ? Font.Medium : Font.Normal
                color: stop.chosen || stopHover.hovered ? Theme.tokens.text : Theme.tokens.textMuted
                wrapMode: Text.NoWrap
            }
            HoverHandler { id: stopHover; enabled: root.enabled; cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: root.enabled; onTapped: { root.pointerFocus = true; root.forceActiveFocus(); root.pick(stop.index); } }
        }
    }
}
