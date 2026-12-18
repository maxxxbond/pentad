pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.theme
import qs.components

ContinuousSurface {
    id: root
    required property var services
    property bool horizontal: true
    property string tool: 'select'
    property bool layersOpen: false
    property bool busy: false
    property string pendingAction: ''
    property string failedAction: ''
    property bool copied: false
    property bool canUndo: false
    property bool canRedo: false
    readonly property int padding: Metrics.space2
    readonly property real thickness: Metrics.controlSmall + 2 * padding
    readonly property real length: Math.max(body.implicitWidth, body.implicitHeight) + 2 * padding
    readonly property bool dragging: gripArea.pressed
    signal toolChosen(string tool)
    signal layersToggled
    signal undoRequested
    signal redoRequested
    signal copyRequested
    signal saveRequested
    signal closeRequested
    signal dragged(real x, real y, real grabAlong)
    readonly property var frameTools: [
        {
            id: 'select',
            icon: 'near-me',
            label: 'Select'
        },
        {
            id: 'crop',
            icon: 'crop',
            label: 'Crop'
        }
    ]
    readonly property var drawTools: [
        {
            id: 'brush',
            icon: 'edit',
            label: 'Brush'
        },
        {
            id: 'highlight',
            icon: 'ink-highlighter',
            label: 'Highlight'
        },
        {
            id: 'line',
            icon: 'horizontal-rule',
            label: 'Line'
        },
        {
            id: 'arrow',
            icon: 'north-east',
            label: 'Arrow'
        },
        {
            id: 'rectangle',
            icon: 'rectangle',
            label: 'Rectangle'
        },
        {
            id: 'ellipse',
            icon: 'circle',
            label: 'Ellipse'
        },
        {
            id: 'text',
            icon: 'text-fields',
            label: 'Text'
        },
        {
            id: 'step',
            icon: 'counter-1',
            label: 'Numbered step'
        },
        {
            id: 'redact',
            icon: 'format-color-fill',
            label: 'Redact'
        },
        {
            id: 'blur',
            icon: 'blur-on',
            label: 'Blur'
        },
        {
            id: 'spotlight',
            icon: 'flare',
            label: 'Focus area'
        }
    ]
    // The visible name of a tool, for the panel that edits it.
    function toolLabel(id) {
        const all = frameTools.concat(drawTools);
        for (let i = 0; i < all.length; i++)
            if (all[i].id === id)
                return services.text(all[i].label);
        return '';
    }
    // Where the button of a tool sits along the toolbar, from its leading edge to the button's centre.
    function toolOffset(id) {
        for (let i = 0; i < body.children.length; i++) {
            const item = body.children[i];
            if (item.toolId === id)
                return horizontal ? body.x + item.x + item.width / 2 : body.y + item.y + item.height / 2;
        }
        return length / 2;
    }
    function icon(name) {
        return Qt.resolvedUrl('../../assets/icons/material/screenshot/' + name + '-symbolic.svg');
    }
    function help(label, action) {
        const key = services.config.documents.screenshots?.localKeys?.[action] || '';
        return label + (key ? ' · ' + key : '');
    }
    width: horizontal ? length : thickness
    height: horizontal ? thickness : length
    extent: thickness / 2
    fill: Theme.tokens.surface
    edge: Theme.tokens.layerWell
    clipContent: false
    component Divider: Rectangle {
        property bool horizontal: true
        Layout.alignment: Qt.AlignCenter
        Layout.leftMargin: horizontal ? 4 : 0
        Layout.rightMargin: horizontal ? 4 : 0
        Layout.topMargin: horizontal ? 0 : 4
        Layout.bottomMargin: horizontal ? 0 : 4
        implicitWidth: horizontal ? 1 : Metrics.controlSmall - 10
        implicitHeight: horizontal ? Metrics.controlSmall - 10 : 1
        color: Theme.tokens.layerTrack
    }

    GridLayout {
        id: body
        x: root.padding
        y: root.padding
        flow: root.horizontal ? GridLayout.LeftToRight : GridLayout.TopToBottom
        rows: 64
        columns: 64
        rowSpacing: 2
        columnSpacing: 2

        Item {
            id: grip
            Layout.preferredWidth: root.horizontal ? 14 : Metrics.controlSmall
            Layout.preferredHeight: root.horizontal ? Metrics.controlSmall : 14
            Accessible.name: root.services.text('Move toolbar')
            Grid {
                anchors.centerIn: parent
                columns: root.horizontal ? 2 : 3
                spacing: 3
                Repeater {
                    model: 6
                    Rectangle {
                        width: 3
                        height: 3
                        radius: 1.5
                        color: gripArea.pressed || gripArea.containsMouse ? Theme.tokens.text : Theme.tokens.textMuted
                    }
                }
            }
            MouseArea {
                id: gripArea
                property real grabAlong: 0
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                enabled: !root.busy
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPressed: function (mouse) {
                    const p = mapToItem(root, mouse.x, mouse.y);
                    grabAlong = root.horizontal ? p.x : p.y;
                }
                onPositionChanged: function (mouse) {
                    if (!pressed || !root.parent)
                        return;
                    const p = mapToItem(root.parent, mouse.x, mouse.y);
                    root.dragged(p.x, p.y, grabAlong);
                }
            }
        }

        Repeater {
            model: root.frameTools
            ScreenshotIconButton {
                tipBeside: !root.horizontal
                required property var modelData
                readonly property string toolId: modelData.id
                iconSource: root.icon(modelData.icon)
                accessibleName: root.services.text(modelData.label)
                helpText: root.help(accessibleName, modelData.id)
                checkable: true
                checked: root.tool === modelData.id
                requestedEnabled: !root.busy
                onClicked: root.toolChosen(modelData.id)
            }
        }
        Divider {
            horizontal: root.horizontal
        }
        Repeater {
            model: root.drawTools
            ScreenshotIconButton {
                tipBeside: !root.horizontal
                required property var modelData
                readonly property string toolId: modelData.id
                iconSource: root.icon(modelData.icon)
                accessibleName: root.services.text(modelData.label)
                helpText: root.help(accessibleName, modelData.id)
                checkable: true
                checked: root.tool === modelData.id
                requestedEnabled: !root.busy
                onClicked: root.toolChosen(modelData.id)
            }
        }
        Divider {
            horizontal: root.horizontal
        }

        ScreenshotIconButton {
            tipBeside: !root.horizontal
            iconSource: root.icon('layers')
            accessibleName: root.services.text('Layers')
            checkable: true
            checked: root.layersOpen
            requestedEnabled: !root.busy
            onClicked: root.layersToggled()
        }
        Divider {
            horizontal: root.horizontal
        }

        ScreenshotIconButton {
            tipBeside: !root.horizontal
            iconSource: root.icon('undo')
            accessibleName: root.services.text('Undo')
            helpText: root.help(accessibleName, 'undo')
            requestedEnabled: root.canUndo && !root.busy
            onClicked: root.undoRequested()
        }
        ScreenshotIconButton {
            tipBeside: !root.horizontal
            iconSource: root.icon('redo')
            accessibleName: root.services.text('Redo')
            helpText: root.help(accessibleName, 'redo')
            requestedEnabled: root.canRedo && !root.busy
            onClicked: root.redoRequested()
        }
        Divider {
            horizontal: root.horizontal
        }

        ScreenshotIconButton {
            tipBeside: !root.horizontal
            iconSource: root.icon('save')
            accessibleName: root.services.text('Save')
            helpText: root.help(accessibleName, 'save')
            pending: root.busy && root.pendingAction === 'save'
            error: root.failedAction === 'save'
            feedbackDescription: pending ? root.services.text('Saving…') : error ? root.services.text('Error') : ''
            requestedEnabled: !root.busy
            onClicked: root.saveRequested()
        }
        ScreenshotIconButton {
            tipBeside: !root.horizontal
            objectName: 'screenshot-copy-action'
            emphasized: true
            confirmed: root.copied
            iconSource: root.icon(root.copied ? 'check' : 'content-copy')
            accessibleName: root.services.text('Copy')
            helpText: root.help(accessibleName, 'copy')
            pending: root.busy && root.pendingAction === 'copy'
            error: root.failedAction === 'copy'
            feedbackDescription: pending ? root.services.text('Copying…')
                : error ? root.services.text('Error') : confirmed ? root.services.text('Copied') : ''
            requestedEnabled: !root.busy
            onClicked: root.copyRequested()
        }
        ScreenshotIconButton {
            tipBeside: !root.horizontal
            iconSource: Qt.resolvedUrl('../../assets/icons/material/media/close-symbolic.svg')
            accessibleName: root.services.text('Close')
            helpText: root.help(accessibleName, 'cancel')
            requestedEnabled: !root.busy
            onClicked: root.closeRequested()
        }
    }
}
