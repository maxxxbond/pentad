import QtQuick
import qs.theme
import "../logic/spring.mjs" as SpringLogic

// A number that follows `to` on a spring, stepped once for every frame its window shows
// (PentadFrameClock), where a Behavior would move it by the program's timer at about 60 steps a
// second on any screen. `value` is the number to draw with; it starts at `to` and lands on it exactly.
// With reduced motion it follows at once. It takes no room and draws nothing.
Item {
    id: follower
    property real to: 0
    property real value: 0
    property bool ready: false
    Component.onCompleted: {
        value = to;
        ready = true;
    }
    property real velocity: 0
    // [stiffness, damping] for unit mass; the default glides in without passing its place.
    property var spring: [420, 38]
    // The value counts as landed this close to `to`, in its own units and units per second.
    property real rest: 0.001
    readonly property bool moving: clock.running

    visible: false
    width: 0
    height: 0

    onToChanged: {
        if (!ready || Theme.tokens.reducedMotion) {
            value = to;
            velocity = 0;
            clock.running = false;
        } else if (value !== to) {
            clock.running = true;
        }
    }
    PentadFrameClock {
        id: clock
        onTriggered: {
            const next = SpringLogic.stepSpringExact(follower.value, follower.velocity, follower.to, follower.spring[0], follower.spring[1], frameTime);
            if (Math.abs(next.value - follower.to) < follower.rest && Math.abs(next.velocity) < follower.rest * 20) {
                follower.value = follower.to;
                follower.velocity = 0;
                running = false;
                return;
            }
            follower.value = next.value;
            follower.velocity = next.velocity;
        }
    }
}
