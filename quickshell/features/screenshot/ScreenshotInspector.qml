pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/screenshot.mjs" as Model

// A small card beside the toolbar with the properties of what is being drawn or of the selected
// annotation. The first row names it, the second holds one chip per property; a chip unfolds the
// card downwards with that property's choices, and a choice folds it back.
ContinuousSurface {
    id: root
    required property var services
    // The annotation type whose properties are shown: the active drawing tool, or the selected annotation's type.
    property string kind: ''
    property string title: ''
    // True when the card edits a selected annotation rather than the next one to be drawn.
    property bool editingSelection: false
    property bool locked: false
    property string annotationColor: Model.inkColors[0]
    property real strokeWidth: 4
    property real fontSize: 24
    property string startCap: 'none'
    property string endCap: 'none'
    property string dash: 'solid'
    property bool busy: false
    // The property whose choices are unfolded: '', 'color', 'size' or 'style'.
    property string openSection: ''
    // The section the drawer draws: it keeps the last open one while the drawer folds away.
    property string shownSection: ''
    onOpenSectionChanged: if (openSection) shownSection = openSection
    readonly property bool hasColor: !!kind && ['crop', 'select', 'blur', 'spotlight'].indexOf(kind) < 0
    // For a blur the width sets how coarse its squares are.
    readonly property bool hasWidth: kind === 'blur' || (hasColor && ['text', 'step', 'redact'].indexOf(kind) < 0)
    readonly property bool hasFontSize: kind === 'text' || kind === 'step'
    readonly property bool hasSize: hasWidth || hasFontSize
    readonly property bool hasLineStyle: kind === 'line' || kind === 'arrow'
    readonly property bool hasContent: hasColor || hasSize || editingSelection
    readonly property bool editable: !busy && !locked
    readonly property var strokePresets: [2, 4, 8, 12, 20]
    readonly property var fontPresets: [14, 18, 24, 36, 48]
    readonly property var capLabels: ({
            none: 'No cap',
            arrow: 'Arrowhead',
            dot: 'Dot',
            bar: 'Crossbar'
        })
    readonly property int padding: Metrics.space2
    // Five buttons wide: five chips, five swatches, five size presets.
    readonly property real innerWidth: 5 * Metrics.controlSmall + 4 * Metrics.space1
    signal colorChosen(string color)
    signal widthChosen(real width)
    signal fontSizeChosen(real size)
    signal lineStyleChosen(var patch)
    signal deleteRequested

    // A choice folds the drawer after the click has finished, so the pressed button is not destroyed in its own handler.
    function fold() {
        Qt.callLater(function () {
            root.openSection = '';
        });
    }
    function toggle(section) {
        openSection = openSection === section ? '' : section;
    }
    function available(section) {
        return section === 'color' ? hasColor : section === 'size' ? hasSize : section === 'style' ? hasLineStyle : false;
    }
    onKindChanged: if (!available(openSection)) openSection = ''
    onEditableChanged: if (!editable) openSection = ''
    onVisibleChanged: if (!visible) openSection = ''

    width: innerWidth + 2 * padding
    height: column.height + 2 * padding
    extent: Metrics.radiusCard
    fill: Theme.tokens.surface
    edge: Theme.tokens.layerWell

    // A chip shows the current value of one property and unfolds its choices.
    component Chip: ScreenshotIconButton {
        required property string section
        checked: root.openSection === section
        requestedEnabled: root.editable
        onClicked: root.toggle(section)
    }

    // One choice of a line style: a short stroke drawn with that cap or dash.
    component StyleOption: ScreenshotIconButton {
        id: option
        property string startCap: 'none'
        property string cap: 'none'
        property bool dashed: false
        helpText: accessibleName
        requestedEnabled: root.editable
        contentItem: ScreenshotLineGlyph {
            startCap: option.startCap
            cap: option.cap
            dashed: option.dashed
            ink: option.checked ? Theme.tokens.accent : Theme.tokens.text
        }
    }

    Column {
        id: column
        x: root.padding
        y: root.padding
        width: root.innerWidth
        spacing: Metrics.space1

        Item {
            width: parent.width
            height: Metrics.controlSmall
            PentadText {
                anchors.left: parent.left
                anchors.right: deleteButton.visible ? deleteButton.left : parent.right
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: Metrics.space1
                role: 'caption'
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                color: Theme.tokens.textMuted
                text: root.title
            }
            ScreenshotIconButton {
                id: deleteButton
                anchors.right: parent.right
                visible: root.editingSelection
                iconSource: Qt.resolvedUrl('../../assets/icons/material/network/delete-symbolic.svg')
                accessibleName: root.services.text('Delete')
                requestedEnabled: root.editable
                onClicked: root.deleteRequested()
            }
        }

        Row {
            spacing: Metrics.space1
            Chip {
                id: colorChip
                section: 'color'
                visible: root.hasColor
                accessibleName: root.services.text('Color') + ' ' + root.annotationColor
                contentItem: Item {
                    implicitWidth: Metrics.exposedIcon
                    implicitHeight: Metrics.exposedIcon
                    opacity: colorChip.enabled ? 1 : Metrics.stateDisabled
                    Rectangle {
                        anchors.centerIn: parent
                        width: Metrics.exposedIcon
                        height: Metrics.exposedIcon
                        radius: width / 2
                        color: root.annotationColor
                        border.width: 1
                        border.color: Theme.tokens.textFaint
                    }
                }
            }
            Chip {
                id: sizeChip
                section: 'size'
                visible: root.hasSize
                accessibleName: root.hasFontSize ? root.services.text('Text size') + ' ' + root.fontSize : root.services.text('Stroke width') + ' ' + root.strokeWidth
                contentItem: Item {
                    implicitWidth: Metrics.exposedIcon
                    implicitHeight: Metrics.exposedIcon
                    opacity: sizeChip.enabled ? 1 : Metrics.stateDisabled
                    Rectangle {
                        visible: !root.hasFontSize
                        anchors.centerIn: parent
                        readonly property real diameter: Math.max(5, Math.min(16, 3 + root.strokeWidth * 0.75))
                        width: diameter
                        height: diameter
                        radius: diameter / 2
                        color: sizeChip.checked ? Theme.tokens.accent : Theme.tokens.text
                    }
                    PentadText {
                        visible: root.hasFontSize
                        anchors.centerIn: parent
                        role: 'caption'
                        wrapMode: Text.NoWrap
                        font.features: ({
                                'tnum': 1
                            })
                        color: sizeChip.checked ? Theme.tokens.accent : Theme.tokens.text
                        text: Math.round(root.fontSize)
                    }
                }
            }
            Chip {
                id: styleChip
                section: 'style'
                visible: root.hasLineStyle
                accessibleName: root.services.text('Line style')
                contentItem: ScreenshotLineGlyph {
                    startCap: root.startCap
                    cap: root.endCap
                    dashed: root.dash === 'dashed'
                    ink: styleChip.checked ? Theme.tokens.accent : Theme.tokens.text
                    opacity: styleChip.enabled ? 1 : Metrics.stateDisabled
                }
            }
        }

        // The unfolded choices. Its height follows the open section with an expressive spring curve.
        Item {
            id: drawer
            width: parent.width
            height: root.openSection ? choices.height + Metrics.space1 : 0
            clip: true
            visible: height > 0
            Behavior on height {
                NumberAnimation {
                    duration: Motion.fastSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Motion.curveFastSpatial
                }
            }
            Rectangle {
                width: parent.width
                height: 1
                color: Theme.tokens.layerTrack
            }
            Item {
                id: choices
                y: Metrics.space1 + 1
                width: parent.width
                height: (root.shownSection === 'color' ? colorGrid.height : root.shownSection === 'size' ? sizeChoices.height : root.shownSection === 'style' ? styleRows.height : 0) + Metrics.space1
                opacity: root.openSection ? 1 : 0
                Behavior on opacity {
                    NumberAnimation {
                        duration: Motion.short
                        easing.type: Motion.easeStandard
                    }
                }

                Grid {
                    id: colorGrid
                    y: Metrics.space1
                    visible: root.shownSection === 'color'
                    columns: 5
                    spacing: Metrics.space1
                    Repeater {
                        model: Model.inkColors
                        ScreenshotIconButton {
                            id: swatchButton
                            required property string modelData
                            readonly property bool current: root.annotationColor.toLowerCase() === modelData.toLowerCase()
                            iconSource: current ? Qt.resolvedUrl('../../assets/icons/material/screenshot/check-symbolic.svg') : ''
                            foreground: Model.inkOn(modelData)
                            accessibleName: root.services.text('Color ') + modelData
                            helpText: ''
                            checked: current
                            requestedEnabled: root.editable
                            background: Rectangle {
                                radius: height / 2
                                color: swatchButton.modelData
                                border.width: swatchButton.visualFocus || swatchButton.hovered ? 2 : 1
                                border.color: swatchButton.visualFocus || swatchButton.hovered ? Theme.tokens.text : Theme.tokens.layerHandle
                            }
                            onClicked: {
                                root.colorChosen(modelData);
                                root.fold();
                            }
                        }
                    }
                }

                Column {
                    id: sizeChoices
                    y: Metrics.space1
                    visible: root.shownSection === 'size'
                    width: parent.width
                    spacing: Metrics.space1
                    Row {
                        spacing: Metrics.space1
                        Repeater {
                            model: root.hasFontSize ? root.fontPresets : root.strokePresets
                            ScreenshotIconButton {
                                id: presetButton
                                required property real modelData
                                readonly property real current: root.hasFontSize ? root.fontSize : root.strokeWidth
                                accessibleName: String(modelData)
                                helpText: ''
                                checked: current === modelData
                                requestedEnabled: root.editable
                                onClicked: {
                                    root.hasFontSize ? root.fontSizeChosen(modelData) : root.widthChosen(modelData);
                                    root.fold();
                                }
                                contentItem: Item {
                                    implicitWidth: Metrics.exposedIcon
                                    implicitHeight: Metrics.exposedIcon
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
                                        color: presetButton.checked ? Theme.tokens.accent : Theme.tokens.text
                                        text: presetButton.modelData
                                    }
                                }
                            }
                        }
                    }
                    PentadSpinBox {
                        id: sizeControl
                        width: parent.width
                        implicitHeight: Metrics.controlSmall
                        from: root.hasFontSize ? 8 : 1
                        to: root.hasFontSize ? 144 : 48
                        stepSize: root.hasFontSize ? 2 : 1
                        value: root.hasFontSize ? root.fontSize : root.strokeWidth
                        enabled: root.editable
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
                }

                // A line style is three choices, so they stay unfolded until the chip is pressed again.
                Column {
                    id: styleRows
                    y: Metrics.space1
                    visible: root.shownSection === 'style'
                    spacing: Metrics.space1
                    Row {
                        spacing: Metrics.space1
                        Repeater {
                            model: Model.lineCaps
                            StyleOption {
                                required property string modelData
                                startCap: modelData
                                accessibleName: root.services.text('Line start') + ': ' + root.services.text(root.capLabels[modelData] || '')
                                checked: root.startCap === modelData
                                onClicked: root.lineStyleChosen({
                                    startCap: modelData
                                })
                            }
                        }
                    }
                    Row {
                        spacing: Metrics.space1
                        Repeater {
                            model: Model.lineDashes
                            StyleOption {
                                required property string modelData
                                dashed: modelData === 'dashed'
                                accessibleName: root.services.text(modelData === 'dashed' ? 'Dashed line' : 'Solid line')
                                checked: root.dash === modelData
                                onClicked: root.lineStyleChosen({
                                    dash: modelData
                                })
                            }
                        }
                    }
                    Row {
                        spacing: Metrics.space1
                        Repeater {
                            model: Model.lineCaps
                            StyleOption {
                                required property string modelData
                                cap: modelData
                                accessibleName: root.services.text('Line end') + ': ' + root.services.text(root.capLabels[modelData] || '')
                                checked: root.endCap === modelData
                                onClicked: root.lineStyleChosen({
                                    endCap: modelData
                                })
                            }
                        }
                    }
                }
            }
        }
    }
}
