pragma ComponentBehavior: Bound

import QtQuick
import qs.components
import qs.theme

// The same field surface for tool search / first message and replies. The owner handles keys.
PentadTextField {
    id: root
    property string surfaceName: ""
    background: ContinuousSurface {
        objectName: root.surfaceName
        fill: root.activeFocus ? Theme.tokens.surfaceOverlay : Theme.tokens.layerWash
        extent: Metrics.radiusSmall
        Behavior on fill {
            enabled: !Theme.tokens.reducedMotion
            ColorAnimation { duration: Motion.short }
        }
    }
}
