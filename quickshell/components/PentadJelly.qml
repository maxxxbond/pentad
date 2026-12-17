import QtQuick
import qs.theme
import "../logic/jelly.mjs" as JellyLogic

// Makes a surface soft: takes `velocity`, the speed of the surface's free edge in px per second
// (either sign), and turns it into `deform`, an underdamped spring the surface reads through
// `scaleFor()` and `shoulderFor()`. Fast travel stretches the surface along its way and spreads its
// shoulders; the landing squashes it once and it settles. With the smooth motion style
// (Theme.tokens.motionStyle) the same number stays small and never swings below rest, and
// `reveal()` fades the content in as the surface arrives. With reduced motion `deform` stays 0.
// It steps itself on every frame while the surface is visible and something moves; a picture
// harness can set `autoStep: false` and call step(dt) for exact frames.
QtObject {
    id: root
    property real velocity: 0
    property bool active: true
    property bool autoStep: true
    // An item in the surface's window, so the spring steps at the screen's own rate (PentadFrameClock).
    property Item frameItem: null
    // The surface's length along its travel in px. With it the spring stops as soon as what is left
    // of the wobble moves the outline less than a quarter of a pixel; without it, on fixed thresholds.
    property real extent: 0
    // px a unit of deform moves on screen: the stretch along the surface or the shoulders, if larger.
    readonly property real pixelsPerDeform: Math.max(extent, style.limits.max > 0 ? style.limits.shoulder / style.limits.max : 0)
    readonly property bool reduced: Theme.tokens.reducedMotion
    readonly property var style: JellyLogic.motionStyle(Theme.tokens.motionStyle)
    readonly property real deform: reduced ? 0 : value
    readonly property bool resting: velocity === 0 && value === 0 && rate === 0
    // The spring's own state: read `deform`, never set these.
    property real value: 0
    property real rate: 0

    readonly property PentadFrameClock driver: PentadFrameClock {
        parent: root.frameItem
        running: root.autoStep && root.active && !root.reduced && !root.resting
        onTriggered: root.step(frameTime)
    }

    function step(dt) {
        if (!(dt > 0) || reduced) return;
        const next = JellyLogic.stepDeform(value, rate, velocity, dt, style);
        // A still surface comes to rest on exactly 0, so the frame loop can stop.
        const px = extent > 0 ? pixelsPerDeform : 0;
        const still = velocity === 0 && (px > 0
            ? Math.abs(next.value) * px < 0.25 && Math.abs(next.velocity) * px < 8
            : Math.abs(next.value) < 0.0002 && Math.abs(next.velocity) < 0.002);
        value = still ? 0 : next.value;
        rate = still ? 0 : next.velocity;
    }
    // Back to rest at once, such as when the surface is hidden or starts over from nothing.
    function reset() {
        value = 0;
        rate = 0;
    }
    // Scale factors {along, across} for a surface `length` px along its travel and `width` across,
    // with `alongRoom` and `acrossRoom` px of free space past its free edges.
    function scaleFor(length, width, alongRoom, acrossRoom) {
        return JellyLogic.jellyScale(deform, length, width, alongRoom, acrossRoom, style.limits);
    }
    // Extra px for the concave shoulders, at most `room`.
    function shoulderFor(room) {
        return JellyLogic.shoulderSpread(deform, room, style.limits);
    }
    // Opacity for the surface's content at a travel of 0..1: 1 unless the style fades content in.
    function reveal(travel) {
        return reduced ? 1 : JellyLogic.contentReveal(travel, style);
    }
    onActiveChanged: reset()
    onReducedChanged: reset()
    onStyleChanged: reset()
}
