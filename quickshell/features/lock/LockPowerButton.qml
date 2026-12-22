pragma ComponentBehavior: Bound

import QtQuick
import qs.components

// One quiet icon in the session dock. The separate confirmation lives on the lock surface.
PentadButton {
    id: root
    required property string powerAction
    required property string question
    implicitWidth: controlHeight
    restFill: "transparent"

    Keys.onReturnPressed: event => {
        if (!event.isAutoRepeat)
            root.clicked();
    }
    Keys.onEnterPressed: event => {
        if (!event.isAutoRepeat)
            root.clicked();
    }

    HoverHandler { id: hover }

    PentadHint {
        objectName: "lock-power-hint"
        // A disabled dock must not leave a passive hint handling Escape over the confirmation.
        text: root.enabled ? root.text : ""
        shown: root.enabled && (hover.hovered || root.visualFocus)
    }
}
