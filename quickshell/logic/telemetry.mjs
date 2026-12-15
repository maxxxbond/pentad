export function parseCpu(text) {
    const values = /^cpu\s+(.+)$/m.exec(text)?.[1]?.trim().split(/\s+/).slice(0, 8).map(Number);
    if (!values || values.length < 4 || values.some(value => !Number.isFinite(value) || value < 0)) return null;
    return { total: values.reduce((a, b) => a + b, 0), idle: values[3] + (values[4] || 0) };
}

export function cpuUsage(previous, next) {
    if (!previous || !next || next.total <= previous.total || next.idle < previous.idle) return null;
    return Math.max(0, Math.min(1, 1 - (next.idle - previous.idle) / (next.total - previous.total)));
}

export function memoryUsage(text) {
    const total = Number(/^MemTotal:\s+(\d+)\s+kB$/m.exec(text)?.[1]) * 1024;
    const available = Number(/^MemAvailable:\s+(\d+)\s+kB$/m.exec(text)?.[1]) * 1024;
    return Number.isFinite(total) && total > 0 && Number.isFinite(available) && available <= total
        ? { used: total - available, total } : null;
}

export function memoryRatio(memory) {
    return memory && Number.isFinite(memory.total) && memory.total > 0
        && Number.isFinite(memory.used) && memory.used >= 0 && memory.used <= memory.total
        ? memory.used / memory.total : null;
}

export function networkBytes(text) {
    let received = 0, sent = 0, count = 0;
    for (const line of text.split('\n')) {
        const match = /^\s*([^:]+):\s*(.*)$/.exec(line);
        if (!match || match[1].trim() === 'lo') continue;
        const values = match[2].trim().split(/\s+/).map(Number);
        if (values.length < 16 || values.some(value => !Number.isFinite(value) || value < 0)) continue;
        received += values[0]; sent += values[8]; count++;
    }
    return count ? { received, sent } : null;
}

export function gpuSample(id, loadText, usedText, totalText) {
    const number = text => /^\d+$/.test(String(text).trim()) ? Number(String(text).trim()) : NaN;
    const load = number(loadText), used = number(usedText), total = number(totalText);
    return {
        id,
        load: Number.isFinite(load) && load <= 100 ? load / 100 : null,
        memory: Number.isSafeInteger(used) && Number.isSafeInteger(total) && total > 0 && used <= total
            ? { used, total } : null
    };
}

// sysfs files read per DRM card, by sample field.
export const gpuFiles = Object.freeze({ load: 'gpu_busy_percent', used: 'mem_info_vram_used', total: 'mem_info_vram_total' });

// Card directories from a `ls -1` of /sys/class/drm; connectors such as card0-DP-1 are skipped.
export function drmCards(text) {
    return String(text || '').split(/\r?\n/).filter(name => /^card\d+$/.test(name)).sort().slice(0, 16);
}

// Builds per-card samples from this tick's file reads; a card appears only when one of its files was read.
export function gpuSamplesFromReadings(readings) {
    const raw = {};
    for (const reading of readings || []) {
        if (!reading || !reading.ok || !Object.prototype.hasOwnProperty.call(gpuFiles, reading.field)) continue;
        const entry = raw[reading.card] || (raw[reading.card] = { load: '', used: '', total: '' });
        entry[reading.field] = reading.value;
    }
    return Object.keys(raw).sort().map(id => gpuSample(id, raw[id].load, raw[id].used, raw[id].total));
}

// Ticks to skip before reading a file again after `failures` failed reads in a row.
// A single failure retries on the next tick; a file that keeps failing (a runtime-suspended GPU
// refuses reads, Quickshell then logs a warning) is retried at most every 16 ticks.
export function gpuRetryDelay(failures) {
    return failures > 1 ? Math.min(15, 2 ** (failures - 2)) : 0;
}

export function gpuPercent(samples) {
    const loads = samples.map(sample => sample.load).filter(value => Number.isFinite(value));
    return loads.length ? Math.max(...loads) : null;
}

export function rates(previous, next, elapsedSeconds) {
    if (!previous || !next || !(elapsedSeconds > 0) || next.received < previous.received || next.sent < previous.sent) return null;
    return { rxBytesPerSecond: (next.received - previous.received) / elapsedSeconds,
        txBytesPerSecond: (next.sent - previous.sent) / elapsedSeconds };
}

function validRate(bytes) {
    return Number.isFinite(bytes) && bytes >= 0;
}

export function compactByteRate(bytes) {
    if (!validRate(bytes)) return '';
    if (bytes > 0 && bytes < 1) return '<1B';
    const units = ['B', 'K', 'M', 'G', 'T'];
    let value = bytes, unit = 0;
    while (value >= 999.5 && unit < units.length - 1) { value /= 1024; unit++; }
    if (value >= 1000) return '999T+';
    return `${value < 100 && unit > 0 ? value.toFixed(1) : Math.round(value)}${units[unit]}`;
}

export function compactDetailByteRate(bytes) {
    const compact = compactByteRate(bytes);
    return compact ? compact.replace(/\.0(?=[KMGT]$)/, '') + '/s' : '';
}

// Accessible labels use explicit binary units, rather than the space-saving characters in the UI.
export function byteRate(bytes) {
    if (!validRate(bytes)) return '';
    if (bytes > 0 && bytes < 1) return '<1 B/s';
    const units = ['B/s', 'KiB/s', 'MiB/s', 'GiB/s', 'TiB/s', 'PiB/s'];
    let reading = bytes, unit = 0;
    while (reading >= 1024 && unit < units.length - 1) { reading /= 1024; unit++; }
    return `${Number(reading.toFixed(unit > 0 ? 1 : 0))} ${units[unit]}`;
}

// Each direction stands on its own; partial readings must never become a total or a false zero.
export function networkReadings(sample) {
    function reading(bytes) {
        return { compact: compactDetailByteRate(bytes), full: byteRate(bytes) };
    }
    return {
        download: reading(sample?.rxBytesPerSecond),
        upload: reading(sample?.txBytesPerSecond)
    };
}

// How far a bar disc must be from the reading before it moves. A 20 px disc shows a few percent as
// a sliver; letting every one-percent wobble start an animation repaints the bar on almost every
// sample while nothing visible changes. The number beside the disc stays exact.
export const discStep = 0.03;

// The ratio a bar disc shows for `ratio`, given what it shows now (`shown`): whole percent, and
// unchanged until the reading moves `discStep` away, reaches empty or full, or first arrives.
export function discRatio(shown, ratio) {
    if (!Number.isFinite(ratio)) return 0;
    const next = Math.round(Math.max(0, Math.min(1, ratio)) * 100) / 100;
    if (!Number.isFinite(shown) || next === 0 || next === 1) return next;
    return Math.abs(next - shown) >= discStep - 1e-9 ? next : shown;
}
