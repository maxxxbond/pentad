// Pentad's shortcuts for compositors without Hyprland's global shortcuts. There the compositor
// itself owns the keys, so every action of the hotkey registry (logic/hotkeys.mjs) becomes one
// bind in the compositor's own syntax that runs `pentad hotkey <id>`.
import { hyprKeys } from './hotkeys.mjs';

const SWAY_MODS = { SUPER: 'Mod4', CTRL: 'Control', ALT: 'Mod1', SHIFT: 'Shift' };
const NIRI_MODS = { SUPER: 'Super', CTRL: 'Ctrl', ALT: 'Alt', SHIFT: 'Shift' };

function plainArgument(value) {
    return typeof value === 'string' && value !== '' && !/[\0\r\n]/.test(value);
}

// What a bind runs, as an argument list: `launcher` is the pentad command with the options it was
// started with (['pentad'] when installed).
export function hotkeyCommand(launcher, id) {
    const base = Array.isArray(launcher) && launcher.length && launcher.every(plainArgument) ? launcher.slice() : ['pentad'];
    return [base[0], 'hotkey', String(id)].concat(base.slice(1));
}

// The registry's actions that have a key, as [{ id, label, mods, key }] in registry order.
export function bindEntries(actions, effective) {
    const entries = [];
    const taken = new Set();
    for (const item of Array.isArray(actions) ? actions : []) {
        if (!item || typeof item.id !== 'string' || !/^[a-z0-9][a-z0-9:._-]*$/i.test(item.id)) continue;
        const chosen = effective && effective[item.id] ? effective[item.id].combo : '';
        const keys = hyprKeys(chosen || (item.fixed ? item.defaultKeys : ''));
        if (!keys || !/^[A-Za-z0-9_]+$/.test(keys.key)) continue;
        const signature = keys.mods.join('+') + '+' + keys.key.toLowerCase();
        if (taken.has(signature)) continue;
        taken.add(signature);
        entries.push({ id: item.id, label: typeof item.label === 'string' ? item.label : item.id,
            mods: keys.mods, key: keys.key });
    }
    return entries;
}

function shellQuote(argument) {
    return /^[A-Za-z0-9_\/.:=+-]+$/.test(argument) ? argument : '\'' + argument.replace(/'/g, '\'\\\'\'') + '\'';
}

function kdlString(text) {
    return '"' + String(text).replace(/[\\"]/g, '\\$&').replace(/[\r\n]+/g, ' ') + '"';
}

export function swayCombo(entry) {
    // A capital letter is its own keysym in Sway and would need Shift held.
    const key = entry.key.length === 1 ? entry.key.toLowerCase() : entry.key;
    return entry.mods.map(mod => SWAY_MODS[mod]).concat([key]).join('+');
}

// One Sway command per shortcut; they can be sent to a running Sway or kept in its config.
export function swayLines(entries, launcher) {
    return entries.map(entry => 'bindsym --no-warn ' + swayCombo(entry) + ' exec '
        + hotkeyCommand(launcher, entry.id).map(shellQuote).join(' '));
}

export function swayUnbindLines(entries) {
    return entries.map(entry => 'unbindsym ' + swayCombo(entry));
}

// A file for Niri's `include`: one `binds` block.
export function niriConfig(entries, launcher) {
    const lines = entries.map(entry => '    ' + entry.mods.map(mod => NIRI_MODS[mod]).concat([entry.key]).join('+')
        + ' repeat=false hotkey-overlay-title=' + kdlString('Pentad: ' + entry.label) + ' { spawn '
        + hotkeyCommand(launcher, entry.id).map(kdlString).join(' ') + '; }');
    return '// Written by Pentad from Settings > Shortcuts. Changes made here are overwritten.\nbinds {\n'
        + lines.join('\n') + '\n}\n';
}

// A file for MangoWC's `source=`.
export function mangoConfig(entries, launcher) {
    const lines = entries.map(entry => 'bindn=' + (entry.mods.length ? entry.mods.join('+') : 'NONE') + ',' + entry.key
        + ',spawn_shell,' + hotkeyCommand(launcher, entry.id).map(shellQuote).join(' '));
    return '# Written by Pentad from Settings > Shortcuts. Changes made here are overwritten.\n' + lines.join('\n') + '\n';
}

// Where the file for `kind` is kept, under Pentad's own config directory.
export function configFileName(kind) {
    return kind === 'niri' ? 'niri-binds.kdl' : (kind === 'mango' ? 'mango-binds.conf' : (kind === 'sway' ? 'sway-binds.conf' : ''));
}

export function configText(kind, entries, launcher) {
    if (kind === 'niri') return niriConfig(entries, launcher);
    if (kind === 'mango') return mangoConfig(entries, launcher);
    if (kind === 'sway') return '# Written by Pentad from Settings > Shortcuts. Changes made here are overwritten.\n'
        + swayLines(entries, launcher).join('\n') + '\n';
    return '';
}
