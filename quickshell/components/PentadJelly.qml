import QtQuick
import qs.theme
import "../logic/jelly.mjs" as JellyLogic

// Makes a surface soft: watches `progress` (the surface's travel, any unit per second) and turns its
// speed into `deform`, an underdamped spring the surface reads through `scaleFor()` and
// `shoulderFor()`. Fast travel stretches the surface along its way and spreads its shoulders; the
// landing squashes it once and it settles. With reduced motion `deform` stays 0.
// It steps itself on every frame while the surface is visible and something moves; a picture
// harness can set `autoStep: false` and call step(dt) for exact frames.
QtObject {
    id: root
    property real progress: 0
    property bool active: true
    property bool autoStep: true
    readonly property bool reduced: Theme.tokens.reducedMotion
    readonly property real deform: reduced ? 0 : spring.value
    readonly property bool resting: spring.settled && spring.target === 0 && lastProgress === progress
    property real lastProgress: 0
    property real speed: 0

    readonly property PentadSpring spring: PentadSpring {
        stiffness: JellyLogic.jellySpring[0]
        damping: JellyLogic.jellySpring[1]
        target: 0
    }
    readonly property FrameAnimation driver: FrameAnimation {
        running: root.autoStep && root.active && !root.reduced && !root.resting
        onTriggered: root.step(frameTime)
    }

    function step(dt) {
        if (!(dt > 0)) return;
        speed = JellyLogic.smoothSpeed(speed, lastProgress, progress, dt);
        // A still surface stops counting a fading speed, so the spring can come to rest on 0.
        if (lastProgress === progress && Math.abs(speed) < 0.01) speed = 0;
        lastProgress = progress;
        spring.target = JellyLogic.deformTarget(speed);
        spring.advance(dt);
    }
    // Back to rest at once, such as when the surface is hidden or starts over from nothing.
    function reset() {
        lastProgress = progress;
        speed = 0;
        spring.target = 0;
        spring.jump(0);
    }
    // Scale factors {along, across} for a surface `length` px along its travel and `width` across,
    // with `alongRoom` and `acrossRoom` px of free space past its free edges.
    function scaleFor(length, width, alongRoom, acrossRoom) {
        return JellyLogic.jellyScale(deform, length, width, alongRoom, acrossRoom);
    }
    // Extra px for the concave shoulders, at most `room`.
    function shoulderFor(room) {
        return JellyLogic.shoulderSpread(deform, room);
    }
    onActiveChanged: reset()
    onReducedChanged: reset()
}
