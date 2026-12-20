import QtQuick
import Quickshell
import qs.components
import qs.features.gamecapture
import "../logic/instant-replay.mjs" as Rules

// Object interactions only. This scene owns its writer and never accesses a real clipboard.
ShellRoot {
    id: scene
    property var checks: []
    property var replies: []
    readonly property string fixtures: Quickshell.env("PENTAD_REPLAY_FIXTURE_ROOT")
    // The hard-coded missing file raises a decoder warning; keep that separate from the valid smoke.
    readonly property bool testMissing: Quickshell.env("PENTAD_REPLAY_MISSING_CONTROL") === "1"
    readonly property string original: "/fixture/source.mp4"
    readonly property string exported: "/fixture/export.mp4"
    readonly property string firstPicture: fixtures + "/Screenshot #?%20.png"
    readonly property string nextPicture: fixtures + "/Next screenshot.png"
    readonly property string gif: fixtures + "/Saved moment.gif"
    property string picture: firstPicture
    property var previewCapture: scene.fixtures ? ({ path: scene.picture, kind: "screenshot" }) : null
    property bool showExport: true
    property string requestedPath: ""
    property Image stillImage
    property AnimatedImage animation
    property PentadIcon placeholder
    property int phase: 0
    property int ticks: 0
    property int seenFrames: 0
    property bool sawLoading: false
    property bool loadingCovered: true

    function check(name, pass) { checks.push({ name, passed: pass === true }); }
    QtObject {
        id: writer
        readonly property bool safeMode: false
        readonly property bool preview: false
        function copyCapture(path, done) { scene.replies.push({ path, done }); return true; }
    }
    QtObject {
        id: jobs
        property var progress: ({})
        property var jobs: scene.showExport ? [Object.assign(Rules.exportJob("trim", { path: scene.original, kind: "clip" }, null, 0), {
            id: "fixture", state: "done", finishedAt: Date.now(), outputs: [{ uri: Rules.fileUri(scene.exported) }]
        })] : []
        signal jobFinished()
    }
    QtObject {
        id: service
        readonly property var instantReplay: writer
        readonly property var jobs: scene.exportJobs
        function text(s) { return s; }
    }
    readonly property var exportJobs: jobs
    PictureViewer {
        id: viewer
        width: 600
        zoom: 1.25
        services: service
        capture: scene.previewCapture
        captures: [scene.firstPicture, scene.nextPicture, scene.gif].map(path => ({ path: path }))
        onMoveRequested: function(path) { scene.requestedPath = path; }
    }
    ClipExports { id: list; width: 600; services: service; path: scene.original }
    function run() {
        const pictureButton = viewer.rows[2][0], exportButton = list.stops[0][1];
        const width = pictureButton.implicitWidth;
        viewer.copyPicture(); viewer.copyPicture(); exportButton.clicked();
        check("gamepad and export independently await the file they requested",
            replies.length === 2 && replies[0].path === picture && replies[1].path === exported
            && pictureButton.pending && exportButton.pending && !pictureButton.enabled);
        check("the Copy label and its width are stable", pictureButton.text === "Copy" && pictureButton.implicitWidth === width);
        replies[1].done({ ok: false });
        check("a failed copy allows retry without changing the other row", exportButton.error && exportButton.enabled && pictureButton.pending);
        picture = nextPicture;
        viewer.copyPicture();
        replies[0].done({ ok: true });
        check("the previous picture cannot confirm its replacement", pictureButton.pending && !pictureButton.confirmed);
        replies[2].done({ ok: true });
        check("only the current receipt is confirmed, in place", pictureButton.confirmed && pictureButton.text === "Copy"
            && pictureButton.feedbackDescription === "Copied" && pictureButton.implicitWidth === width);
        exportButton.clicked();
        showExport = false;
        Qt.callLater(startPreviewChecks);
    }
    function startPreviewChecks() {
        replies[3].done({ ok: true });
        check("the removed export is not revived by its receipt", list.stops.length === 0);
        const surface = viewer.rows[1][0];
        check("the picture is still the d-pad stop in both directions",
            !!surface && surface === viewer.firstStop && typeof surface.nudge === "function"
            && surface.nudge("left") && requestedPath === firstPicture
            && surface.nudge("right") && requestedPath === gif);
        // Inspect the actual children of the clipped surface, not a separate image loader.
        for (const child of surface ? (surface.content || []) : []) {
            if (child instanceof AnimatedImage) animation = child;
            else if (child instanceof Image) stillImage = child;
            else if (child instanceof PentadIcon) placeholder = child;
        }
        check("the surface owns both image loaders and the fallback", !!stillImage && !!animation && !!placeholder);
        if (!stillImage || !animation || !placeholder) {
            finish();
            return;
        }
        phase = 1;
    }
    function sourceMatches(image) {
        return image.source.toString() === Qt.resolvedUrl(Rules.fileUri(previewCapture.path)).toString();
    }
    function selectPreview(path, kind, nextPhase) {
        previewCapture = path ? { path: path, kind: kind } : null;
        if (stillImage.status === Image.Loading) {
            sawLoading = true;
            loadingCovered = loadingCovered && placeholder.visible;
        }
        ticks = 0;
        phase = nextPhase;
    }
    function checkStill(name) {
        check(name, stillImage.status === Image.Ready && stillImage.visible && sourceMatches(stillImage)
            && stillImage.sourceSize.width === Math.ceil(viewer.firstStop.width * viewer.zoom)
            && !animation.visible && !animation.playing && animation.status === Image.Null
            && !animation.source.toString() && !placeholder.visible);
    }
    Timer {
        interval: 20
        running: scene.phase > 0
        repeat: true
        onTriggered: {
            const expired = ++scene.ticks >= 100;
            switch (scene.phase) {
            case 1:
                if (!expired && scene.stillImage.status !== Image.Ready) return;
                scene.checkStill("static screenshot loads at the hub zoom");
                scene.selectPreview(scene.gif, "gif", 2);
                break;
            case 2:
                if (scene.animation.status === Image.Ready && scene.animation.currentFrame >= 0
                    && scene.animation.currentFrame < 2)
                    scene.seenFrames |= 1 << scene.animation.currentFrame;
                if (!expired && scene.seenFrames !== 3) return;
                scene.check("real GIF plays both frames without retaining the static source",
                    scene.animation.status === Image.Ready && scene.animation.visible && scene.animation.playing
                    && scene.animation.frameCount === 2 && scene.seenFrames === 3 && scene.sourceMatches(scene.animation)
                    && !scene.stillImage.visible && scene.stillImage.status === Image.Null
                    && !scene.stillImage.source.toString() && !scene.placeholder.visible);
                const wasPlaying = scene.animation.playing;
                viewer.visible = false;
                scene.check("hiding the viewer stops GIF playback", wasPlaying && !scene.animation.playing);
                viewer.visible = true;
                scene.selectPreview(scene.firstPicture, "screenshot", 3);
                break;
            case 3:
                if (!expired && scene.stillImage.status !== Image.Ready) return;
                scene.checkStill("switching from GIF to a literal local PNG stops playback and clears its source");
                if (scene.testMissing)
                    scene.selectPreview(scene.fixtures + "/Removed screenshot.png", "screenshot", 4);
                else
                    scene.selectPreview("", "", 6);
                break;
            case 4:
                if (!expired && scene.stillImage.status !== Image.Error) return;
                scene.check("a missing capture shows the fallback instead of the previous frame",
                    scene.stillImage.status === Image.Error && scene.placeholder.visible && !scene.animation.playing);
                scene.selectPreview(scene.nextPicture, "screenshot", 5);
                break;
            case 5:
                if (!expired && scene.stillImage.status !== Image.Ready) return;
                scene.checkStill("a readable capture recovers after a missing file");
                scene.selectPreview("", "", 6);
                break;
            case 6:
                scene.check("during asynchronous PNG loading the viewer shows its fallback", scene.sawLoading && scene.loadingCovered);
                scene.check("without a capture both loaders are empty and the fallback is visible",
                    scene.stillImage.status === Image.Null && scene.animation.status === Image.Null
                    && !scene.animation.playing && scene.placeholder.visible);
                scene.finish();
                break;
            }
        }
    }
    function finish() {
        phase = 0;
        console.log("PENTAD_TEST " + JSON.stringify({ status: checks.every(item => item.passed) ? "pass" : "fail", checks }));
        Qt.quit();
    }
    Component.onCompleted: {
        if (fixtures)
            Qt.callLater(run);
        else {
            check("the replay fixture has a private media directory", false);
            finish();
        }
    }
}
