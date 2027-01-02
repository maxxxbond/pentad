import { barTools, colorFormats, deeplTargets, magnifierZooms, searchEngines } from './bar-tools.mjs';
import { supportedEmojiLanguages, webSearchEngines } from './spotlight-providers.mjs';

// Display names for the emoji annotation languages Spotlight can load.
const emojiLanguageNames = Object.freeze({
  bn: 'Bengali', da: 'Danish', de: 'German', en: 'English',
  'en-gb': 'English (UK)', es: 'Spanish', 'es-mx': 'Spanish (Mexico)',
  et: 'Estonian', fi: 'Finnish', fr: 'French', hi: 'Hindi',
  hu: 'Hungarian', it: 'Italian', ja: 'Japanese', ko: 'Korean',
  lt: 'Lithuanian', ms: 'Malay', nb: 'Norwegian Bokmål',
  nl: 'Dutch', pl: 'Polish', pt: 'Portuguese', ru: 'Russian',
  sv: 'Swedish', th: 'Thai', uk: 'Ukrainian', vi: 'Vietnamese',
  zh: 'Chinese', 'zh-hant': 'Chinese (Traditional)',
});
export const emojiLanguageChoices = Object.freeze(supportedEmojiLanguages.map(code => {
  return Object.freeze({ value: code, label: emojiLanguageNames[code] || code });
}));

export const groupCaptions = Object.freeze({
  personalization: 'Personalization',
  devices: 'Devices',
  shell: 'Shell',
  behavior: 'Behavior',
  system: 'System',
});

const opt = (value, label) => ({ value, label });
// An option that says what picking it gives and what it takes.
const costly = (value, label, cost) => ({ value, label, cost });
// An option shown as a small picture (SettingsPictureArt.qml draws `art`).
const pictured = (value, label, art) => ({ value, label, art });
// An option on a segmented control with an icon before its label (a path under assets/icons) ...
const iconed = (value, label, icon) => ({ value, label, icon });
// ... or with the icon alone; the label then names it on hover, and the row's help says what each means.
const pictogram = (value, label, icon) => ({ value, label, icon, iconOnly: true });
const toggle = (key, document, path, label, def, extra = {}) =>
  Object.assign({ key, kind: 'boolean', control: 'toggle', document, path, label, default: def }, extra);

