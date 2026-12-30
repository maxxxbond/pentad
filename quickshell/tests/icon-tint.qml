import QtQuick
import Quickshell
import qs.components
import qs.theme

// Grab the actual layer effect, then read the unpremultiplied RGBA pixels through Canvas.
ShellRoot {
    id: root
    property var grab: null
    property var checks: []
    property bool finished: false
    function check(name, passed, detail) {
        checks.push({ name: name, passed: passed === true, detail: detail || '' });
    }
    function describe(pixel) { return [0, 1, 2, 3].map(channel => pixel[channel]).join(','); }
    function finish() {
        if (finished) return;
        finished = true;
        console.log('PENTAD_TEST ' + JSON.stringify({ status: checks.length > 0 && checks.every(c => c.passed) ? 'pass' : 'fail', checks: checks }));
        Qt.quit();
    }
    FloatingWindow {
        visible: true
        implicitWidth: Metrics.space6 * 8
        implicitHeight: Metrics.space6 * 8
        color: Theme.tokens.surface
        Item {
            id: samples
            width: 128
            height: 192
            Repeater {
                model: [Theme.tokens.text, Theme.tokens.accent, Theme.tokens.error]
                delegate: Item {
                    id: row
                    required property int index
                    required property color modelData
                    y: index * 64
                    width: 128
                    height: 64
                    PentadIcon {
                        source: Qt.resolvedUrl('assets/icons/material/media/pause-symbolic.svg')
                        pixelSize: 64
                        color: Qt.alpha(row.modelData, 1)
                    }
                    PentadIcon {
                        x: 64
                        source: Qt.resolvedUrl('assets/icons/material/media/pause-symbolic.svg')
                        pixelSize: 64
                        color: Qt.alpha(row.modelData, 0.4)
                    }
                }
            }
        }
        Canvas {
            id: pixels
            width: samples.width
            height: samples.height
            x: samples.width
            onImageLoaded: requestPaint()
            onPaint: {
                if (!root.grab || !isImageLoaded(root.grab.url)) return;
                const context = getContext('2d');
                context.clearRect(0, 0, width, height);
                context.drawImage(root.grab.url, 0, 0, width, height);
                const colors = [Theme.tokens.text, Theme.tokens.accent, Theme.tokens.error];
                for (let row = 0; row < colors.length; row++) {
                    const opaque = context.getImageData(20, row * 64 + 32, 1, 1).data;
                    const translucent = context.getImageData(84, row * 64 + 32, 1, 1).data;
                    const expected = Qt.color(colors[row]);
                    root.check('opaque-tint-' + row, Math.abs(opaque[0] - expected.r * 255) < 4
                        && Math.abs(opaque[1] - expected.g * 255) < 4
                        && Math.abs(opaque[2] - expected.b * 255) < 4 && opaque[3] > 250, describe(opaque));
                    root.check('translucent-alpha-' + row, Math.abs(translucent[3] - 102) < 4, describe(translucent));
                    root.check('translucent-tint-' + row, [0, 1, 2].every(channel =>
                        Math.abs(translucent[channel] - opaque[channel]) < 5), describe(translucent));
                }
                root.finish();
            }
        }
    }
    Timer {
        interval: 600
        running: true
        onTriggered: {
            const started = samples.grabToImage(result => {
                root.grab = result;
                pixels.loadImage(result.url);
                pixels.requestPaint();
            }, Qt.size(samples.width, samples.height));
            root.check('grab-started', started);
        }
    }
    Timer {
        interval: 5000
        running: true
        onTriggered: { root.check('pixel-read-completed', false); root.finish(); }
    }
    Component.onCompleted: Theme.resolve({ appearance: Quickshell.env('PENTAD_GALLERY_APPEARANCE') || 'dark', accent: '#869677', fontFamily: 'Geist', reducedMotion: true })
}
