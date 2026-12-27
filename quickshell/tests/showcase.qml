import QtQuick
import QtQml
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.theme
import qs.plugins
import qs.services
import qs.components
import qs.features.bar
import qs.features.media
import qs.features.center
import qs.features.screenshot
import qs.features.sidebar
import qs.features.system
import qs.features.settings as SettingsUi
import qs.features.welcome as WelcomeUi
import "../features/overview" as Overview
import "../features/windowswitcher" as Switcher
import "../shell" as Shell
import '../logic/lyrics.mjs' as LyricsLogic
import '../logic/organizer.mjs' as OrganizerLogic
import '../logic/screenshot.mjs' as ScreenshotModel
import "../logic/i18n.mjs" as I18nLogic
import '../logic/jobs.mjs' as JobsModel
import '../logic/wallpaper-palette.mjs' as Palette

// Renders the README images: a brand wallpaper with the real bar and one open surface per scene, fed by
// invented data. Nothing here is personal; the desktop is composed inside one window because the virtual
// compositor offers no screen capture. Scenes: rest, control-center, tools, media, karaoke, spotlight,
// screen-tools, board, switcher, settings, welcome and capture, each saved as <artifact>.<scene>.png (the
// control centre also as <artifact>); then the island in four states (island-music, island-recording,
// island-job, island-game) and the control centre over each wallpaper with its colours grown from it
// (palette-1 … palette-3).
ShellRoot {
    id: root
    readonly property bool light: Quickshell.env('PENTAD_GALLERY_APPEARANCE') === 'light'
    readonly property real captureScale: Number(Quickshell.env('PENTAD_GALLERY_SCALE') || 1)
    readonly property string brand: Quickshell.env('PENTAD_SHOWCASE_BRAND')
    readonly property string brandIcon: brand ? 'file://' + brand + '/app-icon.svg' : ''
    // A real cover only when the maintainer supplied one locally (see test-quickshell.mjs).
    readonly property string coverPath: Quickshell.env('PENTAD_SHOWCASE_COVER')
    readonly property date now: new Date(2026, 10, 27, 9, 41, 0)
    readonly property int canvasWidth: 1280
    readonly property int canvasHeight: 800
    readonly property int barHeight: services.config.documents.layout.barHeight
    property Services services: Services { preview: true; safeMode: true }
    property var checks: []
    property bool ready: false
    property string scene: 'rest'
    // 'crawling' is the real track and never shows lyrics. 'lanterns' is the invented track with invented
    // synced lines.
    property string track: 'crawling'
    property string screenSource: ''
    property string captureSource: ''
    // What the island shows besides the track: '', 'recording', 'job' or 'game'.
    property string islandState: ''
    // The wallpapers of the palette scenes, absolute paths in PENTAD_SHOWCASE_WALLPAPERS (colon separated).
    readonly property var paletteWallpapers: (Quickshell.env('PENTAD_SHOWCASE_WALLPAPERS') || '').split(':').filter(Boolean)
    property int paletteIndex: -1
    readonly property string paletteWallpaper: paletteIndex >= 0 ? paletteWallpapers[paletteIndex] || '' : ''
    property string paletteAccent: ''

    component LightPool: ShapePath {
        property real cx
        property real cy
        property real radius
        property color tint
        strokeColor: 'transparent'
        fillGradient: RadialGradient {
            centerX: cx; centerY: cy; centerRadius: radius
            focalX: cx; focalY: cy
            GradientStop { position: 0; color: tint }
            GradientStop { position: 1; color: 'transparent' }
        }
        PathRectangle { x: 0; y: 0; width: root.canvasWidth; height: root.canvasHeight }
    }

    // Invented window content for the board and the switcher. The headless compositor has no screen
    // capture, so each picture is drawn here and handed to WindowPreview through its shared-capture frame.
    component MockText: Text {
        font.family: 'Geist'
        font.pixelSize: 12
        color: '#D9DED8'
        textFormat: Text.PlainText
    }
    component MockLine: Rectangle {
        height: 6
        radius: 3
        color: '#3A403B'
    }
    component EditorMock: Rectangle {
        color: '#15181C'
        Rectangle {
            width: 150; height: parent.height; color: '#1B1F24'
            Column {
                x: 14; y: 16; spacing: 9
                MockText { text: 'TRAILHEAD'; font.pixelSize: 10; color: '#7D867F'; font.weight: Font.DemiBold }
                Repeater {
                    model: ['src', '  main.rs', '  route.rs', '  weather.rs', '  map', 'assets', 'Cargo.toml', 'README.md']
                    MockText { required property string modelData; text: modelData; color: modelData === '  route.rs' ? '#F2F4F1' : '#9AA39C' }
                }
            }
        }
        Rectangle {
            x: 150; width: parent.width - 150; height: 34; color: '#1B1F24'
            Rectangle { x: 0; width: 120; height: parent.height; color: '#15181C'
                MockText { anchors.centerIn: parent; text: 'route.rs'; color: '#F2F4F1' } }
            MockText { x: 136; anchors.verticalCenter: parent.verticalCenter; text: 'weather.rs'; color: '#7D867F' }
        }
        Column {
            x: 166; y: 50; spacing: 7
            Repeater {
                model: [
                    [['use', '#C792EA'], [' crate::weather::Forecast;', '#D9DED8']],
                    [['', '#D9DED8']],
                    [['/// A route between two trailheads.', '#6B7A70']],
                    [['pub struct', '#C792EA'], [' Route', '#FFCB6B'], [' {', '#D9DED8']],
                    [['    pub stops', '#D9DED8'], [': Vec<', '#89DDFF'], ['Stop', '#FFCB6B'], ['>,', '#89DDFF']],
                    [['    pub length_km', '#D9DED8'], [': f32,', '#89DDFF']],
                    [['}', '#D9DED8']],
                    [['', '#D9DED8']],
                    [['impl', '#C792EA'], [' Route', '#FFCB6B'], [' {', '#D9DED8']],
                    [['    pub fn', '#C792EA'], [' climb', '#82AAFF'], ['(&self) -> f32 {', '#D9DED8']],
                    [['        self', '#F78C6C'], ['.stops.windows(2)', '#D9DED8']],
                    [['            .map(|pair| (pair[1].height - pair[0].height).max(', '#D9DED8'], ['0.0', '#F78C6C'], ['))', '#D9DED8']],
                    [['            .sum()', '#D9DED8']],
                    [['    }', '#D9DED8']],
                    [['', '#D9DED8']],
                    [['    pub fn', '#C792EA'], [' safe_on', '#82AAFF'], ['(&self, day: &', '#D9DED8'], ['Forecast', '#FFCB6B'], [') -> bool {', '#D9DED8']],
                    [['        day.wind_kmh <', '#D9DED8'], [' 45.0', '#F78C6C'], [' && !day.storm', '#D9DED8']],
                    [['    }', '#D9DED8']],
                    [['}', '#D9DED8']]
                ]
                Row {
                    required property var modelData
                    required property int index
                    spacing: 0
                    MockText { width: 30; text: String(index + 1); color: '#4C5550'; font.family: 'monospace'; font.pixelSize: 12 }
                    Repeater {
                        model: parent.modelData
                        MockText { required property var modelData; text: modelData[0]; color: modelData[1]; font.family: 'monospace'; font.pixelSize: 12 }
                    }
                }
            }
        }
    }
    component BrowserMock: Rectangle {
        color: '#F3F1EC'
        clip: true
        Rectangle {
            width: parent.width; height: 44; color: '#22262A'
            Rectangle { x: 64; y: 9; width: parent.width - 128; height: 26; radius: 13; color: '#33383D'
                MockText { x: 14; anchors.verticalCenter: parent.verticalCenter; text: 'driftwood.example/trails/coast'; color: '#C9CEC9' } }
            Row { x: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Repeater { model: 2; Rectangle { width: 10; height: 10; radius: 5; color: '#5A6159' } } }
        }
        Rectangle {
            y: 44; width: parent.width; height: 210
            gradient: Gradient {
                GradientStop { position: 0; color: '#7FB3C8' }
                GradientStop { position: 0.6; color: '#C9DCCB' }
                GradientStop { position: 1; color: '#E8D9B5' }
            }
            Rectangle { x: parent.width * 0.62; y: 40; width: 54; height: 54; radius: 27; color: '#FFF4D6' }
            Rectangle { y: 150; width: parent.width; height: 60; color: '#5E8C74' }
            Rectangle { x: -40; y: 120; width: parent.width * 0.7; height: 120; radius: 60; color: '#4C7A62' }
        }
        Column {
            x: 28; y: 276; width: parent.width - 56; spacing: 12
            MockText { text: 'Coastal trails for winter'; color: '#1E211D'; font.pixelSize: 24; font.weight: Font.DemiBold }
            MockText { text: 'Six routes that stay open when the hills are snowed in.'; color: '#5C5F57'; font.pixelSize: 13 }
            Repeater { model: [1, 0.94, 0.97, 0.6]
                MockLine { required property real modelData; width: parent.width * modelData; color: '#D8D4CA' } }
            Row {
                spacing: 12; topPadding: 8
                Repeater { model: ['#B7CDB9', '#E3C9A4', '#A9C4D2']
                    Rectangle { required property string modelData; width: (parent.parent.width - 24) / 3; height: 110; radius: 10; color: modelData } }
            }
            Repeater { model: [1, 0.9, 0.95, 0.8, 0.98, 0.5]
                MockLine { required property real modelData; width: parent.width * modelData; color: '#D8D4CA' } }
        }
    }
    component TerminalMock: Rectangle {
        color: '#0E1311'
        Column {
            x: 18; y: 16; spacing: 5
            Repeater {
                model: [
                    ['~/garden $ ', '#7FD49B', 'make render', '#E6EAE6'],
                    ['  render ', '#7D867F', 'terrain tiles 1/64 … 64/64', '#C9CEC9'],
                    ['  render ', '#7D867F', 'vegetation pass', '#C9CEC9'],
                    ['  bake   ', '#7D867F', 'lightmaps (8 threads)', '#C9CEC9'],
                    ['  write  ', '#7D867F', 'out/garden-0412.exr  48.2 MB', '#C9CEC9'],
                    ['done ', '#7FD49B', 'in 2 min 14 s', '#E6EAE6'],
                    ['', '#E6EAE6', '', '#E6EAE6'],
                    ['~/garden $ ', '#7FD49B', 'git status', '#E6EAE6'],
                    ['On branch ', '#C9CEC9', 'spring-light', '#82AAFF'],
                    ['Changes not staged for commit:', '#C9CEC9', '', '#C9CEC9'],
                    ['    modified:   ', '#F07178', 'scenes/orchard.toml', '#F07178'],
                    ['    modified:   ', '#F07178', 'shaders/leaf.wgsl', '#F07178'],
                    ['', '#E6EAE6', '', '#E6EAE6'],
                    ['~/garden $ ', '#7FD49B', 'cargo test --quiet', '#E6EAE6'],
                    ['running 128 tests', '#C9CEC9', '', '#C9CEC9'],
                    ['test result: ', '#C9CEC9', 'ok. 128 passed; 0 failed', '#7FD49B'],
                    ['', '#E6EAE6', '', '#E6EAE6'],
                    ['~/garden $ ', '#7FD49B', '▌', '#E6EAE6']
                ]
                Row {
                    required property var modelData
                    MockText { text: parent.modelData[0]; color: parent.modelData[1]; font.family: 'monospace'; font.pixelSize: 13 }
                    MockText { text: parent.modelData[2]; color: parent.modelData[3]; font.family: 'monospace'; font.pixelSize: 13 }
                }
            }
        }
    }
    component MusicMock: Rectangle {
        color: '#17141A'
        clip: true
        MockText { x: 24; y: 22; text: 'Albums'; font.pixelSize: 22; font.weight: Font.DemiBold; color: '#F2EEF4' }
        Grid {
            x: 24; y: 64; columns: 4; spacing: 14
            Repeater {
                model: [['#E07A5F', '#3D405B', 'Low Tide'], ['#81B29A', '#22333B', 'Fern Hours'], ['#F2CC8F', '#9C6644', 'Amber Static'],
                    ['#6D597A', '#E56B6F', 'Night Ferry'], ['#2A9D8F', '#264653', 'Glass Coast'], ['#F4A261', '#6A4C93', 'Slow Signal'],
                    ['#A8DADC', '#457B9D', 'Paper Lanterns'], ['#B5838D', '#6D6875', 'Moth Light']]
                Column {
                    required property var modelData
                    spacing: 6
                    Rectangle {
                        width: 112; height: 112; radius: 8
                        gradient: Gradient {
                            GradientStop { position: 0; color: modelData[0] }
                            GradientStop { position: 1; color: modelData[1] }
                        }
                    }
                    MockText { text: modelData[2]; color: '#E7E2EA'; font.pixelSize: 12 }
                }
            }
        }
        Rectangle {
            y: parent.height - 64; width: parent.width; height: 64; color: '#211C25'
            Rectangle { x: 16; y: 12; width: 40; height: 40; radius: 6
                gradient: Gradient { GradientStop { position: 0; color: '#E07A5F' } GradientStop { position: 1; color: '#3D405B' } } }
            MockText { x: 68; y: 14; text: 'Paper Lanterns'; color: '#F2EEF4'; font.weight: Font.Medium }
            MockText { x: 68; y: 32; text: 'Lumen Fields'; color: '#9C94A3'; font.pixelSize: 11 }
            Rectangle { x: 240; y: 30; width: parent.width - 280; height: 4; radius: 2; color: '#3A3340'
                Rectangle { width: parent.width * 0.35; height: 4; radius: 2; color: '#E7E2EA' } }
        }
    }
    component MailMock: Rectangle {
        color: '#181B1E'
        clip: true
        Rectangle {
            width: 300; height: parent.height; color: '#1E2226'
            Column {
                width: parent.width
                Repeater {
                    model: [['Iris Calder', 'Saturday hike — meeting point', true], ['Trailhead Club', 'December newsletter', false],
                        ['Studio Nine', 'Proofs for the poster', false], ['Noor Haddad', 'Re: lantern festival photos', false],
                        ['Harbor Library', 'Your hold is ready', false], ['Ben Okafor', 'Climbing gym on Thursday?', false]]
                    Rectangle {
                        required property var modelData
                        width: parent.width; height: 70
                        color: modelData[2] ? '#2B3136' : 'transparent'
                        MockText { x: 18; y: 14; text: modelData[0]; color: '#EEF1EE'; font.weight: Font.Medium }
                        MockText { x: 18; y: 34; width: parent.width - 36; text: modelData[1]; color: '#9AA39C'; elide: Text.ElideRight }
                        Rectangle { x: 18; y: 69; width: parent.width - 36; height: 1; color: '#2A2F33' }
                    }
                }
            }
        }
        Column {
            x: 330; y: 26; width: parent.width - 360; spacing: 12
            MockText { text: 'Saturday hike — meeting point'; font.pixelSize: 20; font.weight: Font.DemiBold; color: '#F2F4F1' }
            MockText { text: 'Iris Calder · 8:12'; color: '#9AA39C' }
            Item { width: 1; height: 6 }
            MockText { width: parent.width; wrapMode: Text.WordWrap; lineHeight: 1.3; color: '#C9CEC9'
                text: 'Hi all — we meet at the north car park at 7:30. The ridge path is dry, so boots are fine. Bring water and something warm for the top; the view over the bay should be clear until noon.' }
            Repeater { model: [1, 0.92, 0.7]
                MockLine { required property real modelData; width: parent.width * modelData } }
        }
    }
    component GameMock: Rectangle {
        id: game
        clip: true
        gradient: Gradient {
            GradientStop { position: 0; color: '#2B1B4A' }
            GradientStop { position: 0.45; color: '#C2456B' }
            GradientStop { position: 0.75; color: '#F59E54' }
            GradientStop { position: 1; color: '#F7C66B' }
        }
        Rectangle { x: parent.width * 0.58; y: parent.height * 0.42; width: parent.width * 0.16; height: width; radius: width / 2; color: '#FFE3A3' }
        Shape {
            id: hills
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: 'transparent'; fillColor: '#6B2A55'
                PathPolyline { path: [Qt.point(0, 0.62 * game.height), Qt.point(0.18 * game.width, 0.5 * game.height),
                    Qt.point(0.34 * game.width, 0.6 * game.height), Qt.point(0.52 * game.width, 0.46 * game.height),
                    Qt.point(0.74 * game.width, 0.62 * game.height), Qt.point(0.9 * game.width, 0.52 * game.height),
                    Qt.point(game.width, 0.58 * game.height), Qt.point(game.width, game.height), Qt.point(0, game.height)] }
            }
            ShapePath {
                strokeColor: 'transparent'; fillColor: '#3A1638'
                PathPolyline { path: [Qt.point(0, 0.78 * game.height), Qt.point(0.22 * game.width, 0.7 * game.height),
                    Qt.point(0.46 * game.width, 0.8 * game.height), Qt.point(0.68 * game.width, 0.68 * game.height),
                    Qt.point(game.width, 0.76 * game.height), Qt.point(game.width, game.height), Qt.point(0, game.height)] }
            }
            ShapePath {
                strokeColor: 'transparent'; fillColor: '#1A0B1F'
                PathPolyline { path: [Qt.point(0, 0.88 * game.height), Qt.point(game.width, 0.88 * game.height),
                    Qt.point(game.width, game.height), Qt.point(0, game.height)] }
            }
        }
        // The runner and a trail of embers behind it.
        Repeater {
            model: [[0.18, 0.8, 7], [0.22, 0.77, 5], [0.26, 0.79, 9], [0.3, 0.76, 6], [0.34, 0.78, 4]]
            Rectangle { required property var modelData
                x: modelData[0] * game.width; y: modelData[1] * game.height
                width: modelData[2]; height: width; radius: width / 2; color: '#FFB347'; opacity: 0.9 }
        }
        Rectangle { x: 0.38 * game.width; y: 0.74 * game.height; width: 26; height: 54; radius: 10; color: '#1A0B1F'
            Rectangle { x: 4; y: -18; width: 20; height: 20; radius: 10; color: '#1A0B1F' } }
        MockText { id: score; anchors.right: parent.right; anchors.rightMargin: 24; y: 18; text: '12 480'; font.pixelSize: 26; font.weight: Font.Bold; color: '#FFF1D6' }
        Row {
            anchors.right: parent.right; anchors.rightMargin: 24; y: 56; spacing: 6
            Repeater { model: 3; Rectangle { width: 16; height: 16; radius: 8; color: index < 2 ? '#FF6B5B' : '#5A2B44'; required property int index } }
        }
    }

    function check(name, passed, detail) {
        checks.push({ name: name, passed: passed === true, detail: detail || '' });
    }
    function findNamed(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        // The island's karaoke overhang is a popup window, outside the visual tree.
        const children = (item.children || []).concat(item.overhangSurface ? [item.overhangSurface] : []);
        for (let index = 0; index < children.length; index++) {
            const found = findNamed(children[index], name);
            if (found) return found;
        }
        return null;
    }
    function finish() {
        const passed = checks.every(function(item) { return item.passed; });
        console.log('PENTAD_TEST ' + JSON.stringify({ status: passed ? 'pass' : 'fail', checks: checks }));
        Qt.quit();
    }

    property QtObject fakeMedia: QtObject {
        property var consumers: []
        readonly property var players: [
            root.track === 'crawling'
            ? { id: 'showcase.music', name: 'spotify', title: 'Crawling', artist: 'Linkin Park', album: 'Hybrid Theory',
              playback: 'playing', positionMicros: 72000000, positionUpdatedAt: Date.now() + 600000, lengthMicros: 209000000,
              trackId: '/track/crawling', trackRevision: 'crawling', canPlayPause: true, canPrevious: true, canNext: true, canSeek: true }
            : { id: 'showcase.music', name: 'spotify', title: 'Paper Lanterns', artist: 'Lumen Fields', album: 'Low Tide',
              playback: 'playing', positionMicros: 71000000, positionUpdatedAt: Date.now() + 600000, lengthMicros: 214000000,
              trackId: '/track/lanterns', trackRevision: 'lanterns', canPlayPause: true, canPrevious: true, canNext: true, canSeek: true },
            { id: 'showcase.video', name: 'mpv', title: 'Harbor at Night', artist: 'Field recording', playback: 'paused',
              positionMicros: 0, lengthMicros: 90000000, trackId: '/track/harbor', trackRevision: 'harbor',
              canPlayPause: true, canPrevious: false, canNext: false, canSeek: true }
        ]
        property string selectedId: 'showcase.music'
        signal commandFinished(string requestId, var result)
        readonly property var state: ({ kind: 'ready', value: { players: players, selectedId: selectedId,
            current: players.find(function(item) { return item.id === selectedId; }) || null } })
        function acquire(id) { if (id && !consumers.includes(id)) consumers = consumers.concat([id]); }
        function release(id) { consumers = consumers.filter(function(item) { return item !== id; }); }
        function selectPlayer(id) { selectedId = id; return 'showcase-selection'; }
        function command(id, action) { return 'showcase-command'; }
        function seek(id, track, value, revision) { return 'showcase-seek'; }
    }
    property QtObject fakeLyrics: QtObject {
        property var consumers: []
        property int offsetMs: 0
        readonly property var state: root.track === 'crawling'
            ? ({ kind: 'unavailable', reason: 'not-found' })
            : ({ kind: 'ready', value: {
            lines: LyricsLogic.parseLrc('[01:02.00]We left the porch light burning\n'
                + '[01:08.00]<01:08.00>Paper <01:09.20>lanterns <01:10.60>on <01:11.20>the <01:11.80>water\n'
                + '[01:15.00]Carry what the evening knows'),
            plain: '', instrumental: false
        } })
        function acquire(id) { if (id && !consumers.includes(id)) consumers = consumers.concat([id]); }
        function release(id) { consumers = consumers.filter(function(item) { return item !== id; }); }
    }
    property QtObject fakeVisualizer: QtObject {
        property var consumers: []
        readonly property var state: ({ kind: 'ready', value: { values: [0.25, 0.5, 0.8, 0.95, 0.7, 0.45, 0.3, 0.5, 0.75, 0.6, 0.35, 0.2] } })
        function acquire(id) { if (id && !consumers.includes(id)) consumers = consumers.concat([id]); }
        function release(id) { consumers = consumers.filter(function(item) { return item !== id; }); }
    }
    property QtObject fakeArtwork: QtObject {
        property var states: ({})
        // The real track never shows its real cover unless one was supplied locally; the brand icon stands in.
        function stateFor(id) {
            if (root.track === 'crawling' && (root.coverPath || root.brandIcon))
                return { kind: 'ready', source: root.coverPath ? 'file://' + root.coverPath : root.brandIcon, key: 'showcase-cover' };
            return states[id] || ({ kind: 'unavailable', source: '', reason: 'no-artwork' });
        }
        function request(id, urls) {}
        function release(id) {}
    }
    property QtObject fakeShelf: QtObject {
        property bool ready: true
        property bool writable: false
        property string loadError: ''
        property var entries: []
        signal commandFinished(string requestId, var result)
        function addUris(uris) { return ''; }
        function remove(id) { return ''; }
    }
    property QtObject fakeHyprland: QtObject {
        readonly property var state: ({ kind: 'ready', value: {
            outputs: [{ id: 'showcase', name: 'showcase', activeWorkspaceId: '2' }],
            workspaces: [1, 2, 3, 4, 5].map(function(number) {
                const id = String(number);
                return { id: id, name: id, monitor: 'showcase', special: false, active: id === '2', occupied: number <= 3,
                    apps: id === '2' ? [{ appId: 'org.pentad.Settings', appClass: 'org.pentad.Settings', width: 1200, height: 760 }] : [] };
            }),
            focusedOutputId: 'showcase', activeTitle: 'Settings — Appearance', activeClass: 'Pentad'
        } })
        function focusWorkspace(id) { return ''; }
    }
    property QtObject fakeTray: QtObject {
        readonly property var state: ({ kind: 'unavailable', reason: 'showcase' })
        function nativeItemFor(id) { return null; }
    }
    property QtObject fakeClock: QtObject {
        readonly property var locale: Qt.locale('en_US')
        readonly property date date: root.now
        readonly property var state: ({ kind: 'ready', value: { date: date } })
    }
    property QtObject fakeAudio: QtObject {
        property bool active: true
        property bool preview: false
        property bool safeMode: false
        property real contextualFeedbackUntil: 0
        property var retained: ({})
        function retainMixer(id) { retained = Object.assign({}, retained, { [id]: true }); }
        function releaseMixer(id) { const next = Object.assign({}, retained); delete next[id]; retained = next; }
        property var state: ({ kind: 'ready', value: {
            streams: [{ id: 'showcase-music', nodeId: '41', appName: 'Music', label: root.fakeMedia.state.value.current.title, mediaName: root.fakeMedia.state.value.current.title,
                icon: '', volume: 0.6, muted: false, pendingVolume: false, pendingMute: false, requestedVolume: 0.6 },
                { id: 'showcase-browser', nodeId: '42', appName: 'Driftwood', label: 'Coastal trails — film', mediaName: 'Coastal trails — film',
                icon: '', volume: 0.8, muted: false, pendingVolume: false, pendingMute: false, requestedVolume: 0.8 },
                { id: 'showcase-game', nodeId: '43', appName: 'Ember Run', label: 'Ember Run', mediaName: '',
                icon: '', volume: 0.45, muted: true, pendingVolume: false, pendingMute: false, requestedVolume: 0.45 }],
            output: { id: 'speakers', label: 'Speakers', shortLabel: 'Speakers', icon: 'material/volume-up-symbolic.svg', volume: 0.58, muted: false },
            input: { id: 'microphone', label: 'Microphone', shortLabel: 'Microphone', icon: 'material/media/mic-symbolic.svg', volume: 0.4, muted: false },
            outputs: [{ id: 'speakers', label: 'Speakers', shortLabel: 'Speakers', icon: 'material/volume-up-symbolic.svg', volume: 0.58, muted: false },
                { id: 'headphones', label: 'Earbuds', shortLabel: 'Earbuds', icon: 'material/headphones-symbolic.svg', volume: 0.35, muted: false },
                { id: 'hdmi', label: 'Living room TV', shortLabel: 'Living room TV', icon: 'material/status/tv-symbolic.svg', volume: 0.7, muted: false }],
            inputs: [{ id: 'microphone', label: 'Microphone', shortLabel: 'Microphone', icon: 'material/media/mic-symbolic.svg', volume: 0.4, muted: false },
                { id: 'headset-mic', label: 'Earbuds microphone', shortLabel: 'Earbuds', icon: 'material/media/mic-symbolic.svg', volume: 0.6, muted: false }]
        } })
        signal commandFinished(string requestId, var result)
        function setStreamVolume(id, value) { return ''; }
        function toggleStreamMute(id) { return ''; }
        function setVolume(kind, value) { return ''; }
        function adjustVolume(kind, steps) { return ''; }
        function toggleMute(kind) { return ''; }
        function setMuted(kind, muted) { return ''; }
        function cycleDefault(kind, steps) { return ''; }
        function setDefault(kind, id) { return ''; }
    }
    property QtObject fakeNetwork: QtObject {
        readonly property bool active: true
        readonly property bool preview: false
        readonly property bool safeMode: false
        readonly property var operation: null
        readonly property var state: ({ kind: 'ready', value: {
            label: 'Home', primary: 'wifi', connected: true, connectivity: 'Internet',
            wifiEnabled: true, wifiHardwareEnabled: true, wifiScanEnabled: false,
            devices: [{ name: 'wlan0', type: 'wifi', connected: true }],
            accessPoints: [{ name: 'Home', connected: true, security: 'wpa2', signal: 82, device: 'wlan0' }]
        } })
        signal commandFinished(string requestId, var result)
    }
    // A desktop without a battery, so the bar shows no charge indicator.
    property QtObject fakePower: QtObject {
        readonly property bool active: true
        readonly property bool safeMode: false
        readonly property var state: ({ kind: 'ready', value: { battery: null } })
        property var profileState: ({ kind: 'ready', value: { actual: 'balanced', profiles: ['power-saver', 'balanced', 'performance'], pending: false } })
        signal commandFinished(string id, var result)
        function setProfile(profile) { return ''; }
    }
    property QtObject fakeBrightness: QtObject {
        property bool active: true
        property bool safeMode: false
        property var state: ({ kind: 'ready', value: 0.68 })
        property var operation: null
        signal commandFinished(string requestId, var result)
        function adjust(steps) { return ''; }
    }
    property QtObject fakeDesktop: QtObject {
        readonly property bool preview: false
        readonly property bool safeMode: false
        readonly property string inhibitRequest: ''
        readonly property var state: ({ kind: 'ready', value: { inhibited: false, recording: root.islandState === 'recording', keyboardLayout: 'EN',
            telemetry: { cpuPercent: 0.18, gpuPercent: 0.09, memory: { used: 7.4 * 1073741824, total: 32 * 1073741824 },
                rxBytesPerSecond: 182000, txBytesPerSecond: 24000 } } })
        signal commandFinished(string requestId, var result)
        function command(action) { return ''; }
    }
    property FileView clockManifest: FileView { path: Qt.resolvedUrl('widgets/clock/manifest.json') }
    property FileView telemetryManifest: FileView { path: Qt.resolvedUrl('widgets/telemetry/manifest.json') }
    property FileView toolsManifest: FileView { path: Qt.resolvedUrl('widgets/tools/manifest.json') }
    property FileView activityManifest: FileView { path: Qt.resolvedUrl('widgets/activity/manifest.json') }
    property Plugins barPlugins: Plugins {
        safeMode: true
        services: root.barServices
        onChanged: reconcile(root.services.config.documents.layout.widgets || [])
    }
    property QtObject barServices: QtObject {
        readonly property bool preview: false
        readonly property bool safeMode: false
        readonly property var config: root.services.config
        readonly property var plugins: root.barPlugins
        readonly property var clock: root.fakeClock
        readonly property var tray: root.fakeTray
        readonly property var audio: root.fakeAudio
        readonly property var hyprland: root.fakeHyprland
        readonly property var network: root.fakeNetwork
        readonly property var power: root.fakePower
        readonly property var media: root.fakeMedia
        readonly property var artwork: root.fakeArtwork
        readonly property var lyrics: root.fakeLyrics
        readonly property var activity: root.services.activity
        readonly property var visualizer: root.fakeVisualizer
        readonly property var popups: root.services.popups
        readonly property var shelf: root.fakeShelf
        readonly property var desktop: root.fakeDesktop
        readonly property var jobs: root.islandState === 'job' ? root.islandJobs : null
        readonly property var gameMode: root.islandState === 'game' ? root.fakeGameMode : null
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }
    // One video being compressed, for the island's job state.
    property QtObject islandJobs: QtObject {
        property var jobs: []
        property var progress: ({})
        signal jobFinished(string jobId)
        function find(id) { return jobs.find(function(job) { return job.id === id; }) || null; }
    }
    // A game left open in the background, for the island's game state.
    property QtObject fakeGameMode: QtObject {
        readonly property string phase: 'background'
        readonly property var games: [{ title: 'Ember Run', appId: 'steam_app_2718280' }]
        readonly property var pickedGame: games[0]
        readonly property int pickedIndex: 0
        readonly property int pickedElapsed: 47 * 60 + 12
        function resume() {}
        function cycle(delta) {}
    }
    property QtObject panelServices: QtObject {
        readonly property bool preview: false
        readonly property var plugins: root.services.plugins
        readonly property var popups: root.services.popups
        readonly property var config: root.services.config
        readonly property var organizer: root.services.organizer
        readonly property var notifications: root.services.notifications
        readonly property var clock: root.fakeClock
        readonly property var audio: root.fakeAudio
        readonly property var network: root.fakeNetwork
        readonly property var desktop: root.fakeDesktop
        function brightnessFor(outputId) { return root.fakeBrightness; }
        readonly property QtObject session: QtObject {
            readonly property string userName: 'alex'
            readonly property string displayName: 'Alex'
            readonly property string hostName: 'workstation'
            readonly property bool writable: true
            readonly property var capabilities: ({ lock: 'yes', logout: 'yes', reboot: 'yes', poweroff: 'yes' })
            readonly property var state: ({ action: '', confirmation: '', pending: '', error: '' })
            readonly property string confirmation: ''
            readonly property string pending: ''
            signal actionFinished(string action, bool ok)
            function canRequest(action) { return true; }
            function request(action) { return ''; }
            function confirm() { return ''; }
            function cancel() {}
        }
        readonly property QtObject quickSettings: QtObject {
            readonly property var operation: null
            readonly property string error: ''
            readonly property var state: ({ kind: 'ready', value: {
                bluetooth: true, bluetoothAvailable: true,
                bluetoothDevices: [{ id: 'headphones', label: 'Earbuds', connected: true, paired: true }],
                vpns: [{ uuid: 'work', name: 'Work VPN', active: false }],
                airplane: false, airplaneAvailable: true, night: true, nightAvailable: true,
                profile: 'balanced', busy: false, errorSetting: '', error: ''
            } })
            function toggleBluetooth() { return ''; }
            function toggleVpn(uuid) {}
            function toggleAirplane() {}
            function toggleNight() {}
        }
        readonly property var power: root.fakePower
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }

    function calendarSource(id, color, items) {
        return {
            id: id, label: id, color: color,
            read: function(range, cancellation) {
                return items.map(function(item, index) {
                    const day = new Date(root.now.getFullYear(), root.now.getMonth(), root.now.getDate() + item.offset);
                    if (item.allDay) {
                        const next = new Date(day.getFullYear(), day.getMonth(), day.getDate() + 1);
                        return { id: id + '-' + index, title: item.title, allDay: true,
                            start: OrganizerLogic.dayKey(day), end: OrganizerLogic.dayKey(next) };
                    }
                    const start = new Date(day.getFullYear(), day.getMonth(), day.getDate(), item.hour, 0);
                    return { id: id + '-' + index, title: item.title, allDay: false,
                        start: start.toISOString(), end: new Date(start.getTime() + item.minutes * 60000).toISOString() };
                });
            }
        };
    }
    function addContent() {
        const controller = services.notifications.controller;
        controller.setStatus('available');
        const notes = [{ app: 'Calendar', title: 'Design review at 10:00',
            body: 'Room 4' }];
        for (const note of notes) {
            controller.notify({ app: note.app, icon: '', title: note.title, body: note.body, actions: [],
                hints: { urgency: 1, transient: false, resident: true }, expireTimeout: 0, sender: 'showcase' });
        }
        services.organizer.addTask('Send the release notes');
        services.organizer.addTask('Book train tickets');
        services.organizer.setTab('calendar');
        // Collapsed, the organizer leaves room for every quick control and slider at this height.
        services.organizer.setCollapsed(true);
        services.organizer.setSelectedDay(OrganizerLogic.dayKey(root.now));
        services.calendarSources = [
            calendarSource('work', '#F2C94C', [{ offset: 0, title: 'Design review', hour: 10, minutes: 45 },
                { offset: 3, title: 'Team sync', hour: 10, minutes: 30 }]),
            calendarSource('home', '#4FA3F7', [{ offset: 1, title: 'Dinner with Sam', hour: 19, minutes: 120 },
                { offset: 6, title: 'Climbing', hour: 18, minutes: 90 }])
        ];
    }

    // The left menu holds only tools: a registry of the bundled file and content tools, shown as the catalog.
    function helper(name) { return decodeURIComponent(Qt.resolvedUrl('helpers/' + name).toString().replace(/^file:\/\//, '')); }
    readonly property var toolNames: ['images', 'image-text', 'pdf', 'archive', 'checksum', 'qr', 'color', 'translate',
        'text-cleaner', 'json', 'codec', 'units']
    property var toolManifests: ({})
    property Plugins toolRegistry: Plugins { safeMode: true; services: root.toolServices }
    property QtObject toolServices: QtObject {
        readonly property bool preview: true
        readonly property bool safeMode: true
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
        readonly property var config: QtObject { readonly property var documents: ({ layout: { widgets: [] } }) }
        readonly property var plugins: root.toolRegistry
        readonly property ToolWorkspace toolWorkspace: ToolWorkspace {}
        readonly property FileInput fileInput: FileInput { helperPath: root.helper('pentad_read_input.py') }
        readonly property FileTools fileTools: FileTools { helperPath: root.helper('pentad_file_tool.py') }
        readonly property ToolPreviews toolPreviews: ToolPreviews { helperPath: root.helper('pentad_shelf_preview.py') }
        // Preview jobs never run or save; the Activity list is seeded with invented ones in addContent().
        readonly property Jobs jobs: Jobs { fileTools: root.toolServices.fileTools; preview: true }
    }
    // Two finished jobs, one working and one waiting: the Activity list under the tool catalog.
    function addJobs() {
        const minute = 60000;
        const now = Date.now();
        const file = function(name, folder, mimeType, sizeBytes) {
            return { uri: 'file:///home/alex/' + folder + '/' + encodeURIComponent(name), name: name, mimeType: mimeType, sizeBytes: sizeBytes };
        };
        let jobs = [
            JobsModel.createJob({ toolId: 'pdf', actionId: 'pdf.merge', label: 'Merge', inputs: [
                file('Trail map.pdf', 'Documents', 'application/pdf', 1200000), file('Permits.pdf', 'Documents', 'application/pdf', 640000),
                file('Packing list.pdf', 'Documents', 'application/pdf', 210000)] }, 'showcase-merge', now - 26 * minute),
            JobsModel.createJob({ toolId: 'images', actionId: 'image.compress', label: 'Compress', inputs: [
                file('Harbor at dusk.png', 'Pictures', 'image/png', 8400000)] }, 'showcase-compress', now - 9 * minute),
            JobsModel.createJob({ toolId: 'media', actionId: 'media.video', label: 'Compress', inputs: [
                file('Ridge run.mov', 'Videos', 'video/quicktime', 412000000)] }, 'showcase-video', now - 2 * minute),
            JobsModel.createJob({ toolId: 'images', actionId: 'image.convert', label: 'Convert', inputs: [
                file('Sketch 1.heic', 'Pictures', 'image/heic', 2100000), file('Sketch 2.heic', 'Pictures', 'image/heic', 2300000),
                file('Sketch 3.heic', 'Pictures', 'image/heic', 1900000), file('Sketch 4.heic', 'Pictures', 'image/heic', 2000000)] },
                'showcase-convert', now - minute)
        ];
        for (const id of ['showcase-merge', 'showcase-compress', 'showcase-video']) jobs = JobsModel.markRunning(jobs, id, now - 20 * minute);
        jobs = JobsModel.finishJob(jobs, 'showcase-merge', { ok: true, inputBytes: 2050000, outputBytes: 1980000,
            outputs: [file('Trip pack.pdf', 'Documents', 'application/pdf', 1980000)] }, now - 24 * minute);
        jobs = JobsModel.finishJob(jobs, 'showcase-compress', { ok: true, inputBytes: 8400000, outputBytes: 2100000,
            outputs: [file('Harbor at dusk-small.png', 'Pictures', 'image/png', 2100000)] }, now - 8 * minute);
        toolServices.jobs.jobs = jobs;
        toolServices.jobs.progress = { 'showcase-video': 0.42 };
        islandJobs.jobs = JobsModel.markRunning([JobsModel.createJob({ toolId: 'media', actionId: 'media.video', label: 'Compress', inputs: [
            file('Ridge run.mov', 'Videos', 'video/quicktime', 412000000)] }, 'island-video', now - 3 * minute)], 'island-video', now - 3 * minute);
        islandJobs.progress = { 'island-video': 0.64 };
    }
    Variants {
        model: root.toolNames
        delegate: Component {
            FileView {
                required property var modelData
                path: Qt.resolvedUrl('widgets/' + modelData + '/manifest.json')
                printErrors: false
                onLoaded: root.toolManifests = Object.assign({}, root.toolManifests, { [modelData]: JSON.parse(text()) })
            }
        }
    }

    // Spotlight with a short query; the only application result carries the repository's own icon.
    property QtObject fakeSpotlight: QtObject {
        property bool visible: true
        property string outputName: ''
        property string query: 'set'
        property string page: 'results'
        property int selectedIndex: 0
        property int actionIndex: 0
        property string error: ''
        property string status: ''
        property bool searchPending: false
        readonly property bool pending: searchPending
        property var steamIcons: ({})
        property var results: [
            { id: 'app-org.pentad.Settings.desktop', category: 'app', title: 'Pentad Settings',
                subtitle: 'Appearance, bar and widgets', icon: root.brand ? root.brand + '/app-icon.svg' : '' },
            { id: 'file-setlist', category: 'file', title: 'Setlist — Friday.pdf', subtitle: '~/Documents', icon: 'application-pdf',
                preview: { type: 'file', kind: 'pdf', path: '/home/alex/Documents/Setlist — Friday.pdf', size: 48000, modified: 1795400000000 } },
            { id: 'file-sunset', category: 'file', title: 'Sunset over the bay.png', subtitle: '~/Pictures', icon: 'image-x-generic',
                preview: { type: 'file', kind: 'image', path: '/home/alex/Pictures/Sunset over the bay.png', size: 192345, modified: 1795400000000 } },
            { id: 'file-settings-backup', category: 'file', title: 'Settings backup', subtitle: '~/Documents', icon: 'folder',
                preview: { type: 'file', kind: 'folder', path: '/home/alex/Documents/Settings backup', size: -1, modified: 1795400000000 } },
            { id: 'web-set', category: 'web', title: 'Search the web for “set”',
                subtitle: 'https://duckduckgo.com/?q=set', icon: 'world-search', preview: { metadata: { Query: 'set' } } }
        ]
        readonly property var selectedResult: results[selectedIndex] || null
        property var history: ({ pinned: [], recent: [] })
        property string previewImage: ''
        property string selectionImage: ''
        property var selectionText: null
        property bool clipboardPastes: true
        readonly property var actions: [
            { id: 'primary', label: 'Open', shortcut: 'Enter' },
            { id: 'pin', label: 'Pin', shortcut: 'Ctrl+Shift+P' },
            { id: 'details', label: 'Details', shortcut: 'Ctrl+Space' }
        ]
        function group(result) {
            if (!result) return '';
            return ({ app: 'Apps', file: 'Files', web: 'Web search' })[result.category] || '';
        }
        function primaryLabel(result) { return result?.category === 'web' ? 'Search' : 'Open'; }
        function back() { if (page === 'results') return false; page = 'results'; return true; }
        function runAction(id) {}
        function showActions() {}
        function showDetails() {}
        function activate(index) { return false; }
        function move(delta) {}
        function pin() {}
        function close() {}
        function pointerHover(hovered) {}
    }
    property QtObject spotlightServices: QtObject {
        property var spotlight: root.fakeSpotlight
        property var popups: QtObject { function hostVisibility(name, visible) {} }
        property var config: ({ documents: { interface: { language: 'en' }, layout: { barHeight: root.barHeight } } })
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }

    // The screenshot editor opens on a frozen frame of this very desktop with a document window on it.
    property QtObject screenshotServices: QtObject {
        property bool preview: true
        property bool safeMode: true
        property var config: QtObject {
            property var documents: ({ screenshots: { color: '#FF5A4F', strokeWidth: 4, fontSize: 24,
                localKeys: { cancel: 'Esc', copy: 'Ctrl+C', save: 'Ctrl+S', undo: 'Ctrl+Z', redo: 'Ctrl+Shift+Z' } } })
            function save(name, value) {}
        }
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }
    property QtObject fakeScreenshot: QtObject {
        property string outputId: 'showcase'
        property string imagePath: root.scene === 'capture' ? root.captureSource : root.screenSource
        property string captureMode: 'text'
        function setCaptureMode(id) { captureMode = id; }
        property int imageWidth: root.canvasWidth * root.captureScale
        property int imageHeight: root.canvasHeight * root.captureScale
        property var windowRegions: []
        property bool busy: false
        property string phase: 'selecting'
        property string error: ''
        property var lastExport: null
        property var pickEngines: []
        // Like the real service: live text over the chosen area (Screenshot.liveText).
        property var liveText: ({ state: 'idle', words: [], rect: null, message: '' })
        function readText(rect) { return false; }
        function copyText(text) { return false; }
        function clearLiveText() { liveText = { state: 'idle', words: [], rect: null, message: '' }; }
        signal exported(bool closeAfter)
        function chooseOutput(output) { return true; }
        function exportImage(document, action, closeAfter) { return true; }
        function close() {}
    }
    readonly property rect documentWindow: Qt.rect(250, 150, 720, 470)
    // The code window under the capture overlay, and the lines the text scan reads.
    readonly property rect codeWindow: Qt.rect(200, 92, 880, 540)
    readonly property rect scanArea: Qt.rect(codeWindow.x + 184, codeWindow.y + 102, 536, 222)

    // The Super+Tab board and the Alt+Tab strip read one invented desktop: four workspaces in use and a
    // game in the Play column. Apps carry invented names from launcher entries the harness writes.
    property QtObject navSource: QtObject {
        readonly property var overviewSnapshot: ({ kind: 'ready', value: {
            revision: 1, desktop: { focusedOutputId: 'showcase', outputs: [
                { id: 'showcase', name: 'showcase', x: 0, y: 0, width: 1920, height: 1200, reserved: [0, 48, 0, 0], activeWorkspaceId: '1' }
            ], workspaces: ['1', '2', '3', '4', '5'].map(function(id) {
                return { id: id, name: id, monitor: 'showcase', active: id === '1' };
            }) }, activeAddress: '0xa', mru: ['a:1', 'g:1', 'b:1', 'c:1', 'd:1', 'e:1'], clients: [
                root.navClient('a', 'org.example.Quill', 'route.rs — trailhead', '1', 12, 60, 1128, 1128),
                root.navClient('b', 'org.example.Driftwood', 'Coastal trails for winter', '1', 1152, 60, 756, 1128),
                root.navClient('c', 'org.example.Tide', 'garden — make render', '2', 12, 60, 1896, 1128),
                root.navClient('d', 'org.example.Lumen', 'Albums', '3', 420, 220, 1080, 760),
                root.navClient('e', 'org.example.Postbox', 'Inbox — Saturday hike', '4', 260, 150, 1400, 940),
                Object.assign(root.navClient('g', 'steam_app_2718280', 'Ember Run', '5', 0, 0, 1920, 1200), { fullscreen: true })
            ]
        } })
        signal commandFinished(string requestId, var result)
        function currentOverviewSnapshot() { return overviewSnapshot; }
        function captureSourceFor(ref) { return null; }
        function focusWindow(ref) { return ''; }
        function moveWindow(ref, destination) { return ''; }
        function activateOverviewWorkspace(id) { return ''; }
    }
    function navClient(key, appId, title, workspaceId, x, y, width, height) {
        return { address: '0x' + key, instanceId: key + ':1', appClass: appId, appId: appId, title: title, workspaceId: workspaceId,
            monitorId: 'showcase', x: x, y: y, width: width, height: height, mapped: true, hidden: false, pinned: false, grouped: [] };
    }
    property QtObject navServices: QtObject {
        readonly property bool preview: true
        readonly property bool safeMode: true
        readonly property bool workspaceHeld: false
        readonly property var hyprland: root.navSource
        readonly property var popups: QtObject {
            property string surface: ''
            signal changed()
            function close() {}
        }
        readonly property var config: root.services.config
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }
    property WindowNavigation navigation: WindowNavigation { services: root.navServices }
    // The Settings window reads the preview services, with the invented sound devices and apps.
    property QtObject settingsServices: QtObject {
        readonly property bool preview: root.services.preview
        readonly property bool safeMode: root.services.safeMode
        readonly property var audio: root.fakeAudio
        readonly property var settings: root.services.settings
        readonly property var config: root.services.config
        readonly property var plugins: root.services.plugins
        readonly property var i18n: root.services.i18n
        readonly property var modelSettings: root.services.modelSettings
        readonly property var systemSettings: root.services.systemSettings
        readonly property var networkSettings: root.services.networkSettings
        readonly property var inputSettings: root.services.inputSettings
        readonly property var power: root.services.power
        readonly property var notifications: root.services.notifications
        readonly property var filePicker: root.services.filePicker
        readonly property var desktop: root.services.desktop
        readonly property var wallpaper: root.services.wallpaper
        readonly property var screenshot: root.services.screenshot
        readonly property var quickSettings: root.services.quickSettings
        readonly property var popups: root.services.popups
        readonly property var network: root.services.network
        readonly property var hyprland: root.services.hyprland
        readonly property var gameMode: root.services.gameMode
        readonly property var displays: root.services.displays
        readonly property var cheatsheet: root.services.cheatsheet
        readonly property var capabilities: root.services.capabilities
        readonly property var calendars: root.services.calendars
        readonly property var batteryCare: root.services.batteryCare
        function brightnessFor(outputId) { return root.services.brightnessFor(outputId); }
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }
    // The pictures of the windows, by instance id, in the shape WindowPreview reads from a shared capture.
    readonly property var windowFrames: ({ 'a:1': editorFrame, 'b:1': browserFrame, 'c:1': terminalFrame,
        'd:1': musicFrame, 'e:1': mailFrame, 'g:1': gameFrame })
    property QtObject editorFrame: QtObject { readonly property bool ready: true; readonly property var texture: editorPicture }
    property QtObject browserFrame: QtObject { readonly property bool ready: true; readonly property var texture: browserPicture }
    property QtObject terminalFrame: QtObject { readonly property bool ready: true; readonly property var texture: terminalPicture }
    property QtObject musicFrame: QtObject { readonly property bool ready: true; readonly property var texture: musicPicture }
    property QtObject mailFrame: QtObject { readonly property bool ready: true; readonly property var texture: mailPicture }
    property QtObject gameFrame: QtObject { readonly property bool ready: true; readonly property var texture: gamePicture }
    function feedFrames(item, previews) {
        if (!item) return 0;
        let fed = 0;
        // The board's capture pool hands its frames to every card.
        if (typeof item.frameFor === 'function' && item.retainedIds !== undefined) {
            item.frames = root.windowFrames;
            fed++;
        }
        // The switcher's pictures read their own source; point them at the shared frames instead.
        if (previews && item.objectName === 'navigation-window-preview' && item.client && root.windowFrames[item.client.instanceId]) {
            item.sharedCapture = true;
            item.frame = root.windowFrames[item.client.instanceId];
            fed++;
        }
        for (const child of item.children || []) fed += root.feedFrames(child, previews);
        return fed;
    }

    Component.onCompleted: {
        Theme.resolve({ appearance: light ? 'light' : 'dark',
            accent: Quickshell.env('PENTAD_GALLERY_ACCENT') || '#869677', fontFamily: 'Geist', reducedMotion: true });
    }
    // The wallpaper's colours as the Wallpaper service reads them: the same quantizer settings and accent
    // candidates, then Shell colors: Wallpaper (a palette grown from the first candidate).
    ColorQuantizer {
        id: paletteQuantizer
        source: root.paletteWallpaper ? 'file://' + root.paletteWallpaper.split('/').map(encodeURIComponent).join('/') : ''
        depth: 5
        rescaleSize: 128
        onColorsChanged: {
            const pixels = [];
            for (let i = 0; i < colors.length; i++)
                pixels.push(Math.round(colors[i].r * 255), Math.round(colors[i].g * 255), Math.round(colors[i].b * 255), 255);
            const candidates = pixels.length ? Palette.accentCandidates(pixels, { appearance: root.light ? 'light' : 'dark' }) : [];
            root.paletteAccent = candidates.length ? candidates[0].hex : '#869677';
            Theme.resolve({ appearance: root.light ? 'light' : 'dark', accent: root.paletteAccent, palette: 'wallpaper',
                fontFamily: 'Geist', reducedMotion: true });
        }
    }

    Shell.SpotlightHost {
        id: spotlightHost
        services: root.spotlightServices
    }

    FloatingWindow {
        visible: true
        implicitWidth: root.canvasWidth
        implicitHeight: root.canvasHeight
        color: '#0A0F0C'
        // Invented window content, rendered off screen into textures for the board and the switcher.
        Item {
            x: root.canvasWidth; width: 1200; height: 800
            EditorMock { id: editorMock; width: 677; height: 677 }
            BrowserMock { id: browserMock; width: 454; height: 677 }
            TerminalMock { id: terminalMock; width: 1138; height: 677 }
            MusicMock { id: musicMock; width: 648; height: 456 }
            MailMock { id: mailMock; width: 840; height: 564 }
            GameMock { id: gameMock; width: 1152; height: 720 }
            ShaderEffectSource { id: editorPicture; sourceItem: editorMock; hideSource: true; mipmap: true; smooth: true; width: 1; height: 1 }
            ShaderEffectSource { id: browserPicture; sourceItem: browserMock; hideSource: true; mipmap: true; smooth: true; width: 1; height: 1 }
            ShaderEffectSource { id: terminalPicture; sourceItem: terminalMock; hideSource: true; mipmap: true; smooth: true; width: 1; height: 1 }
            ShaderEffectSource { id: musicPicture; sourceItem: musicMock; hideSource: true; mipmap: true; smooth: true; width: 1; height: 1 }
            ShaderEffectSource { id: mailPicture; sourceItem: mailMock; hideSource: true; mipmap: true; smooth: true; width: 1; height: 1 }
            ShaderEffectSource { id: gamePicture; sourceItem: gameMock; hideSource: true; mipmap: true; smooth: true; width: 1; height: 1 }
        }
        Item {
            id: capture
            width: root.canvasWidth; height: root.canvasHeight
            clip: true

            // The brand wallpaper, the same in every appearance: a deep field with two emerald glows, the
            // colour mark very large and soft with a blurred glow behind it, and a dark veil so it stays quiet.
            Item {
                id: wallpaper
                anchors.fill: parent
                Rectangle { anchors.fill: parent; color: '#0A0F0C' }
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    LightPool { cx: 0; cy: 0; radius: 900; tint: '#1B4A33' }
                    LightPool { cx: root.canvasWidth; cy: root.canvasHeight; radius: 700; tint: Qt.alpha('#123B2A', 0.8) }
                }
                Image {
                    id: markSource
                    visible: false
                    width: 800; height: 800
                    source: root.brand ? 'file://' + root.brand + '/mark.svg' : ''
                    sourceSize: Qt.size(1600, 1600)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }
                MultiEffect {
                    source: markSource
                    width: markSource.width; height: markSource.height
                    x: root.canvasWidth * 0.72 - width / 2
                    y: root.canvasHeight * 0.55 - height / 2
                    rotation: -8
                    opacity: 0.4
                    blurEnabled: true
                    blur: 1
                    blurMax: 64
                    autoPaddingEnabled: true
                }
                MultiEffect {
                    source: markSource
                    width: markSource.width; height: markSource.height
                    x: root.canvasWidth * 0.72 - width / 2
                    y: root.canvasHeight * 0.55 - height / 2
                    rotation: -8
                    opacity: 0.24
                    blurEnabled: true
                    blur: 0.4
                    blurMax: 16
                    autoPaddingEnabled: true
                }
                Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.35) }
                // A wallpaper image for the palette scenes, over the brand field.
                Image {
                    anchors.fill: parent
                    visible: root.scene === 'palette' && !!root.paletteWallpaper
                    source: root.paletteWallpaper ? 'file://' + root.paletteWallpaper : ''
                    sourceSize: Qt.size(root.canvasWidth * 2, root.canvasHeight * 2)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: false
                }
            }

            // A code window, only on the frame the capture overlay freezes.
            Rectangle {
                visible: root.scene === 'capture-source'
                x: root.codeWindow.x; y: root.codeWindow.y
                width: root.codeWindow.width; height: root.codeWindow.height
                radius: 14
                color: '#15181C'
                EditorMock { anchors.fill: parent; anchors.margins: 6; anchors.topMargin: 10 }
            }

            // A document window, only on the frame the screenshot editor freezes.
            Rectangle {
                id: documentWindow
                visible: root.scene === 'screen-source'
                x: root.documentWindow.x; y: root.documentWindow.y
                width: root.documentWindow.width; height: root.documentWindow.height
                radius: 14
                color: '#F4F2EC'
                Rectangle { width: parent.width; height: 40; radius: 14; color: '#E7E3D9'
                    Rectangle { y: 26; width: parent.width; height: 14; color: parent.color } }
                Text { x: 20; y: 11; text: 'Release notes — Pentad 0.1'; color: '#4A4A44'; font.family: 'Geist'; font.pixelSize: 14 }
                Text { x: 36; y: 62; text: 'Pentad 0.1'; color: '#1E211D'; font.family: 'Geist'; font.pixelSize: 30; font.weight: 600 }
                Text { x: 36; y: 104; text: 'The first public preview of the shell.'; color: '#5C5F57'; font.family: 'Geist'; font.pixelSize: 16 }
                Text { x: 36; y: 150; text: 'What’s new'; color: '#1E211D'; font.family: 'Geist'; font.pixelSize: 18; font.weight: 600 }
                Column {
                    x: 36; y: 184; spacing: 10
                    Repeater {
                        model: ['Drag anything onto the bar to route it', 'Spotlight for apps, files, clipboard and emoji',
                            'A screenshot editor with arrows, boxes and blur', 'Synced lyrics in the live island']
                        Row {
                            required property string modelData
                            spacing: 10
                            Rectangle { width: 6; height: 6; radius: 3; color: '#3F7D5C'; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: parent.modelData; color: '#2E312C'; font.family: 'Geist'; font.pixelSize: 16 }
                        }
                    }
                }
                Text { x: 36; y: 330; text: 'Access token'; color: '#5C5F57'; font.family: 'Geist'; font.pixelSize: 14 }
                Text { x: 150; y: 328; text: '4f9c-2b71-a0de-77c3-e015'; color: '#1E211D'; font.family: 'monospace'; font.pixelSize: 16 }
                Rectangle {
                    x: 36; y: 386; width: 150; height: 44; radius: 22; color: '#1E3D2C'
                    Text { anchors.centerIn: parent; text: 'Download'; color: '#F4F2EC'; font.family: 'Geist'; font.pixelSize: 16; font.weight: 500 }
                }
            }

            Rectangle { x: 0; y: 0; width: parent.width; height: root.barHeight; color: Theme.tokens.surface }
            BarFace {
                id: bar
                x: 0; y: 0; width: parent.width; height: root.barHeight
                horizontalInset: 16
                services: root.barServices
                outputId: 'showcase'
            }

            AttachedSideSurface {
                id: leftSurface
                visible: root.scene === 'tools'
                x: 0
                y: root.barHeight
                width: 390 + shoulder
                height: parent.height - root.barHeight
                side: 'left'
                contentComponent: Component { Item {} }
                loadContent: false
                SidebarView {
                    id: sidebar
                    width: 390
                    height: leftSurface.height
                    services: root.toolServices
                    outputId: 'showcase'
                }
            }

            AttachedSideSurface {
                id: rightSurface
                visible: root.scene === 'control-center' || root.scene === 'palette'
                x: parent.width - width
                y: root.barHeight
                width: 390 + shoulder
                height: parent.height - root.barHeight
                side: 'right'
                contentComponent: Component { Item {} }
                loadContent: false
                RightPanel {
                    id: rightPanel
                    width: 390
                    height: rightSurface.height
                    services: root.panelServices
                    outputId: 'showcase'
                    brightness: root.fakeBrightness
                    presented: true
                }
            }

            ContinuousSurface {
                id: menuSurface
                visible: root.scene === 'media'
                x: (parent.width - width) / 2
                y: root.barHeight
                width: menu.implicitWidth + 2 * (Metrics.attachedShoulder + Metrics.activityPadding)
                height: menu.implicitHeight + 24
                extent: Metrics.attachedRadius
                concaveShoulder: Metrics.attachedShoulder
                joinOffset: 0
                fill: Theme.tokens.surface
                CenterPanel {
                    id: menu
                    x: 44; y: 12; width: implicitWidth
                    services: root.barServices
                    stashServices: root.barServices
                    outputId: 'showcase-menu'
                }
            }

            // Spotlight's layer-shell content cannot be grabbed, so its search UI is moved in here.
            Item {
                id: spotlightHolder
                anchors.fill: parent
                visible: root.scene === 'spotlight'
                Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.18) }
            }

            Loader {
                id: editorLoader
                anchors.fill: parent
                active: root.scene === 'screen-tools' && !!root.screenSource
                sourceComponent: ScreenshotEditor {
                    services: root.screenshotServices
                    screenshot: root.fakeScreenshot
                    outputId: 'showcase'
                    capture: ({ path: root.screenSource, width: root.canvasWidth * root.captureScale,
                        height: root.canvasHeight * root.captureScale, windowRegions: [] })
                    mode: 'edit'
                    initialCrop: null
                }
            }
            // The capture overlay in Text mode over the code window, with the text scan sweeping the lines.
            Loader {
                id: captureLoader
                anchors.fill: parent
                active: root.scene === 'capture' && !!root.captureSource
                sourceComponent: ScreenshotEditor {
                    services: root.screenshotServices
                    screenshot: root.fakeScreenshot
                    outputId: 'showcase'
                    capture: ({ path: root.captureSource, width: root.canvasWidth * root.captureScale,
                        height: root.canvasHeight * root.captureScale, windowRegions: [] })
                    mode: 'capture'
                    initialCrop: null
                }
            }
            ScanEffect {
                id: scanEffect
                anchors.fill: parent
                visible: root.scene === 'capture' && !!captureLoader.item
                area: root.scanArea
                phase: 'scanning'
            }

            // Super+Tab: the board on its opaque surface, laid out as NavigationHost lays it out.
            Item {
                id: boardScene
                visible: root.scene === 'board'
                y: root.barHeight
                width: parent.width; height: parent.height - root.barHeight
                Rectangle { anchors.fill: parent; color: Theme.tokens.surface }
                Loader {
                    id: boardLoader
                    active: root.scene === 'board'
                    x: 24; y: 12
                    width: parent.width - 48; height: parent.height - 36
                    sourceComponent: Overview.OverviewWindow { services: root.navServices; navigation: root.navigation }
                }
            }
            // Alt+Tab: the strip over the desktop, at NavigationHost's height.
            Loader {
                id: switcherLoader
                active: root.scene === 'switcher'
                x: 24; y: (parent.height - height) / 2
                width: parent.width - 48; height: 240
                sourceComponent: Switcher.WindowSwitcher { services: root.navServices; navigation: root.navigation }
            }
            // The Settings window on the Sound page, over its scrim as SettingsWindow draws it.
            Item {
                id: settingsScene
                visible: root.scene === 'settings'
                y: root.barHeight
                width: parent.width; height: parent.height - root.barHeight
                Rectangle { anchors.fill: parent; color: Theme.tokens.scrim }
                ContinuousSurface {
                    id: settingsCard
                    anchors.centerIn: parent
                    width: 1120; height: parent.height - 40
                    fill: Theme.tokens.surface
                    extent: Metrics.radiusPopover
                    castsShadow: true
                    Loader {
                        id: settingsLoader
                        anchors.fill: parent
                        active: root.scene === 'settings'
                        sourceComponent: Item {
                            SettingsUi.SettingsSidebar {
                                id: settingsSidebar
                                z: 5
                                width: preferredWidth; height: parent.height
                                services: root.settingsServices
                                collapsed: false
                            }
                            SettingsUi.SettingsPage {
                                objectName: 'showcase-settings-page'
                                x: settingsSidebar.width
                                width: parent.width - x; height: parent.height
                                services: root.settingsServices
                            }
                        }
                    }
                }
            }
            // The welcome tour on its widgets step, over its scrim as WelcomeWindow draws it.
            Item {
                id: welcomeScene
                visible: root.scene === 'welcome'
                y: root.barHeight
                width: parent.width; height: parent.height - root.barHeight
                Rectangle { anchors.fill: parent; color: Theme.tokens.scrim }
                Loader {
                    id: welcomeLoader
                    active: root.scene === 'welcome'
                    anchors.centerIn: parent
                    width: Metrics.welcomeCardWidth
                    height: Math.min(Metrics.welcomeCardHeight, parent.height - 2 * Metrics.space4)
                    sourceComponent: WelcomeUi.WelcomeCard { services: root.services }
                }
            }
        }
    }

    function findBy(item, predicate) {
        if (!item) return null;
        if (predicate(item)) return item;
        for (const child of item.children || []) { const found = findBy(child, predicate); if (found) return found; }
        return null;
    }
    function findItem(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const child of item.children || []) { const found = findItem(child, name); if (found) return found; }
        return null;
    }
    function save(suffix, next) {
        const path = Quickshell.env('PENTAD_ARTIFACT_PATH');
        capture.grabToImage(function(result) {
            root.check('capture-' + (suffix || 'main'), !!path && result.saveToFile(path + suffix));
            next();
        });
    }
    function annotateEditor() {
        const editor = editorLoader.item;
        const canvas = root.findItem(editor, 'screenshot-canvas');
        const s = root.captureScale;
        const w = root.documentWindow;
        const px = function(value) { return Math.round(value * s); };
        editor.edit(ScreenshotModel.setCrop(editor.document, { x: px(w.x - 24), y: px(w.y - 24), width: px(w.width + 48), height: px(w.height + 40) }));
        canvas.selecting = false;
        editor.tool = 'arrow';
        const base = { color: '#FF5A4F', strokeWidth: 3 * s, points: [] };
        editor.edit(ScreenshotModel.addAnnotation(editor.document, Object.assign({}, base, { id: 'box', type: 'rectangle',
            x: px(w.x + 22), y: px(w.y + 140), width: px(436), height: px(168) })));
        editor.edit(ScreenshotModel.addAnnotation(editor.document, Object.assign({}, base, { id: 'arrow', type: 'arrow',
            x: px(w.x + 400), y: px(w.y + 448), width: px(-196), height: px(-38) })));
        // The editor has no blur; a redaction bar in the ink colour hides the token instead.
        editor.edit(ScreenshotModel.addAnnotation(editor.document, Object.assign({}, base, { id: 'redact', type: 'redact', color: '#1E211D',
            x: px(w.x + 142), y: px(w.y + 322), width: px(250), height: px(32) })));
        root.check('editor-annotated', editor.document.annotations.length === 3, String(editor.document.annotations.length));
    }

    // Text mode with the area being dragged over the code: the region frame and the mode strip stay up.
    function markScanArea() {
        const canvas = root.findItem(captureLoader.item, 'screenshot-canvas');
        const s = root.captureScale;
        const a = root.scanArea;
        canvas.selecting = true;
        canvas.draft = { kind: 'crop', rect: { x: Math.round(a.x * s), y: Math.round(a.y * s), width: Math.round(a.width * s), height: Math.round(a.height * s) } };
        // Reduced motion keeps the beam hidden; show it partway down the lines.
        const beam = root.findBy(scanEffect, function(item) { return item.travel !== undefined; });
        if (beam) { beam.parent.visible = true; beam.travel = 0.62; }
        root.check('scan-beam', !!beam);
    }
    Timer {
        interval: 100
        repeat: true
        running: !root.ready
        onTriggered: {
            const manifests = [['clock', root.clockManifest], ['telemetry', root.telemetryManifest],
                ['tools', root.toolsManifest], ['activity', root.activityManifest]];
            if (!manifests.every(function(entry) { return entry[1].loaded; })) return;
            if (Object.keys(root.toolManifests).length !== root.toolNames.length) return;
            for (const [name, file] of manifests)
                root.barPlugins.registerManifest(JSON.parse(file.text()), Qt.resolvedUrl('widgets/' + name + '/'), true);
            root.barPlugins.reconcile(root.services.config.documents.layout.widgets || []);
            for (const name of root.toolNames) {
                const registered = root.toolRegistry.registerManifest(root.toolManifests[name], Qt.resolvedUrl('widgets/' + name + '/'), true);
                if (!registered.ok) root.check('tool-manifest-' + name, false, registered.errors.join('; '));
            }
            root.services.activity.karaoke = true;
            root.addContent();
            root.addJobs();
            root.ready = true;
            stop();
            steps.start();
        }
    }
    Timer {
        id: steps
        interval: 1200
        repeat: true
        property int step: 0
        onTriggered: {
            step++;
            const path = Quickshell.env('PENTAD_ARTIFACT_PATH');
            if (step === 1) {
                root.check('island-shows-crawling', !!root.findNamed(bar, 'island-focus-card') || !!root.findNamed(bar, 'island-lyrics')
                    || !!root.findNamed(bar, 'island'), 'island');
                root.check('workspace-shows-app-icon', !!root.findNamed(bar, 'collapsed-workspace-icon')
                    && root.findNamed(bar, 'collapsed-workspace-icon').status === Image.Ready);
                stop();
                root.save('.rest.png', function() { root.scene = 'control-center'; steps.start(); });
            } else if (step === 2) {
                root.check('control-center-loaded', !!root.findNamed(rightPanel, 'control-center-notifications'));
                root.check('control-center-logo', !!root.findNamed(rightPanel, 'control-center-logo'));
                stop();
                root.save('', function() { root.scene = 'tools'; steps.start(); });
            } else if (step === 3) {
                root.check('tool-catalog-shown', sidebar.visibleTools.length >= 8, String(sidebar.visibleTools.length));
                const activity = root.findNamed(sidebar, 'sidebar-activity');
                root.check('tool-activity-shown', !!activity && activity.visible, activity ? String(activity.count) : 'missing');
                stop();
                root.save('.tools.png', function() { root.scene = 'media'; steps.start(); });
            } else if (step === 4) {
                stop();
                root.save('.media.png', function() { root.track = 'lanterns'; steps.start(); });
            } else if (step === 5) {
                stop();
                root.save('.karaoke.png', function() {
                    root.track = 'crawling';
                    const capsule = root.findItem(spotlightHost.contentItem, 'spotlight-capsule');
                    root.check('spotlight-exists', !!capsule);
                    if (capsule) {
                        const content = capsule.parent.parent;
                        content.parent = spotlightHolder;
                        content.width = root.canvasWidth;
                        content.height = root.canvasHeight;
                    }
                    root.scene = 'spotlight';
                    steps.start();
                });
            } else if (step === 6) {
                stop();
                root.save('.spotlight.png', function() { root.scene = 'screen-source'; steps.start(); });
            } else if (step === 7) {
                stop();
                capture.grabToImage(function(result) {
                    const source = path + '.screen-source.png';
                    root.check('screen-source', result.saveToFile(source));
                    root.screenSource = source;
                    root.scene = 'screen-tools';
                    steps.start();
                });
            } else if (step === 8) {
                if (!editorLoader.item || !editorLoader.item.ready) { step--; return; }
                root.annotateEditor();
            } else if (step === 9) {
                stop();
                root.save('.screen-tools.png', function() {
                    root.check('board-opens', root.navigation.openOverview(), root.navigation.error);
                    root.scene = 'board';
                    steps.start();
                });
            } else if (step === 10) {
                const overview = boardLoader.item;
                root.check('board-frames-fed', root.feedFrames(overview, false) === 1);
                root.check('board-shows-four-workspaces-and-play', !!overview && overview.board.spaces.length === 4
                    && overview.board.games.length === 1, overview ? JSON.stringify(overview.board) : 'missing');
            } else if (step === 11) {
                stop();
                root.save('.board.png', function() {
                    root.navigation.cancel();
                    root.navigation.beginSwitcher('all', 1);
                    root.scene = 'switcher';
                    steps.start();
                });
            } else if (step === 12) {
                const fed = root.feedFrames(switcherLoader.item, true);
                root.check('switcher-frames-fed', fed === 6, String(fed));
                root.check('switcher-selects-second', !!root.navigation.selectedWindow
                    && root.navigation.selectedWindow.instanceId === 'g:1', JSON.stringify(root.navigation.selectedWindow));
            } else if (step === 13) {
                stop();
                root.save('.switcher.png', function() {
                    root.navigation.cancel();
                    root.services.settings.openPage('sound');
                    root.scene = 'settings';
                    steps.start();
                });
            } else if (step === 15) {
                const page = root.findNamed(settingsLoader.item, 'showcase-settings-page');
                root.check('settings-shows-sound', !!page && !!root.findNamed(page, 'settings-panel-sound-input') && !!root.findNamed(page, 'settings-panel-mixer'), root.services.settings.pageId);
                stop();
                root.save('.settings.png', function() {
                    root.services.settings.welcomeStep = 2;
                    root.scene = 'welcome';
                    steps.start();
                });
            } else if (step === 16) {
                const widgets = root.findBy(welcomeLoader.item, function(item) { return item.chipSet !== undefined && item.zone !== undefined; });
                root.check('welcome-widgets-step', !!widgets, 'widgets card missing');
                if (widgets) widgets.zone = 'right';
            } else if (step === 17) {
                stop();
                root.save('.welcome.png', function() {
                    const card = welcomeLoader.item;
                    if (card) card.go(Number.MAX_SAFE_INTEGER);
                    Qt.callLater(function() {
                        const start = root.findNamed(card, 'welcome-next');
                        const settings = root.findNamed(card, 'welcome-open-settings');
                        root.check('welcome-finishes-without-game-setup', !!card && card.last && start && start.visible
                            && settings && settings.visible && !root.findNamed(card, 'welcome-games-open'));
                        root.scene = 'capture-source';
                        steps.start();
                    });
                });
            } else if (step === 18) {
                stop();
                capture.grabToImage(function(result) {
                    const source = path + '.capture-source.png';
                    root.check('capture-source', result.saveToFile(source));
                    root.captureSource = source;
                    root.scene = 'capture';
                    steps.start();
                });
            } else if (step === 19) {
                if (!captureLoader.item || !captureLoader.item.ready) { step--; return; }
                root.markScanArea();
            } else if (step === 20) {
                root.check('capture-mode-strip', !!root.findItem(captureLoader.item, 'capture-mode-strip')
                    && root.findItem(captureLoader.item, 'capture-mode-strip').visible);
                stop();
                root.save('.capture.png', function() { root.scene = 'rest'; steps.start(); });
            } else if (step === 21) {
                stop();
                root.save('.island-music.png', function() { root.islandState = 'recording'; steps.start(); });
            } else if (step === 22) {
                // The island counts from the moment the area recording started (recordingSince follows
                // areaRecordingSince for a screen recording); start it 42 seconds ago.
                const island = root.findBy(bar, function(item) { return item.areaRecordingSince !== undefined && item.activityNow !== undefined; });
                root.check('island-found', !!island);
                if (island) { island.areaRecordingSince = Date.now() - 42000 - 200; island.activityNow = Date.now(); }
            } else if (step === 23) {
                stop();
                root.save('.island-recording.png', function() { root.islandState = 'job'; steps.start(); });
            } else if (step === 24) {
                stop();
                root.save('.island-job.png', function() { root.islandState = 'game'; steps.start(); });
            } else if (step === 25) {
                stop();
                root.save('.island-game.png', function() {
                    root.islandState = '';
                    if (!root.paletteWallpapers.length) { root.check('palette-wallpapers', false, 'none given'); root.finish(); return; }
                    root.scene = 'palette';
                    root.paletteIndex = 0;
                    steps.start();
                });
            } else if (step >= 26 && step <= 28) {
                const index = step - 26;
                root.check('palette-accent-' + (index + 1), !!root.paletteAccent, root.paletteWallpaper + ' ' + root.paletteAccent);
                stop();
                root.save('.palette-' + (index + 1) + '.png', function() {
                    if (index + 1 >= Math.min(3, root.paletteWallpapers.length)) { root.finish(); return; }
                    root.paletteAccent = '';
                    root.paletteIndex = index + 1;
                    steps.start();
                });
            }
        }
    }
    Timer { interval: 110000; running: true; onTriggered: { root.check('showcase-timeout', false); root.finish(); } }
}
