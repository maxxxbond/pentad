import QtQuick
import QtQml
import Quickshell
import qs.theme
import '../shell' as Shell

QtObject {
    id: container
    property bool safeMode: false
    property bool preview: false
    // Status data only, set by the full Shell host; never expose its worker via the service graph.
    property var appThemeStatus: null
    readonly property string apiVersion: "1"
    readonly property var state: ({ kind: "ready", phase: "Q05" })
    // The organizer's calendars; tests and previews may assign their own sources.
    property var calendarSources: calendars.sources
    // Every user-visible string is written in English and translated by catalog lookup:
    // text("Open {name}", { name: app }), plural(count, "{count} file", "{count} files").
    readonly property I18n i18n: I18n { choice: container.config.documents.interface.language }
    function text(source, args) { return i18n.text(source, args); }
    function plural(count, one, other, args) { return i18n.plural(count, one, other, args); }
    // The compositor under the shell: Hyprland, Niri, Sway or MangoWC (services/Compositor.qml).
    readonly property Compositor compositor: Compositor {
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Hyprland hyprland: Hyprland {
        preview: container.preview
        safeMode: container.safeMode
        compositor: container.compositor
        overviewDemanded: !!container.navigation && container.navigation.active
    }
    readonly property Audio audio: Audio { preview: container.preview; safeMode: container.safeMode }
    readonly property Privacy privacy: Privacy {
        preview: container.preview
        safeMode: container.safeMode
        config: container.config
        hyprland: container.hyprland
    }
    readonly property Power power: Power { preview: container.preview; safeMode: container.safeMode }
    readonly property Network network: Network { preview: container.preview; safeMode: container.safeMode }
    readonly property Session session: Session { preview: container.preview; safeMode: container.safeMode; settled: container.config.settled }
    readonly property Weather weather: Weather { preview: container.preview; safeMode: container.safeMode }
    readonly property Chat chat: Chat {
        preview: container.preview
        safeMode: container.safeMode
        capabilities: container.capabilities
        config: container.config
        localize: function(source, args) { return container.text(source, args); }
    }
    // Every settings save lands in the change journal and can be rolled back (Settings, the assistant).
    readonly property ChangeJournal changeJournal: ChangeJournal {
        preview: container.preview
        safeMode: container.safeMode
        config: container.config
    }
    readonly property AssistantToolRunner assistantToolRunner: AssistantToolRunner {
        preview: container.preview
        safeMode: container.safeMode
        workspace: container.toolWorkspace
        plugins: container.plugins
        fileInput: container.fileInput
        filePicker: container.filePicker
        jobService: container.jobs
        localize: (source, args) => container.text(source, args)
    }
    readonly property Assistant assistant: Assistant {
        preview: container.preview
        safeMode: container.safeMode
        capabilities: container.capabilities
        config: container.config
        journal: container.changeJournal
        settingsController: container.settings
        toolRunner: container.assistantToolRunner
        settingsCatalog: container.i18n.catalog
        localize: function(source, args) { return container.text(source, args); }
    }
    readonly property Tray tray: Tray { services: container }
    readonly property SettingsController settings: SettingsController { services: container }
    readonly property DesktopSetup desktopSetup: DesktopSetup { services: container }
    readonly property StoreTemplates storeTemplates: StoreTemplates { services: container }
    readonly property StudioCards studioCards: StudioCards { services: container }
    readonly property CloudSync cloudSync: CloudSync { services: container }
    readonly property GreeterAppearance greeterAppearance: GreeterAppearance { preview: container.preview; safeMode: container.safeMode }
    readonly property Media media: Media { preview: container.preview; safeMode: container.safeMode }
    readonly property Artwork artwork: Artwork { helperPath: container.config.helperPath; preview: container.preview; safeMode: container.safeMode }
    readonly property Lyrics lyrics: Lyrics { media: container.media; helperPath: container.config.helperPath; preview: container.preview; safeMode: container.safeMode }
    readonly property Visualizer visualizer: Visualizer { preview: container.preview; safeMode: container.safeMode }
    property var brightnessAdapters: ({})
    function brightnessFor(outputId) {
        if (!outputId) return null;
        if (!brightnessAdapters[outputId]) {
            var component = Qt.createComponent('Brightness.qml');
            if (component.status !== Component.Ready) return null;
            var adapter = component.createObject(container, {
                outputId: outputId, preview: container.preview, safeMode: container.safeMode
            });
            if (!adapter) return null;
            brightnessAdapters = Object.assign({}, brightnessAdapters, { [outputId]: adapter });
        }
        return brightnessAdapters[outputId];
    }
    function releaseBrightness(outputId) {
        var adapter = brightnessAdapters[outputId];
        if (!adapter) return;
        var next = Object.assign({}, brightnessAdapters);
        delete next[outputId];
        brightnessAdapters = next;
        adapter.destroy();
    }
    readonly property Desktop desktop: Desktop {
        compositor: container.compositor
        networkLinks: container.networkSettings.links
        preview: container.preview
        safeMode: container.safeMode
        screenshotController: container.screenshot
        worker: container.worker
        barcodeHelperPath: container.config.helperPath.replace(/pentad-files\.py$/, 'pentad_file_tool.py')
        writeQrText: function(text, done) { return container.spotlight.copyPlainText(text, done); }
        barTools: container.config.documents.layout.barTools || null
        telemetryEnabled: container.config.documents.layout.widgets.some(function(widget) {
            return widget.enabled && widget.moduleId === 'pentad.telemetry';
        })
    }
    readonly property Shell.PopupManager popups: Shell.PopupManager {}
    readonly property WindowNavigation navigation: WindowNavigation { services: container }
    readonly property Spotlight spotlight: Spotlight { services: container }
    // The shell driven by a gamepad outside games (logic/gamepad.mjs).
    readonly property Gamepad gamepad: Gamepad { services: container }
    readonly property Screenshot screenshot: Screenshot { services: container }
    readonly property LongCapture longCapture: LongCapture { services: container }
    readonly property CaptureHistory captureHistory: CaptureHistory { services: container }
    readonly property CapturePins capturePins: CapturePins { services: container }
    readonly property PictureInPicture pip: PictureInPicture { services: container }
    property bool workspaceHeld: false
    // Settings → Shortcuts → Focus the bar: the bar of that output takes the keyboard (shell/BarWindow.qml).
    signal barFocusRequested(string outputId)
    readonly property QtObject activity: QtObject { property bool karaoke: false; property var processes: []; property string scene: ""; property real notchWidth: 0; property real notchLead: 0; property string notchOutput: ""; property real notchRoom: 0 }
    readonly property QtObject clock: QtObject {
        // Dates follow the interface language, so they never mix with other text.
        readonly property var locale: container.i18n.locale
        readonly property date date: systemClock.date
        readonly property var state: ({ kind: 'ready', value: { date: systemClock.date } })
        property SystemClock systemClock: SystemClock {
            enabled: !container.preview
            precision: SystemClock.Minutes
        }
    }
    readonly property Config config: Config {
        preview: container.preview || container.safeMode
        onDocumentChanged: function(name) {
            if (name === 'theme') Theme.resolve(documents.theme);
            if (name === 'layout') container.plugins.reconcile(documents.layout.widgets || []);
        }
    }
    readonly property Organizer organizer: Organizer {
        config: container.config
        calendarSources: container.calendarSources
    }
    readonly property Notifications notifications: Notifications {
        networkLinks: container.networkSettings.links
        applicationCatalog: container.spotlight.catalog
        config: container.config
        hyprland: container.hyprland
        focusSession: container.focusSessions.focusing
        gameMode: container.gameMode.holdingNotifications
        sounds: container.sounds
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Overnight overnight: Overnight {
        compositor: container.compositor
        services: container
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Lighting lighting: Lighting { services: container }
    readonly property QuickSettings quickSettings: QuickSettings {
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property InputSettings inputSettings: InputSettings {
        compositor: container.compositor
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property WindowBorders windowBorders: WindowBorders {
        compositor: container.compositor
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property WindowMode windowMode: WindowMode {
        compositor: container.compositor
        config: container.config
        settingsTitle: container.text("Pentad Settings")
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Calendars calendars: Calendars {
        config: container.config
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Phone phone: Phone {
        config: container.config
        settled: container.config.settled
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Firewall firewall: Firewall {
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Zram zram: Zram {
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property SoundFilters soundFilters: SoundFilters {
        config: container.config
        audio: container.audio
        plugins: container.plugins
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property SoundProfiles soundProfiles: SoundProfiles {
        audio: container.audio
        filters: container.soundFilters
        playing: !!container.gameMode && container.gameMode.games.length > 0
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property SoundPath soundPath: SoundPath {
        audio: container.audio
        filters: container.soundFilters
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Updates updates: Updates {
        config: container.config
        held: container.gameMode.holdBackground
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Backup backup: Backup {
        config: container.config
        filePicker: container.filePicker
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property DragMotion dragMotion: DragMotion {
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property GameLaunch gameLaunch: GameLaunch {
        config: container.config
        settled: container.config.settled
        helperPath: container.config.helperPath.replace(/pentad-files\.py$/, 'pentad_play.py')
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    // Internal source shared by the game island and the independent stay-on/hold policy.
    readonly property SteamDownloads steamDownloads: SteamDownloads {
        helperPath: container.config.helperPath
        preview: container.preview
        safeMode: container.safeMode
        careWanted: !!container.gameMode && container.gameMode.downloadsWanted
        islandWanted: !!container.gameHub && container.gameHub.downloadsWanted
        islandBusy: !!container.gameHub && !!container.gameHub.downloadActivity
        onCareSample: text => container.gameMode.acceptDownloadSample(text)
        onIslandSample: text => container.gameHub.acceptDownloadSample(text)
    }
    readonly property GameMode gameMode: GameMode {
        compositor: container.compositor
        config: container.config
        hyprland: container.hyprland
        power: container.power
        quickSettings: container.quickSettings
        notifications: container.notifications
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    // The last moments of the screen, saved as a clip by a hotkey (logic/instant-replay.mjs).
    readonly property InstantReplay instantReplay: InstantReplay {
        compositor: container.compositor
        config: container.config
        gameMode: container.gameMode
        desktop: container.desktop
        i18n: container.i18n
        gameLength: container.gameHub.replayLength
        gameQuality: container.gameHub.replayQuality
        privacy: container.gameHub
        sounds: container.sounds
        preview: container.preview
        safeMode: container.safeMode
    }
    // Short interface sounds for captures, notifications, recordings, devices and errors (logic/sounds.mjs).
    readonly property Sounds sounds: Sounds {
        config: container.config
        audio: container.audio
        desktop: container.desktop
        screenshot: container.screenshot
        jobs: container.jobs
        gameMode: container.gameMode
        instantReplay: container.instantReplay
        quickSettings: container.quickSettings
        gamepad: container.gamepad
        preview: container.preview
        safeMode: container.safeMode
    }
    // Each game's own settings, automatic highlights, the summary after a game, play time, Steam
    // downloads, the highlights of the day and the privacy blur (logic/game-hub.mjs).
    readonly property GameHub gameHub: GameHub {
        compositor: container.compositor
        config: container.config
        gameMode: container.gameMode
        instantReplay: container.instantReplay
        adapters: container.gameAdapters
        diagnostics: container.gameDiagnostics
        audio: container.audio
        desktop: container.desktop
        jobs: container.jobs
        preview: container.preview
        safeMode: container.safeMode
    }
    // Why a game crashed or stuttered (logic/game-diagnostics.mjs).
    readonly property GameDiagnostics gameDiagnostics: GameDiagnostics {
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    // Game adapters installed from a link: what a game tells Pentad about its moments
    // (logic/game-adapters.mjs).
    readonly property GameAdapters gameAdapters: GameAdapters {
        config: container.config
        openGames: container.gameHub.adapterGames
        wanted: container.gameHub.highlightsWanted
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property FocusSessions focusSessions: FocusSessions {
        compositor: container.compositor
        config: container.config
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property SessionRestore sessionRestore: SessionRestore {
        compositor: container.compositor
        config: container.config
        hyprland: container.hyprland
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property BatteryCare batteryCare: BatteryCare {
        config: container.config
        power: container.power
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property ResourceWatch resourceWatch: ResourceWatch {
        config: container.config
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    // Keys another shortcut took, programs that are missing, a changed keyboard layout (logic/self-check.mjs).
    readonly property SelfCheck selfCheck: SelfCheck { services: container }
    readonly property DeviceBatteries deviceBatteries: DeviceBatteries {
        config: container.config
        quickSettings: container.quickSettings
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Displays displays: Displays {
        compositor: container.compositor
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property SystemSettings systemSettings: SystemSettings {
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property NetworkSettings networkSettings: NetworkSettings {
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property NetworkRate networkRate: NetworkRate {
        network: container.network
        preview: container.preview
    }
    readonly property PrivateNetworks privateNetworks: PrivateNetworks {
        writeText: function(text, done) { return container.spotlight.copyPlainText(text, done); }
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Shelf shelf: Shelf {
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property StashController stash: StashController {
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    // The shelf at the pointer: a small card that collects drops into the Stash (logic/pointer-shelf.mjs).
    readonly property PointerShelf pointerShelf: PointerShelf {
        shelf: container.shelf
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property CheatsheetController cheatsheet: CheatsheetController {
        hyprland: container.hyprland
        // A document without the key, or with anything but the known values, draws the Pentad logo.
        superKeyLogo: {
            const value = container.config.documents.interface.superKeyLogo;
            return value === 'tux' || value === 'text' ? value : 'pentad';
        }
    }
    readonly property SubmapState submap: SubmapState {
        compositor: container.compositor
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Keybinds keybinds: Keybinds {
        compositor: container.compositor
        preview: container.preview
        safeMode: container.safeMode
        // Read on demand: for the open cheatsheet, and for the submap hint while a submap is active.
        active: container.cheatsheet.open || container.submap.name !== ''
    }
    // Every feature's optional global key, set in Settings > Shortcuts (logic/hotkeys.mjs).
    readonly property Hotkeys hotkeys: Hotkeys {
        compositor: container.compositor
        config: container.config
        plugins: container.plugins
        settings: container.settings
        preview: container.preview
        safeMode: container.safeMode
    }
    // The Ring: a round menu of the person's own actions at the pointer (logic/ring.mjs).
    readonly property Ring ring: Ring {
        hyprlandBackend: container.compositor.hyprland
        config: container.config
        hotkeys: container.hotkeys
        hyprland: container.hyprland
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property Modes modes: Modes {
        config: container.config
        wallpaper: container.wallpaper
        notifications: container.notifications
        plugins: container.plugins
        compositor: container.compositor
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    // Saved texts behind short keywords, expanded while typing (logic/snippets.mjs).
    readonly property Snippets snippets: Snippets {
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
    }
    // Text tools on the selection, run by hotkeys (logic/instant-text.mjs).
    readonly property InstantText instantText: InstantText {
        writeText: function(text, done) { return container.spotlight.copyPlainText(text, done); }
        desktop: container.desktop
        fileTools: container.fileTools
        i18n: container.i18n
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property ToolWorkspace toolWorkspace: ToolWorkspace { resultOffersEnabled: !container.preview && !container.safeMode }
    readonly property FileInput fileInput: FileInput {
        helperPath: container.config.helperPath.replace(/pentad-files\.py$/, 'pentad_read_input.py')
        worker: container.worker
    }
    // One resident helper for OCR, file, model and secret jobs; started on first use.
    readonly property Worker worker: Worker {
        readonly property var settings: container.config.documents.models && container.config.documents.models.worker || ({})
        helperPath: container.config.helperPath.replace(/pentad-files\.py$/, 'pentad_worker.py')
        preview: container.preview
        idleExitSeconds: settings.idleExitSeconds || 600
        cacheMiB: settings.cacheMiB || 64
    }
    readonly property Capabilities capabilities: Capabilities {
        preview: container.preview
        safeMode: container.safeMode
        worker: container.worker
        models: container.config.documents.models
    }
    // The settings window's Models page; host-internal, withheld from every widget.
    readonly property ModelSettings modelSettings: ModelSettings {
        preview: container.preview
        safeMode: container.safeMode
        config: container.config
        capabilities: container.capabilities
    }
    readonly property FileTools fileTools: FileTools {
        helperPath: container.config.helperPath.replace(/pentad-files\.py$/, 'pentad_file_tool.py')
        worker: container.worker
    }
    readonly property Jobs jobs: Jobs {
        writeText: function(text, done) { return container.spotlight.copyPlainText(text, done); }
        fileTools: container.fileTools
        text: (source, args) => container.text(source, args)
        plural: (count, one, other, args) => container.plural(count, one, other, args)
        preview: container.preview
        safeMode: container.safeMode
    }
    readonly property FilePicker filePicker: FilePicker {
        helperPath: container.config.helperPath.replace(/pentad-files\.py$/, 'pentad_pick_files.py')
        popups: container.popups
        workspace: container.toolWorkspace
    }
    readonly property Wallpaper wallpaper: Wallpaper {
        config: container.config
        held: container.gameMode.holdBackground
        preview: container.preview
        safeMode: container.safeMode
        filePicker: container.filePicker
        helperPath: container.config.helperPath.replace(/pentad-files\.py$/, 'pentad_recolor_wallpaper.py')
    }
    readonly property ToolPreviews toolPreviews: ToolPreviews {
        helperPath: container.config.helperPath.replace(/pentad-files\.py$/, 'pentad_shelf_preview.py')
    }
    readonly property VideoMarks videoMarks: VideoMarks {
        config: container.config
        preview: container.preview
        safeMode: container.safeMode
        helperPath: container.config.helperPath.replace(/pentad-files\.py$/, 'pentad_clip_brand.py')
    }
    readonly property Plugins plugins: Plugins {
        safeMode: container.safeMode
        services: container
        onChanged: reconcile(container.config.documents.layout.widgets || [])
    }
}
