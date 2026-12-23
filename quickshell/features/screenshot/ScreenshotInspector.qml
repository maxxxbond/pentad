pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/screenshot.mjs" as Model

// The properties of what is being drawn or of the selected annotation, next to the active tool.
// Folded it is one capsule as thick as the toolbar with a chip per property. A chip unfolds it with
// that property's choices: the card grows wider and taller around them on one spatial curve and
// keeps the toolbar's corner radius; picking a colour or a size folds it back.
ContinuousSurface {
    id: root
    required property var services
    // The annotation type whose properties are shown: the active drawing tool, or the selected annotation's type.
    property string kind: ''
    // What the card edits, for assistive technology; the toolbar already marks the active tool.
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
    // The property whose choices are unfolded: '', 'color', 'size' or 'caps'.
    property string openSection: ''
    // The section the drawer draws: it keeps the last open one while the card folds.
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
    // The toolbar's inset, thickness and button gap, so the two read as one family.
    readonly property int padding: Metrics.space2
    readonly property real thickness: Metrics.controlSmall + 2 * padding
    readonly property real buttonGap: Metrics.space1 / 2
    readonly property real drawerWidth: shownSection === 'color' ? colorGrid.implicitWidth : shownSection === 'size' ? sizeRow.implicitWidth : shownSection === 'caps' ? capGrid.implicitWidth : 0
    readonly property real drawerHeight: shownSection === 'color' ? colorGrid.implicitHeight : shownSection === 'size' ? sizeRow.implicitHeight : shownSection === 'caps' ? capGrid.implicitHeight : 0
    signal colorChosen(string color)
    signal widthChosen(real width)
    signal fontSizeChosen(real size)
    signal lineStyleChosen(var patch)
    signal deleteRequested

    // A choice folds the card after the click has finished, so the pressed button is not destroyed in its own handler.
    function fold() {
        Qt.callLater(function () {
            root.openSection = '';
        });
    }
    function toggle(section) {
        openSection = openSection === section ? '' : section;
    }
    function available(section) {
        return section === 'color' ? hasColor : section === 'size' ? hasSize : section === 'caps' ? hasLineStyle : false;
    }
    // One wheel notch over the size chip is one step, between the presets as well.
    function stepSize(direction) {
        if (hasFontSize)
            fontSizeChosen(Math.max(8, Math.min(144, fontSize + 2 * direction)));
        else if (hasWidth)
            widthChosen(Math.max(1, Math.min(48, strokeWidth + direction)));
    }
    onKindChanged: if (!available(openSection)) openSection = ''
    onEditableChanged: if (!editable) openSection = ''
    onVisibleChanged: if (!visible) openSection = ''

    width: Math.max(chips.implicitWidth, openSection ? drawerWidth : 0) + 2 * padding
    height: thickness + (openSection ? padding + drawerHeight : 0)
    extent: thickness / 2
    fill: Theme.tokens.surface
    edge: Theme.tokens.layerWell
    Accessible.name: title
    Behavior on width {
        NumberAnimation {
            duration: Motion.fastSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.curveFastSpatial
        }
    }
    Behavior on height {
        NumberAnimation {
            duration: Motion.fastSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.curveFastSpatial
        }
    }

    // A chip shows the current value of one property and unfolds its choices.
    component Chip: ScreenshotIconButton {
        required property string section
        checked: root.openSection === section
        requestedEnabled: root.editable
        onClicked: root.toggle(section)
    }

    // One line cap to choose: a short stroke drawn with it.
    component CapOption: ScreenshotIconButton {
        id: option
        property string startCap: 'none'
        property string cap: 'none'
        helpText: accessibleName
        requestedEnabled: root.editable
        contentItem: ScreenshotLineGlyph {
            startCap: option.startCap
            cap: option.cap
            ink: option.checked ? Theme.tokens.accent : Theme.tokens.text
        }
    }

    Row {
        id: chips
        x: root.padding
        y: root.padding
        height: Metrics.controlSmall
        spacing: root.buttonGap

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
                    width: Metrics.exposedIcon - 2
                    height: width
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
                    readonly property real diameter: Math.max(4, Math.min(16, 3 + root.strokeWidth * 0.75))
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
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                enabled: sizeChip.enabled
                target: null
                onWheel: function (event) {
                    if (event.angleDelta.y !== 0)
                        root.stepSize(event.angleDelta.y > 0 ? 1 : -1);
                }
            }
        }
        Chip {
            id: capsChip
            section: 'caps'
            visible: root.hasLineStyle
            accessibleName: root.services.text('Line start') + ': ' + root.services.text(root.capLabels[root.startCap] || '') + ', ' + root.services.text('Line end') + ': ' + root.services.text(root.capLabels[root.endCap] || '')
            contentItem: ScreenshotLineGlyph {
                startCap: root.startCap
                cap: root.endCap
                ink: capsChip.checked ? Theme.tokens.accent : Theme.tokens.text
                opacity: capsChip.enabled ? 1 : Metrics.stateDisabled
            }
        }
        // Solid or dashed is one switch, so it needs no drawer.
        ScreenshotIconButton {
            id: dashButton
            visible: root.hasLineStyle
            accessibleName: root.services.text('Dashed line')
            checkable: true
            checked: root.dash === 'dashed'
            requestedEnabled: root.editable
            onClicked: root.lineStyleChosen({
                dash: root.dash === 'dashed' ? 'solid' : 'dashed'
            })
            contentItem: ScreenshotLineGlyph {
                dashed: true
                ink: dashButton.checked ? Theme.tokens.accent : Theme.tokens.text
                opacity: dashButton.enabled ? 1 : Metrics.stateDisabled
            }
        }
        Item {
            visible: root.editingSelection && (root.hasColor || root.hasSize)
            width: Metrics.space2
            height: parent.height
            Rectangle {
                anchors.centerIn: parent
                width: 1
                height: Metrics.controlSmall - 10
                color: Theme.tokens.layerTrack
            }
        }
        ScreenshotIconButton {
            visible: root.editingSelection
            iconSource: Qt.resolvedUrl('../../assets/icons/material/network/delete-symbolic.svg')
            accessibleName: root.services.text('Delete')
            requestedEnabled: root.editable
            onClicked: root.deleteRequested()
        }
    }

    // The unfolded choices, under the chips and inside the same surface.
    Item {
        id: drawer
        x: root.padding
        y: root.thickness
        width: root.width - 2 * root.padding
        height: root.drawerHeight
        opacity: root.openSection ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            NumberAnimation {
                duration: Motion.short
                easing.type: Motion.easeStandard
            }
        }

        Grid {
            id: colorGrid
            visible: root.shownSection === 'color'
            columns: 5
            spacing: root.buttonGap
            Repeater {
                model: Model.inkColors
                ScreenshotIconButton {
                    id: swatchButton
                    required property string modelData
                    readonly property bool current: root.annotationColor.toLowerCase() === modelData.toLowerCase()
                    accessibleName: root.services.text('Color ') + modelData
                    helpText: ''
                    checked: current
                    Accessible.checkable: true
                    Accessible.checked: current
                    requestedEnabled: root.editable
                    // Focus is a filled tile; the applied ink is marked inside the dot. They
                    // look different even when focus is on another gray swatch.
                    background: Rectangle {
                        objectName: 'annotation-swatch-keyboard-focus'
                        visible: swatchButton.visualFocus
                        radius: Metrics.radiusSmall
                        color: Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.accent, 0.30))
                    }
                    contentItem: Item {
                        implicitWidth: Metrics.exposedIcon
                        implicitHeight: Metrics.exposedIcon
                        Rectangle {
                            id: inkDot
                            anchors.centerIn: parent
                            readonly property real diameter: swatchButton.hovered && !swatchButton.current ? Metrics.exposedIcon + 2 : Metrics.exposedIcon
                            width: diameter
                            height: diameter
                            radius: diameter / 2
                            color: swatchButton.modelData
                            border.width: 1
                            border.color: Theme.tokens.layerHandle
                            Behavior on width {
                                enabled: !Theme.tokens.reducedMotion
                                NumberAnimation {
                                    duration: Motion.short
                                    easing.type: Motion.easeStandard
                                }
                            }
                            PentadIcon {
                                objectName: 'annotation-swatch-selected-check'
                                anchors.centerIn: parent
                                visible: swatchButton.current
                                source: Qt.resolvedUrl('../../assets/icons/material/controls/check-symbolic.svg')
                                pixelSize: Metrics.panelIcon - 2
                                color: Theme.inkOn(swatchButton.modelData)
                                Accessible.ignored: true
                            }
                        }
                    }
                    Keys.onReturnPressed: swatchButton.clicked()
                    Keys.onEnterPressed: swatchButton.clicked()
                    onClicked: {
                        const fromKeyboard = visualFocus;
                        root.colorChosen(modelData);
                        if (fromKeyboard)
                            colorChip.forceActiveFocus(Qt.TabFocusReason);
                        root.fold();
                    }
                }
            }
        }

        Row {
            id: sizeRow
            visible: root.shownSection === 'size'
            spacing: root.buttonGap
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
                            font.features: ({
                                    'tnum': 1
                                })
                            color: presetButton.checked ? Theme.tokens.accent : Theme.tokens.text
                            text: presetButton.modelData
                        }
                    }
                }
            }
        }

        // Start caps over end caps, in the same four columns.
        Grid {
            id: capGrid
            visible: root.shownSection === 'caps'
            columns: Model.lineCaps.length
            spacing: root.buttonGap
            Repeater {
                model: Model.lineCaps
                CapOption {
                    required property string modelData
                    startCap: modelData
                    accessibleName: root.services.text('Line start') + ': ' + root.services.text(root.capLabels[modelData] || '')
                    checked: root.startCap === modelData
                    onClicked: root.lineStyleChosen({
                        startCap: modelData
                    })
                }
            }
            Repeater {
                model: Model.lineCaps
                CapOption {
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
