import { widgetSlots } from './plugin-manifest.mjs';
import { repairPlacementSettings } from './pentads.mjs';
import { isHexColor, paletteSource, resolveTheme, savedAccentLimit } from './theme.mjs';
import { DEFAULT_ORGANIZER, parseOrganizer } from './organizer.mjs';
import { notificationStyles, parseNotificationArchive, stackStyles } from './notifications.mjs';
import { screenshotDefaults, parseScreenshotSettings } from './screenshot-settings.mjs';
import { parseEmojiPreferences, parseSpotlightOptions, spotlightOptionDefaults } from './spotlight-providers.mjs';
import { barToolsDefaults, parseBarTools } from './bar-tools.mjs';
import { parseBarTiles } from './bar-tiles.mjs';
import { edges as barEdges } from './bar-edge.mjs';
import { parseTrayHidden } from './tray.mjs';
import { wallpaperDefaults, parseWallpaper } from './wallpaper.mjs';
import { defaultQuickMenu, validateMenuLayout, supportsTemplate, builtinDefinitions } from './control-model.mjs';
import { barMenuModes } from './menu-prebuild.mjs';
import { modelsDefaults, parseModels } from './models.mjs';
import { isLanguageCode } from './i18n.mjs';
import { chatModelSource } from './chat.mjs';
import { dndModes, focusDefaults, isTime, validRules } from './notification-focus.mjs';
import { validImportant } from './important.mjs';
import { validMusicSources } from './music-sources.mjs';
import { validProfiles } from './display-layout.mjs';
import { parseSaved } from './layout-saved.mjs';
import { validOverrides as validInputOverrides, keptGestures } from './input-settings.mjs';
import { defaults as calendarDefaults, parseCalendars } from './calendars.mjs';
import { appearanceDefaults, appearances, isTime as isClockTime } from './appearance.mjs';
import { SCREEN_OFF_CHOICES as batteryScreenOffChoices } from './battery-care.mjs';
import { MODES as sessionRestoreModes } from './session-restore.mjs';
import { MODES as windowModes, DEFAULT_MODE as windowModeDefault, SETTINGS_WINDOW_MODES as settingsWindowModes, DEFAULT_SETTINGS_WINDOW as settingsWindowDefault } from './window-mode.mjs';
import { STYLES as windowBorderStyles, DEFAULT_STYLE as windowBordersDefault } from './window-borders.mjs';
import { SEND_METHODS as sendMethods, SEND_DEFAULT as sendDefault } from './center-panel.mjs';
import { FOCUS_CHOICES } from './focus-session.mjs';
import { gameDefaults, gameToggleKeys, validGameRules } from './game-mode.mjs';
import { careDefaults, validCareChoices } from './game-care.mjs';
import { GUIDE_CHOICES, LIGHTBAR_CHOICES, gamepadDefaults } from './gamepad.mjs';
import { defaults as hotkeyDefaults, parseHotkeys } from './hotkeys.mjs';
import { defaults as ringDefaults, parseRing } from './ring.mjs';
import { defaults as modeDefaults, parseModes, idleState as idleModeState, parseState as parseModeState } from './modes.mjs';
import { defaults as snippetDefaults, parseSnippets } from './snippets.mjs';
import { filterDefaults, parseSound } from './sound-filters.mjs';
import { replayDefaults, validateReplay } from './instant-replay.mjs';
import { fromBrand, template as marksTemplate, validMarks } from './video-marks.mjs';
import { graphicsDefaults, validateGraphics } from './game-graphics.mjs';
import { hubDefaults, validateHub } from './game-hub.mjs';
import { soundDefaults, validateSounds } from './sounds.mjs';
import { changesDefaults, parseChanges } from './change-journal.mjs';
import { casesDefaults, parseCases } from './assistant-cases.mjs';
import { threadsDefaults, parseThreads } from './assistant-threads.mjs';
import { validSeen } from './self-check.mjs';

