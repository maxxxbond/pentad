pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Templates as T
import qs.theme

// Shared capsule and keyboard ring. Animate paint only, never the hit target.
Rectangle {
    id: surface
    required property T.Control owner
    required property bool pressed
    property bool error: false
    // The local marker is opt-in. The legacy keyboard ring remains the default.
    property bool localFocusMark: false
    readonly property real stateLayer: pressed ? Metrics.statePressed
        : owner.hovered || (localFocusMark && owner.visualFocus) ? Metrics.stateHover : 0
    radius: Metrics.radiusPill
    border.width: owner.visualFocus && !localFocusMark ? Metrics.focusRing : error ? 1 : 0
    border.color: error && (!owner.visualFocus || localFocusMark) ? Qt.alpha(Theme.tokens.error, 0.7) : Theme.tokens.accent
    Behavior on color {
        enabled: surface.visible && !Theme.tokens.reducedMotion
        PentadColorAnimation { speed: surface.pressed ? "press" : "fast" }
    }
}