export const pages = [
  {
    // Wallpaper and appearance on one page: the image, the colours it gives or takes, and the type
    // and motion they are shown with belong together. The old Wallpaper page id opens it
    // (services/SettingsController.qml pageAliases).
    id: 'appearance', group: 'personalization', icon: 'tabler/palette-symbolic.svg', label: 'Appearance',
    summary: 'The picture behind your windows, the colors of the shell, its type and motion',
    hero: 'desktop',
    keywords: ['theme', 'dark', 'light', 'automatic', 'night', 'schedule', 'gtk', 'qt', 'apps', 'accent', 'font', 'motion',
      'colors', 'palette', 'wallpaper', 'wallpaper & appearance', 'material', 'background', 'desktop', 'image', 'picture', 'random', 'tint', 'screen', 'monitor'],
    sections: [
      { id: 'gallery', label: 'Wallpaper', items: [
        { key: 'wallpaperPath', kind: 'text', control: 'wallpapers', document: 'wallpaper', path: 'path', default: '',
          label: 'Wallpaper' },
      ] },
      { id: 'display', label: 'Wallpaper settings', items: [
        { key: 'wallpaperFill', kind: 'select', control: 'segmented', document: 'wallpaper', path: 'fill', default: 'crop',
          label: 'Fit to screen',
          options: [pictogram('crop', 'Fill', 'pentad/wallpaper-fill-symbolic.svg'), pictogram('fit', 'Fit', 'pentad/wallpaper-fit-symbolic.svg'),
            pictogram('stretch', 'Stretch', 'pentad/wallpaper-stretch-symbolic.svg'), pictogram('center', 'Center', 'pentad/wallpaper-center-symbolic.svg')],
          help: 'Fill: covers the screen and crops what does not fit. Fit: shows the whole image, with bars where it does not reach. Stretch: covers the screen and changes the proportions. Center: the image at its own size in the middle.' },
        { key: 'wallpaperTransition', kind: 'select', control: 'dropdown', demo: 'transition', document: 'wallpaper', path: 'transition', default: 'fade',
          label: 'Transition effect', keywords: ['wallpaper change'],
          options: [opt('fade', 'Fade'), opt('wipe', 'Wipe'), opt('disc', 'Disc'),
            opt('pixelate', 'Pixelate'), opt('iris', 'Iris'), opt('random', 'Random'),
            opt('none', 'Instant')],
          help: 'How a new image replaces the old one. The picture beside the list plays it; press it to see it again.' },
        { key: 'wallpaperRotate', kind: 'select', control: 'dropdown', document: 'wallpaper', path: 'rotate', default: 'off',
          label: 'Change wallpaper every', keywords: ['change by itself'],
          options: [opt('off', 'Off'), opt('15m', '15 min'), opt('30m', '30 min'),
            opt('1h', '1 h'), opt('3h', '3 h'), opt('1d', 'Daily')],
          help: 'After the chosen time the wallpaper changes itself to a random image from the folder. Needs at least two images.' },
        { key: 'wallpaperFolder', kind: 'text', control: 'text', rare: true, document: 'wallpaper', path: 'directory', default: '~/Pictures/Wallpapers',
          label: 'Wallpaper folder',
          help: 'The gallery, random and next wallpaper take pictures from here, and also videos and GIFs, which play muted. A video pauses under a fullscreen window and during a game.' },
      ] },
      { id: 'colors', label: 'Interface palette', items: [
        { key: 'themePalette', kind: 'select', control: 'segmented', document: 'theme', path: 'palette', default: 'own',
          label: 'Palette source', keywords: ['colors from'],
          options: [iconed('wallpaper', 'Wallpaper', 'material/tools/image-symbolic.svg'),
            iconed('own', 'Your color', 'material/screenshot/palette-symbolic.svg')],
          help: 'Wallpaper: the background, panels, text and accent grow from a color of the current image and follow it when it changes; the image itself stays as it is. Your color: everything grows from the color you pick, and the Pentad color gives the built-in neutral palette. Every color keeps the contrast the built-in palette has; when a color cannot give that, Pentad keeps its own colors.' },
        { key: 'accent', kind: 'color', control: 'color', presetsFrom: 'saved-accents', document: 'theme', path: 'accent', default: '#869677',
          label: 'Custom color',
          help: 'The Pentad color comes first. A color you pick with the rainbow disc or type in is kept in the row for next time.',
          visibleWhen: { key: 'themePalette', equals: 'own' } },
        { key: 'wallpaperAccent', kind: 'color', control: 'swatches', document: 'theme', path: 'accent', default: '#869677',
          label: 'Base color from wallpaper', keywords: ['lead color'],
          help: 'Colors found in the current wallpaper, adjusted for contrast with the theme. The whole palette grows from the one you pick. Neutral images give none. The first color with the back mark is your own color.',
          visibleWhen: { key: 'themePalette', equals: 'wallpaper' } },
        { key: 'wallpaperTint', kind: 'select', control: 'segmented', document: 'wallpaper', path: 'tint', default: 'none',
          label: 'Wallpaper tint', keywords: ['wallpaper colors'],
          options: [opt('none', 'Original'), opt('theme', 'Tinted'), opt('dots', 'Dot matrix')],
          help: 'Tinted follows your interface color, including moving wallpapers. In software mode it uses a tinted still (ImageMagick or Python Pillow). Dot matrix uses a still of the image, video or GIF, drawn as dots in theme colors; it needs ImageMagick.',
          visibleWhen: { key: 'themePalette', equals: 'own' } },
      ] },
      { id: 'theme', label: 'Theme', items: [
        // Shown in the page header's corner (`corner`), not as a row.
        { key: 'appearance', kind: 'select', control: 'segmented', corner: true, document: 'theme', path: 'appearance', default: 'dark',
          label: 'Theme', keywords: ['mode', 'dark', 'light', 'automatic', 'night'],
          options: [pictogram('light', 'Light', 'material/controls/light-mode-symbolic.svg'),
            pictogram('dark', 'Dark', 'material/controls/dark-mode-symbolic.svg'),
            pictogram('auto', 'Automatic', 'material/controls/contrast-symbolic.svg')],
          help: 'Sun: always light. Moon: always dark. Half circle: light during the day and dark in the evening, at the times you set.' },
        { key: 'lightFrom', kind: 'text', control: 'text', document: 'theme', path: 'lightFrom', default: '07:00',
          label: 'Light theme starts', keywords: ['light from'], bandTo: 'darkFrom', bandLabel: 'Light during', bandHelp: 'Drag either end, or focus it and use the arrow keys. The rest of the day is dark.', help: 'Local time, 24-hour, for example 07:00.', visibleWhen: { key: 'appearance', equals: 'auto' } },
        { key: 'darkFrom', kind: 'text', control: 'text', document: 'theme', path: 'darkFrom', default: '19:00',
          label: 'Dark theme starts', keywords: ['dark from'], help: 'Local time, 24-hour, for example 19:00.', visibleWhen: { key: 'appearance', equals: 'auto' } },
        toggle('appThemes', 'theme', 'appThemes', 'Apply theme to apps', true,
          { keywords: ['apps too'], help: 'Requests light or dark for apps that follow the system preference. Switches GTK 3 between installed light and dark variants, and gives kitty, fish, btop, lazygit and yazi the Pentad colors. Apps with their own themes keep those choices.' }),
      ] },
      { id: 'transparency', label: 'Windows and menus', items: [
        toggle('transparentWindows', 'theme', 'transparentWindows', 'Translucent windows', false, {
          keywords: ['transparency', 'opacity', 'menus', 'background'],
          help: 'Show what is behind Pentad windows and menus. Text and icons stay solid.' }),
        { key: 'windowTransparency', kind: 'integer', control: 'slider', document: 'theme', path: 'windowTransparency',
          min: 0, max: 80, step: 1, unit: '%', default: 40, label: 'Background transparency' },
      ] },
      { id: 'motion', label: 'Font & motion', items: [
        { key: 'fontFamily', kind: 'text', control: 'font', document: 'theme', path: 'fontFamily', default: 'Geist',
          label: 'Font family',
          help: 'Any installed font; the list previews each one in its own face.' },
        // One choice for two settings: "None" is reducedMotion, the others the motion style.
        { key: 'motion', kind: 'select', control: 'segmented', document: 'theme', path: 'motionStyle', default: 'jelly',
          combined: 'reducedMotion', combinedValue: 'none',
          label: 'Panel motion', keywords: ['reduce motion', 'reduced motion', 'animation', 'jelly', 'smooth'],
          options: [pictogram('jelly', 'Jelly', 'pentad/motion-jelly-symbolic.svg'), pictogram('smooth', 'Smooth', 'pentad/motion-smooth-symbolic.svg'),
            pictogram('none', 'Reduce motion', 'pentad/motion-none-symbolic.svg')],
          help: 'Wave: panels come out of the bar soft and spring back when they land. Line: they glide into place without a bounce. Dash: most shell transitions are turned off. The preview plays the motion.' },
      ] },
    ],
  },
  {
    id: 'language', group: 'personalization', icon: 'tabler/scale-symbolic.svg', label: 'Language & formats',
    summary: 'The language of the shell and how dates and times are written',
    keywords: ['language', 'locale', 'translation', 'english', 'week', 'calendar', 'region', 'format', 'clock', '12-hour', '24-hour'],
    sections: [
      { id: 'interface', half: true, label: 'Interface', items: [
        // A picker with a filter (SettingsLanguageField), so the list holds any number of catalogs.
        { key: 'language', kind: 'select', control: 'language', document: 'interface', path: 'language', default: 'auto',
          label: 'Interface language',
          // The languages with a catalog in quickshell/catalogs or the user's folder are added after these two.
          options: [opt('auto', 'Auto'), opt('en', 'English')], optionsFrom: 'interface-languages',
          help: 'Auto follows the system language when Pentad has a translation for it, and shows English otherwise. Emoji languages are set in Spotlight.' },
        { key: 'helpTranslate', kind: 'text', control: 'link', action: 'translations.help', label: 'Help translate',
          icon: 'material/translate-symbolic.svg', keywords: ['translate', 'translation', 'catalog', 'contribute'],
          help: 'Add your language or fix a word. A partial translation is welcome.' },
      ] },
      { id: 'formats', half: true, label: 'Formats', items: [
        { key: 'clockFormat', kind: 'select', control: 'segmented', document: 'layout', path: 'clockFormat', default: '24h',
          label: 'Time format', keywords: ['clock', '12-hour', '24-hour', 'am', 'pm'],
          options: [opt('24h', '24-hour'), opt('12h', '12-hour')],
          help: 'Time format examples: 13:30 or 1:30 PM.' },
        { key: 'firstDayOfWeek', kind: 'select', control: 'dropdown', document: 'interface', path: 'firstDayOfWeek', default: 'auto',
          label: 'First day of week',
          options: [opt('auto', 'System default'), opt('monday', 'Monday'),
            opt('sunday', 'Sunday'), opt('saturday', 'Saturday')],
          help: 'For the calendar in the panel. System default takes the day from your regional settings.' },
        { key: 'openDateTime', kind: 'text', control: 'link', action: 'settings.datetime',
          label: 'Date & time settings', icon: 'material/tools/schedule-symbolic.svg' },
      ] },
    ],
  },
  {
    id: 'modes', group: 'personalization', icon: 'material/activity/target-symbolic.svg', label: 'Desktop modes',
    summary: 'Your desktop for work, play and study',
    keywords: ['mode', 'work', 'play', 'study', 'wallpaper', 'layout', 'apps', 'restore'],
    sections: [{ id: 'modes-list', label: 'Modes', items: [
      { key: 'modesPanel', kind: 'text', control: 'panel', panel: 'modes', label: 'Modes' },
    ] }],
  },
  {
    id: 'network', group: 'devices', icon: 'tabler/wifi-symbolic.svg', label: 'Network',
    summary: 'Wi-Fi, cable, phone and VPN connections, and the firewall',
    keywords: ['network', 'wifi', 'wi-fi', 'wireless', 'internet', 'password', 'ethernet', 'lan', 'cable', 'wired', 'usb', 'tethering', 'modem', 'mobile', 'lte', '5g', 'apn', 'hotspot', 'vpn', 'wireguard', 'openvpn', 'dns', 'ip', 'dhcp', 'mac', 'metered', 'hidden', 'send', 'share', 'kde connect', 'localsend', 'phone', 'firewall', 'firewalld', 'port', 'ports', 'incoming'],
    tabs: [{ id: 'connections', label: 'Connections' }, { id: 'sharing', label: 'Sharing' },
      { id: 'security', label: 'VPN & firewall' }],
    sections: [
      { id: 'status', label: 'Status', items: [
        { key: 'networkOverview', kind: 'text', control: 'panel', panel: 'network-overview', label: 'Network status' },
      ] },
      { tab: 'connections', id: 'wifi', label: 'Wi-Fi', items: [
        { key: 'wifiPanel', kind: 'text', control: 'panel', panel: 'wifi', label: 'Wi-Fi networks' },
      ] },
      { tab: 'connections', id: 'known', label: 'Saved networks', items: [
        { key: 'knownWifi', kind: 'text', control: 'panel', panel: 'network-known-wifi',
          label: 'Saved networks', keywords: ['Saved Wi-Fi networks', 'Known networks'] },
      ] },
      { tab: 'connections', id: 'ethernet', label: 'Ethernet', items: [
        { key: 'wiredPanel', kind: 'text', control: 'panel', panel: 'network-wired', label: 'Wired network' },
      ] },
      { tab: 'connections', id: 'tethering', label: 'Phone & mobile broadband', items: [
        { key: 'tetheringPanel', kind: 'text', control: 'panel', panel: 'network-tethering',
          label: 'USB, Bluetooth and mobile modem' },
      ] },
      { tab: 'sharing', id: 'hotspot', label: 'Hotspot', items: [
        { key: 'hotspotPanel', kind: 'text', control: 'panel', panel: 'network-hotspot',
          label: 'Internet sharing' },
      ] },
      { tab: 'sharing', id: 'sending', label: 'File sharing', items: [
        { key: 'sendFiles', kind: 'select', control: 'dropdown', document: 'interface', path: 'sendFiles', default: 'auto',
          label: 'Send files with',
          options: [opt('auto', 'Automatic'), opt('kdeconnect', 'KDE Connect'), opt('localsend', 'LocalSend'), opt('ask', 'Ask each time')],
          help: 'Files dropped on the send card in the island\'s panel go this way. Automatic sends to a paired phone in reach through KDE Connect, else opens LocalSend.' },
      ] },
      { tab: 'security', id: 'vpn', label: 'VPN', items: [
        { key: 'vpnPanel', kind: 'text', control: 'panel', panel: 'network-vpn', label: 'VPN connections' },
      ] },
      { tab: 'security', id: 'firewall', label: 'Firewall', items: [
        { key: 'firewallPanel', kind: 'text', control: 'panel', panel: 'firewall', label: 'Firewall' },
      ] },
      { tab: 'security', id: 'apps', label: 'App routing', items: [
        { key: 'appRoutes', kind: 'text', control: 'panel', panel: 'network-apps', label: 'Network routes by app', keywords: ['application routes'] },
      ] },
    ],
  },
  {
    id: 'bluetooth', group: 'devices', icon: 'material/bluetooth-symbolic.svg', label: 'Bluetooth',
    summary: 'Headphones, mice, keyboards and phones',
    keywords: ['bluetooth', 'pair', 'headphones', 'mouse', 'keyboard', 'speaker', 'devices'],
    sections: [
      { id: 'adapter', label: 'Bluetooth adapter', items: [
        { key: 'bluetoothPanel', kind: 'text', control: 'panel', panel: 'bluetooth', label: 'Bluetooth adapter' },
      ] },
      { id: 'paired', label: 'Paired devices', items: [
        { key: 'bluetoothDevices', kind: 'text', control: 'panel', panel: 'bluetooth-devices',
          label: 'Paired devices' },
      ] },
      { id: 'nearby', label: 'Nearby devices',
        help: 'Searching runs while this page is open. Devices that ask for a PIN cannot be paired from here yet.',
        items: [
        { key: 'bluetoothNearby', kind: 'text', control: 'panel', panel: 'bluetooth-nearby',
          label: 'Found devices' },
      ] },
    ],
  },
  {
    id: 'displays', group: 'devices', icon: 'fluent/fluent-desktop-symbolic.svg', label: 'Displays',
    summary: 'Arrangement, resolution and refresh rate',
    keywords: ['display', 'displays', 'monitor', 'screen', 'resolution', 'refresh rate', 'hz', 'scale', 'scaling', 'hidpi',
      'rotate', 'rotation', 'portrait', 'arrange', 'arrangement', 'position', 'vrr', 'adaptive sync', 'freesync', 'g-sync'],
    sections: [
      { id: 'arrangement', label: 'Arrangement',
        help: 'Drag a display to place it. Changes apply when you press Apply, and come back on their own unless you keep them.',
        items: [
        { key: 'displaysPanel', kind: 'text', control: 'panel', panel: 'displays', label: 'Displays' },
      ] },
      { id: 'profiles', label: 'Remembered displays', items: [
        toggle('displayRestore', 'displays', 'restore', 'Restore layouts on reconnect', true,
          { keywords: ['restore saved layouts'], help: 'A kept layout is saved for the displays that were connected. Connecting the same displays again brings it back. Your Hyprland configuration is not changed.' }),
      ] },
    ],
  },
  {
    id: 'input', group: 'devices', icon: 'tabler/keyboard-symbolic.svg', label: 'Input',
    summary: 'Keyboard layouts, mouse, touchpad, gamepad and dictation',
    tabs: [{ id: 'devices', label: 'Devices' }, { id: 'voice', label: 'Dictation' }],
    keywords: ['gamepad', 'controller', 'joystick', 'keyboard', 'layout', 'language', 'switch', 'repeat', 'mouse', 'pointer', 'speed', 'sensitivity',
      'acceleration', 'scroll', 'natural', 'touchpad', 'tap', 'left-handed', 'num lock', 'gesture', 'gestures', 'swipe', 'three fingers'],
    sections: [
      { tab: 'devices', id: 'keyboard', label: 'Keyboard layouts', items: [
        { key: 'inputKeyboard', kind: 'text', control: 'panel', panel: 'input-keyboard', label: 'Keyboard layouts' },
      ] },
      { tab: 'devices', id: 'typing', label: 'Typing', items: [
        { key: 'inputTyping', kind: 'text', control: 'panel', panel: 'input-typing', label: 'Typing' },
        { key: 'typingSnippets', kind: 'text', control: 'link', action: 'settings.snippets',
          label: 'Open text snippets', icon: 'material/tools/text-snippet-symbolic.svg' },
      ] },
      { tab: 'devices', id: 'mouse', label: 'Mouse', items: [
        { key: 'inputMouse', kind: 'text', control: 'panel', panel: 'input-mouse', label: 'Mouse' },
      ] },
      { tab: 'devices', id: 'touchpad', label: 'Touchpad', items: [
        { key: 'inputTouchpad', kind: 'text', control: 'panel', panel: 'input-touchpad', label: 'Touchpad' },
      ] },
      { tab: 'devices', id: 'gamepad', label: 'Gamepad', items: [
        toggle('gamepadShell', 'interface', 'gamepadShell', 'Control the shell with a gamepad', true, {
          keywords: ['gamepad', 'controller', 'joystick', 'xbox', 'dualsense', 'playstation', 'big picture', 'couch', 'tv'],
          help: 'The guide button, or View and Menu held together, opens the game hub: what runs now, your games, replays and stats. Over a game, View and Menu open it. LB and RB move between tabs and surfaces, A opens, B goes back. A game or a fullscreen window keeps every other button.' }),
        { key: 'gamepadGuide', rare: true, kind: 'select', control: 'segmented', document: 'interface', path: 'gamepadGuide', default: 'pentad',
          label: 'Guide button action', keywords: ['guide', 'xbox button', 'ps button', 'home', 'steam', 'big picture', 'hub', 'guide button'],
          visibleWhen: { key: 'gamepadShell', equals: true },
          options: [opt('pentad', 'Pentad'), opt('steam', 'Steam')],
          help: 'Pentad: a press opens the game hub, holding it opens Steam Big Picture. Turn off "Guide button focuses Steam" in Steam → Settings → Controller, or both open. Steam: the button stays Steam\'s, and View and Menu open the hub.' },
        { key: 'gamepadStatus', kind: 'text', control: 'panel', panel: 'gamepad', label: 'Connected gamepads',
          keywords: ['battery', 'bluetooth', 'usb', 'dualsense', 'xbox', 'switch'],
          visibleWhen: { key: 'gamepadShell', equals: true } },
        toggle('gamepadRumble', 'interface', 'gamepadRumble', 'Vibrate on shell actions', true, { rare: true,
          keywords: ['rumble', 'vibration', 'haptic', 'feedback', 'force feedback'],
          visibleWhen: { key: 'gamepadShell', equals: true },
          help: 'A short rumble when the game hub opens and when its tab changes. Games keep their own vibration.' }),
        { key: 'gamepadLightbar', rare: true, kind: 'select', control: 'segmented', document: 'interface', path: 'gamepadLightbar', default: 'accent',
          label: 'DualSense light bar', keywords: ['light bar', 'lightbar', 'led', 'color', 'dualsense', 'playstation', 'accent'],
          visibleWhen: { key: 'gamepadShell', equals: true },
          options: [opt('accent', 'Accent color'), opt('custom', 'Own color'), opt('off', 'Off'), opt('keep', 'Leave as is')],
          help: 'The light bar of a DualSense glows in the accent color at full strength, in a color of your own, stays dark, or keeps what the system or a game set.' },
        { key: 'gamepadLightbarColor', rare: true, kind: 'color', control: 'color', swatches: 'vivid', document: 'interface', path: 'gamepadLightbarColor',
          default: '#0A84FF', label: 'Light bar color', keywords: ['light bar', 'lightbar', 'led', 'color', 'dualsense'],
          visibleWhen: { key: 'gamepadLightbar', equals: 'custom' } },
        { key: 'openGameHub', kind: 'text', control: 'link', action: 'settings.games',
          label: 'Open Game hub', icon: 'material/activity/sports-esports-symbolic.svg' },
      ] },
      { tab: 'voice', id: 'voice', untitled: true, label: 'Dictation', items: [
        { key: 'inputVoice', kind: 'text', control: 'panel', panel: 'voice-typing', label: 'Dictation',
          keywords: ['Handy', 'Voxtype', 'dictation', 'speech to text', 'microphone', 'chat', 'voice typing'] },
      ] },
    ],
  },
  {
    id: 'sound', group: 'devices', icon: 'tabler/volume-symbolic.svg', label: 'Sound',
    summary: 'Speakers, microphone and how loud each app plays',
    hero: 'sound',
    keywords: ['sound', 'audio', 'volume', 'speakers', 'headphones', 'microphone', 'mixer', 'apps', 'equalizer', 'filters'],
    tabs: [{ id: 'devices', label: 'Devices' }, { id: 'output', label: 'Output effects' }, { id: 'microphone', label: 'Voice' }, { id: 'profiles', label: 'Profiles' }],
    sections: [
      { tab: 'devices', id: 'outputs', half: true, label: 'Output', items: [
        { key: 'soundOutputsPanel', kind: 'text', control: 'panel', panel: 'sound-outputs', label: 'Output device' },
        { key: 'openOutputEffects', kind: 'text', control: 'link', action: 'settings.sound/output',
          label: 'Open output effects', icon: 'tabler/volume-symbolic.svg' },
      ] },
      { tab: 'devices', id: 'input', half: true, label: 'Input', items: [
        { key: 'soundInputPanel', kind: 'text', control: 'panel', panel: 'sound-input', label: 'Microphone', keywords: ['input device'] },
        { key: 'openVoiceSettings', kind: 'text', control: 'link', action: 'settings.sound/microphone',
          label: 'Open voice settings', icon: 'material/media/mic-symbolic.svg' },
      ] },
      { tab: 'devices', id: 'apps', label: 'Apps', items: [
        { key: 'mixerPanel', kind: 'text', control: 'panel', panel: 'mixer', label: 'App volume' },
      ] },
      { tab: 'devices', id: 'sound-quality', label: 'Music quality', items: [
        { key: 'soundQualityPanel', kind: 'text', control: 'panel', panel: 'sound-quality', label: 'Music playback',
          keywords: ['bit-perfect', 'sample rate', 'hi-res', 'lossless', 'flac', 'dac', 'exclusive', 'khz', 'resampling', 'music', 'music quality'] },
      ] },
      { tab: 'devices', id: 'idle-player', label: 'Player', items: [
        toggle('idlePlayer', 'interface', 'idlePlayer', 'Keep player visible when idle', true, {
          keywords: ['music', 'player', 'spotify', 'youtube music', 'island', 'panel', 'player when nothing plays'],
          help: 'The island\'s panel keeps the player\'s place: the song that played last, ready to go on, and your music sources.' }),
        { key: 'musicSourcesPanel', kind: 'text', control: 'panel', panel: 'music-sources', label: 'Music sources',
          visibleWhen: { key: 'idlePlayer', equals: true },
          keywords: ['spotify', 'youtube music', 'deezer', 'tidal', 'soundcloud', 'apple music', 'bandcamp', 'music app', 'add source', 'streaming'] },
      ] },
      { tab: 'devices', id: 'feedback', label: 'On-screen indicators', items: [
        toggle('levelOverlay', 'interface', 'levelOverlay', 'Show change indicators', true,
          { keywords: ['show the volume level'], help: 'Briefly shows the level after a volume, microphone, brightness or keyboard-layout change. Errors always show.' }),
      ] },
      { tab: 'devices', id: 'effects', label: 'Interface sounds', items: [
        toggle('sounds', 'interface', 'sounds', 'Interface sounds', true, {
          keywords: ['sound effects', 'sounds', 'chime', 'beep', 'click', 'shutter', 'feedback', 'silent', 'mute'],
          help: 'Short sounds when you take a screenshot, a notification arrives, a recording starts or a device connects. Apps keep their own sounds.' }),
        { key: 'soundVolume', kind: 'integer', control: 'slider', document: 'interface', path: 'soundVolume', default: 60,
          min: 10, max: 100, step: 10, label: 'Interface volume, %', keywords: ['sound effects', 'volume', 'loud', 'quiet'],
          visibleWhen: { key: 'sounds', equals: true },
          help: 'A share of the output volume, so the sounds follow your speakers.' },
        toggle('soundCapture', 'interface', 'soundCapture', 'Screenshots and copied text', true, {
          rare: true, keywords: ['screenshot', 'shutter', 'copy', 'ocr', 'text'],
          chipGroup: 'Play a sound for', visibleWhen: { key: 'sounds', equals: true } }),
        toggle('soundRecording', 'interface', 'soundRecording', 'Recording starts and stops', true, {
          rare: true, keywords: ['recording', 'record', 'screen recording'],
          chipGroup: 'Play a sound for', visibleWhen: { key: 'sounds', equals: true } }),
        toggle('soundNotifications', 'interface', 'soundNotifications', 'Notifications', true, {
          rare: true, keywords: ['notification', 'chime', 'alert', 'message'],
          chipGroup: 'Play a sound for', visibleWhen: { key: 'sounds', equals: true },
          help: 'Only for notifications that appear on screen: Do not disturb and games keep them quiet, as do updates to one already shown.' }),
        toggle('soundDevices', 'interface', 'soundDevices', 'Devices connect and disconnect', true, {
          rare: true, keywords: ['bluetooth', 'gamepad', 'controller', 'headphones', 'connect', 'device'],
          chipGroup: 'Play a sound for', visibleWhen: { key: 'sounds', equals: true },
          help: 'Bluetooth devices and gamepads. Quiet while you play.' }),
        toggle('soundErrors', 'interface', 'soundErrors', 'Errors', true, {
          rare: true, keywords: ['error', 'failed', 'warning'],
          chipGroup: 'Play a sound for', visibleWhen: { key: 'sounds', equals: true },
          help: 'When a tool or a capture could not finish.' }),
        toggle('soundRatchet', 'interface', 'soundRatchet', 'Timer dial', true, {
          rare: true, keywords: ['focus', 'timer', 'ratchet', 'detents'],
          chipGroup: 'Play a sound for', visibleWhen: { key: 'sounds', equals: true },
          help: 'Click at each notch as you drag the Focus or Timer button.' }),
        toggle('soundVolumeKeys', 'interface', 'soundVolumeKeys', 'Volume keys', false, {
          rare: true, keywords: ['volume', 'tick', 'keys', 'wheel'],
          chipGroup: 'Play a sound for', visibleWhen: { key: 'sounds', equals: true },
          help: 'A soft tick at each step, so you hear the new level.' }),
      ] },
      { tab: 'output', id: 'output-filters', label: 'Output filters', summary: 'Everything that plays on the device passes these', items: [
        { key: 'outputFiltersPanel', kind: 'text', control: 'panel', panel: 'sound-filters-output', label: 'Output effects',
          keywords: ['equalizer', 'eq', 'bass', 'treble', 'headphones', 'autoeq', 'correction', 'compressor', 'limiter', 'gain', 'filter', 'effect', 'ladspa', 'footsteps', 'output filters'] },
        { key: 'chooseOutputDevice', kind: 'text', control: 'link', action: 'settings.sound/devices',
          label: 'Choose output device', icon: 'tabler/volume-symbolic.svg' },
      ] },
      { tab: 'microphone', id: 'voice', label: 'Voice setup', summary: 'Every app hears you like this: calls, games, recordings', items: [
        { key: 'voicePanel', kind: 'text', control: 'panel', panel: 'sound-voice', label: 'Set up my voice',
          keywords: ['voice', 'microphone', 'tune', 'set up', 'clean up', 'sample', 'record', 'before', 'after', 'obs', 'quiet', 'loud', 'tune to my voice'] },
        { key: 'chooseInputDevice', kind: 'text', control: 'link', action: 'settings.sound/devices',
          label: 'Choose input device', icon: 'material/media/mic-symbolic.svg' },
      ] },
      { tab: 'microphone', id: 'voice-tuning', label: 'Voice controls', items: [
        { key: 'voiceTuningPanel', kind: 'text', control: 'panel', panel: 'sound-voice-tuning', label: 'Voice settings',
          keywords: ['noise suppression', 'noise', 'clicks', 'keyboard', 'loudness', 'automatic gain', 'agc', 'tone', 'bright', 'warm', 'de-esser', 'sibilance', 'deepfilternet', 'rnnoise', 'fine tuning'] },
      ] },
      { tab: 'microphone', id: 'microphone-filters', label: 'Filter chain', summary: 'Each filter with its numbers and order', items: [
        { key: 'microphoneFiltersPanel', kind: 'text', control: 'panel', panel: 'sound-filters-mic', label: 'Microphone filters',
          keywords: ['noise suppression', 'noise', 'gate', 'compressor', 'limiter', 'gain', 'voice', 'obs', 'rnnoise', 'filter', 'echo', 'hear yourself', 'ladspa', 'all filters'] },
      ] },
      { tab: 'profiles', id: 'sound-profiles', label: 'Automatic switching', summary: 'When a game or a call starts, and back when it ends', items: [
        { key: 'soundProfilesPanel', kind: 'text', control: 'panel', panel: 'sound-profiles', label: 'Sound profiles',
          keywords: ['profile', 'music', 'games', 'calls', 'meeting', 'switch', 'automatic', 'output', 'volume', 'equalizer', 'headset'] },
      ] },
    ],
  },
  {
    id: 'power', group: 'devices', icon: 'tabler/battery-symbolic.svg', label: 'Power',
    summary: 'Battery, brightness and when the screen sleeps',
    hero: 'power',
    keywords: ['power', 'battery', 'charge', 'charge limit', 'battery health', 'low battery', 'profile', 'performance', 'saver', 'brightness', 'display', 'sleep', 'idle', 'screen off', 'hypridle'],
    sections: [
      { id: 'power', label: 'Battery and mode', items: [
        { key: 'powerPanel', kind: 'text', control: 'panel', panel: 'power', label: 'Battery and mode' },
      ] },
      { id: 'battery-care', half: true, label: 'Battery alerts', items: [
        toggle('batteryWarnings', 'interface', 'batteryWarnings', 'Warn when the battery runs low', true,
          { keywords: ['low battery', 'warning', 'critical'], help: 'A notification at 20%, 10% and 5% while on battery, once each time it discharges.' }),
      ] },
      { id: 'brightness', label: 'Brightness', items: [
        { key: 'brightnessPanel', kind: 'text', control: 'panel', panel: 'brightness', label: 'Display brightness' },
      ] },
      { id: 'idle', label: 'Screen and sleep', items: [
        { key: 'idlePanel', kind: 'text', control: 'panel', panel: 'idle', label: 'Screen and sleep',
          help: 'Independent hypridle inactivity timers. Screen locking is configured separately.' },
        { key: 'batteryScreenOff', kind: 'select', control: 'steps', document: 'interface', path: 'batteryScreenOff', default: 'same',
          label: 'Display timeout on battery', keywords: ['idle', 'screen off', 'battery', 'ac', 'Screen off on battery'],
          options: [opt('same', 'As plugged in'), opt('1', '1 min'), opt('2', '2 min'), opt('5', '5 min'), opt('10', '10 min')],
          help: 'A shorter delay used only on battery, on top of the timers above. Apps that keep the screen awake still do.' },
      ] },
    ],
  },
  {
    id: 'bar', group: 'shell', icon: 'tabler/device-desktop-symbolic.svg', label: 'Bar',
    summary: 'What the bar shows and how it looks',
    hero: 'bar',
    keywords: ['bar', 'height', 'workspaces', 'seconds', 'clock', 'tray', 'battery', 'percent', 'date', '12-hour', '24-hour', 'am', 'pm', 'tools', 'toggles', 'ocr', 'text', 'translate', 'deepl', 'picker', 'eyedropper', 'color', 'image search', 'lens', 'caffeine'],
    tabs: [{ id: 'layout', label: 'Layout' }, { id: 'tools', label: 'Quick actions' }],
    sections: [
      { tab: 'layout', id: 'size', half: true, label: 'Bar appearance', items: [
        { key: 'barEdge', kind: 'select', control: 'segmented', document: 'layout', path: 'barEdge', default: 'top',
          label: 'Bar position', keywords: ['edge', 'side', 'top', 'bottom', 'left', 'right', 'vertical', 'move the bar', 'dock', 'position'],
          options: [opt('top', 'Top'), opt('bottom', 'Bottom'), opt('left', 'Left side'), opt('right', 'Right side')],
          help: 'On the left and right the bar is a column: icons stand under each other, and the window title is left out.' },
        toggle('barTransparent', 'layout', 'barTransparent', 'Transparent background', false, {
          keywords: ['transparent', 'transparency', 'see-through', 'wallpaper', 'floating', 'capsules', 'background'],
          help: 'The wallpaper shows to the top edge and each part of the bar keeps its own capsule. Menus open as separate cards just under the bar.' }),
        { key: 'barHeight', rare: true, kind: 'integer', control: 'slider', document: 'layout', path: 'barHeight', default: 40,
          min: 28, max: 40, step: 2, label: 'Bar height' },
      ] },
      { tab: 'layout', id: 'content', half: true, label: 'Content', items: [
        toggle('showActiveTitle', 'layout', 'showActiveTitle', 'Active window title', true),
        toggle('showWorkspaces', 'layout', 'showWorkspaces', 'Workspaces', true),
        { key: 'workspaceCount', kind: 'integer', control: 'slider', document: 'layout', path: 'workspaceCount', default: 5,
          min: 1, max: 8, step: 1, label: 'Numbered workspaces',
          help: 'How many numbered workspaces to show even without windows. Occupied workspaces always show.',
          visibleWhen: { key: 'showWorkspaces', equals: true } },
        toggle('showBatteryPercent', 'layout', 'showBatteryPercent', 'Battery percentage', false,
          { help: 'Shows the charge next to the battery icon, when there is one.' }),
        toggle('showDeviceBattery', 'layout', 'showDeviceBattery', 'Gamepad and headset battery', true,
          { help: 'Shows the charge of a connected gamepad or headset next to the status icons.' }),
        { key: 'trayIcons', rare: true, kind: 'select', control: 'segmented', document: 'layout', path: 'trayIcons', default: 'soft',
          label: 'Tray icons',
          options: [opt('soft', 'Soft'), opt('color', 'Color'), opt('monochrome', 'Monochrome')] },
        { key: 'networkTray', kind: 'text', control: 'panel', panel: 'network-tray',
          label: 'Tailscale and Syncthing in tray', keywords: ['tray icons', 'Show Tailscale and Syncthing in the tray'] },
      ] },
      { tab: 'layout', id: 'clock', half: true, label: 'Clock', items: [
        toggle('showSeconds', 'layout', 'showSeconds', 'Seconds in clock', false),
        { key: 'clockDate', kind: 'select', control: 'segmented', document: 'layout', path: 'clockDate', default: 'day-month',
          label: 'Date',
          options: [opt('day-month', 'DD.MM'), opt('month-day', 'MM/DD'), { value: 'hidden', label: 'None', context: 'date format' }] },
        { key: 'clockLayout', rare: true, kind: 'select', control: 'cards', document: 'layout', path: 'clockLayout', default: 'stacked',
          label: 'Clock layout', keywords: ['arrangement'],
          options: [pictured('stacked', 'Two lines', 'clock-stacked'), pictured('emphasis', 'Large time', 'clock-emphasis'),
            pictured('inline', 'One line', 'clock-inline')] },
        { key: 'clockSize', rare: true, kind: 'integer', control: 'slider', document: 'layout', path: 'clockSize', default: 18,
          min: 14, max: 22, step: 1, label: 'Clock size' },
      ] },
      { tab: 'layout', id: 'behavior', half: true, label: 'Behavior', items: [
        toggle('barAutoHide', 'layout', 'barAutoHide', 'Hide automatically', false, {
          keywords: ['auto-hide', 'autohide', 'hide', 'slide', 'full screen', 'more room', 'reveal'],
          help: 'Windows use the whole screen. The bar comes back when the pointer touches the top edge, while Super is held, and while one of its menus is open.' }),
      ] },
      { tab: 'tools', id: 'toggles', tiles: true, label: 'Show switches on bar',
        help: 'What the left pill on the bar shows.',
        items: barTools.filter(tool => tool.kind === 'toggle').map(tool =>
          toggle('show-' + tool.id, 'layout', 'barTools.show.' + tool.id, tool.label, tool.visible, { icon: 'material/' + tool.icon, tool: tool.id })) },
      { tab: 'tools', id: 'actions', tiles: true, label: 'Show tools on bar',
        help: 'What the right pill on the bar shows.',
        items: barTools.filter(tool => tool.kind === 'action').map(tool =>
          toggle('show-' + tool.id, 'layout', 'barTools.show.' + tool.id, tool.label, tool.visible, { icon: 'material/' + tool.icon, tool: tool.id })) },
      // The sections below open under their tool's tile, from its ⋯ button (`tool`).
      { tab: 'tools', id: 'image-search', tool: 'imageSearch', label: 'Search by image',
        help: 'Review where the selection goes before copying or sharing it.',
        items: [
          { key: 'searchMode', kind: 'select', control: 'segmented', document: 'layout', path: 'barTools.search.mode', default: 'ask',
            label: 'After selecting an area',
            options: [opt('ask', 'Choose sites'), opt('direct', 'Use default site')] },
          { key: 'searchEngine', kind: 'select', control: 'dropdown', document: 'layout', path: 'barTools.search.engine', default: 'google',
            label: 'Default engine',
            options: searchEngines.map(engine => opt(engine.id, engine.name)),
            visibleWhen: { key: 'searchMode', equals: 'direct' } },
          ...searchEngines.map(engine => toggle('engine-' + engine.id, 'layout', 'barTools.search.engines.' + engine.id,
            'Search: {name}', true, { labelArgs: { name: engine.name }, chipLabel: '{name}', chipGroup: 'Services in the menu' })),
        ] },
      { tab: 'tools', id: 'ocr', tool: 'ocr', label: 'Recognize text', items: [
        { key: 'ocrLanguages', kind: 'text', control: 'text', document: 'layout', path: 'barTools.ocr.languages', default: 'eng',
          label: 'Recognition languages',
          help: 'Tesseract codes joined by “+”, for example eng+deu. Language packs must be installed.' },
      ] },
      { tab: 'tools', id: 'picker', tool: 'picker', label: 'Color picker', items: [
        { key: 'pickerFormat', kind: 'select', control: 'dropdown', document: 'layout', path: 'barTools.picker.format', default: 'hex',
          label: 'Color format',
          options: colorFormats.map(format => opt(format, format.toUpperCase(), format.toUpperCase())) },
      ] },
      { tab: 'tools', id: 'magnifier', tool: 'magnifier', label: 'Magnifier', items: [
        { key: 'magnifierZoom', kind: 'select', control: 'dropdown', document: 'layout', path: 'barTools.magnifier.zoom', default: 3,
          label: 'Magnifier zoom',
          options: magnifierZooms.map(zoom => opt(zoom, '×' + zoom)) },
      ] },
      { tab: 'tools', id: 'translation', tool: 'translate', label: 'Translate text', items: [
        { key: 'translateProvider', kind: 'select', control: 'segmented', document: 'layout', path: 'barTools.translate.provider', default: 'deepl',
          label: 'Translation service',
          options: [opt('deepl', 'DeepL'), opt('google', 'trans')] },
        { key: 'translateTarget', kind: 'select', control: 'dropdown', document: 'layout', path: 'barTools.translate.target', default: 'EN-US',
          label: 'Translate into', keywords: ['target language'],
          options: deeplTargets.map(code => opt(code, code)) },
        { key: 'translateKeyFile', rare: true, kind: 'text', control: 'text', document: 'layout', path: 'barTools.translate.keyFile', default: '',
          label: 'DeepL key file',
          help: 'Path to a file holding the API key (for example ~/.config/deepl.key). The key never enters the config.',
          visibleWhen: { key: 'translateProvider', equals: 'deepl' } },
      ] },
    ],
  },
  {
    id: 'widgets', group: 'shell', icon: 'material/extension-symbolic.svg', label: 'Widgets',
    summary: 'Pick what lives in your panels. Anyone can make one.',
    keywords: ['widgets', 'modules', 'slots', 'placement', 'install', 'git', 'github', 'link', 'plugin', 'update'],
    sections: [
      { id: 'layout', label: 'Widget placement',
        help: 'Each section of the bar and the menus. Choose a widget to move it, size it or change its settings.', items: [
        { key: 'editLayout', kind: 'text', control: 'link', action: 'layout.edit', label: 'Edit on desktop',
          icon: 'material/controls/edit-symbolic.svg',
          help: 'Drag widgets between the bar and the menus, right on the desktop.',
          keywords: ['arrange', 'drag', 'move', 'sections', 'place', 'bar', 'menu', 'edit layout'] },
        { key: 'layoutStudioPanel', kind: 'text', control: 'panel', panel: 'layout-studio', label: 'Arrange as a list',
          keywords: ['layout', 'sections', 'order', 'move', 'size', 'frame', 'add', 'remove', 'bar', 'menu'] },
      ] },
      { id: 'catalog', label: 'Available widgets',
        help: 'The switch turns a widget on, the gear opens its settings, dragging changes its order on the bar.',
        items: [
        { key: 'widgets', kind: 'select', control: 'catalog', document: 'layout', path: 'widgets',
          label: 'Available widgets', keywords: ['add', 'enable', 'order'] },
      ] },
      { id: 'studio', label: 'Pentad Studio', items: [
        { key: 'studioCardsPanel', kind: 'text', control: 'panel', panel: 'studio-cards', label: 'Studio cards', keywords: ['studio', 'widget designer', 'import', 'card'] },
      ] },
      { id: 'sources', label: 'Install a widget',
        help: 'Widgets made by others, installed from a git repository into your plugins folder.', items: [
        { key: 'browseStore', kind: 'text', control: 'link', action: 'settings.catalog',
          label: 'Browse the Store', icon: 'material/extension-symbolic.svg' },
        { key: 'widgetSourcesPanel', kind: 'text', control: 'panel', panel: 'widget-sources', label: 'Install widget from link', keywords: ['install from a link'] },
      ] },
      { id: 'leftPanel', label: 'Left panel', items: [
        toggle('assistantChat', 'interface', 'assistantChat', 'Show chat in left panel', true, {
          help: 'Off, the left panel is only the tools you pick by hand, and nothing you type there goes to a model.',
          keywords: ['chat', 'assistant', 'ask', 'ai', 'model', 'left panel', 'sidebar', 'tools only', 'disable', 'chat with pentad'] }),
      ] },
    ],
  },
  {
    id: 'catalog', group: 'shell', icon: 'material/extension-symbolic.svg', label: 'Store',
    summary: 'Browse add-ons and manage installed extensions',
    keywords: ['catalog', 'store', 'install', 'download', 'widgets', 'adapters', 'themes', 'translations', 'spotlight', 'automation'],
    tabs: [{ id: 'discover', label: 'Browse' }, { id: 'extensions', label: 'Permissions' }],
    sections: [
      { id: 'discover', tab: 'discover', label: 'Store', items: [
        { key: 'catalogPanel', kind: 'text', control: 'panel', panel: 'catalog', label: 'Store' },
      ] },
      { id: 'extensions', tab: 'extensions', label: 'Extension permissions', untitled: true, items: [
        { key: 'installedExtensions', kind: 'text', control: 'panel', panel: 'extensions', label: 'Extension permissions',
          keywords: ['extensions', 'background', 'permissions', 'plugins', 'Spotlight actions', 'permission', 'buttons'] },
      ] },
    ],
  },
  {
    id: 'spotlight', group: 'shell', icon: 'material/radio-button-checked-symbolic.svg', label: 'Spotlight',
    summary: 'What the search box finds and how it pastes',
    hero: 'spotlight',
    keywords: ['spotlight', 'search', 'emoji', 'languages', 'calculator', 'web', 'engine', 'clipboard', 'paste',
      'windows', 'files', 'index', 'commands', 'ssh', 'tmux', 'projects', 'notes', 'captures', 'games', 'steam'],
    sections: [
      { id: 'sources', tiles: true, label: 'Search sources', items: [
        toggle('sourceSsh', 'spotlight', 'sources.ssh', 'SSH hosts', true,
          { icon: 'material/settings-ethernet-symbolic.svg', help: 'Hosts from ~/.ssh/config. Type ssh to list them all.' }),
        toggle('sourceVscode', 'spotlight', 'sources.vscode', 'Recent projects', true,
          { icon: 'material/tools/code-symbolic.svg', help: 'Folders recently opened in VS Code, VSCodium or Cursor. Type code to list them all.' }),
        toggle('sourceTmux', 'spotlight', 'sources.tmux', 'Terminal sessions', true,
          { icon: 'tabler/keyboard-symbolic.svg', help: 'Running tmux sessions. Type tmux to list them all.' }),
        toggle('sourceObsidian', 'spotlight', 'sources.obsidian', 'Notes', true,
          { icon: 'material/stash/sticky-note-2-symbolic.svg', help: 'Notes from your Obsidian vaults. Type notes to list them all.' }),
        toggle('sourceCaptures', 'spotlight', 'sources.captures', 'Captures', true,
          { icon: 'material/screenshot-region-symbolic.svg', help: 'Saved screenshots, found by the text in them. Type shot to list them all.' }),
        toggle('sourceGames', 'spotlight', 'sources.games', 'Games', true,
          { icon: 'spotlight/game.svg', help: 'Installed games from Steam, Heroic and Lutris, with their cover art. Type game to list them all.' }),
        toggle('sourceSnippets', 'spotlight', 'sources.snippets', 'Text snippets', true,
          { keywords: ['snippets'], icon: 'material/tools/text-snippet-symbolic.svg', help: 'Your saved texts, found by keyword or by what they say. Type snip to list them all.' }),
        toggle('calculator', 'spotlight', 'calculator', 'Calculator', true,
          { icon: 'tabler/gauge-symbolic.svg', help: 'Evaluates expressions such as 2*(3+4) right in the search field.' }),
        toggle('webSearch', 'spotlight', 'webSearch', 'Web search', true,
          { icon: 'material/media/search-symbolic.svg', help: 'Adds a row that opens the query in your browser. Nothing is sent until you choose it.' }),
        toggle('windows', 'spotlight', 'windows', 'Open windows', true,
          { icon: 'tabler/device-desktop-symbolic.svg', help: 'Finds windows by title or app and switches to them.' }),
        toggle('fileIndex', 'spotlight', 'fileIndex', 'Live file index', true,
          { icon: 'spotlight/folder.svg', help: 'Keeps the names of the files in your home folder in memory, so files appear as you type. Without it, Spotlight searches with plocate and fd.' }),
        { key: 'spotlightSnippets', kind: 'text', control: 'link', action: 'settings.snippets',
          label: 'Open text snippets', icon: 'material/tools/text-snippet-symbolic.svg' },
      ] },
      { id: 'results', tiles: true, label: 'Search behavior', items: [
        { key: 'webEngine', kind: 'select', control: 'dropdown', document: 'spotlight', path: 'webEngine', default: 'duckduckgo',
          label: 'Search engine',
          options: webSearchEngines.map(engine => opt(engine.id, engine.name)),
          visibleWhen: { key: 'webSearch', equals: true } },
        toggle('layoutFallback', 'spotlight', 'layoutFallback', 'Try other keyboard layouts', false,
          { icon: 'tabler/keyboard-symbolic.svg', keywords: ['keyboard', 'language', 'wrong layout', 'try other layouts'],
            help: 'Find apps and windows using the same keys on another keyboard layout. Your text stays unchanged.' }),
        toggle('useGameActivity', 'spotlight', 'useGameActivity', 'Use game play time', false,
          { icon: 'spotlight/game.svg', help: 'Use already recorded weekly Steam play time to rank games. Only works when Game Hub play-time tracking is enabled; does not add tracking.' }),
      ] },
      { id: 'presentation', label: 'Launcher appearance', items: [
        { key:'spotlightProfile', kind:'select', control:'dropdown', document:'spotlight', path:'presentation.profile', default:'default', label:'Layout profile',
          options:[opt('default','Default'),opt('minimal','Minimal'),opt('gaming','Gaming')],
          help:'Choose a layout starting point. Overrides below keep your individual choices.' },
        { key:'spotlightWidth', kind:'select', control:'dropdown', document:'spotlight', path:'presentation.width', default:'preset', label:'Launcher width',
          options:[opt('preset','Use profile'),opt('compact','Compact'),opt('standard','Standard'),opt('wide','Wide')] },
        { key:'spotlightDensity', kind:'select', control:'dropdown', document:'spotlight', path:'presentation.density', default:'preset', label:'Row density',
          options:[opt('preset','Use profile'),opt('compact','Compact'),opt('standard','Standard'),opt('comfortable','Comfortable')] },
        { key:'spotlightHomeTiles', kind:'select', control:'dropdown', document:'spotlight', path:'presentation.homeTiles', default:'preset', label:'Home tiles',
          options:[opt('preset','Use profile'),opt('0','List only'),opt('3','3'),opt('4','4'),opt('6','6'),opt('8','8')],
          help:'Show at most this many tiles. On narrow screens the rest remain in the list.' },
        { key:'spotlightPreview', kind:'select', control:'dropdown', document:'spotlight', path:'presentation.preview', default:'preset', label:'Side preview',
          options:[opt('preset','Use profile'),opt('auto','Automatic'),opt('hidden','Hidden')],
          help:'Hide the automatic side preview without disabling explicit Quick Look or details.' },
        { key:'spotlightSurface', kind:'select', control:'dropdown', document:'spotlight', path:'presentation.surface', default:'theme', label:'Launcher surface',
          options:[opt('theme','Use theme'),opt('solid','Solid')],
          help:'Make only Spotlight opaque, without changing other windows.' },
        { key:'spotlightSelection', kind:'select', control:'dropdown', document:'spotlight', path:'presentation.selection', default:'theme', label:'Selection style',
          options:[opt('theme','Use theme'),opt('marked','Marked selection')],
          help:'Add a visible shape marker and a solid tonal highlight to the selected result.' },
        { key:'spotlightCorners', kind:'select', control:'dropdown', document:'spotlight', path:'presentation.corners', default:'theme', label:'Panel corners',
          options:[opt('theme','Use theme'),opt('compact','Compact')],
          help:'Use smaller concentric corners on the results panel and previews. Search stays a capsule.' },
      ] },
      { id: 'savedActions', label: 'Saved actions', items: [
        { key: 'spotlightSavedActions', kind: 'text', control: 'panel', panel: 'spotlight-saved-actions', label: 'Saved actions', keywords: ['shortcut', 'bookmark', 'web', 'action'] },
      ] },
      { id: 'aliases', label: 'Aliases', items: [
        { key: 'spotlightAliases', kind: 'text', control: 'panel', panel: 'spotlight-aliases', label: 'Search aliases', keywords: ['shortcut', 'alias', 'game', 'command'] },
      ] },
      { id: 'clipboard', half: true, label: 'Clipboard', items: [
        { key: 'clipboardEnter', kind: 'select', control: 'segmented', document: 'spotlight', path: 'clipboardEnter', default: 'paste',
          label: 'Enter key action', keywords: ['paste', 'copy', 'enter in clipboard'],
          options: [opt('paste', 'Paste'), opt('copy', 'Copy')],
          help: 'Paste copies the entry, closes Spotlight and pastes it into the window you opened it from. Copy only puts the entry on the clipboard.' },
        { key: 'pasteShortcut', kind: 'select', control: 'dropdown', document: 'spotlight', path: 'pasteShortcut', default: 'auto',
          label: 'Paste shortcut', keywords: ['shortcut', 'terminal', 'paste keys'],
          options: [opt('auto', 'Auto'), opt('ctrl-v', 'Ctrl+V'),
            opt('ctrl-shift-v', 'Ctrl+Shift+V'), opt('shift-insert', 'Shift+Insert')],
          help: 'Auto presses Ctrl+Shift+V in terminals and Ctrl+V everywhere else.',
          visibleWhen: { key: 'clipboardEnter', equals: 'paste' } },
      ] },
      { id: 'emoji', half: true, label: 'Emoji', summary: 'Names you can search emoji by', items: [
        { key: 'emojiLanguages', kind: 'select', control: 'chips', document: 'spotlight', path: 'emoji.languages', default: 'auto',
          label: 'Emoji languages', keywords: ['language'],
          sentinel: 'auto', sentinelLabel: 'Auto', choices: emojiLanguageChoices,
          help: 'Auto follows your keyboard layouts. Pick languages to search emoji by their names in those languages.' },
      ] },
    ],
  },
  {
    id: 'ring', group: 'shell', icon: 'material/radio-button-checked-symbolic.svg', label: 'Ring menu',
    summary: 'Your own actions in a circle around the pointer',
    keywords: ['ring', 'radial', 'pie', 'menu', 'circle', 'wheel', 'mouse', 'button', 'pointer', 'cursor', 'quick',
      'actions', 'launcher', 'command', 'keys', 'macro'],
    sections: [
      { id: 'ring-pieces', label: 'Menu actions',
        help: 'Eight places. Each runs a Pentad action, an app, a command or keys, or opens a group of up to five more.', items: [
        { key: 'ringPieces', kind: 'text', control: 'panel', panel: 'ring-pieces', label: 'Menu actions', keywords: ['pieces'] },
      ] },
      { id: 'ring-keys', label: 'Open Ring',
        help: 'The ring opens where the pointer is. Esc or the middle of the ring closes it without running anything.', items: [
        { key: 'ringKeys', kind: 'text', control: 'panel', panel: 'ring-keys', label: 'Open Ring with', keywords: ['opens with'] },
      ] },
      { id: 'ring-drag', label: 'Drag integration', items: [
        toggle('dragRing', 'interface', 'dragRing', 'Open Ring with Shift-drag', true, {
          keywords: ['drag', 'drop', 'files', 'tools', 'plugin', 'hyprland', 'shift while dragging'],
          help: 'On Hyprland, drag a file and press Shift to see compatible tools. This plugin needs a C++ compiler, pkg-config and the Hyprland headers.' }),
        { key: 'dragRingStatus', kind: 'text', control: 'panel', panel: 'drag-motion', label: 'Drag integration status',
          visibleWhen: { key: 'dragRing', equals: true } },
      ] },
    ],
  },
  {
    // Every item edits the `models` document (logic/models.mjs) through services.modelSettings,
    // except the local-only switch, which is an ordinary toggle.
    id: 'models', group: 'shell', icon: 'material/memory-symbolic.svg', label: 'AI models',
    summary: 'Local and cloud models that power smart features',
    keywords: ['models', 'ai', 'llm', 'ollama', 'openai', 'openrouter', 'anthropic', 'gemini', 'provider', 'api key', 'key', 'local', 'cloud', 'vram', 'chat', 'embeddings', 'translation', 'privacy', 'worker', 'cache'],
    sections: [
      { id: 'overview', untitled: true, label: 'Overview', items: [
        { key: 'modelsHero', kind: 'text', control: 'modelsHero', document: 'models', path: 'roles',
          label: 'Models overview' },
      ] },
      { id: 'privacy', label: 'Privacy and access', items: [
        toggle('localOnly', 'models', 'privacy.localOnly', 'Use only local models', false, { keywords: ['local only'],
          help: 'No model outside this computer receives any data, from Pentad or from widgets.' }),
        { key: 'modelGrants', kind: 'select', control: 'modelGrants', document: 'models', path: 'grants',
          label: 'Widget access to cloud models', keywords: ['cloud for widgets'] },
      ] },
      { id: 'providers', untitled: true, label: 'Providers', items: [
        { key: 'modelProviders', kind: 'select', control: 'modelProviders', document: 'models', path: 'providers',
          label: 'Providers' },
      ] },
      { id: 'roles', label: 'Model assignments',
        help: 'A widget asks for a capability, such as chat or translation; the role decides which model answers.', items: [
        { key: 'modelRoles', kind: 'select', control: 'modelRoles', document: 'models', path: 'roles',
          label: 'Models for roles' },
      ] },
      { id: 'installed', label: 'Installed models', items: [
        { key: 'installedModels', kind: 'select', control: 'installedModels', document: 'models', path: 'providers',
          label: 'Local models' },
      ] },
      { id: 'worker', label: 'Diagnostics',
        help: 'A separate process runs models, text recognition and tools so the shell never freezes.', items: [
        { key: 'modelWorker', kind: 'select', control: 'modelWorker', document: 'models', path: 'worker',
          label: 'Model worker status', keywords: ['worker status'] },
      ] },
    ],
  },
  {
    id: 'windows', group: 'behavior', icon: 'material/devices/desktop-windows-symbolic.svg', label: 'Windows',
    summary: 'Tiled side by side, or floating like on most desktops',
    keywords: ['windows', 'tiling', 'tiled', 'tile', 'floating', 'float', 'layout', 'dwindle', 'master', 'kde', 'gnome', 'overlap', 'stacking'],
    sections: [
      { id: 'arrangement', label: 'Arrangement', items: [
        { key: 'windowMode', kind: 'select', control: 'cards', document: 'interface', path: 'windowMode', default: 'tile',
          label: 'New windows',
          options: [pictured('tile', 'Tiled', 'windows-tile'), pictured('float', 'Floating', 'windows-float')],
          help: 'Tiled windows share the screen without overlapping. Floating windows open over each other, and the ones already open are lifted too. '
            + 'With Hyprland\'s usual mouse keys, hold Super and drag a window to move it, or drag with the right button to resize it. '
            + 'Pentad sets this in Hyprland while it runs; your Hyprland config is not changed.' },
        { key: 'settingsWindow', kind: 'select', control: 'segmented', document: 'interface', path: 'settingsWindow', default: 'float',
          label: 'Pentad Settings window', keywords: ['settings', 'tiling', 'tiled', 'floating', 'settings window'],
          options: [opt('float', 'Floating'), opt('tile', 'Tiled')],
          help: 'Floating opens Settings over your windows, so they stay where they are. Tiled opens it in the layout like other windows, which moves them aside. '
            + 'While new windows float, Settings floats too. Applies the next time Settings opens.' },
      ] },
      { id: 'borders', label: 'Borders', items: [
        { key: 'windowBorders', kind: 'select', control: 'segmented', document: 'interface', path: 'windowBorders', default: 'own',
          label: 'Window borders', keywords: ['border', 'outline', 'frame', 'colour', 'color', 'gradient'],
          options: [opt('own', 'From Hyprland'), opt('pentad', 'Pentad')],
          help: 'Pentad draws a thin quiet line around the window in use and a fainter one around the rest. '
            + 'From Hyprland keeps the borders your Hyprland config sets.' },
      ] },
    ],
  },
  {
    id: 'notifications', group: 'behavior', icon: 'material/notifications-symbolic.svg', label: 'Notifications',
    summary: 'How alerts appear, and when they keep quiet',
    keywords: ['notifications', 'dnd', 'do not disturb', 'popup', 'banner', 'duration', 'focus', 'quiet', 'mute', 'app', 'schedule', 'fullscreen', 'screen share'],
    sections: [
      { id: 'popups', label: 'Popups', items: [
        { key: 'notificationStyle', kind: 'select', control: 'cards', document: 'interface', path: 'notificationStyle', default: 'toast',
          label: 'Style', keywords: ['look', 'card'],
          options: [pictured('toast', 'Compact', 'notice-toast'), pictured('bold', 'Large', 'notice-bold'),
            pictured('line', 'One line', 'notice-line'), pictured('source', 'With source', 'notice-source')],
          help: 'How notifications look on screen and in the notification center. One line shows a single row and opens under the pointer.' },
        { key: 'notificationStack', kind: 'select', control: 'segmented', document: 'interface', path: 'notificationStack', default: 'deck',
          label: 'Stacks in the center', keywords: ['group', 'grouped', 'fold', 'folded', 'pile', 'count', 'badge', 'preview'],
          options: [iconed('deck', 'Deck', 'material/screenshot/layers-symbolic.svg'),
            iconed('list', 'List', 'material/tools/format-list-bulleted-symbolic.svg')],
          help: 'Several notifications from one app fold into one card. Deck counts them on the app icon and shows the rest after the arrow. List shows the next two as lines under the card.' },
        { key: 'notificationTimeout', kind: 'integer', control: 'slider', document: 'interface', path: 'notificationTimeout', default: 7,
          min: 2, max: 30, step: 1, label: 'Popup duration, s', keywords: ['duration, s'],
          help: 'How many seconds a popup stays on screen. An app may ask for its own time; critical notifications never close by themselves.' },
        { key: 'notificationPopups', kind: 'integer', control: 'slider', document: 'interface', path: 'notificationPopups', default: 3,
          min: 1, max: 5, step: 1, label: 'Maximum visible popups', keywords: ['on screen at once'],
          help: 'Older popups move to the notification center.' },
      ] },
      { id: 'apps', label: 'App notifications', items: [
        { key: 'notificationApps', kind: 'text', control: 'panel', panel: 'notification-apps', label: 'App notifications',
          keywords: ['level', 'levels', 'important', 'normal', 'quiet', 'off', 'app', 'apps'] },
      ] },
      { id: 'important', label: 'Priority rules', items: [
        { key: 'importantNotifications', kind: 'text', control: 'panel', panel: 'important-notifications', label: 'Priority rules',
          keywords: ['important', 'priority', 'people', 'favourite', 'words', 'keywords', 'light', 'notch', 'calls', 'urgent'] },
      ] },
      { id: 'general', label: 'Do not disturb', items: [
        toggle('dnd', 'notifications', 'dnd', 'Do not disturb', false),
        { key: 'dndMode', kind: 'select', control: 'segmented', document: 'interface', path: 'dndMode', default: 'important',
          label: 'Allow during Do not disturb', keywords: ['do not disturb', 'dnd', 'important', 'silence', 'off', 'mute all', 'while do not disturb is on'],
          options: [opt('important', 'Only important'), opt('all', 'Nothing')],
          help: 'Only important lets important apps, people and calls through, and critical alerts. Nothing keeps every popup away; all of them still wait in the notification center.' },
      ] },
      { id: 'focus', half: true, label: 'Automatic Do not disturb', items: [
        toggle('focusFullscreen', 'interface', 'focusFullscreen', 'While a window is fullscreen', true, { rare: true,
          keywords: ['game', 'video', 'film', 'presentation', 'focus'],
          help: 'Games, films and slides are not interrupted. Critical notifications still appear.' }),
        toggle('focusScreenShare', 'interface', 'focusScreenShare', 'While sharing the screen', true, { rare: true,
          keywords: ['screen share', 'call', 'meeting', 'presentation', 'privacy'],
          help: 'Nobody watching your screen sees your messages. Critical notifications still appear.' }),
        toggle('focusSchedule', 'interface', 'focusSchedule', 'On a schedule', false, {
          keywords: ['night', 'evening', 'schedule', 'time'],
          help: 'Every day between the two times. A range that passes midnight runs overnight.' }),
        { key: 'focusFrom', kind: 'text', control: 'text', document: 'interface', path: 'focusFrom', default: '22:00',
          label: 'From', bandTo: 'focusTo', bandLabel: 'Quiet during', bandHelp: 'Drag either end, or focus it and use the arrow keys. Ranges can cross midnight.', help: 'Local time, 24-hour, for example 22:00.', visibleWhen: { key: 'focusSchedule', equals: true } },
        { key: 'focusTo', kind: 'text', control: 'text', document: 'interface', path: 'focusTo', default: '07:00',
          label: 'Until', help: 'Local time, 24-hour, for example 07:00.', visibleWhen: { key: 'focusSchedule', equals: true } },
        toggle('focusSummary', 'interface', 'focusSummary', 'Summarize missed notifications', true, {
          keywords: ['summary', 'missed', 'game', 'fullscreen', 'catch up', 'held', 'summary afterwards'],
          help: 'When automatic Do not disturb ends, one card says how many notifications arrived meanwhile and from which apps. Press it to open the notification center.' }),
      ] },
      { id: 'focus-link', untitled: true, label: 'Focus sessions', items: [
        { key: 'focusSettings', kind: 'text', control: 'link', action: 'settings.focus',
          label: 'Focus settings', icon: 'material/activity/target-symbolic.svg', help: 'Session length and screen time' },
      ] },
    ],
  },
  {
    id: 'focus', group: 'behavior', sidebarParent: 'notifications', icon: 'material/activity/target-symbolic.svg',
    label: 'Focus sessions', summary: 'Session length and screen time',
    keywords: ['focus', 'pomodoro', 'screen time'],
    sections: [
      { id: 'focus-sessions', half: true, label: 'Focus sessions', items: [
        { key: 'focusLength', kind: 'select', control: 'steps', document: 'interface', path: 'focusLength', default: 25,
          label: 'Session length', keywords: ['focus', 'pomodoro', 'timer', 'work', 'session'],
          options: [opt(15, '15 min'), opt(25, '25 min'), opt(50, '50 min'), opt(90, '90 min')],
          help: 'Start a session from the Focus tab under the calendar. Do not disturb stays on until it ends, then a 5-minute break follows.' },
        toggle('screenTime', 'interface', 'screenTime', 'Count screen time', true, {
          keywords: ['screen time', 'usage', 'wellbeing', 'statistics', 'apps'],
          help: 'How long each app had the focused window today, shown in the Focus tab. Kept on this computer for 14 days.' }),
      ] },
    ],
  },
  {
    id: 'games', group: 'behavior', icon: 'material/activity/sports-esports-symbolic.svg', label: 'Games',
    // Lives in the game hub (logic/hub-settings.mjs): Settings shows a signpost that opens it.
    opens: 'game-hub',
    hero: 'game-hub',
    summary: 'What changes while a game has the screen',
    keywords: ['game', 'games', 'game mode', 'gaming', 'play', 'steam', 'proton', 'gamescope', 'lutris', 'heroic', 'fullscreen', 'performance', 'fps', 'fsr', 'upscaling'],
    sections: [
      { id: 'mode', label: 'Game mode', items: [
        toggle('gameMode', 'interface', 'gameMode', 'Game mode', true, {
          help: 'On while a game covers the screen and has the focus. Everything below is undone when the game closes.' }),
      ] },
      { id: 'effects', label: 'While a game has the screen', items: [
        toggle('gamePlaySpace', 'interface', 'gamePlaySpace', 'Use a separate workspace', true, {
          keywords: ['workspace', 'play', 'overview', 'give the game its own space'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'The game moves to a Play space, so the windows it covered stay on their workspace. Closing the game brings that workspace back.' }),
        toggle('gameHoldNotifications', 'interface', 'gameHoldNotifications', 'Hold notifications', true, {
          keywords: ['do not disturb', 'dnd', 'popup', 'quiet'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'Popups wait while you play. When the game closes, one card in the corner says how many arrived. Critical notifications still appear, and so do important ones (Notifications → App notifications).' }),
        toggle('gameCallsThrough', 'interface', 'gameCallsThrough', 'Let calls through', true, {
          keywords: ['call', 'phone', 'ring', 'do not disturb', 'dnd', 'popup'], visibleWhen: { key: 'gameHoldNotifications', equals: true },
          help: 'A notification that says it is a call shows at once, also during automatic Do not disturb. Apps that do not mark their calls can be set to Important in Notifications → App notifications.' }),
        toggle('gameKeepAwake', 'interface', 'gameKeepAwake', 'Keep display on with a gamepad', true, {
          keywords: ['idle', 'sleep', 'lock', 'dim', 'gamepad', 'keep the screen awake'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'The screen does not dim or lock while you play with a gamepad.' }),
        toggle('gameNightLightOff', 'interface', 'gameNightLightOff', 'Switch night light off', true, {
          keywords: ['night light', 'colour', 'color', 'warm'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'Games keep their own colours. Night light comes back on when the game closes, if it was on.' }),
        toggle('gamePerformance', 'interface', 'gamePerformance', 'Use the performance power mode', true, {
          keywords: ['power', 'profile', 'performance', 'fps'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'Only where the computer offers this mode. The mode you had returns when the game closes.' }),
        toggle('gameGamemode', 'interface', 'gameGamemode', 'Tune the system with GameMode', true, { rare: true,
          keywords: ['gamemode', 'feral', 'cpu', 'governor', 'performance', 'fps'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'Feral GameMode sets the processor to full speed and raises the game\'s priority. Needs the gamemode package; without it nothing changes.' }),
        toggle('gameHideBar', 'interface', 'gameHideBar', 'Hide the bar', true, {
          keywords: ['bar', 'panel', 'top bar', 'hide', 'distraction'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'Only on the game\'s screen. The bar is not drawn and takes no clicks until you leave the game.' }),
        toggle('gameAdaptiveSync', 'interface', 'gameAdaptiveSync', 'Turn on adaptive sync', true, { rare: true,
          keywords: ['vrr', 'freesync', 'g-sync', 'gsync', 'adaptive sync', 'refresh', 'stutter'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'Variable refresh rate for the game in fullscreen, on screens that support FreeSync or G-Sync. It stays while the game is open, so switching windows does not make the screen flicker.' }),
        toggle('gameTearing', 'interface', 'gameTearing', 'Allow tearing for lower latency', false, { rare: true,
          keywords: ['tearing', 'latency', 'immediate', 'vsync', 'input lag'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'Frames appear the moment they are ready, at the cost of visible tear lines. Only the game\'s window.' }),
      ] },
      { id: 'background', label: 'In the background', items: [
        toggle('gameAwayQuiet', 'interface', 'gameAwayQuiet', 'Turn the game down', true, {
          keywords: ['sound', 'volume', 'audio', 'mute', 'alt tab', 'background'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'Its sound drops to a fifth while you use another window and comes back as it was.' }),
        toggle('gameAwayPause', 'interface', 'gameAwayPause', 'Freeze the game', false, { rare: true,
          keywords: ['pause', 'freeze', 'stop', 'fps', 'cpu', 'gpu', 'alt tab', 'background'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'The game stops completely until you go back to it, so it uses no processor or graphics. For single-player games: online games may disconnect.' }),
      ] },
      { id: 'playtime', label: 'Play time', items: [
        toggle('gamePlayTime', 'interface', 'gamePlayTime', 'Count play time', true, {
          keywords: ['time', 'hours', 'break', 'late', 'reminder', 'health'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'The island counts how long you play. Reminders show the bar for a moment, never a notification.' }),
        { key: 'gameBreakAfter', kind: 'select', control: 'steps', document: 'interface', path: 'gameBreakAfter', default: 120,
          label: 'Break reminder', keywords: ['break', 'rest', 'hours', 'reminder'], visibleWhen: { key: 'gamePlayTime', equals: true },
          options: [opt(0, 'Off'), opt(60, '1 h'), opt(90, '1.5 h'), opt(120, '2 h'), opt(180, '3 h')],
          help: 'After this much play without a ten-minute pause, and again after each further stretch. In a game whose adapter reports rounds, it waits for the round to end.' },
        { key: 'gameLateAt', rare: true, kind: 'select', control: 'steps', document: 'interface', path: 'gameLateAt', default: 'off',
          label: 'Late reminder', keywords: ['late', 'night', 'sleep', 'bedtime', 'reminder'], visibleWhen: { key: 'gamePlayTime', equals: true },
          options: [opt('off', 'Off'), opt('22:00', '22:00'), opt('23:00', '23:00'), opt('00:00', '00:00'), opt('01:00', '01:00')],
          help: 'Once a night, when you are still playing at this hour.' },
      ] },
      { id: 'stay-on', label: 'Sleep & background work', items: [
        toggle('gameStayOn', 'interface', 'gameStayOn', 'Stay awake for games & downloads', true, {
          keywords: ['sleep', 'suspend', 'steam', 'download', 'update', 'idle', 'stay awake for games'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'The computer does not go to sleep while a game is open or Steam is downloading one.' }),
        toggle('gameHoldBackground', 'interface', 'gameHoldBackground', 'Hold back background work', true, { rare: true,
          keywords: ['updates', 'wallpaper', 'background', 'stutter', 'download', 'steam'], visibleWhen: { key: 'gameMode', equals: true },
          help: 'Update checks and wallpaper changes wait while a game is open or Steam is downloading.' }),
        { key: 'gameBackgroundShare', kind: 'select', control: 'steps', document: 'interface', path: 'gameBackgroundShare', default: 10,
          label: 'Limit for background services', keywords: ['cpu', 'processor', 'limit', 'background', 'service', 'systemd', 'stutter', 'lag'],
          visibleWhen: { key: 'gameMode', equals: true },
          options: [opt(5, '5%'), opt(10, '10%'), opt(25, '25%'), opt(50, '50%'), opt(0, 'No limit')],
          help: 'The most each background service, such as sync, a bot or a local model, may use while a game is open. Apps you opened and system services are not limited.' },
        toggle('gameDownloads', 'interface', 'gameDownloads', 'Steam downloads on the island', true, {
          keywords: ['steam', 'download', 'update', 'shader', 'progress', 'island'],
          help: 'How far Steam is with downloads and updates, and when it processes shaders, without opening Steam.' }),
      ] },
      { id: 'summary', label: 'After a game', items: [
        toggle('gameSummary', 'interface', 'gameSummary', 'Summary on the island', true, {
          keywords: ['summary', 'stats', 'statistics', 'fps', 'temperature', 'session', 'island', 'clips'],
          help: 'When a game closes: how long you played, the frame rate, the graphics card\'s temperature and how many clips you made. Press it to see the clips.' }),
        toggle('gameFrameStats', 'interface', 'gameFrameStats', 'Measure the frame rate', true, {
          keywords: ['fps', 'frame rate', '1% low', 'lows', 'mangohud', 'benchmark', 'stutter'], visibleWhen: { key: 'gameSummary', equals: true },
          help: 'MangoHud logs every game in the background, without its overlay, so the summary shows the average frame rate and the 1% lows. Pentad adds its launch option to your games for it. Needs mangohud; settings of your own for MangoHud are left alone.' }),
        toggle('gameDiagnostics', 'interface', 'gameDiagnostics', 'Explain crashes and stutters', true, {
          keywords: ['crash', 'stutter', 'lag', 'freeze', 'drops', 'proton', 'wine', 'log', 'report', 'diagnostics', 'vram', 'shader'],
          help: 'While a game is open Pentad notes what else loads the computer and what the game prints. After a crash the island names the likely cause with the last lines of the log, ready to copy into a report; after stutters it says what was busy at that moment. Pentad adds its launch option to your games for it. Nothing leaves the computer, and the notes are deleted after a week.' }),
        toggle('gameSaveBackups', 'interface', 'gameSaveBackups', 'Back up saves before updates', true, {
          keywords: ['save', 'saves', 'backup', 'back up', 'update', 'proton', 'prefix', 'restore', 'progress'],
          help: 'The first time a Steam game starts after it or its Proton was updated, Pentad packs its saves first, to ~/.local/share/pentad/save-backups, and keeps the last five. Pentad adds its launch option to your games for it.' }),
        toggle('gameWeekCard', 'interface', 'gameWeekCard', 'Your week in games on Monday', true, {
          keywords: ['week', 'recap', 'summary', 'stats', 'monday', 'card', 'share', 'play time'],
          help: 'On Monday the island offers a card of last week: hours played, the game you played most, your longest session, clips and highlights. You can save it as a picture or send it to your phone. It needs play time on.' }),
        toggle('gameFriends', 'interface', 'gameFriends', 'Friends playing', false, {
          keywords: ['friends', 'steam', 'online', 'playing', 'together', 'party', 'invite', 'chat'],
          help: 'When a Steam friend starts a game while you are not playing, the island says who and what, and pressing it opens your chat with them. It needs a Steam Web API key (steamcommunity.com/dev/apikey) saved in ~/.config/pentad/steam-api-key; Pentad asks Steam every three minutes.' }),
      ] },
      { id: 'library', label: 'Games shelf', items: [
        { key: 'gameHubShelf', kind: 'select', control: 'segmented', document: 'interface', path: 'gameHubShelf', default: 'covers',
          label: 'Games in the hub', keywords: ['game hub', 'covers', 'box art', 'icons', 'tiles', 'library', 'shelf'],
          options: [opt('covers', 'Covers'), opt('icons', 'Icons')],
          help: 'How the Games page of the game hub shows your games: tall covers, or square tiles.' },
        { key: 'gameHubColour', kind: 'select', control: 'segmented', document: 'interface', path: 'gameHubColour', default: 'game',
          label: 'Colour of a game\'s page', keywords: ['game hub', 'colour', 'color', 'accent', 'theme', 'tint', 'game colour'],
          options: [opt('game', 'From the game'), opt('shell', 'From the shell')],
          help: 'A game\'s page in the hub takes the main colour of the game\'s art, or keeps the shell\'s accent.' },
        toggle('gameHubCutouts', 'interface', 'gameHubCutouts', 'Characters over the frame', true, {
          keywords: ['game hub', 'hero', 'key art', 'character', 'cut out', 'cutout', 'background removal', '3d'],
          help: 'The characters of a game\'s art step out of its frame. Pentad cuts them out on this PC once per game; it needs the cut-out model below.' }),
        { key: 'gameArt', kind: 'text', control: 'panel', panel: 'game-art', label: 'Cut-out model',
          keywords: ['game hub', 'cut out', 'cutout', 'model', 'download', 'rembg'] },
      ] },
      { id: 'apps', label: 'Game detection', items: [
        { key: 'gameApps', kind: 'text', control: 'panel', panel: 'game-apps', label: 'Which apps are games' },
      ] },
      { id: 'stores', label: 'Game stores', items: [
        { key: 'gameStores', kind: 'text', control: 'panel', panel: 'game-stores', label: 'Game stores',
          keywords: ['steam', 'heroic', 'gog', 'amazon', 'lutris', 'epic', 'epic games', 'fortnite', 'launcher', 'store', 'install', 'anti-cheat', 'easy anti-cheat', 'eac', 'secure boot', 'cachyos', 'gaming packages', 'proton'] },
      ] },
      { id: 'profiles', label: 'Per-game settings', items: [
        { key: 'gameProfiles', kind: 'text', control: 'panel', panel: 'game-profiles', label: 'Per-game settings',
          keywords: ['profile', 'per game', 'fsr', 'fps', 'latency', 'steam', 'heroic', 'lutris', 'each game'] },
      ] },
      { id: 'graphics', label: 'Graphics', items: [
        toggle('gameUpscale', 'interface', 'gameUpscale', 'Upscale every game with FSR', false, {
          keywords: ['fsr', 'upscale', 'upscaling', 'super resolution', 'rsr', 'gamescope', 'resolution', 'fps', 'amd', 'adrenalin'],
          help: 'Games render below your screen\'s resolution and FSR sharpens them up to it, through Gamescope, on any graphics card. More frames for a little detail. Starts with the next game. Needs gamescope; on NVIDIA also nvidia-drm with modeset=1. NVIDIA cards get DLSS in the game\'s own settings, which Pentad switches on for Proton games.' }),
        { key: 'gameUpscaleQuality', kind: 'select', control: 'segmented', document: 'interface', path: 'gameUpscaleQuality', default: 'quality',
          label: 'Upscaling quality', keywords: ['fsr', 'quality', 'balanced', 'performance', 'resolution'],
          visibleWhen: { key: 'gameUpscale', equals: true },
          options: [opt('ultra', 'Ultra quality'), opt('quality', 'Quality'), opt('balanced', 'Balanced'), opt('performance', 'Performance')],
          help: 'Quality renders at two thirds of your resolution, Performance at half for the most frames.' },
        { key: 'gameUpscaleSharpness', rare: true, kind: 'integer', control: 'slider', document: 'interface', path: 'gameUpscaleSharpness', default: 50,
          min: 0, max: 100, step: 10, unit: '%', label: 'Sharpness', keywords: ['fsr', 'sharpen', 'sharpness', 'rcas'],
          visibleWhen: { key: 'gameUpscale', equals: true } },
        { key: 'gameFpsLimit', kind: 'select', control: 'dropdown', document: 'interface', path: 'gameFpsLimit', default: 0,
          label: 'Frame limit', keywords: ['fps', 'frame rate', 'limit', 'cap', 'chill', 'power', 'heat', 'fan'],
          options: [opt(0, 'Off'), opt(30, '30 FPS'), opt(40, '40 FPS'), opt(45, '45 FPS'), opt(60, '60 FPS'), opt(72, '72 FPS'),
            opt(90, '90 FPS'), opt(120, '120 FPS'), opt(144, '144 FPS'), opt(165, '165 FPS'), opt(240, '240 FPS')],
          help: 'Fewer frames, less heat and fan noise. Works for Windows games through Proton, and for every game while it is upscaled.' },
        toggle('gameLowLatency', 'interface', 'gameLowLatency', 'Low latency', false, {
          keywords: ['latency', 'input lag', 'anti-lag', 'antilag', 'reflex', 'responsive'],
          help: 'Fewer frames wait in line before the screen, so your input shows sooner. AMD and Intel: Anti-Lag where the driver has it. NVIDIA: Reflex, which you also turn on in the game.' }),
        toggle('gameLatestDlss', 'interface', 'gameLatestDlss', 'Use latest DLSS in Proton', false, {
          keywords: ['dlss', 'nvidia', 'dlss swapper', 'preset', 'ray reconstruction', 'frame generation', 'upscaling', 'newest dlss'],
          help: 'For NVIDIA cards. Games started through Proton use the newest DLSS and its newest preset instead of the one they shipped with. Turn DLSS on in the game itself. Other cards are not affected.' }),
        { key: 'gameScreen', kind: 'select', control: 'dropdown', document: 'interface', path: 'gameScreen', default: '',
          label: 'Screen for games', keywords: ['monitor', 'display', 'screen', 'output', 'second monitor', 'wrong screen', 'primary'],
          options: [opt('', 'Where the game opens')], optionsFrom: 'screens',
          help: 'Games start on this screen and pick its resolution. A game that still opens elsewhere is moved here. Starts with the next game.' },
        toggle('gameFullscreen', 'interface', 'gameFullscreen', 'Always full screen', false, {
          keywords: ['fullscreen', 'full screen', 'borderless', 'windowed', 'window', 'resolution', 'size'],
          help: 'A game\'s window fills its screen as soon as it opens, even when the game starts in a window.' }),
        { key: 'gameLaunch', kind: 'text', control: 'panel', panel: 'game-launch', label: 'Game launchers' },
      ] },
      { id: 'replay', label: 'Clips and recordings', items: [
        toggle('replayBuffer', 'interface', 'replayBuffer', 'Instant replay', false, {
          keywords: ['replay', 'clip', 'highlight', 'record', 'recording', 'video', 'last seconds', 'buffer', 'gpu-screen-recorder', 'relive', 'shadowplay'],
          help: 'Keeps the last moments of the screen ready to save. Alt+F10 saves them as a clip in Videos, Clips; Alt+Z opens the game overlay. The graphics card does the encoding, so games keep their frame rate. Needs gpu-screen-recorder.' }),
        { key: 'replayWhen', kind: 'select', control: 'segmented', document: 'interface', path: 'replayWhen', default: 'games',
          label: 'Keep replay buffer active', keywords: ['replay', 'game', 'always', 'runs'], visibleWhen: { key: 'replayBuffer', equals: true },
          options: [opt('games', 'In games'), opt('always', 'Always')],
          help: 'In games: only while a game is open, also in the background. Always: also while you browse or work, so any moment can become a clip.' },
        toggle('replayIndicator', 'interface', 'replayIndicator', 'Show in the bar', true, {
          keywords: ['replay', 'indicator', 'bar', 'icon', 'privacy', 'recording'], visibleWhen: { key: 'replayBuffer', equals: true },
          help: 'A replay mark next to the status icons while the buffer keeps the screen, so you always know. Click it for the overlay.' }),
        { key: 'replayLength', kind: 'select', control: 'steps', document: 'interface', path: 'replayLength', default: 30,
          label: 'Clip length', keywords: ['replay', 'seconds', 'minutes', 'length', 'duration', 'buffer'], visibleWhen: { key: 'replayBuffer', equals: true },
          options: [opt(15, '15 s'), opt(30, '30 s'), opt(60, '1 min'), opt(120, '2 min'), opt(300, '5 min'),
            opt(600, '10 min'), opt(1200, '20 min'), opt(3600, '1 h'), opt(7200, '2 h')],
          help: 'Up to about 1.5 GB stays in memory; a longer buffer is kept on the disk instead. 1 h and 2 h keep the whole session on the disk: save it from the overlay, then scrub through it and cut what you want. A long buffer on the disk writes to it all the time.' },
        { key: 'replayQuality', rare: true, kind: 'select', control: 'segmented', document: 'interface', path: 'replayQuality', default: 'high',
          label: 'Quality', keywords: ['replay', 'quality', 'bitrate', 'size'],
          options: [opt('standard', 'Standard'), opt('high', 'High'), opt('ultra', 'Ultra')],
          help: 'Higher quality makes larger clips. The bitrate follows the size of your screen.' },
        { key: 'replayFps', rare: true, kind: 'select', control: 'segmented', document: 'interface', path: 'replayFps', default: 60,
          label: 'Frame rate', keywords: ['replay', 'fps', 'frame rate', 'smooth'],
          options: [opt(30, '30'), opt(60, '60'), opt(120, '120')] },
        { key: 'replayCodec', rare: true, kind: 'select', control: 'costCards', document: 'interface', path: 'replayCodec', default: 'h264',
          label: 'Video format', keywords: ['replay', 'codec', 'h264', 'hevc', 'h265', 'av1', 'format'],
          options: [costly('h264', 'H.264', 'Plays everywhere. Largest files.'),
            costly('hevc', 'HEVC', 'Smaller files. Some browsers and chats cannot play it.'),
            costly('av1', 'AV1', 'Smallest files. Needs a recent graphics card.')],
          help: 'H.264 plays everywhere, also in browsers and chat apps. HEVC and AV1 make smaller files; a card that cannot encode the one you pick records H.264 instead (AV1 needs an NVIDIA RTX 40, a Radeon RX 7000 or newer).' },
        toggle('replayAudio', 'interface', 'replayAudio', 'Record sound', true, {
          keywords: ['replay', 'audio', 'sound'],
          help: 'What you hear goes into clips and recordings. Alt+F9 records the whole game, Alt+F1 takes a screenshot of it.' }),
        toggle('replayMic', 'interface', 'replayMic', 'Record the microphone', false, {
          keywords: ['replay', 'microphone', 'mic', 'voice', 'track'],
          help: 'On its own audio track, so a video editor can turn your voice down or remove it.' }),
        toggle('replayShoutMarks', 'interface', 'replayShoutMarks', 'Mark loud moments', false, {
          keywords: ['replay', 'microphone', 'mic', 'shout', 'scream', 'loud', 'mark', 'timeline', 'moment'],
          help: 'When you shout or laugh much louder than the room, the moment gets a mark on the clip\'s timeline, in any game. Only the loudness is measured; nothing is recorded or sent. The microphone stays in use while a game is open.' }),
        toggle('replayMomentFrames', 'interface', 'replayMomentFrames', 'Pictures of moments', true, {
          keywords: ['replay', 'moment', 'picture', 'frame', 'timeline', 'preview', 'mark'],
          help: 'When a moment is marked in a game, a small picture of the screen is kept for the timeline in the game hub until the moment leaves the replay.' }),
        { key: 'replayAudioSource', rare: true, kind: 'select', control: 'costCards', document: 'interface', path: 'replayAudioSource', default: 'everything',
          label: 'Clip audio source', keywords: ['replay', 'audio', 'game sound', 'discord', 'music', 'app audio', 'sound in clips'],
          visibleWhen: { key: 'replayAudio', equals: true },
          options: [costly('everything', 'Everything', 'Voice chat and music are in the clip too.'),
            costly('game', 'Game only', 'Only the game and your microphone.')],
          help: 'Game only leaves out voice chat, music and the browser. Outside games the clip then has no sound except the microphone.' },
        toggle('replayPerGame', 'interface', 'replayPerGame', 'A folder for each game', true, {
          keywords: ['replay', 'folder', 'game', 'sort', 'organize'],
          help: 'Clips, recordings and screenshots made while a game is open go to a folder named after it.' }),
        { key: 'replayFolderLimit', rare: true, kind: 'select', control: 'steps', document: 'interface', path: 'replayFolderLimit', default: 0,
          label: 'Clips folder limit', keywords: ['replay', 'size', 'disk', 'space', 'limit', 'delete', 'cleanup'],
          options: [opt(0, 'No limit'), opt(10, '10 GB'), opt(25, '25 GB'), opt(50, '50 GB'), opt(100, '100 GB'), opt(200, '200 GB')],
          help: 'Above the limit the oldest clips, recordings and screenshots are deleted. Files you made or renamed yourself stay.' },
        toggle('replaySound', 'interface', 'replaySound', 'Sound when saved', true, { rare: true,
          keywords: ['replay', 'sound', 'click', 'shutter', 'feedback'],
          help: 'A short sound when a clip, recording or screenshot is saved, also while the bar is hidden. Its level follows Sound > Interface sounds.' }),
        toggle('replayCopy', 'interface', 'replayCopy', 'Copy new clips', false, { rare: true,
          keywords: ['replay', 'clipboard', 'copy', 'paste', 'discord', 'share'],
          help: 'Every new clip and recording goes on the clipboard as a file, ready to paste into a chat.' }),
        { key: 'videoMarks', rare: true, kind: 'text', control: 'link', action: 'videomarks.open',
          icon: 'material/tools/aspect-ratio-symbolic.svg', label: 'Marks on vertical videos',
          keywords: ['brand', 'watermark', 'logo', 'vertical', 'shorts', 'reels', 'tiktok', 'credit', 'distro', 'stamp', 'caption', 'date'],
          help: 'The game\'s logo, the moment a game adapter caught, Pentad with your system, the date and your own words: place them in Video and audio, Vertical video. Clips from the game hub use the same places.' },
        toggle('replayPrivacy', 'interface', 'replayPrivacy', 'Blur notifications in clips', true, { rare: true,
          keywords: ['privacy', 'private', 'blur', 'notification', 'password', 'popup', 'hide', 'stream'],
          help: 'A notification or password prompt that appeared while a clip or recording was made is blurred out of it before you see it. Takes a few seconds longer to save.' }),
      ] },
      { id: 'highlights', label: 'Automatic highlights', items: [
        { key: 'gameHighlights', kind: 'select', control: 'segmented', document: 'interface', path: 'gameHighlights', default: 'big',
          label: 'Save highlights automatically', keywords: ['highlight', 'auto clip', 'automatic', 'moment', 'ace', 'multikill', 'kills', 'adapter', 'cs2', 'minecraft', 'save by itself'],
          visibleWhen: { key: 'replayBuffer', equals: true },
          options: [opt('off', 'Off'), opt('all', 'Every moment'), opt('big', 'Big moments'), opt('best', 'Only the best')],
          help: 'A game adapter tells Pentad about moments in its game, like an ace or a beaten boss, and a big enough one is saved as a clip without a key. At most one clip every 20 seconds and 20 an hour from each adapter.' },
        { key: 'gameAdapters', kind: 'text', control: 'panel', panel: 'game-adapters', label: 'Game adapters',
          keywords: ['adapter', 'game adapter', 'extension', 'install', 'link', 'cs2', 'counter-strike', 'minecraft', 'gsi', 'highlight'] },
      ] },
    ],
  },
  {
    id: 'screenshots', group: 'behavior', icon: 'material/screenshot-region-symbolic.svg', label: 'Screenshots',
    opens: 'screenshots',
    summary: 'Where captures go and the keys that take them',
    keywords: ['screenshot', 'capture'],
    sections: [
      { id: 'capture', label: 'Capture', items: [
        { key: 'openScreenshotSettings', kind: 'text', control: 'link', action: 'screenshots.open',
          icon: 'material/screenshot-region-symbolic.svg', label: 'Open screenshot settings', keywords: ['screenshot settings'],
          help: 'Folder, saving and the editor keys' },
      ] },
    ],
  },
  {
    id: 'datetime', group: 'system', icon: 'material/tools/schedule-symbolic.svg', label: 'Date & time',
    summary: 'Clock, time zone, calendars and reminders',
    keywords: ['date', 'time', 'timezone', 'time zone', 'ntp', 'clock', '24-hour', 'week', 'calendar', 'caldav', 'ics',
      'reminder', 'events'],
    sections: [
      { id: 'zone', label: 'Time', items: [
        { key: 'datetimePanel', kind: 'text', control: 'panel', panel: 'datetime', label: 'Zone and sync' },
        { key: 'openLanguageFormats', kind: 'text', control: 'link', action: 'settings.language',
          label: 'Language & format settings', icon: 'tabler/scale-symbolic.svg' },
      ] },
      { id: 'calendars', label: 'Calendars',
        help: 'Subscribed events appear in the panel and in Pentad Calendar. Subscribed calendars are read-only.', items: [
        { key: 'calendarsPanel', kind: 'text', control: 'panel', panel: 'calendars', label: 'Calendars' },
      ] },
      { id: 'reminders', half: true, label: 'Reminders', items: [
        toggle('calendarReminders', 'calendars', 'reminders', 'Remind me of events', true,
          { help: 'A notification appears when an event is about to start.' }),
        { key: 'calendarDefaultReminder', kind: 'integer', control: 'slider', document: 'calendars', path: 'defaultReminder',
          default: 10, min: 0, max: 120, step: 5, label: 'Remind before event, min', keywords: ['default reminder, min'],
          help: 'For timed events without a reminder of their own. 0 means only the calendar\'s own reminders.',
          visibleWhen: { key: 'calendarReminders', equals: true } },
      ] },
    ],
  },
  {
    id: 'default-apps', group: 'system', icon: 'material/tools/folder-open-symbolic.svg',
    label: 'Default apps',
    summary: 'Which app opens each kind of file and link',
    keywords: ['default', 'apps', 'applications', 'browser', 'mail', 'open with', 'mime'],
    sections: [
      { id: 'apps', label: 'Open with',
        help: 'Saved through xdg-mime, so other apps follow it too.', items: [
        { key: 'defaultAppsPanel', kind: 'text', control: 'panel', panel: 'default-apps', label: 'Default apps' },
      ] },
      { id: 'recommended', label: 'Recommended apps',
        help: 'The apps Pentad suggests, and what a PC needs for games. Nothing installs before you confirm it.', items: [
        { key: 'recommendedAppsPanel', kind: 'text', control: 'panel', panel: 'recommended-apps', label: 'Recommended apps',
          keywords: ['recommended', 'install', 'file manager', 'media player', 'video', 'terminal', 'shell', 'games', 'steam', 'epic', 'fish', 'kitty', 'firefox', 'nautilus', 'haruna'] },
      ] },
    ],
  },
  {
    id: 'snippets', group: 'system', icon: 'material/tools/text-snippet-symbolic.svg', label: 'Text snippets',
    sidebarParent: 'input',
    summary: 'Type a short keyword and get the whole text',
    keywords: ['snippet', 'text', 'expand', 'expander', 'autotext', 'abbreviation', 'keyword', 'template', 'signature',
      'email', 'address', 'macro', 'replace', 'typing'],
    sections: [
      { id: 'snippets-typing', label: 'Text expansion', items: [
        toggle('snippetsEnabled', 'snippets', 'enabled', 'Expand keywords as you type', true,
          { keywords: ['expand keywords'], help: 'Works in apps that tell the desktop what is in their text field, such as Firefox and GNOME apps. Never in password fields or terminals. Everywhere else, find the snippet in Spotlight.' }),
      ] },
      { id: 'snippets-list', label: 'Snippets', items: [
        { key: 'snippetsPanel', kind: 'text', control: 'panel', panel: 'snippets', label: 'Text snippets', keywords: ['snippets'] },
      ] },
    ],
  },
  {
    id: 'shortcuts', group: 'system', icon: 'material/keyboard-symbolic.svg', label: 'Keyboard shortcuts',
    summary: 'A key for any feature, tool or text action',
    keywords: ['shortcuts', 'keys', 'hotkeys', 'keyboard', 'bind', 'binding', 'global', 'capture', 'screenshot',
      'record', 'translate', 'selected text', 'tools', 'conflict', 'hyprland'],
    sections: [
      { id: 'hotkeys-shell', label: 'Shell',
        help: 'Pentad sets these keys in Hyprland while it runs; your Hyprland config is not changed. '
          + 'A default or a conflict repair uses only a free key.', items: [
        { key: 'hotkeysShell', kind: 'text', control: 'panel', panel: 'hotkeys-shell', label: 'Shell' },
      ] },
      { id: 'hotkeys-capture', label: 'Capture', items: [
        { key: 'hotkeysCapture', kind: 'text', control: 'panel', panel: 'hotkeys-capture', label: 'Capture' },
      ] },
      { id: 'hotkeys-text', label: 'Selected text',
        help: 'Works on the text you selected, or on the clipboard when nothing is selected. The result is copied.', items: [
        { key: 'hotkeysText', kind: 'text', control: 'panel', panel: 'hotkeys-text', label: 'Selected text' },
      ] },
      { id: 'hotkeys-system', half: true, label: 'System', items: [
        { key: 'hotkeysSystem', kind: 'text', control: 'panel', panel: 'hotkeys-system', label: 'System' },
      ] },
      { id: 'hotkeys-tools', label: 'Tools', help: 'Opens the tool in the Tools panel.', items: [
        { key: 'hotkeysTools', kind: 'text', control: 'panel', panel: 'hotkeys-tools', label: 'Tools' },
      ] },
      { id: 'keycaps', label: 'Key appearance', items: [
        { key: 'superKeyLogo', rare: true, kind: 'select', control: 'dropdown', document: 'interface', path: 'superKeyLogo', default: 'pentad',
          label: 'Super key symbol',
          keywords: ['logo', 'tux', 'penguin', 'linux', 'meta', 'windows key', 'cheatsheet', 'submap'],
          options: [opt('pentad', 'Pentad logo'), opt('tux', 'Tux penguin'),
            opt('text', 'The word Super')],
          help: 'How the Super key looks in the shortcut cheatsheet and the submap hint.' },
      ] },
      { id: 'hotkeys-reset', label: 'Reset all shortcuts', items: [
        { key: 'hotkeysReset', kind: 'text', control: 'button', action: 'hotkeys.reset', label: 'Reset all shortcuts', keywords: ['restore default keys'],
          icon: 'material/controls/restart-alt-symbolic.svg', tone: 'danger', help: 'Every shortcut goes back to the one Pentad ships' },
      ] },
    ],
  },
  {
    id: 'system', group: 'system', icon: 'material/shield-symbolic.svg', label: 'Session & performance',
    summary: 'Login, passwords, memory and performance',
    keywords: ['system', 'session', 'restore apps', 'performance', 'speed', 'memory', 'ram', 'zram', 'swap', 'menus', 'experimental',
      'temperature', 'overheating', 'vram', 'warnings',
      'login', 'reopen', 'apps', 'polkit', 'password', 'administrator'],
    sections: [
      { id: 'restore', half: true, label: 'Login', items: [
        { key: 'sessionRestore', kind: 'select', control: 'segmented', document: 'interface', path: 'sessionRestore', default: 'ask',
          label: 'Reopen apps after login', keywords: ['restore', 'session', 'reopen', 'apps', 'workspaces', 'login'],
          options: [opt('off', 'Off'), opt('ask', 'Ask'), opt('auto', 'Always')],
          help: 'Pentad remembers which apps were open on which workspace. After the next login it can start them again and put their windows back.' },
      ] },
      { id: 'admin', half: true, label: 'Administrator rights', items: [
        toggle('polkitAgent', 'interface', 'polkitAgent', 'Ask for the password in Pentad', true, {
          keywords: ['polkit', 'password', 'administrator', 'admin', 'root', 'sudo', 'authentication', 'agent'],
          help: 'When an app or a setting needs administrator rights, Pentad asks for your password. Turn it off to use another polkit agent; only one can serve the session.' }),
      ] },
      { id: 'performance', half: true, label: 'Performance', items: [
        { key: 'barMenus', kind: 'select', control: 'costCards', document: 'interface', path: 'barMenus', default: 'speed',
          label: 'Preload bar menus', keywords: ['bar menus'],
          options: [costly('speed', 'Speed', 'Menus open at once. About 100 MB more memory.'),
            costly('memory', 'Save memory', 'A short wait the first time a menu opens.')],
          help: 'Build bar menus ahead of time so they open instantly. Uses more memory. '
            + 'After switching to Save memory, menus that are already built are released when the shell restarts.' },
      ] },
      { id: 'memory', label: 'Memory',
        help: 'Compressed memory (zram) packs what apps rarely use inside RAM, so the computer stays responsive when memory runs low. Disk swap stays as the fallback.', items: [
        { key: 'zramPanel', kind: 'text', control: 'panel', panel: 'zram', label: 'Compressed memory',
          keywords: ['zram', 'swap', 'compressed', 'compression', 'memory', 'ram', 'lag', 'freeze', 'zstd', 'zram-generator'] },
      ] },
      { id: 'resource-warnings', half: true, label: 'Warnings', items: [
        toggle('resourceWarnings', 'interface', 'resourceWarnings', 'Warn about memory and heat', true, {
          keywords: ['memory', 'ram', 'vram', 'video memory', 'temperature', 'overheating', 'hot', 'cpu', 'gpu', 'fans', 'warning'],
          help: 'A notification when memory or video memory stays over 90%, or the processor or graphics card over 90 °C, for a minute. The same warning comes at most every half hour; during a game it waits in the notification center.' }),
      ] },
      { id: 'experimental', label: 'Experimental',
        help: 'Unfinished features that reach outside Pentad. Turn one off if something misbehaves.', items: [
        { key: 'launchProfiles', kind: 'text', control: 'panel', panel: 'launch-profiles', label: 'Launch profiles in Spotlight',
          keywords: ['isolated', 'sandbox', 'vpn', 'proxy', 'wireguard', 'tailscale', 'vm', 'virtual machine', 'launch profiles'] },
        toggle('dragMotion', 'interface', 'dragMotion', 'Drag motion in every app', false, {
          keywords: ['drag', 'drop', 'tilt', 'lean', 'icon', 'plugin', 'hyprland', 'hyprpm', 'experimental', 'animation'],
          help: 'The dragged icon follows your pointer with a slight tilt. '
            + 'Pentad builds this plugin with a C++ compiler and the Hyprland headers.' }),
        { key: 'dragMotionStatus', kind: 'text', control: 'panel', panel: 'drag-motion', label: 'Drag animation status',
          visibleWhen: { key: 'dragMotion', equals: true } },
      ] },
    ],
  },
  {
    id: 'backup', group: 'system', icon: 'material/screenshot/history-symbolic.svg', label: 'Backup & restore',
    summary: 'Save or restore theme, layout and settings',
    keywords: ['backup', 'restore', 'checkpoint', 'theme', 'layout', 'move to a new computer', 'export', 'import', 'migrate'],
    sections: [
      { id: 'backup', half: true, label: 'Theme & layout checkpoint',
        help: 'A checkpoint saves the current theme and layout.', items: [
        { key: 'checkpoint', kind: 'text', control: 'button', action: 'config.checkpoint',
          icon: 'material/screenshot/save-symbolic.svg', label: 'Save theme and layout', keywords: ['create checkpoint'], help: 'Saves the theme and layout as they are now' },
        { key: 'restore', kind: 'text', control: 'button', action: 'config.restore',
          icon: 'material/screenshot/history-symbolic.svg', tone: 'danger', label: 'Restore theme and layout', keywords: ['restore checkpoint'],
          help: 'Puts back the theme and layout of the last checkpoint' },
      ] },
      { id: 'move', label: 'Settings backup file',
        help: 'One file with your settings, wallpapers and the list of your apps. Passwords and keys are never in it.', items: [
        { key: 'movePanel', kind: 'text', control: 'panel', panel: 'move', label: 'Settings backup file',
          keywords: ['move', 'migrate', 'new computer', 'export', 'import', 'backup', 'restore', 'transfer', 'file', 'copy', 'backup file', 'export or restore settings'] },
      ] },
    ],
  },
  {
    id: 'setup', group: 'system', icon: 'material/activity/check-circle-symbolic.svg', label: 'Setup check',
    summary: 'What Pentad can do, and what still needs setup',
    keywords: ['setup', 'check', 'features', 'broken', 'missing', 'not working', 'problem', 'fix', 'install', 'programs', 'packages',
      'print screen', 'conflict', 'doctor', 'health', 'diagnose'],
    sections: [
      { id: 'setup-list', untitled: true, label: 'Features', items: [
        { key: 'setupCheckPanel', kind: 'text', control: 'panel', panel: 'setup-check', label: 'Features' },
      ] },
      { id: 'setup-notices', half: true, label: 'Setup alerts', items: [
        toggle('setupNotices', 'interface', 'setupNotices', 'Notify me about setup issues', true, {
          keywords: ['notification', 'problem', 'setup', 'tell me about setup problems'],
          help: 'One notification when another shortcut takes a Pentad key, Pentad cannot save to its folder or the keyboard layout changes. Each problem is told once, and never during a game.' }),
      ] },
    ],
  },
  {
    id: 'about', group: 'system', icon: 'pentad/info-symbolic.svg', label: 'About Pentad',
    summary: 'This computer and this copy of Pentad',
    keywords: ['about', 'system', 'hostname', 'kernel', 'cpu', 'memory', 'version', 'uptime', 'welcome', 'tour', 'first start'],
    sections: [
      { id: 'device', label: 'Device', items: [
        { key: 'aboutPanel', kind: 'text', control: 'panel', panel: 'about', label: 'Device details' },
      ] },
      { id: 'tour', label: 'Welcome tour', items: [
        { key: 'welcomeTour', kind: 'text', control: 'link', action: 'welcome.open', label: 'Show the welcome tour',
          icon: 'material/screenshot/near-me-symbolic.svg',
          help: 'The cards from the first start: language, look, keyboard and the keys to know.' },
      ] },
    ],
  },
];
