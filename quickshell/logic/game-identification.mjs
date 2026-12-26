const gameClasses = new Set([
    'cs2', 'dota2', 'dota 2', 'dota 2 beta', 'dota', 'eldenring', 'elden ring',
    'helldivers2', 'helldivers 2', 'hades2', 'hades ii', 'r5apex', 'apex legends',
    'cyberpunk2077', 'cyberpunk 2077', 'witcher3', 'the witcher 3', 'starfield',
]);

// Launchers, stores and settings tools that carry the Game category without being a game. Matched
// against a desktop id (with or without .desktop) or a window class, which may differ from the id.
const gameTools = new RegExp('^(?:' + [
    'steam|com\\.valvesoftware\\.steam|steam-native|steam-runtime|steamwebhelper',
    'heroic|com\\.heroicgameslauncher\\.hgl|lutris|net\\.lutris\\.lutris',
    'pentad-epic-games-launcher|epicgameslauncher|io\\.github\\.faugus\\.faugus-launcher|faugus-launcher',
    'com\\.usebottles\\.bottles|bottles|itch|io\\.itch\\.itch|org\\.prismlauncher\\.prismlauncher|prismlauncher',
    'minigalaxy|io\\.github\\.sharkwouter\\.minigalaxy|gamehub|com\\.github\\.tkashkin\\.gamehub|org\\.pentad\\.multibox',
    'goverlay|io\\.github\\.benjamimgois\\.goverlay|kcm_gamecontroller|.*gamecontroller.*|.*joystick.*',
    'protonup-qt|net\\.davidotek\\.pupgui2|piper|org\\.freedesktop\\.piper|oversteer|io\\.github\\.berarma\\.oversteer',
].join('|') + ')(?:\\.desktop)?$', 'i');
export function isGameTool(id) {
    return gameTools.test(String(id || '').trim());
}

// The person's own rules (interface.gameRules: "<class>": "game" | "never"), set by the game mode
// service. A module is one instance per engine, so the overview, the switcher and the Play space all
// follow the same answer.
let personRules = {};
export function configureGameRules(rules) {
    personRules = rules !== null && typeof rules === 'object' && !Array.isArray(rules) ? rules : {};
}

// Window class beginnings that installed game adapters claim (logic/game-adapters.mjs
// windowPrefixes), set by services/GameAdapters.qml: Minecraft's class carries its version.
let adapterPrefixes = [];
export function configureAdapterGames(prefixes) {
    adapterPrefixes = Array.isArray(prefixes) ? prefixes.filter(item => typeof item === 'string' && item.length >= 3) : [];
}

export function isRecognizedGameClass(appClass) {
    const normalized = String(appClass || '').trim().toLocaleLowerCase();
    const rule = personRules[normalized];
    if (rule === 'never') return false;
    if (rule === 'game') return true;
    return /^steam_app_\d+$/.test(normalized) || normalized === 'gamescope' || gameClasses.has(normalized)
        || adapterPrefixes.some(prefix => normalized.indexOf(prefix) === 0);
}
