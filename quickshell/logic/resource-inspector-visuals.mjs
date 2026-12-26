// The inspector never invents usage. It lays out the bounded sampler's reported CPU shares
// in units of *the whole machine*, not percentages of the processes we could observe.
export const historyMs = 60000;
export const gapMs = 2500;
export const unattributedId = "@unattributed";
export const idleId = "@idle";
export const otherId = "@other";

export function readyCpu(sample) {
    return sample && sample.cpu && sample.cpu.status === "ready" ? sample.cpu : null;
}

export function latest(history) {
    return history.length ? history[history.length - 1] : null;
}

export function sampleAt(history, time) {
    if (time === null || time < 0) return latest(history);
    return history.find(sample => sample.time === time) || latest(history);
}

export function nearestSample(history, time) {
    const sample = history.reduce((best, item) =>
        !best || Math.abs(item.time - time) < Math.abs(best.time - time) ? item : best, null);
    return sample && Math.abs(sample.time - time) <= gapMs / 2 && readyCpu(sample) ? sample : null;
}

// A deterministic color per stable ID survives rank changes across the history.
// Actual process labels remain visible as an independent encoding.
const palette = ["#B6D59D", "#E0B68A", "#91BDB0", "#A9B2D3", "#C6A7B8",
    "#DAD597", "#A7C6D9", "#B6BE98", "#D5A991", "#ACB5C0"];
function colorHash(id) {
    let hash = 2166136261;
    for (const char of String(id)) hash = Math.imul(hash ^ char.charCodeAt(0), 16777619);
    return (hash >>> 0) % palette.length;
}
// Preserve slots for visible trace groups, then resolve collisions for added groups.
// A new process entering the chart cannot acquire the existing group's slot.
export function colorSlots(ids, previous = []) {
    const next = [], used = [];
    const primary = ids.slice(0, palette.length);
    for (const id of primary) {
        const entry = previous.find(row => row.id === id);
        if (entry && !used.includes(entry.slot)) { next.push(entry); used.push(entry.slot); }
    }
    for (const id of primary) {
        if (next.some(row => row.id === id)) continue;
        let slot = 0;
        while (used.includes(slot)) slot++;
        next.push({id,slot}); used.push(slot);
    }
    return next;
}
export function groupColor(id, accent, neutral, slots = []) {
    if (id === idleId) return neutral;
    if (id === unattributedId) return "#7F979F";
    if (id === otherId) return "#D0CCAF";
    const entry = slots.find(row => row.id === id);
    const slot = entry ? entry.slot : colorHash(id);
    return slot === 0 ? accent : palette[slot];
}

export function groups(cpu) {
    if (!cpu || cpu.status !== "ready") return [];
    return cpu.groups.slice().sort((a,b) => b.cpu - a.cpu || a.id.localeCompare(b.id));
}

export function blocks(cpu) {
    if (!cpu || cpu.status !== "ready") return [];
    return [
        ...groups(cpu),
        {id: unattributedId, name: "", cpu: cpu.unattributed},
        {id: idleId, name: "", cpu: cpu.idle}
    ].filter(node => Number.isFinite(node.cpu) && node.cpu > 0);
}

// Capacity is partitioned recursively, separating the idle share first (rather than
// rounding every process to pixels, which can create apparent holes or overlap).
// The area of every leaf is exactly its share of the reported total area.
export function capacityLayout(nodes, width, height) {
    if (!(width > 0 && height > 0)) return [];
    const items = nodes.filter(node => node.cpu > 0 && Number.isFinite(node.cpu));
    const result = [];
    function recurse(parts, x, y, w, h, total) {
        if (!parts.length || total <= 0) return;
        if (parts.length === 1) {
            result.push(Object.assign({}, parts[0], {x, y, w, h}));
            return;
        }
        let split = 1, left = parts[0].cpu;
        while (split < parts.length - 1
            && Math.abs(total / 2 - (left + parts[split].cpu)) < Math.abs(total / 2 - left)) {
            left += parts[split++].cpu;
        }
        const fraction = left / total;
        if (w >= h) {
            recurse(parts.slice(0, split), x, y, w * fraction, h, left);
            recurse(parts.slice(split), x + w * fraction, y, w * (1-fraction), h, total-left);
        } else {
            recurse(parts.slice(0, split), x, y, w, h * fraction, left);
            recurse(parts.slice(split), x, y + h * fraction, w, h * (1-fraction), total-left);
        }
    }
    const total = items.reduce((sum,node) => sum + node.cpu, 0);
    if (total <= 0) return [];
    // A hatched idle section runs along the right side, visible even when the working set is small.
    const idle = items.find(node => node.id === idleId);
    const busy = items.filter(node => node.id !== idleId).sort((a,b) => b.cpu - a.cpu);
    const busyTotal = busy.reduce((sum,node) => sum + node.cpu, 0);
    const busyWidth = width * busyTotal / total;
    recurse(busy, 0, 0, busyWidth, height, busyTotal);
    if (idle) result.push(Object.assign({}, idle, {x: busyWidth, y: 0, w: width-busyWidth, h: height}));
    return result;
}

// Top bands are fixed for the displayed history range, so positions and colors don't
// reshuffle between adjacent samples. Everything else visible in /proc has its own
// "Other processes" band, separate from CPU that couldn't be attributed at all.
export function trace(history) {
    const end = latest(history)?.time || 0;
    const start = end - historyMs;
    const samples = history.filter(sample => sample.time >= start);
    const scores = new Map();
    for (const sample of samples) for (const group of groups(readyCpu(sample)))
        scores.set(group.id, (scores.get(group.id) || 0) + group.cpu);
    const ids = [...scores.keys()].sort((a,b) => scores.get(b) - scores.get(a) || a.localeCompare(b)).slice(0, 7);
    const series = [...ids, otherId, unattributedId];
    const segments = [];
    let segment = [], previous = -Infinity;
    for (const sample of samples) {
        const cpu = readyCpu(sample);
        if (!cpu || sample.time <= previous || sample.time - previous > gapMs) {
            if (segment.length) segments.push(segment);
            segment = [];
        }
        previous = sample.time;
        if (!cpu) continue;
        const values = ids.map(id => cpu.groups.find(group => group.id === id)?.cpu || 0);
        const other = Math.max(0, cpu.groups.reduce((sum,g) => sum + g.cpu,0) - values.reduce((a,b) => a+b,0));
        values.push(other, Math.max(0, cpu.unattributed));
        segment.push({time:sample.time, values, used:cpu.used});
    }
    if (segment.length) segments.push(segment);
    return {start, end, series, segments};
}

export function pct(value) {
    return Number.isFinite(value) ? value.toFixed(1) + "%" : "—";
}

export function bytes(value, rate = false) {
    if (!Number.isFinite(value) || value < 0) return "—";
    const units = ["B", "KiB", "MiB", "GiB", "TiB"];
    let unit = 0;
    while (value >= 1024 && unit < units.length - 1) { value /= 1024; unit++; }
    return value.toFixed(unit > 0 ? 1 : 0) + " " + units[unit] + (rate ? "/s" : "");
}
