import QtQuick
import qs.theme
import qs.components

PentadButton {
    id: control
    property string iconSource: ''
    property string helpText: accessibleName
    property bool emphasized: false
    property bool confirmed: false
    // The tip clears the toolbar edge: the toolbar padding plus a 6 px gap.
    property bool tipBeside: false
    property real tipOffset: 12
    readonly property color stateAccent: error ? Theme.tokens.error : confirmed ? Theme.tokens.success : Theme.tokens.accent
    pendingInk: stateAccent
    property color foreground: confirmed || error || checked || emphasized ? stateAccent : visualFocus ? Theme.tokens.text : hovered || down ? Theme.tokens.textStrong : Theme.tokens.textMuted
    readonly property color stateFill: visualFocus ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(stateAccent, 0.24)) : down ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(stateAccent, 0.18)) : checked || emphasized || confirmed || error ? Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(stateAccent, hovered ? 0.18 : 0.10)) : hovered ? Theme.tokens.surfaceOverlay : 'transparent'
    controlHeight: Metrics.controlSmall
    implicitWidth: text ? buttonContent.implicitWidth + 16 : controlHeight
    scale: down && !Theme.tokens.reducedMotion ? 0.97 : 1
    Behavior on scale {
        NumberAnimation {
            duration: Motion.short
        }
    }
    contentItem: Item {
        id: buttonContent
        implicitWidth: Metrics.exposedIcon + (control.text ? label.implicitWidth + 8 : 0)
        implicitHeight: Metrics.exposedIcon
        opacity: control.enabled || control.pending ? 1 : Metrics.stateDisabled
        Row {
            anchors.centerIn: parent
            spacing: Metrics.space2
            Item {
                width: Metrics.exposedIcon
                height: width
                PentadIcon {
                    anchors.centerIn: parent
                    visible: !control.pending
                    source: control.error ? Qt.resolvedUrl('../../assets/icons/material/screenshot/error-symbolic.svg') : control.iconSource
                    pixelSize: parent.width
                    color: control.foreground
                }
                Loader {
                    objectName: 'screenshot-action-progress'
                    anchors.fill: parent
                    active: control.visible && control.pending
                    visible: active
                    sourceComponent: control.pendingIndicator
                }
            }
            PentadText {
                id: label
                visible: !!control.text
                text: control.text
                color: control.visualFocus ? Theme.tokens.text : Theme.tokens.textStrong
                wrapMode: Text.NoWrap
            }
        }
    }
    background: ContinuousSurface {
        extent: height / 2
        fill: control.stateFill
        Behavior on fill {
            enabled: !Theme.tokens.reducedMotion
            ColorAnimation {
                duration: Motion.short
            }
        }
        opacity: control.enabled || control.pending ? 1 : Metrics.stateDisabled
    }

    // Above or below the button (beside it on a vertical toolbar), flipped when the window edge leaves no room.
    PentadHint {
        axis: control.tipBeside ? "horizontal" : "vertical"
        gap: control.tipOffset
        text: control.helpText
        shown: control.hovered || control.visualFocus
        delay: control.hovered ? Metrics.tooltipDelay : 0
    }
}
