import QtQuick
import qs.theme

// The Wi-Fi mark with its strength drawn in: lit arcs are the signal (1 = the dot only, 4 = every
// arc), the rest stay faint. A network row shows its strength here and nowhere else.
Canvas {
    id: root
    // 0..4, as NetworkLogic.signalBars; a negative level draws the full mark.
    property int level: 4
    property color ink: Theme.tokens.text
    implicitWidth: 20
    implicitHeight: 20
    Accessible.ignored: true
    onLevelChanged: requestPaint()
    onInkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onPaint: {
        const context = getContext("2d");
        context.reset();
        const full = level < 0 ? 4 : level;
        const lit = root.ink;
        const faint = Qt.alpha(root.ink, 0.28);
        const centreX = width / 2;
        const centreY = height * 0.86;
        context.lineCap = "round";
        context.lineWidth = width * 0.12;
        const radii = [width * 0.26, width * 0.48, width * 0.70];
        for (let i = 0; i < radii.length; ++i) {
            context.beginPath();
            context.arc(centreX, centreY, radii[i], -Math.PI * 0.77, -Math.PI * 0.23, false);
            context.strokeStyle = full >= i + 2 ? lit : faint;
            context.stroke();
        }
        context.beginPath();
        context.arc(centreX, centreY, width * 0.08, 0, Math.PI * 2);
        context.fillStyle = full >= 1 ? lit : faint;
        context.fill();
    }
}
