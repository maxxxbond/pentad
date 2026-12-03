pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/screenshot.mjs" as Model

// The properties of what is being drawn or of the selected annotation, in one row beside the toolbar.
// Every choice is in view: colour swatches, width or text size, and for lines the caps and the dash.
ContinuousSurface {
    id: root
    required property var services
    // The annotation type whose properties are shown: the active drawing tool, or the selected annotation's type.
    property string kind: ''
    property string title: ''
    // True when the row edits a selected annotation rather than the next one to be drawn.
    property bool editingSelection: false
    property bool locked: false
    property string annotationColor: Model.inkColors[0]
    property real strokeWidth: 4
    property real fontSize: 24
    property string startCap: 'none'
    property string endCap: 'none'
    property string dash: 'solid'
    property bool busy: false
    readonly property bool hasColor: !!kind && ['crop', 'select', 'blur', 'spotlight'].indexOf(kind) < 0
    // For a blur the width sets how coarse its squares are.
    readonly property bool hasWidth: kind === 'blur' || (hasColor && ['text', 'step', 'redact'].indexOf(kind) < 0)
    readonly property bool hasFontSize: kind === 'text' || kind === 'step'
    readonly property bool hasLineStyle: kind === 'line' || kind === 'arrow'
    readonly property bool hasContent: hasColor || hasWidth || hasFontSize || editingSelection
    readonly property var inkColors: Model.inkColors
    readonly property var strokePresets: [2, 4, 8, 12, 20]
    readonly property var fontPresets: [14, 18, 24, 36, 48]
    readonly property var capLabels: ({
            none: 'No cap',
            arrow: 'Arrowhead',
            dot: 'Dot',
            bar: 'Crossbar'
        })
    readonly property int padding: Metrics.space2
    signal colorChosen(string color)
    signal widthChosen(real width)
    signal fontSizeChosen(real size)
    signal lineStyleChosen(var patch)
    signal deleteRequested

    width: body.implicitWidth + 2 * padding
    height: Metrics.controlSmall + 2 * padding
    extent: height / 2
    fill: Theme.tokens.surface
    edge: Theme.tokens.layerWell
    clipContent: false

    component Divider: Rectangle {
        implicitWidth: 1
        implicitHeight: Metrics.controlSmall - 10
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        color: Theme.tokens.layerTrack
    }

    // One choice of a line style: a short stroke drawn with that cap or dash.
    component StyleOption: ScreenshotIconButton {
        id: option
        property string startCap: 'none'
        property string cap: 'none'
        property bool dashed: false
        helpText: accessibleName
        requestedEnabled: !root.busy && !root.locked
        contentItem: ScreenshotLineGlyph {
            startCap: option.startCap
            cap: option.cap
            dashed: option.dashed
            ink: option.checked ? Theme.tokens.accent : Theme.tokens.text
            opacity: option.enabled ? 1 : Metrics.stateDisabled
        }
    }

    Row {
        id: body
        x: root.padding
        y: root.padding
        height: Metrics.controlSmall
        spacing: Metrics.space1

        PentadText {
            visible: !!root.title
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: Metrics.space2
            rightPadding: Metrics.space2
            role: 'caption'
            wrapMode: Text.NoWrap
            color: Theme.tokens.textMuted
            text: root.title
        }

        Repeater {
            model: root.hasColor ? root.inkColors : []
            ScreenshotIconButton {
                id: swatchButton
                required property string modelData
                readonly property bool current: root.annotationColor.toLowerCase() === modelData.toLowerCase()
                iconSource: current ? Qt.resolvedUrl('../../assets/icons/material/screenshot/check-symbolic.svg') : ''
                foreground: Model.inkOn(modelData)
                accessibleName: root.services.text('Color ') + modelData
                helpText: ''
                checked: current
                requestedEnabled: !root.busy && !root.locked
                background: Rectangle {
                    anchors.centerIn: parent
                    width: Metrics.controlSmall - 6
                    height: width
                    radius: width / 2
                    color: swatchButton.modelData
                    opacity: swatchButton.enabled ? 1 : Metrics.stateDisabled
                    border.width: swatchButton.visualFocus || swatchButton.hovered ? 2 : 1
                    border.color: swatchButton.visualFocus || swatchButton.hovered ? Theme.tokens.text : Theme.tokens.layerHandle
                }
                onClicked: root.colorChosen(modelData)
            }
        }

        Divider {
            visible: root.hasColor && (root.hasWidth || root.hasFontSize)
        }

        Repeater {
            model: root.hasFontSize ? root.fontPresets : root.hasWidth ? root.strokePresets : []
            ScreenshotIconButton {
                id: presetButton
                required property real modelData
                readonly property real current: root.hasFontSize ? root.fontSize : root.strokeWidth
                accessibleName: (root.hasFontSize ? root.services.text('Text size') : root.services.text('Stroke width')) + ' ' + modelData
                helpText: accessibleName
                checked: current === modelData
                requestedEnabled: !root.busy && !root.locked
                onClicked: root.hasFontSize ? root.fontSizeChosen(modelData) : root.widthChosen(modelData)
                contentItem: Item {
                    implicitWidth: Metrics.exposedIcon
                    implicitHeight: Metrics.exposedIcon
                    opacity: presetButton.enabled ? 1 : Metrics.stateDisabled
                    Rectangle {
                        visible: !root.hasFontSize
                        anchors.centerIn: parent
                        readonly property real diameter: Math.max(4, Math.min(18, 3 + presetButton.modelData * 0.75))
                        width: diameter
                        height: diameter
                        radius: diameter / 2
                        color: presetButton.checked ? Theme.tokens.accent : Theme.tokens.text
                    }
                    PentadText {
                        visible: root.hasFontSize
                        anchors.centerIn: parent
                        role: 'caption'
                        wrapMode: Text.NoWrap
                        font.features: ({
                                'tnum': 1
                            })
                        color: presetButton.checked ? Theme.tokens.accent : Theme.tokens.text
                        text: presetButton.modelData
                    }
                }
            }
        }
        PentadSpinBox {
            id: sizeControl
            visible: root.hasWidth || root.hasFontSize
            width: Metrics.controlSmall * 2 + Metrics.space3
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: Metrics.controlSmall
            from: root.hasFontSize ? 8 : 1
            to: root.hasFontSize ? 144 : 48
            stepSize: root.hasFontSize ? 2 : 1
            value: root.hasFontSize ? root.fontSize : root.strokeWidth
            enabled: !root.busy && !root.locked
            accessibleName: root.hasFontSize ? root.services.text('Text size') : root.services.text('Stroke width')
            font.features: ({
                    'tnum': 1
                })
            onValueModified: root.hasFontSize ? root.fontSizeChosen(value) : root.widthChosen(value)
            background: ContinuousSurface {
                extent: Metrics.radiusSmall
                fill: sizeControl.activeFocus ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.accent, 0.20)) : sizeControl.hovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
            }
            up.indicator: PentadIcon {
                color: sizeControl.up.pressed || sizeControl.up.hovered || sizeControl.activeFocus ? Theme.tokens.accent : Theme.tokens.textMuted
                x: sizeControl.width - 36
                width: 16
                height: sizeControl.height
                source: Qt.resolvedUrl('../../assets/icons/material/media/add-symbolic.svg')
            }
            down.indicator: PentadIcon {
                color: sizeControl.down.pressed || sizeControl.down.hovered || sizeControl.activeFocus ? Theme.tokens.accent : Theme.tokens.textMuted
                x: sizeControl.width - 20
                width: 16
                height: sizeControl.height
                source: Qt.resolvedUrl('../../assets/icons/material/media/remove-symbolic.svg')
            }
        }

        Divider {
            visible: root.hasLineStyle
        }
        Repeater {
            model: root.hasLineStyle ? Model.lineCaps : []
            StyleOption {
                required property string modelData
                startCap: modelData
                accessibleName: root.services.text('Line start') + ': ' + root.services.text(root.capLabels[modelData])
                checked: root.startCap === modelData
                onClicked: root.lineStyleChosen({
                    startCap: modelData
                })
            }
        }
        Divider {
            visible: root.hasLineStyle
        }
        StyleOption {
            visible: root.hasLineStyle
            accessibleName: root.services.text('Solid line')
            checked: root.dash !== 'dashed'
            onClicked: root.lineStyleChosen({
                dash: 'solid'
            })
        }
        StyleOption {
            visible: root.hasLineStyle
            dashed: true
            accessibleName: root.services.text('Dashed line')
            checked: root.dash === 'dashed'
            onClicked: root.lineStyleChosen({
                dash: 'dashed'
            })
        }
        Divider {
            visible: root.hasLineStyle
        }
        Repeater {
            model: root.hasLineStyle ? Model.lineCaps : []
            StyleOption {
                required property string modelData
                cap: modelData
                accessibleName: root.services.text('Line end') + ': ' + root.services.text(root.capLabels[modelData])
                checked: root.endCap === modelData
                onClicked: root.lineStyleChosen({
                    endCap: modelData
                })
            }
        }

        Divider {
            visible: root.editingSelection && (root.hasColor || root.hasWidth || root.hasFontSize)
        }
        ScreenshotIconButton {
            visible: root.editingSelection
            iconSource: Qt.resolvedUrl('../../assets/icons/material/network/delete-symbolic.svg')
            accessibleName: root.services.text('Delete')
            requestedEnabled: !root.busy && !root.locked
            onClicked: root.deleteRequested()
        }
    }
}
