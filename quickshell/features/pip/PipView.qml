pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Wayland
import qs.components
import qs.theme
import qs.features.screenshot

// One picture in picture (services/PictureInPicture.qml): the live window with room for its shadow
// around it. A click goes to the real window, a drag moves the picture, the wheel or its corner
// resizes it, a middle click closes it. Close shows on hover. With the keyboard, after a Tab or a
// click: Enter goes to the window, Escape or Delete closes, the arrows move, + and - resize.
// shell/PipHost.qml puts each one in its own layer window.
Item {
    id: root
    required property var services
    required property var store
    required property var pip
    readonly property var toplevel: pip ? store.toplevelFor(pip.address) : null
    readonly property string title: toplevel ? String(toplevel.title || '') : ''
    readonly property alias frame: frame
    // What is captured; the real window, or a stand-in for a picture of this view.
    property var captureSource: toplevel ? toplevel.wayland : null
    // Room for the floating shadow; only the picture takes input.
    readonly property int room: Metrics.overlayShadowRoom
    readonly property int dragStart: Metrics.space1
    // While dragging, the window follows the pointer; the store gets the place on release.
    property bool dragging: false
    property real dragX: 0
    property real dragY: 0
    readonly property real placeX: dragging ? dragX : pip ? pip.x : 0
    readonly property real placeY: dragging ? dragY : pip ? pip.y : 0
    property bool forceControls: false
    readonly property bool showControls: forceControls || activeFocus || pictureArea.containsMouse || corner.containsMouse || corner.pressed || closeButton.hovered
    implicitWidth: (pip ? pip.width : 1) + 2 * room
    implicitHeight: (pip ? pip.height : 1) + 2 * room
    focus: true
    Accessible.role: Accessible.Button
    Accessible.name: services.text('Picture in picture: {title}', {
        title: title
    })
    Accessible.onPressAction: root.jump()

    function jump() {
        if (root.pip)
            root.store.show(root.pip.address);
    }
    function close() {
        if (root.pip)
            root.store.close(root.pip.address);
    }
    function moveBy(dx, dy) {
        root.store.move(root.pip.address, root.pip.x + dx, root.pip.y + dy);
    }
    Keys.onPressed: function (event) {
        if (!root.pip || root.dragging)
            return;
        // Longer than the pull of an edge, so an arrow always gets a picture away from it.
        const step = Metrics.space4 * 3;
        switch (event.key) {
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Space:
            root.jump();
            break;
        case Qt.Key_Escape:
        case Qt.Key_Delete:
            root.close();
            break;
        case Qt.Key_Plus:
        case Qt.Key_Equal:
            root.store.resize(root.pip.address, root.pip.width * 1.1, 0.5, 0.5);
            break;
        case Qt.Key_Minus:
            root.store.resize(root.pip.address, root.pip.width / 1.1, 0.5, 0.5);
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
        objectName: 'pip-frame'
        x: root.room
        y: root.room
        width: root.pip ? root.pip.width : 1
        height: root.pip ? root.pip.height : 1
        extent: Metrics.radiusCard
        fill: Theme.tokens.surface
        castsShadow: true

        // Until the first frame, and for a window that stopped giving any: what it is.
        PentadText {
            anchors.centerIn: parent
            width: parent.width - 2 * Metrics.space4
            visible: !picture.hasContent
            text: root.title
            color: Theme.tokens.textMuted
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            maximumLineCount: 2
        }
        ScreencopyView {
            id: picture
            objectName: 'pip-picture'
            anchors.fill: parent
            captureSource: root.captureSource
            live: true
            paintCursor: false
            // A window that was resized while its picture is open.
            onSourceSizeChanged: if (hasContent && root.pip)
                root.store.reshape(root.pip.address, sourceSize.width, sourceSize.height)
        }

        MouseArea {
            id: pictureArea
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
            property real pressX: 0
            property real pressY: 0
            onPressed: function (mouse) {
                pressX = mouse.x;
                pressY = mouse.y;
            }
            onPositionChanged: function (mouse) {
                if (!(pressedButtons & Qt.LeftButton) || !root.pip)
                    return;
                if (!root.dragging) {
                    if (Math.hypot(mouse.x - pressX, mouse.y - pressY) < root.dragStart)
                        return;
                    root.dragX = root.pip.x;
                    root.dragY = root.pip.y;
                    root.dragging = true;
                }
                // The window moves under the pointer, so the offset from the press point is the step.
                root.dragX += mouse.x - pressX;
                root.dragY += mouse.y - pressY;
            }
            onReleased: function (mouse) {
                if (root.dragging) {
                    root.store.move(root.pip.address, root.dragX, root.dragY);
                    root.dragging = false;
                } else if (containsMouse && mouse.button === Qt.MiddleButton)
                    root.close();
                else if (containsMouse)
                    root.jump();
            }
            onCanceled: root.dragging = false
            onWheel: function (wheel) {
                const steps = wheel.angleDelta.y / 120;
                if (steps !== 0 && root.pip)
                    root.store.resize(root.pip.address, root.pip.width * Math.pow(1.1, steps), wheel.x / width, wheel.y / height);
            }
        }

        // The bottom right corner resizes, with the top left one held.
        MouseArea {
            id: corner
            objectName: 'pip-corner'
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: Metrics.controlSmall
            height: width
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.SizeFDiagCursor
            property real grip: 0
            onPressed: function (mouse) {
                grip = width - mouse.x;
            }
            onPositionChanged: function (mouse) {
                if (pressed && root.pip)
                    root.store.resize(root.pip.address, mapToItem(frame, mouse.x, mouse.y).x + grip, 0, 0);
            }
        }

        ContinuousSurface {
            objectName: 'pip-controls'
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Metrics.space2
            width: closeButton.implicitWidth + 2 * Metrics.space1
            height: Metrics.controlSmall + 2 * Metrics.space1
            capsule: true
            fill: Theme.tokens.surface
            clipContent: false
            opacity: root.showControls ? 1 : 0
            Behavior on opacity {
                NumberAnimation {
                    duration: Motion.short
                }
            }
            ScreenshotIconButton {
                id: closeButton
                anchors.centerIn: parent
                iconSource: Qt.resolvedUrl('../../assets/icons/material/close-symbolic.svg')
                accessibleName: root.services.text('Close')
                onClicked: root.close()
            }
        }
    }
}
