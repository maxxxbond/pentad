// The members of the `services` object one widget view or controller receives
// (plugins/WidgetServices.qml), defined once for the QML facade and its tests. Qt-free.
//
// Built-in widgets (from builtin-registry.json) get every forwarded member of the shared
// container (services/Services.qml). External widgets get only `externalServices`: the
// documented `WidgetServices` of widget API v1 (packages/widget-api/v1/contracts.d.ts). Every
// other member is host-internal and is undefined for them; `chat` is null.
//
// TODO(isolation): this is an API boundary, not a sandbox. Widgets run in-process as trusted
// user code and can still walk QML parents or start processes. Run external widgets out of
// process (a separate Quickshell/QML engine or a helper process speaking the capability
// protocol) so the allowlist and remote consent become a real security boundary.

// Container properties forwarded to built-in widgets.
export const forwarded = Object.freeze(['safeMode', 'preview', 'apiVersion', 'state', 'calendarSources', 'compositor', 'hyprland',
  'audio', 'power', 'network', 'session', 'weather', 'tray', 'settings', 'media', 'artwork', 'lyrics', 'visualizer',
  'brightnessAdapters', 'desktop', 'popups', 'navigation', 'spotlight', 'screenshot', 'longCapture', 'captureHistory', 'capturePins', 'workspaceHeld', 'activity',
  'clock', 'config', 'organizer', 'notifications', 'overnight', 'quickSettings', 'systemSettings', 'networkSettings', 'networkRate', 'privateNetworks', 'displays', 'inputSettings', 'calendars', 'phone', 'updates', 'batteryCare', 'deviceBatteries', 'sessionRestore', 'focusSessions', 'gameMode', 'gamepad',
  'shelf', 'stash', 'cheatsheet', 'submap', 'keybinds', 'hotkeys', 'instantText', 'instantReplay', 'gameHub', 'toolWorkspace', 'fileInput', 'fileTools', 'jobs', 'filePicker',
  'wallpaper', 'toolPreviews', 'videoMarks', 'plugins', 'i18n']);
// Container functions forwarded to built-in widgets.
export const forwardedFunctions = Object.freeze(['text', 'plural', 'brightnessFor', 'releaseBrightness']);
// Forwarded to built-in widgets only, and null for every other widget: `chat` spends provider
// keys on behalf of an instance id it is told; the `assistant` changes settings and stops processes
// on the person's behalf, the `changeJournal` rolls settings back, and `gameDiagnostics` holds lines
// of a game's log.
export const builtinOnly = Object.freeze(['chat', 'assistant', 'changeJournal', 'gameDiagnostics']);
// Never forwarded, to any widget: the worker, the Models page's state (it stores keys), the drag
// motion plugin, which builds and loads code into Hyprland, the game launch option, which
// rewrites the settings of game launchers, the window mode, which sets Hyprland window rules,
// game adapters, which install from links and write into game folders, the interface sounds,
// which are not part of the widget API (a widget could make the shell play them), the firewall,
// which opens the computer to the network, and privacy, which says who uses the camera and can end
// a screen share (not part of the widget API), and compressed memory, a system setting that asks
// for the administrator password, the Ring, which runs the person's own commands and presses keys
// in their windows, the text snippets, which hold private text, the sound filters, which run processes and load libraries, their profiles and the signal path, which change where sound plays, picture in picture, which copies any window, the shelf at the pointer, the internal Steam download poller, the assistant’s file-action runner, the resource warnings, the self-check, which installs packages and takes keys,
// the backup file and lighting, which reads and replaces every setting, and the Greeter
// appearance publisher, which opens an administrator challenge to change system-wide login data,
// and the desktop setup controller, which holds private local Undo snapshots and applies settings.
// The app-theme synchronization status is Settings-only; widgets do not get even the status snapshot.
export const withheld = Object.freeze(['worker', 'modelSettings', 'dragMotion', 'gameLaunch', 'windowMode', 'windowBorders', 'gameAdapters', 'sounds', 'firewall', 'privacy', 'zram', 'soundFilters', 'soundProfiles', 'soundPath', 'ring', 'snippets', 'modes', 'pip', 'pointerShelf', 'steamDownloads', 'assistantToolRunner', 'resourceWatch', 'selfCheck', 'backup', 'lighting', 'greeterAppearance', 'desktopSetup', 'storeTemplates', 'studioCards', 'cloudSync', 'appThemeStatus']);
// Everything an external widget receives. `capabilities` is the per-instance facade
// (plugins/CapabilityFacade.qml), never the container's service.
export const externalServices = Object.freeze(['apiVersion', 'preview', 'safeMode', 'text', 'plural', 'audio', 'media',
  'toolWorkspace', 'capabilities']);

// Whether a widget sees `name`; `builtin` is true only for entries from the built-in registry.
export function exposed(name, builtin) {
  if (withheld.indexOf(name) >= 0) return false;
  if (externalServices.indexOf(name) >= 0) return true;
  return builtin === true && (forwarded.indexOf(name) >= 0 || forwardedFunctions.indexOf(name) >= 0
    || builtinOnly.indexOf(name) >= 0);
}
