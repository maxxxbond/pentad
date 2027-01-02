import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel
import '../logic/wallpaper.mjs' as Rules
import '../logic/wallpaper-palette.mjs' as Palette
import '../logic/theme.mjs' as ThemeRules
import qs.theme

// Pentad's own wallpaper: which image each screen shows, the folder the picker browses,
// accent candidates sampled from the shared image, and one shared tonal ramp for every
// wallpaper surface. Raster Qt and the static dot-matrix mode use cached posters.
// A video wallpaper is drawn as a still frame (taken once with ffmpeg and cached) wherever an image
// is needed, and played over it by the background window; without ffmpeg it plays with no still,
// and the accent stays as it was. The background windows only render; this object decides.
QtObject {
    id: root
    required property var config
    property bool preview: false
    property bool safeMode: false
    // True while a game is open or Steam downloads (services.gameMode.holdBackground): rotation waits.
    property bool held: false
    property var filePicker: null
    property string helperPath: ''
    readonly property string home: Quickshell.env('HOME') || ''
    readonly property string cacheRoot: (Quickshell.env('XDG_CACHE_HOME') || home + '/.cache') + '/pentad/wallpapers'
    readonly property string stillRoot: cacheRoot + '/stills'
    readonly property var document: config.documents.wallpaper || Rules.wallpaperDefaults
    readonly property var theme: config.documents.theme
    // The theme as it will look: an automatic appearance resolved to light or dark, and a palette change
    // that is still on its way already counted, so the recoloured copy is made while the shell waits
    // for it and both change together (Theme.qml waitRecolor, shell/WallpaperWindow.qml).
    readonly property var look: Theme.upcomingConfig
    readonly property string directory: Rules.expandHome(document.directory, home)
    // The wallpapers that ship with Pentad: what a clean install draws and offers until the user picks their own.
    readonly property string builtinDirectory: Rules.fileUrlToPath(String(Qt.resolvedUrl('../assets/wallpapers')))
    property var builtinImages: []
    readonly property string builtinPath: Rules.builtinDefault(builtinImages, theme ? theme.appearance : 'dark')
    readonly property string sharedPath: Rules.expandHome(document.path, home) || builtinPath
    // Absolute paths of the images in the folder, in name order.
    property var folderImages: []
    // What the picker and the rotation offer: the folder's images, or the shipped ones while it has none.
    readonly property var images: Rules.availableImages(folderImages, builtinImages)
    property string error: ''
    // Screens a picture can target: connector name and the monitor's model for a label.
    readonly property var outputs: Quickshell.screens.map(function(screen) {
        return { value: screen.name, label: screen.model ? String(screen.model).trim() : screen.name };
    })

    function pathFor(output) { return Rules.expandHome(Rules.wallpaperFor(document, output), home) || builtinPath; }

    // The picture that stands for a wallpaper: the file itself, or for a video its frame ('' until made).
    function stillFor(path) { return Rules.isVideoPath(path) ? (stills[path] || '') : path; }
    // The file a screen plays over the still: the video or GIF, '' for a plain picture.
    function liveFor(path) { return Rules.isLivePath(path) ? path : ''; }

    // On a normal Qt scene graph WallpaperSurface maps original pixels directly. Only the
    // software renderer needs a cached copy. Sampling and image names always use the source.
    function presentedStill(path, raster) {
        const still = stillFor(path);
        return still && tinting && (raster || dotting) && tintedMode === document.tint ? (tinted[still] || still) : still;
    }
    function displayPathFor(output, raster) { return presentedStill(pathFor(output), raster !== false); }

    function save(next) {
        if (preview || safeMode) return '';
        error = '';
        return config.save('wallpaper', next);
    }

    function set(path, output) {
        const absolute = Rules.fileUrlToPath(path);
        if (!absolute || !Rules.isWallpaperPath(absolute)) { error = 'Not a picture or a video: ' + absolute; return ''; }
        return save(Rules.withWallpaper(document, Rules.collapseHome(absolute, home), output || ''));
    }
    function step(action, output) {
        const current = pathFor(output || '');
        const next = action === 'random' ? Rules.pickRandom(images, current)
            : Rules.stepWallpaper(images, current, action === 'previous' ? -1 : 1);
        return next ? set(next, output) : '';
    }
    function chooseFile(output) {
        if (!filePicker) return false;
        return filePicker.pick({ title: 'Choose wallpaper', multiple: false,
            filters: ['Pictures and videos (' + Rules.wallpaperExtensions.map(function(ext) { return '*.' + ext + ' *.' + ext.toUpperCase(); }).join(' ') + ')'],
            done: function(result) {
                if (result.ok && result.uris && result.uris.length) root.set(result.uris[0], output || '');
                else if (!result.ok && !result.cancelled) root.error = result.reason || 'The file chooser failed.';
            } });
    }

    property FolderListModel folder: FolderListModel {
        folder: root.safeMode || !root.directory ? '' : 'file://' + root.directory
        nameFilters: Rules.wallpaperExtensions.concat(Rules.wallpaperExtensions.map(function(ext) { return ext.toUpperCase(); }))
            .map(function(ext) { return '*.' + ext; })
        showDirs: false
        showDotAndDotDot: false
        showHidden: false
        showOnlyReadable: true
        sortField: FolderListModel.Name
        onCountChanged: Qt.callLater(root.collect)
        onStatusChanged: Qt.callLater(root.collect)
    }
    function collect() {
        const list = [];
        for (let i = 0; i < folder.count; i++) list.push(String(folder.get(i, 'filePath')));
        folderImages = list;
    }
    property FolderListModel builtinFolder: FolderListModel {
        folder: root.builtinDirectory ? 'file://' + root.builtinDirectory : ''
        nameFilters: root.folder.nameFilters
        showDirs: false
        showDotAndDotDot: false
        showOnlyReadable: true
        sortField: FolderListModel.Name
        onCountChanged: Qt.callLater(root.collectBuiltin)
        onStatusChanged: Qt.callLater(root.collectBuiltin)
    }
    function collectBuiltin() {
        const list = [];
        for (let i = 0; i < builtinFolder.count; i++) list.push(String(builtinFolder.get(i, 'filePath')));
        builtinImages = list;
    }

    // Automatic rotation: while the user picked an interval and the folder holds more than one
    // image, swap to a random one on that interval, reusing step('random') (it saves and runs the
    // transition). A hidden preview, safe mode or a one-image folder keeps it idle, so nothing runs
    // when rotation is off; changing the interval or turning it off re-binds and restarts cleanly. A game
    // holds it (`held`), so a transition and a recolour never cost the game frames.
    property Timer rotateTimer: Timer {
        readonly property int seconds: Rules.rotateSeconds(root.document.rotate)
        interval: Math.max(1, seconds) * 1000
        repeat: true
        running: seconds > 0 && !root.preview && !root.safeMode && !root.held && root.images.length > 1
        onTriggered: root.step('random')
    }

    // Accent candidates for the shared image. Median-cut buckets hold about equal pixel
    // counts, so the quantized colors stand in for an evenly weighted sample of the image.
    readonly property string samplePath: stillFor(sharedPath)
    property string sampledPath: ''
    property var candidates: []
    property var lastPixels: null
    property ColorQuantizer quantizer: ColorQuantizer {
        source: root.samplePath && !root.safeMode ? 'file://' + root.samplePath.split('/').map(encodeURIComponent).join('/') : ''
        depth: 5
        rescaleSize: 128
        onColorsChanged: {
            const pixels = [];
            for (let i = 0; i < colors.length; i++)
                pixels.push(Math.round(colors[i].r * 255), Math.round(colors[i].g * 255), Math.round(colors[i].b * 255), 255);
            if (pixels.length) root.reportSample(root.samplePath, pixels);
        }
    }
    function reportSample(path, pixels) {
        if (path !== samplePath) return;
        sampledPath = path;
        sampling = false;
        lastPixels = pixels;
        candidates = Palette.accentCandidates(pixels, { appearance: look.appearance });
        // Deferred: the theme write must not run inside the binding update that got us here.
        Qt.callLater(syncAccent);
    }
    onSamplePathChanged: {
        if (samplePath !== sampledPath) {
            candidates = [];
            lastPixels = null;
        }
        if (samplePath === '') sampledPath = '';
        // A new image after the first: its colours are on their way (or never come, for a broken file).
        sampling = sampledPath !== '' && samplePath !== '' && sampledPath !== samplePath;
        if (sampling) samplingTimer.restart();
    }
    property bool sampling: false
    property Timer samplingTimer: Timer {
        interval: 8000
        onTriggered: root.sampling = false
    }
    // Candidates depend on the appearance; recolored copies on the whole palette. Both follow the
    // resolved theme, so an automatic switch at dusk recolours the wallpaper too.
    onLookChanged: {
        if (root.lastPixels) root.candidates = Palette.accentCandidates(root.lastPixels, { appearance: root.look.appearance });
    }
    // Interface colours from the wallpaper grow the whole palette from one of its colours, so the accent
    // follows the image.
    readonly property bool accentFromWallpaper: !!theme && ThemeRules.paletteSource(theme.palette) === 'wallpaper'
    // A copy recoloured toward the theme only with the user's own colour: with colours taken from the
    // image, the image would tint the theme and the theme the image, round and round.
    readonly property bool tinting: Rules.tintMakesCopy(document.tint) && !accentFromWallpaper
    readonly property bool dotting: tinting && document.tint === 'dots'
    readonly property string dotBackground: dotting ? Palette.dotBackground(look) : ''
    readonly property string tintCacheRoot: dotting ? cacheRoot + '/dots-v1' : cacheRoot
    readonly property bool posterTintNeeded: rasterTintNeeded || dotting
    onDotBackgroundChanged: Qt.callLater(refreshTint)
    onTintCacheRootChanged: Qt.callLater(refreshTint)
    readonly property var toneStops: Palette.screenStops(look)
    onToneStopsChanged: Qt.callLater(refreshTint)
    // All clients are in the same process, but each viewport chooses its own render path.
    // Unknown (before a window is shown) must not start a helper on a normal GPU.
    property bool rasterTintNeeded: false
    function requestRasterTint() { rasterTintNeeded = true; }
    property string hoveredStill: ""
    // The older "Accent follows wallpaper" switch becomes the wallpaper palette source, once.
    property bool accentSourceMoved: false
    function moveAccentSource() {
        if (preview || safeMode || accentSourceMoved || !accentInputsReady) return;
        const moved = ThemeRules.migrateAccentSource(theme, document);
        if (!moved) return;
        accentSourceMoved = true;
        if (moved.theme) config.save('theme', moved.theme);
        config.save('wallpaper', moved.wallpaper);
    }
    // Config starts with defaults while its disk read is in flight. Restoring those two
    // documents is not a request to replace the saved swatch with the first sampled colour.
    readonly property bool accentInputsReady: config?.documentStates?.theme?.kind === 'ready'
        && config.documentStates.wallpaper?.kind === 'ready'
    // Track the chosen image, not the moment FolderListModel discovers a shipped fallback.
    readonly property string accentImageChoice: document.path ? Rules.expandHome(document.path, home)
        : 'builtin:' + (theme && theme.appearance === 'light' ? 'light' : 'dark')
    property var lastAccentChoice: null
    property bool wantsSampleAccent: false
    onAccentInputsReadyChanged: {
        Qt.callLater(moveAccentSource);
        Qt.callLater(syncAccent);
    }
    onAccentImageChoiceChanged: Qt.callLater(syncAccent)
    onAccentFromWallpaperChanged: Qt.callLater(syncAccent)
    Component.onCompleted: Qt.callLater(syncAccent)

    function syncAccent() {
        if (preview || safeMode || !accentInputsReady) return;
        const before = lastAccentChoice;
        const follow = accentFromWallpaper;
        if (!before || before.follow !== follow || before.image !== accentImageChoice) {
            lastAccentChoice = { follow: follow, image: accentImageChoice };
            // A preconfigured wallpaper with no theme document has no saved swatch to protect.
            wantsSampleAccent = follow && (!!before || !config.revisions?.theme);
            if (before && before.follow && !follow && ThemeRules.isHexColor(theme.ownAccent))
                useAccent(theme.ownAccent);
        }
        if (!wantsSampleAccent || !samplePath || sampledPath !== samplePath) return;
        wantsSampleAccent = false;
        if (candidates.length) useAccent(candidates[0].hex);
    }
    // A wallpaper colour in place of the accent; the theme keeps the user's own one to come back to.
    function useAccent(hex) {
        if (preview || safeMode || !ThemeRules.isHexColor(hex) || String(theme.accent).toUpperCase() === hex.toUpperCase()) return '';
        pendingAccent = hex.toUpperCase();
        pendingAccentTimer.restart();
        return config.save('theme', ThemeRules.keepOwnAccent(theme, Object.assign({}, theme, { accent: hex.toUpperCase() }),
            'wallpaper', false));
    }
    // An accent on its way to theme.json: written by a helper, then read back, which takes a moment on a
    // slow machine. Cleared when the theme shows it, or after a while if the write never lands.
    property string pendingAccent: ''
    onThemeChanged: if (pendingAccent && theme && String(theme.accent).toUpperCase() === pendingAccent) pendingAccent = ''
    property Timer pendingAccentTimer: Timer {
        interval: 10000
        onTriggered: root.pendingAccent = ''
    }
    // True while a recoloured copy of `original` in the colours to come is still being made.
    function tintComing(original) {
        const still = stillFor(original);
        if (!posterTintNeeded || !tinting || !still) return false;
        if (tintProcess.running && tintProcess.job && tintProcess.job.original === still) return true;
        return tintQueue.some(function(job) { return job.original === still; });
    }
    // True while the colours a recoloured wallpaper needs are not known yet: a new image is being
    // sampled for its accent, or that accent is being saved. A screen keeps its picture meanwhile.
    readonly property bool colorsComing: tinting && !preview && !safeMode
        && ((sampling && accentFromWallpaper) || pendingAccent !== '')
    // True while the colours are still on their way after a change: a new image being sampled for its
    // accent, the accent being saved, or a recoloured copy of the wallpaper being made. The island says so
    // when this lasts (features/bar/LiveIsland.qml).
    readonly property bool recoloring: !preview && !safeMode && (pendingAccent !== ''
        || (sampling && accentFromWallpaper)
        || tintProcess.running || tintQueue.length > 0)

    // The poster cache: ordinary tint on raster Qt, dots on every renderer.
    property var tinted: ({})
    property string tintedMode: ''
    property var tintQueue: []
    property var rasterErrors: ({})
    readonly property string tintError: {
        for (const original of wantedTints) {
            const failure = rasterErrors[original];
            if (failure && failure.target === tintTarget(original)) return failure.message;
        }
        return '';
    }
    readonly property bool missingRasterPoster: posterTintNeeded && tinting && stillError !== ''
        && [sharedPath].concat(Object.values(document.outputs)).some(function(path) {
            const absolute = Rules.expandHome(path, root.home);
            return Rules.isVideoPath(absolute) && !root.stillFor(absolute);
        })
    readonly property var wantedTints: {
        if (!posterTintNeeded || !tinting || preview || safeMode) return [];
        const paths = [document.path || root.builtinPath].concat(Object.keys(document.outputs).map(function(name) { return document.outputs[name]; }), [hoveredStill])
            .filter(function(path) { return path; })
            .map(function(path) { return root.stillFor(Rules.expandHome(path, root.home)); })
            .filter(function(path) { return path; });
        return paths.filter(function(path, index) { return paths.indexOf(path) === index; });
    }
    onWantedTintsChanged: refreshTint()
    function tintTarget(original) {
        const stops = Palette.stopsArgument(toneStops) + (dotting ? '|dots-v1:' + dotBackground : '');
        const stem = original.split('/').pop().replace(/\.[^.]+$/, '').replace(/[^\w.-]+/g, '-').slice(0, 48);
        return tintCacheRoot + '/' + Qt.md5(original).slice(0, 12) + '-' + Qt.md5(stops).slice(0, 8) + '-' + stem + '.png';
    }
    function refreshTint() {
        if (preview || safeMode || !tintProcess) return;
        if (!wantedTints.length) rasterErrors = {};
        const keep = {};
        const queue = [];
        wantedTints.forEach(function(original) {
            const target = tintTarget(original);
            // A copy in the old colours stays on screen until the new one is made, so the wallpaper
            // never drops back to the untinted image in between.
            if (tintedMode === document.tint && tinted[original]) keep[original] = tinted[original];
            if (keep[original] !== target && !(tintProcess.job && tintProcess.job.original === original && tintProcess.job.target === target))
                queue.push({ original: original, target: target, stops: Palette.stopsArgument(toneStops),
                    dots: dotBackground, cache: tintCacheRoot });
        });
        tinted = keep;
        tintedMode = document.tint;
        tintQueue = queue;
        if (!tintProcess.running) nextTint();
    }
    function nextTint() {
        if (!tintQueue.length || tintProcess.running || tintProcess.job) return;
        const job = tintQueue[0];
        tintQueue = tintQueue.slice(1);
        tintProcess.job = job;
        // An existing copy from an earlier session is reused; the helper only runs when missing.
        tintProcess.command = ['sh', '-c', 'mkdir -p "$1" && { { [ -s "$3" ] && [ "$3" -nt "$2" ]; } || { python3 -I "$0" "$2" "$3.part.png" --screen --stops "$4" ${5:+--dots "$5"} && mv -f "$3.part.png" "$3"; }; }',
            root.helperPath, job.cache, job.original, job.target, job.stops, job.dots];
        tintProcess.running = true;
    }
    property Process tintProcess: Process {
        property var job: null
        stdout: StdioCollector {}
        stderr: StdioCollector { id: tintErrors }
        onExited: function(code) {
            const job = tintProcess.job;
            tintProcess.job = null;
            if (job && code === 0 && root.wantedTints.indexOf(job.original) >= 0 && root.tintTarget(job.original) === job.target) {
                root.tinted = Object.assign({}, root.tintedMode === root.document.tint ? root.tinted : {}, { [job.original]: job.target });
                root.tintedMode = root.document.tint;
                if (root.rasterErrors[job.original]) {
                    const errors = Object.assign({}, root.rasterErrors);
                    delete errors[job.original];
                    root.rasterErrors = errors;
                }
                root.pruneTint(job);
            } else if (job && code !== 0 && root.wantedTints.indexOf(job.original) >= 0 && root.tintTarget(job.original) === job.target) {
                const message = code === 127 ? (job.dots ? 'Dot matrix requires ImageMagick.' : 'Software wallpaper tint requires ImageMagick or Python Pillow.')
                    : (tintErrors.text.trim() || 'Recoloring failed.');
                root.rasterErrors = Object.assign({}, root.rasterErrors, { [job.original]: { target: job.target, message: message } });
            }
            Qt.callLater(root.nextTint);
        }
    }
    // Older copies of the same image (other palettes) are removed once the new one exists.
    property Process pruneProcess: Process {}
    function pruneTint(job) {
        if (pruneProcess.running) return;
        const prefix = job.target.split('/').pop().slice(0, 12);
        pruneProcess.command = ['find', job.cache, '-maxdepth', '1', '-type', 'f', '-name', prefix + '-*',
            '!', '-name', job.target.split('/').pop(), '-delete'];
        pruneProcess.running = true;
    }

    // Frames of the videos on the screens and in visible previews, made one at a time with ffmpeg into
    // stillRoot and reused across sessions. A missing ffmpeg stops the queue for this session.
    property var stills: ({})
    property var stillQueue: []
    property var stillFailed: ({})
    property string stillError: ''
    property var previewStillPaths: ({})
    function setStillPreviews(owner, paths) {
        const previews = Object.assign({}, previewStillPaths);
        if (paths && paths.length) previews[owner] = paths.slice();
        else delete previews[owner];
        if (JSON.stringify(previews) !== JSON.stringify(previewStillPaths)) previewStillPaths = previews;
    }
    readonly property var wantedStills: preview || safeMode ? [] : Rules.videosNeedingStills(
        [document.path].concat(Object.keys(document.outputs).map(function(name) { return document.outputs[name]; }))
            .filter(function(path) { return path; })
            .map(function(path) { return Rules.expandHome(path, root.home); }),
        Object.keys(previewStillPaths).reduce(function(paths, owner) { return paths.concat(previewStillPaths[owner]); }, []))
    onWantedStillsChanged: refreshStills()
    function refreshStills() {
        if (stillError !== '') return;
        const runningVideo = stillProcess.job ? stillProcess.job.video : "";
        const queue = wantedStills.filter(function(path) { return path !== runningVideo && !root.stills[path] && !root.stillFailed[path]; });
        stillQueue = queue;
        if (!stillProcess.running) nextStill();
    }
    function nextStill() {
        if (!stillQueue.length || stillError !== '') return;
        const video = stillQueue[0];
        stillQueue = stillQueue.slice(1);
        const target = Rules.stillTarget(stillRoot, Qt.md5(video));
        stillProcess.job = { video: video, target: target };
        // A second in, past a fade from black; a clip shorter than that gives its first frame.
        stillProcess.command = ['sh', '-c', 'command -v ffmpeg >/dev/null || exit 127; mkdir -p "$0" && { [ -s "$2" ] || { '
            + 'ffmpeg -nostdin -loglevel error -y -ss 1 -i "$1" -frames:v 1 -vf "scale=1920:-2" "$2.part.jpg"; '
            + '[ -s "$2.part.jpg" ] || ffmpeg -nostdin -loglevel error -y -i "$1" -frames:v 1 -vf "scale=1920:-2" "$2.part.jpg"; '
            + '[ -s "$2.part.jpg" ] && mv -f "$2.part.jpg" "$2"; }; }', root.stillRoot, video, target];
        stillProcess.running = true;
    }
    property Process stillProcess: Process {
        property var job: null
        stdout: StdioCollector {}
        stderr: StdioCollector { id: stillErrors }
        onExited: function(code) {
            const job = stillProcess.job;
            stillProcess.job = null;
            if (job && code === 0) {
                root.stills = Object.assign({}, root.stills, { [job.video]: job.target });
            } else if (job && code === 127) {
                root.stillError = 'ffmpeg is not installed.';
                root.stillQueue = [];
                return;
            } else if (job) {
                root.stillFailed = Object.assign({}, root.stillFailed, { [job.video]: true });
                console.warn('Wallpaper: no frame from ' + job.video + ': ' + stillErrors.text.trim());
            }
            Qt.callLater(root.nextStill);
        }
    }
}
