import QtQuick
import qs.theme

// The last minute of one speed as a line over a fading fill. A missing reading breaks the line.
Canvas {
    id: root
    property var values: []
    property real peak: 1
    property color ink: Theme.tokens.accent
    implicitHeight: 32
    Accessible.ignored: true
    onValuesChanged: requestPaint()
    onPeakChanged: requestPaint()
    onInkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onPaint: {
        const context = getContext("2d");
        context.reset();
        const count = values ? values.length : 0;
        if (count < 2 || width <= 0) return;
        // A fixed minute wide, so the line grows in from the right instead of stretching.
        const step = width / 59;
        const left = width - (count - 1) * step;
        const y = function(value) { return height - 2 - (height - 4) * Math.min(1, value / Math.max(1, root.peak)); };
        let open = false;
        let start = 0;
        const stroke = function(end) {
            if (!open) return;
            context.lineTo(left + end * step, height);
            context.lineTo(left + start * step, height);
            context.closePath();
            const gradient = context.createLinearGradient(0, 0, 0, height);
            gradient.addColorStop(0, Qt.alpha(root.ink, 0.22));
            gradient.addColorStop(1, Qt.alpha(root.ink, 0));
            context.fillStyle = gradient;
            context.fill();
            open = false;
        };
        context.lineWidth = 2;
        context.lineJoin = "round";
        context.lineCap = "round";
        context.strokeStyle = root.ink;
        // The line first, then each run's fill under it.
        context.beginPath();
        for (let i = 0; i < count; ++i) {
            if (values[i] === null || values[i] === undefined) { open = false; continue; }
            if (!open) { context.moveTo(left + i * step, y(values[i])); open = true; }
            else context.lineTo(left + i * step, y(values[i]));
        }
        context.stroke();
        open = false;
        for (let i = 0; i < count; ++i) {
            const missing = values[i] === null || values[i] === undefined;
            if (missing) { stroke(i - 1); continue; }
            if (!open) { context.beginPath(); context.moveTo(left + i * step, y(values[i])); open = true; start = i; }
            else context.lineTo(left + i * step, y(values[i]));
        }
        stroke(count - 1);
    }
}
