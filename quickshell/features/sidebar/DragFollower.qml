import QtQuick
import qs.components
import qs.theme
import '../../logic/drag-chip.mjs' as Chip

// The held item trailing a drag over a shell surface: a DragChip that springs after the pointer,
// leans with its sideways speed, lifts in when the drag arrives and sinks into the surface when it
// is dropped or leaves. The host fills the surface with it and drives `active`, `point` (the
// pointer in this item's coordinates) and `items`. It takes no input, so drops pass to the
// surface's own targets, and it does no work at rest.
Item {
    id: root
    required property var services
    property bool active: false
    property point point: Qt.point(0, 0)
    property var items: []
    // A drop target under the pointer pulls the card part of the way towards its middle.
    property point attractor: Qt.point(0, 0)
    property real pull: 0
    // The last items shown, kept while the chip sinks away after the drag has ended.
    property var shownItems: []
    readonly property real heldX: point.x + (attractor.x - point.x) * pull
    readonly property real heldY: point.y + (attractor.y - point.y) * pull
    readonly property real targetX: heldX + Chip.CHIP_OFFSET.x - chip.room
    readonly property real targetY: heldY + Chip.CHIP_OFFSET.y - chip.room
    // The source supplies the native drag icon for files, including files from other apps.
    readonly property bool shown: active && items.length > 0 && services.toolWorkspace.exports === 0
        && !items.some(item => item.kind === 'file')
    readonly property var springs: [xs, ys, presence]
    readonly property bool moving: springs.some(spring => !spring.settled)

    onItemsChanged: if (items.length) shownItems = items
    onShownChanged: {
        // A drag that arrives starts the chip under the pointer instead of flying in from afar.
        if (shown && presence.value < 0.01) {
            xs.jump(targetX);
            ys.jump(targetY);
        }
    }

    PentadSpring {
        id: xs
        stiffness: Chip.FOLLOW_SPRING[0]
        damping: Chip.FOLLOW_SPRING[1]
        target: root.targetX
    }
    PentadSpring {
        id: ys
        stiffness: Chip.FOLLOW_SPRING[0]
        damping: Chip.FOLLOW_SPRING[1]
        target: root.targetY
    }
    PentadSpring {
        id: presence
        stiffness: 420
        damping: 30
        target: root.shown ? 1 : 0
    }
    PentadFrameClock {
        running: root.visible && root.moving
        onTriggered: root.springs.forEach(spring => spring.advance(frameTime))
    }

    DragChip {
        id: chip
        objectName: 'drag-follower-chip'
        visible: presence.value > 0.01
        services: root.services
        items: root.shownItems
        x: xs.value
        y: ys.value
        // It lifts in and sinks away towards the pointer, not towards its own middle.
        transformOrigin: Item.TopLeft
        tilt: Chip.chipTilt(xs.velocity, Theme.tokens.reducedMotion)
        opacity: Math.max(0, Math.min(1, presence.value))
        scale: 0.86 + 0.14 * presence.value
    }
}
