pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.theme
import qs.components
import "../../logic/capture.mjs" as Capture

// What to do with the chosen area: keep the picture, read it, or record it. The bar sits where the
// editor toolbar would and can be dragged the same way.
ContinuousSurface {
    id: root
    required property var services
    property bool horizontal: true
    property bool busy: false
    property string pendingAction: ''
    property string failedAction: ''
    property bool copied: false
    readonly property int padding: Metrics.space2 - 2
    readonly property real thickness: Metrics.controlSmall + 2 * padding
    readonly property real length: Math.max(body.implicitWidth, body.implicitHeight) + 2 * padding
    readonly property var actions: Capture.captureBar()
    property bool historyOpen: false
    // The action whose mode is on in the overlay now, such as live text; its button shows as checked.
    property string activeAction: ''
    signal actionChosen(string id)
    signal historyToggled
    signal closeRequested
    signal dragged(real x, real y, real grabAlong)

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
            Layout.preferredWidth: root.horizontal ? 14 : Metrics.controlSmall
            Layout.preferredHeight: root.horizontal ? Metrics.controlSmall : 14
            Accessible.name: root.services.text('Move toolbar')
            Grid {
                anchors.centerIn: parent
                columns: root.horizontal ? 2 : 3
                spacing: Metrics.space1 - 1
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
            model: root.actions
            delegate: GridLayout {
                id: slot
                required property var modelData
                readonly property bool primary: modelData.id === 'copy'
                flow: root.horizontal ? GridLayout.LeftToRight : GridLayout.TopToBottom
                rowSpacing: 0
                columnSpacing: 0
                Divider {
                    visible: slot.modelData.divided === true
                    horizontal: root.horizontal
                }
                ScreenshotIconButton {
                    objectName: 'capture-action-' + slot.modelData.id
                    tipBeside: !root.horizontal
                    emphasized: slot.primary
                    confirmed: slot.primary && root.copied
                    // The main action carries its name while the bar lies flat.
                    text: slot.primary && root.horizontal ? root.services.text(slot.modelData.label) : ''
                    iconSource: Qt.resolvedUrl('../../assets/icons/material/' + (slot.primary && root.copied ? 'screenshot/check-symbolic.svg' : slot.modelData.icon))
                    accessibleName: root.services.text(slot.modelData.label)
                    helpText: slot.primary ? root.help(accessibleName, 'accept') : slot.modelData.id === 'save' ? root.help(accessibleName, 'save') : accessibleName
                    checked: root.activeAction === slot.modelData.id
                    pending: root.busy && root.pendingAction === slot.modelData.id
                    error: root.failedAction === slot.modelData.id
                    feedbackDescription: pending ? root.services.text(slot.primary ? 'Copying…' : 'In progress')
                        : error ? root.services.text('Error') : confirmed ? root.services.text('Copied') : ''
                    requestedEnabled: !root.busy
                    onClicked: root.actionChosen(slot.modelData.id)
                }
            }
        }
        Divider {
            horizontal: root.horizontal
        }
        ScreenshotIconButton {
            objectName: 'capture-history-button'
            tipBeside: !root.horizontal
            iconSource: Qt.resolvedUrl('../../assets/icons/material/screenshot/history-symbolic.svg')
            accessibleName: root.services.text('Captures')
            checkable: true
            checked: root.historyOpen
            requestedEnabled: !root.busy
            onClicked: root.historyToggled()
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
