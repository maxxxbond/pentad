// The selected card is a DRM device id, never its position in a list. A bare GPU
// route means the bar had no card; do not silently substitute card0.
export function streamKey(route) {
    if (['cpu', 'ram', 'network'].includes(route)) return 'system';
    const match = /^gpu:(card[0-9]{1,6})$/.exec(route);
    return match ? match[1] : '';
}

// A DRM card can offer per-client fdinfo without the global AMD-style busy/VRAM
// files used by the historic bar. Let the user pick that exact card explicitly.
export function knownCards(inventory, readings) {
    const measured = Array.isArray(readings) ? readings : [];
    const ids = Array.isArray(inventory) ? inventory : measured.map(card => card.id);
    return [...new Set(ids.filter(id => /^card[0-9]{1,6}$/.test(id)))].slice(0, 16)
        .map(id => measured.find(card => card.id === id) || {id, load: null, memory: null});
}

export const maximumSamples = 61;
export const historyMs = 60000;

export function decodeReport(line, key) {
    if (typeof line !== 'string' || line.length > 512 * 1024) return null;
    let r;
    try { r = JSON.parse(line); } catch (error) { return null; }
    if (r?.version !== 1 || !Number.isSafeInteger(r.time) || r.time < 0) return null;
    const valid = s => ['warming', 'ready', 'unavailable'].includes(s);
    if (key === 'system') {
        if (!valid(r.cpu?.status) || !valid(r.ram?.status) || !valid(r.network?.status)
            || !Array.isArray(r.cpu.groups) || r.cpu.groups.length > 16
            || !Array.isArray(r.ram.processes) || r.ram.processes.length > 80
            || !Array.isArray(r.network.interfaces) || r.network.interfaces.length > 64
            || r.cpu.groups.some(g => !g || typeof g.id !== 'string' || !Array.isArray(g.processes)
                || g.processes.length > 24)) return null;
    } else if (!/^card[0-9]{1,6}$/.test(key) || key !== r.deviceId
        || !valid(r.status) || !Array.isArray(r.rows) || r.rows.length > 32) return null;
    return r;
}

export function appendReport(rows, sample) {
    const last = rows[rows.length - 1];
    // Wall-clock steps are possible after suspend or NTP. Never join two eras.
    if (!last || sample.time < last.time) return [sample];
    if (sample.time === last.time) return rows;
    return rows.filter(s => s.time >= sample.time - historyMs).slice(1 - maximumSamples).concat([sample]);
}
