pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// A capture pinned over the desktop (services/CapturePins.qml): the picture with room for its
// shadow around it. Drag moves it, the wheel zooms around the pointer, a double click returns it
// to the size it was taken at, a middle click closes it. Copy and Close show on hover.
// A click also gives the pin the keyboard: Escape or Delete closes it, Ctrl+C copies, + and - zoom,
// 0 returns it to the size it was taken at, the arrows move it (Shift for longer steps). Without a
// pointer, the `capture-pin-close` shortcut (Super+Shift+Escape) closes the newest pin.
// shell/PinHost.qml puts each one in its own layer window.
Item {
    id: root
    required property var services
    required property var store
    required property var pin
    readonly property alias frame: frame
    // Room for the floating shadow; only the picture takes input.
    readonly property int room: Metrics.overlayShadowRoom
    readonly property real pictureWidth: pin ? Math.max(1, Math.round(pin.width * pin.scale)) : 1
    readonly property real pictureHeight: pin ? Math.max(1, Math.round(pin.height * pin.scale)) : 1
    // While dragging, the window follows the pointer; the store gets the place on release.
    property bool dragging: false
    property real dragX: 0
    property real dragY: 0
    readonly property real placeX: dragging ? dragX : pin ? pin.x : 0
    readonly property real placeY: dragging ? dragY : pin ? pin.y : 0
    // Shown while the pointer is over the pin; `forceControls` keeps them for a picture of them.
    property bool forceControls: false
    // The controls also stay while the pin has the keyboard, so it shows which pin the keys reach.
    readonly property bool showControls: forceControls || activeFocus || pictureArea.containsMouse || copyButton.hovered || closeButton.hovered || zoomButton.hovered
    implicitWidth: pictureWidth + 2 * room
    implicitHeight: pictureHeight + 2 * room
    focus: true

    function moveBy(dx, dy) {
        if (root.pin)
            root.store.move(root.pin.id, root.pin.x + dx, root.pin.y + dy);
    }
    function zoomBy(factor) {
        if (root.pin)
            root.store.zoom(root.pin.id, factor, root.pictureWidth / 2, root.pictureHeight / 2);
    }
    Keys.onPressed: function (event) {
        if (!root.pin || root.dragging)
            return;
        if (event.matches(StandardKey.Copy)) {
            root.store.copy(root.pin.id);
            event.accepted = true;
            return;
        }
        const step = (event.modifiers & Qt.ShiftModifier) !== 0 ? Metrics.space4 * 4 : Metrics.space2;
        switch (event.key) {
        case Qt.Key_Escape:
        case Qt.Key_Delete:
            root.store.close(root.pin.id);
            break;
        case Qt.Key_Plus:
        case Qt.Key_Equal:
            root.zoomBy(1.1);
            break;
        case Qt.Key_Minus:
            root.zoomBy(1 / 1.1);
            break;
        case Qt.Key_0:
            root.store.resetZoom(root.pin.id);
            break;
        case Qt.Key_Left:
            root.moveBy(-step, 0);
            break;
        case Qt.Key_Right:
            root.moveBy(step, 0);
            break;
        case Qt.Key_Up:
            root.moveBy(0, -step);
            break;
        case Qt.Key_Down:
            root.moveBy(0, step);
            break;
        default:
            return;
        }
        event.accepted = true;
    }

    ContinuousSurface {
        id: frame
        objectName: 'capture-pin-frame'
        x: root.room
        y: root.room
        width: root.pictureWidth
        height: root.pictureHeight
        extent: Math.min(Metrics.radiusCard, Math.min(width, height) / 4)
        fill: Theme.tokens.surface
        castsShadow: true

        Image {
            objectName: 'capture-pin-image'
            anchors.fill: parent
            source: root.pin ? 'file://' + root.pin.path : ''
            cache: false
            asynchronous: true
            smooth: true
            mipmap: root.pin && root.pin.scale < 1
            fillMode: Image.Stretch
            Accessible.role: Accessible.Graphic
            Accessible.name: root.services.text('Pinned capture')
        }

        MouseArea {
            id: pictureArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property real pressX: 0
            property real pressY: 0
            onPressed: function (mouse) {
                root.forceActiveFocus();
                if (mouse.button !== Qt.LeftButton)
                    return;
                pressX = mouse.x;
                pressY = mouse.y;
                root.dragX = root.placeX;
                root.dragY = root.placeY;
                root.dragging = true;
            }
            onPositionChanged: function (mouse) {
                if (!root.dragging)
                    return;
                // The window moves under the pointer, so the offset from the press point is the step.
                root.dragX += mouse.x - pressX;
                root.dragY += mouse.y - pressY;
            }
            onReleased: function (mouse) {
                if (mouse.button === Qt.MiddleButton) {
                    root.store.close(root.pin.id);
                    return;
                }
                if (!root.dragging)
                    return;
                root.store.move(root.pin.id, root.dragX, root.dragY);
                root.dragging = false;
            }
            onCanceled: root.dragging = false
            onDoubleClicked: root.store.resetZoom(root.pin.id)
            onWheel: function (wheel) {
                const steps = wheel.angleDelta.y / 120;
                if (steps !== 0)
                    root.store.zoom(root.pin.id, Math.pow(1.1, steps), wheel.x, wheel.y);
            }
        }

        ContinuousSurface {
            id: controls
            objectName: 'capture-pin-controls'
            readonly property int padding: Metrics.space1
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Metrics.space2
            width: controlRow.implicitWidth + 2 * padding
            height: Metrics.controlSmall + 2 * padding
            capsule: true
            fill: Theme.tokens.surface
            clipContent: false
            visible: root.pictureWidth >= width + 2 * Metrics.space2 && root.pictureHeight >= height + 2 * Metrics.space2
            opacity: root.showControls ? 1 : 0
            Behavior on opacity {
                NumberAnimation {
                    duration: Motion.short
                }
            }
            Row {
                id: controlRow
                x: controls.padding
                y: controls.padding
                spacing: Metrics.space1 / 2
                ScreenshotIconButton {
                    id: zoomButton
                    visible: root.pin && root.pin.scale !== 1
                    // How far it is zoomed; a click returns it to the size it was taken at.
                    text: root.pin ? Math.round(root.pin.scale * 100) + '%' : ''
                    iconSource: Qt.resolvedUrl('../../assets/icons/material/zoom-in-symbolic.svg')
                    accessibleName: root.services.text('Original size')
                    onClicked: root.store.resetZoom(root.pin.id)
                }
                ScreenshotIconButton {
                    id: copyButton
                    iconSource: Qt.resolvedUrl('../../assets/icons/material/screenshot/content-copy-symbolic.svg')
                    accessibleName: root.services.text('Copy')
                    onClicked: root.store.copy(root.pin.id)
                }
                ScreenshotIconButton {
                    id: closeButton
                    iconSource: Qt.resolvedUrl('../../assets/icons/material/close-symbolic.svg')
                    accessibleName: root.services.text('Close')
                    onClicked: root.store.close(root.pin.id)
                }
            }
        }
    }
}
