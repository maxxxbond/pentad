const gameClasses = new Set([
    'cs2', 'dota2', 'dota 2', 'dota 2 beta', 'dota', 'eldenring', 'elden ring',
    'helldivers2', 'helldivers 2', 'hades2', 'hades ii', 'r5apex', 'apex legends',
    'cyberpunk2077', 'cyberpunk 2077', 'witcher3', 'the witcher 3', 'starfield',
]);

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
