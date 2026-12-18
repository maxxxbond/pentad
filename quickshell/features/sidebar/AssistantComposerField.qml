pragma ComponentBehavior: Bound

import QtQuick
import qs.components
import qs.theme

// The same field surface for tool search / first message and replies. The owner handles keys.
PentadTextField {
    id: root
    property string surfaceName: ""
    property string actionMode: ""
    property string actionName: ""
    property string actionObjectName: ""
    property bool actionEnabled: false
    readonly property real actionInset: submitButton.visible ? submitButton.width + 2 * submitButton.anchors.rightMargin : 0
    signal primaryAction

    PentadButton {
        id: submitButton
        objectName: root.actionObjectName
        visible: root.actionMode !== ""
        anchors { right: parent.right; rightMargin: (root.height - height) / 2; verticalCenter: parent.verticalCenter }
        width: Metrics.controlSmall
        controlHeight: Metrics.controlSmall
        variant: root.actionMode === "send" ? "primary" : "secondary"
        iconSource: Qt.resolvedUrl("../../assets/icons/material/" + (root.actionMode === "send" ? "notifications/send" : "media/arrow-forward") + "-symbolic.svg")
        iconSize: Metrics.panelIcon
        accessibleName: root.actionName
        requestedEnabled: root.actionEnabled
        onClicked: root.primaryAction()
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat && submitButton.enabled) root.primaryAction(); }
        Keys.onEnterPressed: event => { if (!event.isAutoRepeat && submitButton.enabled) root.primaryAction(); }
    }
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
