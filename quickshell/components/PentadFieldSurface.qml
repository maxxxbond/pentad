pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// Single-line and growing editors own their cursor and text metrics. The
// surrounding field shows a focus edge only for keyboard navigation.
ContinuousSurface {
    id: surface
    required property color restFill
    required property bool engaged
    required property bool keyboardFocus
    required property bool error
    fill: engaged ? Qt.tint(restFill, Theme.tokens.layerHover) : restFill
    edge: error ? Qt.alpha(Theme.tokens.error, 0.7) : keyboardFocus ? Theme.tokens.accent : "transparent"
    edgeWidth: keyboardFocus ? Metrics.focusRing : 1
    extent: Metrics.radiusSmall
    Behavior on fill {
        enabled: surface.visible && !Theme.tokens.reducedMotion
        PentadColorAnimation { speed: "fast" }
    }
}
