import QtQuick
import qs.theme
import "../logic/jelly.mjs" as JellyLogic

// Throws an attached surface out of the bar and pulls it back: drives a 0..1 progress on `target`
// with the travel springs of logic/jelly.mjs. The progress and its velocity live on the target
// (`property` and `velocityProperty`), so an opening and a closing travel hand the motion to each
// other without a jolt: restart() carries on from wherever the surface is, at the speed it has.
// With the jelly style an opening passes 1 a little before it settles; with the smooth style it
// glides in and stops. A closing finishes when it reaches 0. The style is Theme.tokens.motionStyle.
// With reduced motion restart() lands at once.
QtObject {
    id: root
    required property QtObject target
    property string property: "slideProgress"
    property string velocityProperty: "slideVelocity"
    property real to: 1
    property bool running: false
    property bool autoStep: true
    // An item in the surface's window: the travel then steps once for every frame that window shows,
    // at the screen's own rate (PentadFrameClock). Without one it steps by the program's timer.
    property Item frameItem: null
    readonly property var style: JellyLogic.motionStyle(Theme.tokens.motionStyle)
    signal finished()

    readonly property PentadFrameClock driver: PentadFrameClock {
        parent: root.frameItem
        running: root.running && root.autoStep
        onTriggered: root.step(frameTime)
    }

    function restart() {
        if (Theme.tokens.reducedMotion) land();
        else running = true;
    }
    function stop() {
        running = false;
    }
    function land() {
        target[property] = to > 0 ? 1 : 0;
        target[velocityProperty] = 0;
        running = false;
        finished();
    }
    function step(dt) {
        if (!running || !(dt > 0)) return;
        const next = JellyLogic.stepTravel(target[property], target[velocityProperty], to, dt, style);
        target[property] = next.progress;
        target[velocityProperty] = next.velocity;
        if (!next.done) return;
        running = false;
        finished();
    }
}
