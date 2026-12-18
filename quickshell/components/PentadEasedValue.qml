import QtQuick
import qs.theme
import "../logic/motion.mjs" as MotionLogic

// A number that follows `to` on one of the expressive curves, stepped once for every frame its
// window shows (PentadFrameClock). It is what `Behavior on x { PentadSpatialAnimation {} }` does,
// with the same curve and time, but a Behavior is moved by the program's timer at about 60 steps a
// second on any screen. `value` is the number to draw with; it starts at `to` and lands on it exactly.
// kind: "spatial" (position and size) or "effects" (opacity and other numbers that never overshoot);
// speed: "fast", "default" or "slow". With reduced motion, or `animated` false, it follows at once.
// It takes no room and draws nothing.
Item {
    id: follower
    property real to: 0
    property real value: 0
    property string kind: "spatial"
    property string speed: "default"
    // As a Behavior's `enabled`: read when `to` changes.
    property bool animated: true
    readonly property bool moving: clock.running
    readonly property int duration: kind === "effects"
        ? (speed === "fast" ? Motion.fastEffects : speed === "slow" ? Motion.slowEffects : Motion.defaultEffects)
        : (speed === "fast" ? Motion.fastSpatial : speed === "slow" ? Motion.slowSpatial : Motion.defaultSpatial)
    readonly property var curve: kind === "effects"
        ? (speed === "fast" ? Motion.curveFastEffects : speed === "slow" ? Motion.curveSlowEffects : Motion.curveDefaultEffects)
        : (speed === "fast" ? Motion.curveFastSpatial : speed === "slow" ? Motion.curveSlowSpatial : Motion.curveDefaultSpatial)
    property bool ready: false
    property real from: 0
    // Milliseconds since `to` last changed.
    property real elapsed: 0
    Component.onCompleted: {
        value = to;
        ready = true;
    }

    visible: false
    width: 0
    height: 0

    onToChanged: {
        if (!ready || !animated || duration <= 0) {
            value = to;
            clock.running = false;
        } else if (value !== to) {
            from = value;
            elapsed = 0;
            clock.running = true;
        }
    }
    PentadFrameClock {
        id: clock
        onTriggered: {
            follower.elapsed += frameTime * 1000;
            const next = MotionLogic.easedValue(follower.from, follower.to, follower.elapsed, follower.duration, follower.curve);
            follower.value = next.value;
            if (next.done)
                running = false;
        }
    }
}
