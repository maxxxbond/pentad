import QtQuick
import qs.theme
import qs.components

PentadButton {
    id: control
    property string helpText: accessibleName
    property bool emphasized: false
    actionFeedback: true
    // The tip clears the toolbar edge: the toolbar padding plus a 6 px gap.
    property bool tipBeside: false
    property real tipOffset: 12
    readonly property color stateAccent: error ? Theme.tokens.error : confirmed ? Theme.tokens.success : Theme.tokens.accent
    pendingInk: stateAccent
    property color foreground: confirmed || error || checked || emphasized ? stateAccent : visualFocus ? Theme.tokens.text : hovered || down ? Theme.tokens.textStrong : Theme.tokens.textMuted
    readonly property color restStateFill: visualFocus ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(stateAccent, 0.24)) : down ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(stateAccent, 0.18)) : checked || emphasized || confirmed || error ? Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(stateAccent, hovered ? 0.18 : 0.10)) : hovered ? Theme.tokens.surfaceOverlay : 'transparent'
    readonly property color stateFill: actionPhase !== "idle" ? Qt.tint(restStateFill, actionGlyph.wash) : restStateFill
    controlHeight: Metrics.controlSmall
    implicitWidth: text ? buttonContent.implicitWidth + 16 : controlHeight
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
                    visible: control.actionPhase === "idle"
                    source: control.iconSource
                    pixelSize: parent.width
                    color: control.foreground
                }
                PentadActionFeedback {
                    id: actionGlyph
                    objectName: 'screenshot-action-progress'
                    anchors.fill: parent
                    phase: control.actionPhase
                    measuredProgress: control.pendingProgress
                    rasterScale: control.iconRasterScale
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
        edge: control.visualFocus ? Theme.tokens.accent : "transparent"
        edgeWidth: control.visualFocus ? Metrics.focusRing : 0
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
