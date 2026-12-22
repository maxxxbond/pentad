// Reads the active keyboard layout from `hyprctl -j devices`.
// Hyprland reports the layout list per keyboard; the main keyboard is the one the user types on.
export function keyboardLayoutState(text, previous = null) {
    let devices = null;
    // During virtual keyboard setup Hyprland can return incomplete or invalid device data.
    try { devices = JSON.parse(text); } catch (error) { return previous; }
    if (!devices || !Array.isArray(devices.keyboards)) return previous;
    if (devices.keyboards.length === 0) return null;
    const keyboards = devices.keyboards.filter(item => item && typeof item === 'object');
    const keyboard = keyboards.find(item => item.main === true) || keyboards[0];
    if (!keyboard) return previous;
    const codes = String(keyboard.layout || '').split(',').map(code => code.trim());
    const variants = String(keyboard.variant || '').split(',').map(variant => variant.trim());
    const layouts = codes.map((code, index) => ({ index, code, variant: variants[index] || '', label: shortLabel(code, 3) }))
        .filter(layout => layout.code && layout.label);
    const rawIndex = keyboard.active_layout_index;
    const index = rawIndex === null || rawIndex === '' ? -1 : Number(rawIndex);
    const name = typeof keyboard.active_keymap === 'string' && keyboard.active_keymap.trim().toLowerCase() !== 'none'
        ? keyboard.active_keymap : '';
    const active = layouts.find(layout => layout.index === index) || null;
    const label = active ? active.label : shortLabel(name, 2);
    if (!label) return previous;
    return { label, name: name || label, index: active ? index : -1, count: layouts.length, layouts };
}

function shortLabel(text, length) {
    return String(text || '').replace(/[^A-Za-z]/g, '').slice(0, length).toUpperCase();
}

// Human names from the XKB registry (`evdev.lst`): "de" → "German", "de(us)" → "German (US)".
export function keyboardLayoutNames(text) {
    const names = {};
    let section = '';
    for (const line of String(text || '').split('\n')) {
        const header = /^!\s*(\w+)/.exec(line);
        if (header) { section = header[1]; continue; }
        const entry = /^\s+(\S+)\s+(.+?)\s*$/.exec(line);
        if (!entry) continue;
        if (section === 'layout') names[entry[1]] = entry[2];
        else if (section === 'variant') {
            const variant = /^([^:\s]+):\s*(.+)$/.exec(entry[2]);
            if (variant) names[variant[1] + '(' + entry[1] + ')'] = variant[2];
        }
    }
    return names;
}

export function keyboardLayoutName(layout, names) {
    if (!layout) return '';
    const table = names || {};
    return (layout.variant && table[layout.code + '(' + layout.variant + ')']) || table[layout.code] || layout.label;
}

const variantAbbreviations = { dvorak: 'DV', 'dvorak-l': 'DVL', 'dvorak-r': 'DVR', colemak: 'CM',
    'colemak-dh': 'CDH', intl: 'INT', altgr_intl: 'AGR', nodeadkeys: 'ND', phonetic: 'PH' };

// A short status mark is only needed when the ordinary code would be ambiguous. Leave the
// unmodified base layout alone (US vs US·DV), and keep unfamiliar or identical variants distinct.
export function keyboardLayoutMenuRows(layouts, names) {
    if (!Array.isArray(layouts)) return [];
    const groups = new Map(), candidates = new Map();
    const rows = layouts.map(layout => {
        const label = String(layout.label || '').toUpperCase();
        const code = String(layout.code || ''), variant = String(layout.variant || '').toLowerCase();
        // Sway/Niri can supply human keymap names instead of separate code/variant fields.
        const human = /\(([^()]+)\)\s*$/.exec(code);
        const detail = variant || (human ? human[1].toLowerCase() : '');
        const hint = Object.prototype.hasOwnProperty.call(variantAbbreviations, detail) ? variantAbbreviations[detail]
            : detail.replace(/[^a-z0-9]/g, '').slice(0, 3).toUpperCase();
        // Numeric marks are reserved for configured slots; raw variants cannot conflict with them.
        const tag = /^[A-Z]/.test(hint) ? hint : '';
        const candidate = label + (tag ? '·' + tag : '');
        groups.set(label, (groups.get(label) || 0) + 1);
        candidates.set(candidate, (candidates.get(candidate) || 0) + 1);
        let name = keyboardLayoutName(layout, names);
        if (variant && !(names && names[code + '(' + variant + ')'])) name += ' (' + variant + ')';
        else if (!variant && human && name === layout.label) name = code;
        return { index: layout.index, label, name, candidate };
    });
    return rows.map(({ index, label, name, candidate }) => ({ index, label, name,
        barLabel: groups.get(label) === 1 ? label : candidates.get(candidate) === 1
            ? candidate : label + '·' + String(index + 1) }));
}

// The layout reached after `steps` wheel notches; it wraps around like Hyprland's next/prev.
export function keyboardLayoutAfter(index, count, steps) {
    if (!(count > 1) || !Number.isInteger(steps) || steps === 0) return -1;
    const start = index >= 0 && index < count ? index : 0;
    return ((start + steps) % count + count) % count;
}

// Same physical keys on the three letter rows, not phonetic transliteration. A variant
// can move letters (Dvorak, phonetic, …), so never infer one from its base layout.
const qwerty = "qwertyuiop[]asdfghjkl;'zxcvbnm,.";
const keyRows = new Map([
    ['us', qwerty], ['gb', qwerty],
    ['de', 'qwertzuiopü+asdfghjklöäyxcvbnm,.'],
    ['ua', 'йцукенгшщзхїфівапролджєячсмитьбю'],
    ['ru', 'йцукенгшщзхъфывапролджэячсмитьбю'],
]);

// Work only with Desktop's existing main-keyboard snapshot. Do not query or change
// the system layout, infer a language from the UI locale, or retain any typed text.
export function otherLayoutQueries(text, state) {
    if (typeof text !== 'string' || text.length > 64 || !Array.isArray(state?.layouts)) return [];
    const query = text.trim().toLowerCase();
    if (query.length < 2 || !/[a-zа-яіїєäöü]/.test(query)) return [];
    const layouts = state.layouts.slice(0, 4);
    const rows = layout => layout && !layout.variant && keyRows.get(layout.code);
    const from = rows(layouts.find(layout => layout?.index === state.index));
    if (!from) return [];
    const alternatives = [];
    for (const layout of layouts) {
        const to = rows(layout);
        if (!to || to === from) continue;
        let mapped = '';
        for (const key of query) {
            const index = from.indexOf(key);
            if (index >= 0) mapped += to[index];
            else if (/[0-9 ]/.test(key)) mapped += key;
            else return []; // Mixed scripts, paths or an unsupported key.
        }
        if (mapped !== query && !alternatives.includes(mapped)) alternatives.push(mapped);
    }
    return alternatives;
}
