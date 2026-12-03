import QtQuick
import qs.theme

// A short stroke with a cap at each end, solid or dashed: the icon of a line style.
Item {
    id: glyph
    property string startCap: 'none'
    property string cap: 'none'
    property bool dashed: false
    property color ink: Theme.tokens.text
    implicitWidth: Metrics.exposedIcon
    implicitHeight: Metrics.exposedIcon
    onStartCapChanged: glyphCanvas.requestPaint()
    onCapChanged: glyphCanvas.requestPaint()
    onDashedChanged: glyphCanvas.requestPaint()
    onInkChanged: glyphCanvas.requestPaint()
    Canvas {
        id: glyphCanvas
        anchors.centerIn: parent
        width: 20
        height: 20
        onPaint: glyph.paint(getContext('2d'), width, height)
    }
    function paintCap(ctx, kind, tip, y, direction) {
        ctx.beginPath();
        if (kind === 'arrow') {
            ctx.moveTo(tip - 5 * direction, y - 5);
            ctx.lineTo(tip, y);
            ctx.lineTo(tip - 5 * direction, y + 5);
            ctx.stroke();
        } else if (kind === 'dot') {
            ctx.arc(tip - direction, y, 3.5, 0, Math.PI * 2);
            ctx.fill();
        } else if (kind === 'bar') {
            ctx.moveTo(tip, y - 5);
            ctx.lineTo(tip, y + 5);
            ctx.stroke();
        }
    }
    function paint(ctx, width, height) {
        ctx.reset();
        ctx.strokeStyle = ink;
        ctx.fillStyle = ink;
        ctx.lineWidth = 2;
        ctx.lineCap = 'round';
        const y = height / 2, head = 3, tip = width - 3;
        if (dashed) {
            for (let x = head + 1; x < tip; x += 5) {
                ctx.beginPath();
                ctx.moveTo(x, y);
                ctx.lineTo(Math.min(tip, x + 1), y);
                ctx.stroke();
            }
        } else {
            ctx.beginPath();
            ctx.moveTo(head, y);
            ctx.lineTo(tip, y);
            ctx.stroke();
        }
        paintCap(ctx, startCap, head, y, -1);
        paintCap(ctx, cap, tip, y, 1);
    }
}
