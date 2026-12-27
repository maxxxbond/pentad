pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import '../../logic/image-geometry.mjs' as Geo

// Only the image itself is hit-testable; letterboxing never changes the pixel origin.
Item {
    id: root
    required property string preview
    required property int sourceW
    required property int sourceH
    required property var box
    required property real ratio
    required property var translate
    signal framed(var rectangle)
    property alias ready: photo.status
    activeFocusOnTab: true
    implicitHeight: Math.max(130, Math.min(226, width * sourceH / Math.max(1, sourceW)))
    Accessible.role: Accessible.Graphic
    Accessible.name: translate('Crop area')
    Accessible.description: translate('Drag to frame. Arrows move; Shift + arrows resize.')
    property var pressBox: null
    property string handle: ''
    function clamp(n, low, high) { return Math.min(high, Math.max(low, n)); }
    function keyEdit(event) {
        if (event.key === Qt.Key_Escape && pressBox) { framed(pressBox); pressBox = null; handle = ''; event.accepted = true; return; }
        const dx = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0;
        const dy = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0;
        if ((!dx && !dy) || !box || !enabled) return;
        const step = event.modifiers & Qt.ControlModifier ? 10 : 1;
        framed(event.modifiers & Qt.ShiftModifier
            ? Geo.dimensions(box, dx ? 'w' : 'h', dx ? box.w + dx * step : box.h + dy * step, sourceW, sourceH, ratio)
            : Geo.move(box, dx * step, dy * step, sourceW, sourceH));
        event.accepted = true;
    }
    Keys.onPressed: event => keyEdit(event)
    Rectangle { anchors.fill: parent; radius: Metrics.radiusSmall; color: Theme.tokens.surfaceRaised }
    Item {
        id: frame
        objectName: 'image-crop-pixels'
        anchors.centerIn: parent
        readonly property real scalePx: Math.min(root.width / Math.max(1, root.sourceW), root.height / Math.max(1, root.sourceH))
        width: root.sourceW * scalePx; height: root.sourceH * scalePx
        clip: true
        Image {
            id: photo
            anchors.fill: parent
            source: root.preview
            // The helper has already auto-oriented this bounded, metadata-free preview.
            fillMode: Image.Stretch
            cache: false
        }
        readonly property real bx: root.box ? root.box.x * scalePx : 0
        readonly property real by: root.box ? root.box.y * scalePx : 0
        readonly property real bw: root.box ? root.box.w * scalePx : 0
        readonly property real bh: root.box ? root.box.h * scalePx : 0
        Item {
            anchors.fill: parent
            visible: !!root.box && photo.status === Image.Ready
            component Shade: Rectangle { color: Qt.alpha(Theme.tokens.scrim, .58) }
            Shade { x: 0; y: 0; width: frame.width; height: frame.by }
            Shade { x: 0; y: frame.by + frame.bh; width: frame.width; height: Math.max(0, frame.height-y) }
            Shade { x: 0; y: frame.by; width: frame.bx; height: frame.bh }
            Shade { x: frame.bx + frame.bw; y: frame.by; width: Math.max(0, frame.width-x); height: frame.bh }
            Rectangle {
                x: frame.bx; y: frame.by; width: frame.bw; height: frame.bh
                color: 'transparent'; border.width: 1; border.color: Qt.alpha(Theme.tokens.onGlass, .94)
                Repeater {
                    model: [0,1,2,3]
                    delegate: Item {
                        required property int modelData
                        readonly property bool rightSide: modelData % 2 === 1
                        readonly property bool bottomSide: modelData >= 2
                        width: Math.min(Metrics.space4, frame.bw / 3); height: Math.min(Metrics.space4, frame.bh / 3)
                        x: rightSide ? frame.bw - width : 0; y: bottomSide ? frame.bh - height : 0
                        Rectangle { width: parent.width; height: 3; color: Theme.tokens.onGlass; y: parent.bottomSide ? parent.height-height : 0 }
                        Rectangle { width: 3; height: parent.height; color: Theme.tokens.onGlass; x: parent.rightSide ? parent.width-width : 0 }
                    }
                }
                Repeater {
                    model: mouse.pressed || root.activeFocus ? [1,2,3,4] : []
                    delegate: Rectangle {
                        required property int modelData
                        readonly property bool vertical: modelData <= 2
                        x: vertical ? frame.bw * modelData / 3 : 0; y: vertical ? 0 : frame.bh * (modelData-2) / 3
                        width: vertical ? 1 : frame.bw; height: vertical ? frame.bh : 1; color: Qt.alpha(Theme.tokens.onGlass, .38)
                    }
                }
            }
        }
        MouseArea {
            id: mouse
            objectName: 'image-crop-drag'
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: pressed
            enabled: !!root.box && photo.status === Image.Ready
            property point down
            function hit(x, y) {
                const right = frame.bx + frame.bw, bottom = frame.by + frame.bh;
                const hx = Math.min(14, frame.bw / 3), hy = Math.min(14, frame.bh / 3);
                const ew = Math.abs(x-frame.bx) <= hx ? 'w' : Math.abs(x-right) <= hx ? 'e' : '';
                const ns = Math.abs(y-frame.by) <= hy ? 'n' : Math.abs(y-bottom) <= hy ? 's' : '';
                if (ew && ns) return ns + ew;
                return x >= frame.bx && x <= right && y >= frame.by && y <= bottom ? 'move' : 'new';
            }
            readonly property string hoveredKind: root.handle || hit(mouseX, mouseY)
            cursorShape: hoveredKind === 'move' ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                : hoveredKind === 'nw' || hoveredKind === 'se' ? Qt.SizeFDiagCursor
                : hoveredKind === 'ne' || hoveredKind === 'sw' ? Qt.SizeBDiagCursor : Qt.CrossCursor
            onPressed: function(event) {
                root.forceActiveFocus(Qt.MouseFocusReason);
                root.pressBox = root.box; root.handle = hit(event.x, event.y);
                down = Qt.point(root.clamp(Math.floor(event.x / frame.scalePx), 0, root.sourceW-1),
                                root.clamp(Math.floor(event.y / frame.scalePx), 0, root.sourceH-1));
            }
            onPositionChanged: function(event) {
                if (!pressed || !root.pressBox) return;
                const px = root.clamp(Math.round(event.x / frame.scalePx), 0, root.sourceW);
                const py = root.clamp(Math.round(event.y / frame.scalePx), 0, root.sourceH);
                if (root.handle === 'move') root.framed(Geo.move(root.pressBox, px-down.x, py-down.y, root.sourceW, root.sourceH));
                else if (root.handle === 'new') {
                    const east = px >= down.x, south = py >= down.y;
                    root.framed(Geo.corner({x:down.x,y:down.y,w:1,h:1}, (south?'s':'n')+(east?'e':'w'), px, py, root.sourceW, root.sourceH, root.ratio));
                } else root.framed(Geo.corner(root.pressBox, root.handle, px, py, root.sourceW, root.sourceH, root.ratio));
            }
            onReleased: { root.handle = ''; root.pressBox = null; }
            onCanceled: { if (root.pressBox) root.framed(root.pressBox); root.handle = ''; root.pressBox = null; }
        }
    }
}