export const slots = widgetSlots;
export function normalizeSlot(slot) { return slot === 'left' ? 'telemetry' : slot === 'right' ? 'tools' : slot; }
export const defaultWidgets = [
  // The left panel draws no widgets. These two stand nowhere and only keep settings there: the city
  // the island panel's forecast reads, and the chat tool's model.
  { instanceId: 'weather-main', moduleId: 'pentad.weather', slot: 'sidebar-left', enabled: true, settings: {
    city: '', country: '', region: '', latitude: 0, longitude: 0, timezone: '', units: 'celsius' } },
  { instanceId: 'chat-main', moduleId: 'pentad.chat', slot: 'sidebar-left', enabled: true, settings: {
    modelSource: 'registry', modelRole: 'chat', provider: 'api', baseUrl: '', model: '', credentialRef: 'pentad-chat-api', apiKeyEnv: '' } },
  // Things that last have a place of their own beside the clock, hidden while nothing runs, so the
  // island keeps music, recording and passing events.
  // The pinned tiles, the tray and the status icons were fixed parts of the bar; as widgets they can
  // move, take a frame or be taken off like the rest.
  { instanceId: 'pinned-tiles-main', moduleId: 'pentad.pinned-tiles', slot: 'system', enabled: true, settings: {} },
  { instanceId: 'tray-main', moduleId: 'pentad.tray', slot: 'system', enabled: true, settings: {} },
  { instanceId: 'status-main', moduleId: 'pentad.status', slot: 'system', enabled: true, settings: {} },
  { instanceId: 'focus-main', moduleId: 'pentad.focus', slot: 'system', enabled: true, settings: {} },
  { instanceId: 'work-main', moduleId: 'pentad.work', slot: 'system', enabled: true, settings: {} },
  { instanceId: 'clock-main', moduleId: 'pentad.clock', slot: 'system', enabled: true, settings: { defaultDurationSeconds: 1500 } },
  { instanceId: 'activity-main', moduleId: 'pentad.activity', slot: 'center', enabled: true, settings: { preferredId: '' } },
  // The full player on the panel that opens from the island; it can move to either menu.
  { instanceId: 'player-main', moduleId: 'pentad.player', slot: 'island-panel', enabled: true, settings: {} },
  { instanceId: 'telemetry-main', moduleId: 'pentad.telemetry', slot: 'telemetry', enabled: true, settings: {} },
  { instanceId: 'tools-main', moduleId: 'pentad.tools', slot: 'tools', enabled: true, settings: {} },
  // The application mixer lives in the bar's sound popup; this placement stays available but starts off.
  { instanceId: 'mixer-main', moduleId: 'pentad.audio-mixer', slot: 'sidebar-right', enabled: false, settings: {} },
  { instanceId: 'mixer-bar', moduleId: 'pentad.audio-mixer', slot: 'tools', enabled: false, settings: {} },
  { instanceId: 'shelf-main', moduleId: 'pentad.shelf', slot: 'tools', enabled: false, settings: {} },
];
export const defaults = {
  theme: { schemaVersion: 1, appearance: 'dark', accent: '#869677', fontFamily: 'Geist', blur: false, transparentWindows: true, windowTransparency: 0, reducedMotion: false, motionStyle: 'jelly', palette: 'own', ownAccent: '', savedAccents: [], notificationColors: {},
    lightFrom: appearanceDefaults.lightFrom, darkFrom: appearanceDefaults.darkFrom, appThemes: appearanceDefaults.appThemes },
  layout: { schemaVersion: 1, barHeight: 40, showActiveTitle: true, showWorkspaces: true, showSeconds: false, clockLayout: 'stacked', clockSize: 18, trayIcons: 'soft', widgets: defaultWidgets,
    controlCenter: defaultQuickMenu, audioPresentation: 'range-horizontal', barTools: barToolsDefaults, barTiles: [], trayHidden: [],
    clockFormat: '24h', clockDate: 'day-month', showBatteryPercent: false, showDeviceBattery: true, workspaceCount: 5, presets: [], barAutoHide: false, barTransparent: false, barEdge: 'top' },
  interface: { voiceTypingProvider: 'auto', language: 'auto', firstDayOfWeek: 'auto', levelOverlay: true, notificationTimeout: 7, notificationPopups: 3,
    stashWindow: 'overlay', barMenus: 'speed', notificationStyle: 'toast', notificationStack: 'deck', superKeyLogo: 'pentad', polkitAgent: true,
    notificationRules: {}, focusFullscreen: focusDefaults.focusFullscreen, focusScreenShare: focusDefaults.focusScreenShare,
    focusSchedule: focusDefaults.focusSchedule, focusFrom: focusDefaults.focusFrom, focusTo: focusDefaults.focusTo,
    focusSummary: focusDefaults.focusSummary, dndMode: focusDefaults.dndMode,
    batteryWarnings: true, batteryScreenOff: 'same', sessionRestore: 'ask', resourceWarnings: true, setupNotices: true,
    focusLength: 25, screenTime: true,
    gameMode: gameDefaults.gameMode, gamePlaySpace: gameDefaults.gamePlaySpace,
    gameHoldNotifications: gameDefaults.gameHoldNotifications, gameKeepAwake: gameDefaults.gameKeepAwake,
    gameNightLightOff: gameDefaults.gameNightLightOff, gamePerformance: gameDefaults.gamePerformance,
    gameGamemode: gameDefaults.gameGamemode, gameHideBar: gameDefaults.gameHideBar,
    gameAdaptiveSync: gameDefaults.gameAdaptiveSync, gameTearing: gameDefaults.gameTearing, gameRules: {},
    gameAwayQuiet: gameDefaults.gameAwayQuiet, gameAwayPause: gameDefaults.gameAwayPause,
    gameStayOn: gameDefaults.gameStayOn, gameHoldBackground: gameDefaults.gameHoldBackground,
    gameBackgroundShare: careDefaults.gameBackgroundShare,
    gamePlayTime: gameDefaults.gamePlayTime, gameBreakAfter: careDefaults.gameBreakAfter, gameLateAt: careDefaults.gameLateAt,
    replayBuffer: replayDefaults.replayBuffer, replayWhen: replayDefaults.replayWhen,
    replayLength: replayDefaults.replayLength, replayAudio: replayDefaults.replayAudio,
    replayMic: replayDefaults.replayMic, replayQuality: replayDefaults.replayQuality,
    replayFps: replayDefaults.replayFps, replayCodec: replayDefaults.replayCodec,
    replayAudioSource: replayDefaults.replayAudioSource, replayPerGame: replayDefaults.replayPerGame,
    replayFolderLimit: replayDefaults.replayFolderLimit, replayCopy: replayDefaults.replayCopy,
    replaySound: replayDefaults.replaySound, replayIndicator: replayDefaults.replayIndicator, replayBrand: replayDefaults.replayBrand,
    replayShoutMarks: replayDefaults.replayShoutMarks, replayMomentFrames: replayDefaults.replayMomentFrames, videoMarks: marksTemplate('stamp'),
    gameUpscale: graphicsDefaults.gameUpscale, gameUpscaleQuality: graphicsDefaults.gameUpscaleQuality,
    gameUpscaleSharpness: graphicsDefaults.gameUpscaleSharpness, gameFpsLimit: graphicsDefaults.gameFpsLimit,
    gameLowLatency: graphicsDefaults.gameLowLatency, gameLatestDlss: graphicsDefaults.gameLatestDlss, gameScreen: graphicsDefaults.gameScreen,
    gameFullscreen: graphicsDefaults.gameFullscreen, gameProfiles: {},
    gameCallsThrough: hubDefaults.gameCallsThrough, gameHighlights: hubDefaults.gameHighlights,
    gameSummary: hubDefaults.gameSummary,
    gameFrameStats: hubDefaults.gameFrameStats, gameDownloads: hubDefaults.gameDownloads, replayPrivacy: hubDefaults.replayPrivacy, gameHubShelf: hubDefaults.gameHubShelf, gameHubColour: hubDefaults.gameHubColour, gameHubCutouts: hubDefaults.gameHubCutouts, gameDiagnostics: hubDefaults.gameDiagnostics, gameSaveBackups: hubDefaults.gameSaveBackups, gameWeekCard: hubDefaults.gameWeekCard, gameFriends: hubDefaults.gameFriends,
    dragMotion: false, dragRing: true, gamepadShell: gamepadDefaults.gamepadShell, gamepadGuide: gamepadDefaults.gamepadGuide, gamepadRumble: gamepadDefaults.gamepadRumble, gamepadLightbar: gamepadDefaults.gamepadLightbar, gamepadLightbarColor: gamepadDefaults.gamepadLightbarColor, windowMode: windowModeDefault, settingsWindow: settingsWindowDefault, windowBorders: windowBordersDefault, sendFiles: sendDefault, idlePlayer: true, idleSpotify: true, idleYouTubeMusic: true,
    sounds: soundDefaults.sounds, soundVolume: soundDefaults.soundVolume, soundCapture: soundDefaults.soundCapture,
    soundRecording: soundDefaults.soundRecording, soundNotifications: soundDefaults.soundNotifications,
    soundVolumeKeys: soundDefaults.soundVolumeKeys, soundRatchet: soundDefaults.soundRatchet, soundDevices: soundDefaults.soundDevices, soundErrors: soundDefaults.soundErrors, assistantChat: true },
  spotlight: Object.assign({ emoji: { languages: 'auto' } }, spotlightOptionDefaults),
  organizer: DEFAULT_ORGANIZER,
  notifications: { schemaVersion: 1, dnd: false, records: [] },
  screenshots: screenshotDefaults,
  wallpaper: wallpaperDefaults,
  models: modelsDefaults,
  displays: { schemaVersion: 1, restore: true, profiles: {} },
  input: { schemaVersion: 1, overrides: {}, gestures: {} },
  calendars: calendarDefaults,
  hotkeys: hotkeyDefaults,
  ring: ringDefaults,
  snippets: snippetDefaults,
  modes: modeDefaults,
  'mode-state': idleModeState(),
  sound: filterDefaults,
  changes: changesDefaults,
  cases: casesDefaults,
  threads: threadsDefaults,
};
const object = (value) => value && typeof value === 'object' && !Array.isArray(value);
export function parseDocument(name, text) {
  try {
    const input = JSON.parse(text);
    if (!object(input)) throw new Error('Document must be an object');
    const value = Object.assign({}, defaults[name] || {}, input);
    if (name === 'screenshots') return { ok: true, value: parseScreenshotSettings(input) };
    if (name === 'hotkeys') return { ok: true, value: parseHotkeys(input) };
    if (name === 'ring') return { ok: true, value: parseRing(input) };
    if (name === 'modes') return { ok: true, value: parseModes(input) };
    if (name === 'mode-state') return { ok: true, value: parseModeState(input) };
    if (name === 'snippets') return { ok: true, value: parseSnippets(input) };
    if (name === 'sound') return { ok: true, value: parseSound(input) };
    if (name === 'wallpaper') return { ok: true, value: parseWallpaper(input) };
    if (name === 'models') return { ok: true, value: parseModels(input) };
    if (name === 'spotlight') return { ok: true, value: Object.assign({}, value, parseSpotlightOptions(input), { emoji: parseEmojiPreferences(text) }) };
    if (name === 'calendars') return { ok: true, value: parseCalendars(value) };
    if (name === 'input') {
      if (value.schemaVersion !== 1 || !validInputOverrides(value.overrides)) throw new Error('Invalid input settings');
      // `gestures` came later: a file without it is fine, and a gesture this version does not know is dropped.
      const gestures = keptGestures(value.gestures);
      return { ok: true, value: { schemaVersion: 1, overrides: value.overrides, gestures } };
    }
    if (name === 'displays') {
      if (value.schemaVersion !== 1 || typeof value.restore !== 'boolean' || !validProfiles(value.profiles))
        throw new Error('Invalid display profiles');
      return { ok: true, value: { schemaVersion: 1, restore: value.restore, profiles: value.profiles } };
    }
    if (name === 'theme') {
      if (value.schemaVersion !== 1 || value.blur !== false) throw new Error('Unsupported theme version or blur');
      if (!appearances.includes(value.appearance)) throw new Error('Invalid theme appearance');
      if (!isClockTime(value.lightFrom) || !isClockTime(value.darkFrom)) throw new Error('Invalid automatic appearance times');
      if (typeof value.transparentWindows !== 'boolean' || !Number.isInteger(value.windowTransparency)
          || value.windowTransparency < 0 || value.windowTransparency > 80) throw new Error('Invalid window transparency');
      // One slider now: 0 % is solid. An older document with the switch off keeps solid windows.
      if (value.transparentWindows === false) value.windowTransparency = 0;
      value.transparentWindows = true;
      if (typeof value.appThemes !== 'boolean') throw new Error('Invalid app theme switch');
      if (value.ownAccent !== '' && !isHexColor(value.ownAccent)) throw new Error('Invalid own accent');
      if (!Array.isArray(value.savedAccents) || value.savedAccents.length > savedAccentLimit || !value.savedAccents.every(isHexColor))
        throw new Error('Invalid saved colors');
      // "pentad" is the older name of the user's own colour.
      value.palette = paletteSource(value.palette);
      resolveTheme(Object.assign({}, value, { appearance: value.appearance === 'auto' ? 'dark' : value.appearance }));
    } else if (name === 'layout') {
      if (value.schemaVersion !== 1 || !Number.isInteger(value.barHeight) || value.barHeight < 28 || value.barHeight > 40)
        throw new Error('Invalid layout version or bar height');
      for (const key of ['showActiveTitle', 'showWorkspaces', 'showSeconds', 'showBatteryPercent', 'showDeviceBattery', 'barAutoHide', 'barTransparent'])
        if (typeof value[key] !== 'boolean') throw new Error('Invalid layout toggle');
      if (!barEdges.includes(value.barEdge)) throw new Error('Invalid bar edge');
      if (!['stacked', 'emphasis', 'inline'].includes(value.clockLayout)) throw new Error('Invalid clock layout');
      if (!Number.isInteger(value.clockSize) || value.clockSize < 14 || value.clockSize > 22) throw new Error('Invalid clock size');
      if (!['24h', '12h'].includes(value.clockFormat)) throw new Error('Invalid clock format');
      if (!['day-month', 'month-day', 'hidden'].includes(value.clockDate)) throw new Error('Invalid clock date');
      if (!['soft', 'color', 'monochrome'].includes(value.trayIcons)) throw new Error('Invalid tray icon mode');
      if (!Number.isInteger(value.workspaceCount) || value.workspaceCount < 1 || value.workspaceCount > 8)
        throw new Error('Invalid workspace count');
      const menu = validateMenuLayout(value.controlCenter);
      if (!menu.ok) throw new Error('Invalid control center: ' + menu.errors.join('; '));
      const quickIds = new Set(defaultQuickMenu.items.map(item => item.definitionId));
      const retiredIds = new Set(['tailscale']);
      if (menu.value.items.some(item => !quickIds.has(item.definitionId) && !retiredIds.has(item.definitionId)))
        throw new Error('Unsupported quick control');
      menu.value.items = menu.value.items.filter(item => !retiredIds.has(item.definitionId));
      value.controlCenter = menu.value;
      value.barTools = parseBarTools(input.barTools);
      value.barTiles = parseBarTiles(input.barTiles);
      value.trayHidden = parseTrayHidden(input.trayHidden);
      if (!supportsTemplate(builtinDefinitions['audio-output'], value.audioPresentation))
        throw new Error('Invalid audio presentation');
      value.presets = parseSaved(input.presets);
      if (!Array.isArray(value.widgets)) throw new Error('Invalid placements');
      const ids = new Set();
      value.widgets = value.widgets.map((placement) => {
        if (!object(placement) || typeof placement.instanceId !== 'string' || !placement.instanceId
          || ids.has(placement.instanceId) || typeof placement.moduleId !== 'string' || !placement.moduleId
          || !slots.includes(normalizeSlot(placement.slot)) || typeof placement.enabled !== 'boolean' || !object(placement.settings))
          throw new Error('Invalid or duplicate widget placement');
        ids.add(placement.instanceId);
        // A broken placement key (an empty _zones written by an older editor, say) is dropped so the
        // widget falls back to its slot, instead of the whole layout failing to load.
        let settings = repairPlacementSettings(placement.settings).settings;
        if (placement.moduleId === 'pentad.weather' && Object.prototype.hasOwnProperty.call(settings, 'location')) {
          const oldLocation = object(settings.location) ? settings.location : {};
          settings = {
            city: typeof oldLocation.name === 'string' ? oldLocation.name : '',
            country: typeof oldLocation.country === 'string' ? oldLocation.country : '',
            region: typeof oldLocation.region === 'string' ? oldLocation.region : '',
            latitude: Number.isFinite(oldLocation.latitude) ? oldLocation.latitude : 0,
            longitude: Number.isFinite(oldLocation.longitude) ? oldLocation.longitude : 0,
            timezone: typeof oldLocation.timezone === 'string' ? oldLocation.timezone : '',
            units: settings.units === 'fahrenheit' ? 'fahrenheit' : 'celsius',
          };
        }
        // Chat placements from before model sources keep their own endpoint when they name one;
        // the rest use the model registry. Only a missing modelSource is filled in, legacy keys stay.
        if (placement.moduleId === 'pentad.chat' && !Object.prototype.hasOwnProperty.call(settings, 'modelSource'))
          settings.modelSource = chatModelSource(settings);
        return Object.assign({}, placement, { slot: normalizeSlot(placement.slot), settings });
      });
      if (Object.prototype.hasOwnProperty.call(input, 'widgets')) {
        for (const placement of defaultWidgets.filter(widget => widget.moduleId === 'pentad.audio-mixer')) {
          if (!ids.has(placement.instanceId) && !value.widgets.some(widget =>
            widget.moduleId === placement.moduleId && widget.slot === placement.slot)) {
            value.widgets.push(Object.assign({}, placement, { enabled: false, settings: {} }));
            ids.add(placement.instanceId);
          }
        }
        // The island panel drew the player itself before it became a widget: layouts saved before
        // then get it back on the panel, unless they already place a player somewhere.
        if (!ids.has('player-main') && !value.widgets.some(widget => widget.moduleId === 'pentad.player')) {
          value.widgets.push(Object.assign({}, defaultWidgets.find(widget => widget.moduleId === 'pentad.player'), { settings: {} }));
          ids.add('player-main');
        }
        // Focus and work moved off the island into widgets of their own: layouts saved before then get
        // them in front of the clock, unless they already place them.
        for (const moduleId of ['pentad.focus', 'pentad.work']) {
          const placement = defaultWidgets.find(widget => widget.moduleId === moduleId);
          if (ids.has(placement.instanceId) || value.widgets.some(widget => widget.moduleId === moduleId)) continue;
          const clock = value.widgets.findIndex(widget => widget.moduleId === 'pentad.clock' && widget.slot === 'system');
          const added = Object.assign({}, placement, { settings: {} });
          if (clock >= 0) value.widgets.splice(clock, 0, added); else value.widgets.push(added);
          ids.add(placement.instanceId);
        }
        // The pinned tiles, the tray and the status icons became widgets: layouts saved before then get
        // them where they stood, in front of the right section's widgets, unless they already place them.
        const barParts = ['pentad.pinned-tiles', 'pentad.tray', 'pentad.status'];
        const missing = barParts.filter(moduleId => !value.widgets.some(widget => widget.moduleId === moduleId));
        if (missing.length) {
          const first = value.widgets.findIndex(widget => widget.slot === 'system');
          const added = missing.map(moduleId => Object.assign({}, defaultWidgets.find(widget => widget.moduleId === moduleId), { settings: {} }))
            .filter(placement => !ids.has(placement.instanceId));
          value.widgets.splice(first >= 0 ? first : value.widgets.length, 0, ...added);
          for (const placement of added) ids.add(placement.instanceId);
        }
      }
    } else if (name === 'interface') {
      if (!['auto', 'off', 'handy', 'voxtype'].includes(value.voiceTypingProvider)) throw new Error('Invalid voice typing provider');
      if (value.language !== 'auto' && !isLanguageCode(value.language)) throw new Error('Invalid language');
      if (!['auto', 'monday', 'sunday', 'saturday'].includes(value.firstDayOfWeek)) throw new Error('Invalid first day of week');
      if (typeof value.levelOverlay !== 'boolean') throw new Error('Invalid level overlay toggle');
      validateSounds(value);
      if (!Number.isInteger(value.notificationTimeout) || value.notificationTimeout < 2 || value.notificationTimeout > 30)
        throw new Error('Invalid notification timeout');
      if (!Number.isInteger(value.notificationPopups) || value.notificationPopups < 1 || value.notificationPopups > 5)
        throw new Error('Invalid notification popup count');
      if (!notificationStyles.includes(value.notificationStyle)) throw new Error('Invalid notification style');
      if (!stackStyles.includes(value.notificationStack)) throw new Error('Invalid notification stack');
      if (!['overlay', 'window'].includes(value.stashWindow)) throw new Error('Invalid stash window mode');
      if (!barMenuModes.includes(value.barMenus)) throw new Error('Invalid bar menu mode');
      // How the cheatsheet and the submap hint draw the Super key: a logo, or the word "Super".
      if (!['pentad', 'tux', 'text'].includes(value.superKeyLogo)) throw new Error('Invalid Super key symbol');
      if (typeof value.polkitAgent !== 'boolean') throw new Error('Invalid polkit agent toggle');
      if (value.welcomed !== undefined && typeof value.welcomed !== 'boolean') throw new Error('Invalid welcome flag');
      if (!validRules(value.notificationRules)) throw new Error('Invalid notification rules');
      if (!validImportant(value.importantNotifications)) throw new Error('Invalid important notification rules');
      for (const key of ['focusFullscreen', 'focusScreenShare', 'focusSchedule', 'focusSummary'])
        if (typeof value[key] !== 'boolean') throw new Error(`Invalid ${key}`);
      if (!isTime(value.focusFrom) || !isTime(value.focusTo)) throw new Error('Invalid Do not disturb schedule');
      if (!dndModes.includes(value.dndMode)) throw new Error('Invalid Do not disturb mode');
      if (typeof value.batteryWarnings !== 'boolean') throw new Error('Invalid battery warnings toggle');
      if (typeof value.resourceWarnings !== 'boolean') throw new Error('Invalid resource warnings toggle');
      if (typeof value.setupNotices !== 'boolean') throw new Error('Invalid setup notifications toggle');
      // The problems the self-check already told about (logic/self-check.mjs); absent until the first one.
      if (value.setupSeen !== undefined && !validSeen(value.setupSeen)) throw new Error('Invalid list of setup notices');
      if (!batteryScreenOffChoices.includes(value.batteryScreenOff)) throw new Error('Invalid battery screen-off delay');
      if (!sessionRestoreModes.includes(value.sessionRestore)) throw new Error('Invalid session restore mode');
      if (!FOCUS_CHOICES.includes(value.focusLength)) throw new Error('Invalid focus session length');
      if (typeof value.screenTime !== 'boolean') throw new Error('Invalid screen time toggle');
      for (const key of gameToggleKeys)
        if (typeof value[key] !== 'boolean') throw new Error(`Invalid ${key}`);
      if (!validGameRules(value.gameRules)) throw new Error('Invalid game rules');
      if (!validCareChoices(value)) throw new Error('Invalid play time reminders or background share');
      validateReplay(value);
      // The marks on vertical videos; a document from before they could be moved keeps its look.
      if (input.videoMarks === undefined) value.videoMarks = fromBrand(value.replayBrand);
      if (!validMarks(value.videoMarks)) throw new Error('Invalid marks on vertical videos');
      validateGraphics(value);
      validateHub(value);
      if (typeof value.dragRing !== 'boolean') throw new Error('Invalid drag Ring toggle');
      if (typeof value.dragMotion !== 'boolean') throw new Error('Invalid drag motion toggle');
      if (typeof value.gamepadShell !== 'boolean') throw new Error('Invalid gamepad toggle');
      if (!GUIDE_CHOICES.includes(value.gamepadGuide)) throw new Error('Invalid guide button owner');
      if (typeof value.gamepadRumble !== 'boolean') throw new Error('Invalid gamepad rumble toggle');
      if (!LIGHTBAR_CHOICES.includes(value.gamepadLightbar)) throw new Error('Invalid light bar choice');
      if (!isHexColor(value.gamepadLightbarColor)) throw new Error('Invalid light bar color');
      if (!windowModes.includes(value.windowMode)) throw new Error('Invalid window mode');
      if (!settingsWindowModes.includes(value.settingsWindow)) throw new Error('Invalid settings window mode');
      if (!windowBorderStyles.includes(value.windowBorders)) throw new Error('Invalid window borders');
      if (!sendMethods.includes(value.sendFiles)) throw new Error('Invalid send method');
      if (typeof value.assistantChat !== 'boolean') throw new Error('Invalid assistantChat');
      for (const key of ['idlePlayer', 'idleSpotify', 'idleYouTubeMusic'])
        if (typeof value[key] !== 'boolean') throw new Error(`Invalid ${key}`);
      // Optional: the idle player's sources; without it the two switches above decide.
      if (value.musicSources !== undefined && !validMusicSources(value.musicSources)) throw new Error('Invalid music sources');
    } else if (name === 'organizer') return { ok: true, value: parseOrganizer(input) };
    else if (name === 'changes') return { ok: true, value: parseChanges(input) };
    else if (name === 'cases') return { ok: true, value: parseCases(input) };
    else if (name === 'threads') return { ok: true, value: parseThreads(input) };
    else if (name === 'notifications') {
      const archive = parseNotificationArchive(input);
      if (!archive) throw new Error('Invalid notification archive');
      return { ok: true, value: archive };
    }
    return { ok: true, value };
  } catch (error) { return { ok: false, reason: 'invalid', message: error.message }; }
}
