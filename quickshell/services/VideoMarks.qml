import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import '../logic/video-marks.mjs' as Marks

// The marks on vertical videos (interface.videoMarks): which of them show and where. The media tool's
// editor changes them here, and its picture of them comes from the same drawing code as the export
// (tools/pentad_clip_brand.py preview), so what the editor shows is what the video gets.
QtObject {
    id: root
    required property var config
    property string helperPath: ''
    property bool preview: false
    property bool safeMode: false

    readonly property var marks: Marks.marksOf(config && config.documents ? config.documents.interface : null)
    // The latest picture: { file, boxes: [{ id, x, y, width, height }], picture: { top, height }, key }.
    property var drawn: null
    property bool drawing: false
    property string failure: ''

    readonly property string home: Quickshell.env('HOME') || ''
    readonly property string cacheRoot: (Quickshell.env('XDG_CACHE_HOME') || home + '/.cache') + '/pentad/marks'
    property int serial: 0
    property var wanted: null

    function save(next) {
        if (preview || safeMode || !config || !config.documents || !Marks.validMarks(next))
            return '';
        return config.save('interface', Object.assign({}, config.documents.interface, { videoMarks: next }));
    }

    // Draws `marks` for `request` { fit, width, height, path, game, title, samples }. A newer request
    // replaces one that waits; the one being drawn finishes first.
    function draw(marks, request) {
        if (preview || safeMode || !helperPath || !Marks.validMarks(marks))
            return;
        wanted = Object.assign({}, request || {}, { marks: marks });
        if (!worker.running)
            next();
    }
    function next() {
        if (!wanted)
            return;
        const request = wanted;
        wanted = null;
        serial = (serial + 1) % 4;
        // Changing names, so the Image that shows it loads the new picture instead of its cached one.
        const file = cacheRoot + '/preview-' + serial + '.png';
        worker.request = request;
        worker.command = ['sh', '-c', 'mkdir -p "$1" && exec python3 -I "$2" preview "$3"', 'pentad-marks', cacheRoot, helperPath,
            JSON.stringify(Object.assign({}, request, { out: file }))];
        worker.file = file;
        drawing = true;
        worker.running = true;
    }
    property Process worker: Process {
        property var request: null
        property string file: ''
        stdout: StdioCollector {}
        stderr: StdioCollector {}
        onExited: function(code) {
            let result = null;
            try {
                result = JSON.parse(String(worker.stdout.text || '').trim().split('\n').pop() || 'null');
            } catch (error) {
                result = null;
            }
            if (result && result.ok) {
                root.failure = result.drawable === false ? 'Marks need python-cairo to be drawn.' : '';
                root.drawn = {
                    file: result.boxes.length ? 'file://' + worker.file : '',
                    boxes: result.boxes,
                    picture: result.picture,
                    key: worker.request ? worker.request.fit + ':' + worker.request.width + 'x' + worker.request.height : ''
                };
            } else {
                root.failure = result && result.reason ? result.reason : 'The marks could not be drawn.';
            }
            root.drawing = false;
            root.next();
        }
    }
}
