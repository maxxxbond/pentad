pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import "../logic/icon-action.mjs" as IconAction

// An icon-only action is a PentadButton, not a second interaction state machine.
// Presentation describes its surroundings; variant still describes the action's importance.
PentadButton {
    id: action
    property string presentation: "circle"
    readonly property string effectivePresentation: IconAction.presentation(presentation)
    // Authors can correct unusual SVG ink bounds without moving the hit target or receipt.
    property point opticalOffset: Qt.point(0, 0)
    readonly property var boundedOffset: IconAction.offset(opticalOffset.x, opticalOffset.y,
        width, height, iconSize, Metrics.space1 / 2)

    controlHeight: Metrics.space6
    implicitWidth: controlHeight
    padding: 0
    leftInset: Metrics.space1 / 2
    rightInset: leftInset
    topInset: leftInset
    bottomInset: leftInset
    iconSize: Metrics.statusIcon
    restFill: effectivePresentation === "circle" ? Theme.tokens.surfaceRaised : "transparent"
    iconOpticalOffset: Qt.point(boundedOffset.x, boundedOffset.y)
    localFocusMark: true
    // Only the additive icon action creates a marker. Legacy buttons allocate no extra item.
    Rectangle {
        objectName: "pentad-button-focus-mark"
        visible: action.visualFocus
        anchors.horizontalCenter: action.horizontalCenter
        anchors.bottom: action.bottom
        anchors.bottomMargin: action.bottomInset + Metrics.space1 / 2
        width: Math.max(0, Math.min(Metrics.space3, (action.width - action.leftInset - action.rightInset) / 2))
        height: Metrics.focusRing
        radius: Metrics.radiusPill
        color: action.primary || action.accentFilled ? Theme.tokens.onAccent : Theme.tokens.accent
        z: 1
        Accessible.ignored: true
    }
    // Use AbstractButton's native click() so a checkable action toggles and emits its usual
    // signals exactly once, including pressed/released. Space is already handled by Button.
    Keys.onReturnPressed: event => {
        if (action.enabled && !event.isAutoRepeat) action.click();
        event.accepted = true;
    }
    Keys.onEnterPressed: event => {
        if (action.enabled && !event.isAutoRepeat) action.click();
        event.accepted = true;
    }
}
