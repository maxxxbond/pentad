pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// One segment per real visible child. The terminal segment ends at the label centre;
// intervening T-junctions touch the segment below even when the child is multiline.
Canvas {
    id: root
    property bool last: true
    property real joinY: height / 2
    property color ink: Theme.tokens.layerHandle
    width: 27
    antialiasing: true
    onLastChanged: requestPaint()
    onJoinYChanged: requestPaint()
    onInkChanged: requestPaint()
    onPaint: {
        const c = getContext('2d');
        c.reset();
        const x = 9.5, end = width - 2, mid = Math.max(1, Math.min(height - 1, joinY));
        const radius = Math.min(8, mid, end - x);
        c.strokeStyle = ink; c.lineWidth = 1.25; c.lineJoin = 'round'; c.lineCap = 'round';
        c.beginPath(); c.moveTo(x, 0);
        if (last) {
            c.lineTo(x, mid - radius);
            c.quadraticCurveTo(x, mid, x + radius, mid);
        } else {
            c.lineTo(x, height);
            c.moveTo(x, mid);
        }
        c.lineTo(end, mid); c.stroke();
    }
}
