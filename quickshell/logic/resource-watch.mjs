// Warnings when the computer runs short for a while (services/ResourceWatch.qml): memory or video
// memory nearly full, or the processor or graphics card running hot. A reading must stay over its
// limit for a minute before it counts, it ends only once it drops a little below (so a value that
// hovers at the limit does not warn twice), and the same kind warns at most every half hour.
// Readings come from /proc/meminfo and the sysfs files `pentad_game_stats.py sensors` finds.

export const sampleSeconds = 15;
export const sustainMs = 60 * 1000;
export const cooldownMs = 30 * 60 * 1000;
// [over, back to normal]: ratios for memory, °C for temperatures.
export const limits = Object.freeze({
  memory: [0.9, 0.85],
  vram: [0.9, 0.85],
  'cpu-temp': [90, 85],
  'gpu-temp': [90, 85],
});
export const kinds = Object.freeze(Object.keys(limits));

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

// The sensor files from the helper's JSON; anything missing or odd becomes ''.
export function parseSensors(text) {
  let value = null;
  try { value = JSON.parse(String(text || '')); } catch (error) { value = null; }
  const file = key => isObject(value) && typeof value[key] === 'string' && value[key].startsWith('/sys/') ? value[key] : '';
  return { vramUsed: file('vramUsed'), vramTotal: file('vramTotal'), gpuTemp: file('gpuTemp'), cpuTemp: file('cpuTemp') };
}

const integer = text => /^\d+$/.test(String(text || '').trim()) ? Number(String(text).trim()) : NaN;

// One reading: a ratio or °C per kind, null where the computer gives none.
export function sample({ meminfo = '', vramUsed = '', vramTotal = '', gpuTemp = '', cpuTemp = '' } = {}) {
  const total = Number(/^MemTotal:\s+(\d+)\s+kB$/m.exec(meminfo)?.[1]);
  const available = Number(/^MemAvailable:\s+(\d+)\s+kB$/m.exec(meminfo)?.[1]);
  const used = integer(vramUsed), size = integer(vramTotal);
  const celsius = text => { const value = integer(text); return value > 1000 && value < 150000 ? value / 1000 : null; };
  return {
    memory: total > 0 && available >= 0 && available <= total ? (total - available) / total : null,
    vram: size > 0 && used >= 0 && used <= size ? used / size : null,
    'cpu-temp': celsius(cpuTemp),
    'gpu-temp': celsius(gpuTemp),
  };
}

export function emptyState() {
  return { since: {}, warned: {} };
}

// Folds one reading into the state. Returns the next state and the kinds to warn about now, each
// with its value.
export function step(state, reading, now) {
  const before = isObject(state) ? state : emptyState();
  const since = Object.assign({}, before.since), warned = Object.assign({}, before.warned), warnings = [];
  for (const kind of kinds) {
    const value = isObject(reading) ? reading[kind] : null;
    const [over, normal] = limits[kind];
    if (typeof value !== 'number' || !Number.isFinite(value) || value < normal) { delete since[kind]; continue; }
    if (value < over && since[kind] === undefined) continue;
    if (since[kind] === undefined) since[kind] = now;
    if (now - since[kind] >= sustainMs && (warned[kind] === undefined || now - warned[kind] >= cooldownMs)) {
      warned[kind] = now;
      warnings.push({ kind, value });
    }
  }
  return { state: { since, warned }, warnings };
}

// The notification for one warning; `text` translates (services.text).
export function warningMessage(warning, text) {
  const t = typeof text === 'function' ? text : (source, args) => String(source).replace(/\{(\w+)\}/g, (m, k) => args && k in args ? args[k] : m);
  const value = warning && Number.isFinite(warning.value) ? warning.value : 0;
  const percent = `${Math.round(value * 100)}%`, degrees = `${Math.round(value)} °C`;
  switch (warning && warning.kind) {
  case 'memory':
    return { title: t('Memory almost full'), icon: 'dialog-warning',
      body: t('{percent} of the memory has been in use for a minute. Closing an app or browser tabs frees some.', { percent }) };
  case 'vram':
    return { title: t('Video memory almost full'), icon: 'dialog-warning',
      body: t('{percent} of the video memory has been in use for a minute. Games and video may stutter until some is free.', { percent }) };
  case 'cpu-temp':
    return { title: t('Processor running hot'), icon: 'dialog-warning',
      body: t('{degrees} for a minute. Check that the fans spin and the vents are clear.', { degrees }) };
  case 'gpu-temp':
    return { title: t('Graphics card running hot'), icon: 'dialog-warning',
      body: t('{degrees} for a minute. Check that the fans spin and the vents are clear.', { degrees }) };
  default:
    return null;
  }
}
