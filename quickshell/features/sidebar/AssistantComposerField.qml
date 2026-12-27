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
    property AssistantAttachments attachments: null
    property string attachObjectName: "composer-attach"
    readonly property real attachInset: attachButton.visible ? attachButton.width + 2 * Metrics.space2 : 0
    readonly property real actionInset: submitButton.visible ? submitButton.width + 2 * submitButton.anchors.rightMargin : 0
    signal primaryAction

    PentadButton {
        id: attachButton
        objectName: root.attachObjectName
        visible: !!root.attachments?.available
        anchors { left: parent.left; leftMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
        width: Metrics.controlSmall
        controlHeight: Metrics.controlSmall
        restFill: "transparent"
        iconSource: Qt.resolvedUrl("../../assets/icons/pentad/attach-symbolic.svg")
        iconSize: Metrics.panelIcon
        accessibleName: root.attachments ? root.attachments.t("Attach files or links") : ""
        Accessible.expandable: true
        Accessible.expanded: !!root.attachments?.menuOpened
        onClicked: root.attachments.open(attachButton)
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) root.attachments.open(attachButton); }
        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) root.attachments.open(attachButton); }
        PentadToolTip {
            visible: (attachButton.hovered || attachButton.visualFocus) && !root.attachments?.menuOpened
            text: attachButton.accessibleName
        }
    }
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
