// Display arrangement for Settings → Displays and the profiles Pentad restores.
//
// Pentad never edits the Hyprland configuration for this. A change is applied live (`hyprctl eval
// 'hl.monitor{...}'` on a Lua config, `hyprctl keyword monitor ...` on hyprlang) and, once the user keeps
// it, saved in displays.json as a profile for that exact set of connected displays. When the same set
// is connected again, or Hyprland reloads its configuration, Pentad applies the profile again, so the
// laptop on its own and the laptop at the desk each keep their own layout.
//
// An output here is { name, id, label, description, width, height, refresh, x, y, scale, transform,
// enabled, vrr, modes: [{ width, height, refresh }] } in physical pixels; positions are layout pixels.

export const transforms = Object.freeze([0, 1, 2, 3]);
export const vrrValues = Object.freeze([0, 1, 2]);
export const confirmSeconds = 15;
export const maxProfiles = 32;
const scaleCandidates = [1, 1.25, 4 / 3, 1.5, 1.6, 5 / 3, 1.75, 2, 2.25, 2.5, 3];
const snapDistance = 48; // layout pixels within which a dragged display joins an edge
const modePattern = /^(\d{2,5})x(\d{2,5})(?:@(\d+(?:\.\d+)?)(?:Hz)?)?$/i;

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const finite = (value, fallback) => Number.isFinite(Number(value)) ? Number(value) : fallback;
const round2 = value => Math.round(value * 100) / 100;

export function parseMode(text) {
  const match = modePattern.exec(String(text || '').trim());
  if (!match) return null;
  return { width: Number(match[1]), height: Number(match[2]), refresh: match[3] ? round2(Number(match[3])) : 60 };
}

export function modeText(mode) {
  return mode.width + 'x' + mode.height + '@' + Number(mode.refresh).toFixed(2);
}

// The stable identity of a physical display: make, model and serial when the display reports them,
// else the connector name. Profiles are keyed by these, so moving a cable keeps the layout.
export function identity(monitor) {
  const description = String(monitor && monitor.description || '').trim();
  const parts = [monitor && monitor.make, monitor && monitor.model, monitor && monitor.serial]
    .map(part => String(part || '').trim()).filter(part => part !== '' && part !== 'Unknown');
  if (parts.length >= 2) return parts.join(' ');
  return description || String(monitor && monitor.name || '');
}

// hyprctl monitors all -j → outputs, sorted by position so the list reads left to right.
export function outputsFrom(monitors) {
  if (!Array.isArray(monitors)) return [];
  const outputs = [];
  for (const monitor of monitors) {
    if (!isObject(monitor) || !monitor.name) continue;
    const seen = new Set();
    const modes = [];
    for (const text of Array.isArray(monitor.availableModes) ? monitor.availableModes : []) {
      const mode = parseMode(text);
      if (!mode) continue;
      const key = modeText(mode);
      if (seen.has(key)) continue;
      seen.add(key);
      modes.push(mode);
    }
    const width = Math.max(1, Math.round(finite(monitor.width, 1920)));
    const height = Math.max(1, Math.round(finite(monitor.height, 1080)));
    const refresh = round2(finite(monitor.refreshRate, 60));
    if (!modes.some(mode => mode.width === width && mode.height === height && Math.abs(mode.refresh - refresh) < 0.05))
      modes.push({ width, height, refresh });
    modes.sort((a, b) => b.width * b.height - a.width * a.height || b.width - a.width || b.refresh - a.refresh);
    const model = String(monitor.model || '').trim();
    const make = String(monitor.make || '').trim();
    outputs.push({
      name: String(monitor.name),
      id: identity(monitor),
      label: [make, model].filter(part => part && part !== 'Unknown').join(' ') || String(monitor.name),
      description: String(monitor.description || ''),
      width, height, refresh,
      x: Math.round(finite(monitor.x, 0)),
      y: Math.round(finite(monitor.y, 0)),
      scale: Math.round(finite(monitor.scale, 1) * 1e6) / 1e6 || 1,
      transform: transforms.includes(Number(monitor.transform) % 4) ? Number(monitor.transform) % 4 : 0,
      enabled: monitor.disabled !== true,
      vrr: monitor.vrr === true ? 1 : vrrValues.includes(Number(monitor.vrr)) ? Number(monitor.vrr) : 0,
      modes,
    });
  }
  return outputs.sort((a, b) => Number(b.enabled) - Number(a.enabled) || a.x - b.x || a.y - b.y || a.name.localeCompare(b.name));
}

// Resolutions offered for an output, largest first, each once.
export function resolutions(output) {
  const seen = new Set();
  const list = [];
  for (const mode of output && output.modes || []) {
    const key = mode.width + 'x' + mode.height;
    if (seen.has(key)) continue;
    seen.add(key);
    list.push({ width: mode.width, height: mode.height });
  }
  return list;
}

// Refresh rates offered at one resolution, fastest first.
export function refreshRates(output, width, height) {
  const rates = (output && output.modes || [])
    .filter(mode => mode.width === width && mode.height === height)
    .map(mode => mode.refresh);
  return Array.from(new Set(rates)).sort((a, b) => b - a);
}

// Scales Hyprland accepts as they are: the layout size stays a whole number of pixels both ways.
export function scales(width, height) {
  const valid = scaleCandidates.filter(scale => {
    const w = width / scale, h = height / scale;
    return Math.abs(w - Math.round(w)) < 0.01 && Math.abs(h - Math.round(h)) < 0.01;
  });
  return Array.from(new Set(valid.concat([1, 2]))).sort((a, b) => a - b);
}

// A sensible scale for a size: about 1 for ordinary desktop pixels, larger on dense panels.
export function suggestedScale(width, height) {
  const list = scales(width, height);
  const target = width >= 3800 ? 2 : width >= 2800 ? 1.5 : width >= 2500 && height >= 1600 ? 1.25 : 1;
  return list.reduce((best, scale) => Math.abs(scale - target) < Math.abs(best - target) ? scale : best, list[0] || 1);
}

// The size an output takes in the layout: rotated a quarter turn swaps the sides, scale shrinks both.
export function layoutSize(output) {
  const turned = Number(output.transform) % 2 === 1;
  const width = turned ? output.height : output.width;
  const height = turned ? output.width : output.height;
  const scale = Number(output.scale) > 0 ? Number(output.scale) : 1;
  return { width: Math.round(width / scale), height: Math.round(height / scale) };
}

function rect(output) {
  const size = layoutSize(output);
  return { x: output.x, y: output.y, width: size.width, height: size.height };
}

function overlaps(a, b) {
  return a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
}

function touches(a, b) {
  const sideBySide = (a.x + a.width === b.x || b.x + b.width === a.x) && a.y < b.y + b.height && b.y < a.y + a.height;
  const stacked = (a.y + a.height === b.y || b.y + b.height === a.y) && a.x < b.x + b.width && b.x < a.x + a.width;
  return sideBySide || stacked;
}

// Moves the layout so its top-left display starts at 0x0, as Hyprland expects.
export function normalized(outputs) {
  const active = outputs.filter(output => output.enabled);
  if (active.length === 0) return outputs.map(output => Object.assign({}, output));
  const minX = Math.min(...active.map(output => output.x));
  const minY = Math.min(...active.map(output => output.y));
  return outputs.map(output => output.enabled ? Object.assign({}, output, { x: output.x - minX, y: output.y - minY })
    : Object.assign({}, output));
}

// The free spots for one display around a point: touching another display, overlapping none, with
// edges and centres snapped when they are close. Empty when the display is alone or unknown.
function freeSpots(outputs, name, x, y) {
  const moving = outputs.find(output => output.name === name);
  if (!moving) return [];
  const others = outputs.filter(output => output.enabled && output.name !== name).map(rect);
  const size = layoutSize(moving);
  const candidates = [];
  for (const other of others) {
    const alongX = [x, other.x, other.x + other.width - size.width, other.x + Math.round((other.width - size.width) / 2)];
    const alongY = [y, other.y, other.y + other.height - size.height, other.y + Math.round((other.height - size.height) / 2)];
    for (const cy of alongY) {
      candidates.push({ x: other.x - size.width, y: cy });
      candidates.push({ x: other.x + other.width, y: cy });
    }
    for (const cx of alongX) {
      candidates.push({ x: cx, y: other.y - size.height });
      candidates.push({ x: cx, y: other.y + other.height });
    }
  }
  const snap = (value, targets) => {
    const near = targets.find(target => Math.abs(target - value) <= snapDistance);
    return near === undefined ? value : near;
  };
  // Not Array.prototype.flatMap: the QML engine does not have it.
  const edgesX = [], edgesY = [];
  for (const other of others) {
    edgesX.push(other.x, other.x + other.width - size.width);
    edgesY.push(other.y, other.y + other.height - size.height);
  }
  const spots = [];
  for (const raw of candidates) {
    const spot = { x: Math.round(snap(raw.x, edgesX)), y: Math.round(snap(raw.y, edgesY)), width: size.width, height: size.height };
    if (others.some(other => overlaps(spot, other))) continue;
    if (!others.some(other => touches(spot, other))) continue;
    spots.push(spot);
  }
  return spots;
}

function nearest(spots, x, y) {
  let best = null;
  for (const spot of spots) {
    const distance = Math.hypot(spot.x - x, spot.y - y);
    if (!best || distance < best.distance) best = { x: spot.x, y: spot.y, distance };
  }
  return best;
}

// Drag magnet: the hit radius is supplied in layout coordinates by the scaled canvas.
// Keep the same neighbour and side for a slightly wider radius so the guide does not
// flicker at the boundary. The release position can be used as-is by placed().
export function magnetSpot(outputs, name, x, y, radius, held = null) {
  const output = outputs.find(item => item.enabled && item.name === name);
  if (!output || ![x, y, radius].every(Number.isFinite) || radius <= 0) return null;
  const { width, height } = layoutSize(output);
  const others = outputs.filter(item => item.enabled && item.name !== name)
    .map(item => Object.assign(rect(item), { name: item.name }));
  let best = null, sticky = null;
  for (const other of others) {
    for (const [side, vertical, line, fixed] of [
      ['left', true, other.x, other.x - width],
      ['right', true, other.x + other.width, other.x + other.width],
      ['up', false, other.y, other.y - height],
      ['down', false, other.y + other.height, other.y + other.height],
    ]) {
      const wasHeld = held?.neighbour === other.name && held?.side === side;
      const gap = Math.abs((vertical ? x : y) - fixed);
      if (gap > radius * (wasHeld ? 1.55 : 1)) continue;
      const loose = vertical ? y : x;
      const start = vertical ? other.y : other.x;
      const length = vertical ? other.height : other.width;
      const own = vertical ? height : width;
      const corners = [start, start + length - own, start + (length - own) / 2]
        .filter(value => Math.abs(value - loose) <= radius * 0.6)
        .sort((a, b) => Math.abs(a - loose) - Math.abs(b - loose));
      for (const along of corners.concat([loose])) {
        const spot = { x: vertical ? fixed : Math.round(along),
          y: vertical ? Math.round(along) : fixed, width, height };
        if (!touches(spot, other) || others.some(item => overlaps(spot, item))) continue;
        const axisStart = vertical ? spot.y : spot.x;
        const result = { x: spot.x, y: spot.y, neighbour: other.name, side, vertical, line,
          start: Math.max(start, axisStart), end: Math.min(start + length, axisStart + own) };
        if (wasHeld) sticky = result;
        const distance = Math.hypot(spot.x - x, spot.y - y);
        const seam = result.end - result.start;
        const key = other.name + ':' + side;
        if (gap <= radius && (!best || distance < best.distance
            || (distance === best.distance && (seam > best.seam || (seam === best.seam && key < best.key)))))
          best = { distance, seam, key, result };
        break;
      }
    }
  }
  return sticky || best?.result || null;
}

function moved(outputs, name, spot) {
  return normalized(outputs.map(output => output.name === name ? Object.assign({}, output, { x: spot.x, y: spot.y }) : output));
}

// Where a dragged display lands: the free spot touching another display that is nearest to the drop,
// edges and centres snapping when they are close. A display alone stays at the origin.
export function placed(outputs, name, x, y) {
  const moving = outputs.find(output => output.name === name);
  if (!moving) return outputs;
  const others = outputs.filter(output => output.enabled && output.name !== name).map(rect);
  if (others.length === 0) return moved(outputs, name, { x: 0, y: 0 });
  // An exact, valid preview already touches a real edge. Don't snap it again
  // against another monitor's alignment or the tile would jump on release.
  const atContact = Object.assign(layoutSize(moving), { x, y });
  if (others.some(other => touches(atContact, other)) && !others.some(other => overlaps(atContact, other)))
    return moved(outputs, name, atContact);
  const best = nearest(freeSpots(outputs, name, x, y), x, y);
  return best ? moved(outputs, name, best) : outputs;
}

export const sides = Object.freeze(["left", "right", "up", "down"]);

// The keyboard's way to arrange: the display goes to one side of all the others ("left" puts it
// left of every other display), into the free spot there that is nearest to where it stands. A
// display that is alone, or already the only one on that side, stays where it is.
export function movedToSide(outputs, name, side) {
  const moving = outputs.find(output => output.name === name);
  if (!moving || !moving.enabled || !sides.includes(side)) return outputs;
  const others = outputs.filter(output => output.enabled && output.name !== name).map(rect);
  if (others.length === 0) return outputs;
  const beyond = {
    left: spot => spot.x + spot.width <= Math.min(...others.map(other => other.x)),
    right: spot => spot.x >= Math.max(...others.map(other => other.x + other.width)),
    up: spot => spot.y + spot.height <= Math.min(...others.map(other => other.y)),
    down: spot => spot.y >= Math.max(...others.map(other => other.y + other.height)),
  }[side];
  const best = nearest(freeSpots(outputs, name, moving.x, moving.y).filter(beyond), moving.x, moving.y);
  return best ? moved(outputs, name, best) : outputs;
}

// After a size change (resolution, scale, rotation) neighbours to the right and below move with the
// edge they touched, so the layout stays joined without overlaps.
export function reflowed(outputs, name, before) {
  const changed = outputs.find(output => output.name === name);
  if (!changed || !before) return normalized(outputs);
  const after = rect(changed);
  const dx = after.width - before.width;
  const dy = after.height - before.height;
  const moved = outputs.map(output => {
    if (output.name === name || !output.enabled) return output;
    const other = rect(output);
    let x = output.x, y = output.y;
    if (dx !== 0 && other.x >= before.x + before.width) x += dx;
    if (dy !== 0 && other.y >= before.y + before.height) y += dy;
    return x === output.x && y === output.y ? output : Object.assign({}, output, { x, y });
  });
  return normalized(moved);
}

export function withChange(outputs, name, change) {
  const current = outputs.find(output => output.name === name);
  if (!current) return outputs;
  const before = rect(current);
  let next = outputs.map(output => output.name === name ? Object.assign({}, output, change) : output);
  if ('enabled' in change && change.enabled && !current.enabled) {
    const right = Math.max(0, ...next.filter(output => output.enabled && output.name !== name).map(output => rect(output).x + rect(output).width));
    next = next.map(output => output.name === name ? Object.assign({}, output, { x: right, y: 0 }) : output);
    return normalized(next);
  }
  if ('width' in change || 'height' in change || 'scale' in change || 'transform' in change) {
    const fixed = next.find(output => output.name === name);
    const valid = scales(fixed.width, fixed.height);
    if (!valid.some(scale => Math.abs(scale - fixed.scale) < 0.005)) {
      const scale = valid.reduce((best, item) => Math.abs(item - fixed.scale) < Math.abs(best - fixed.scale) ? item : best, valid[0]);
      next = next.map(output => output.name === name ? Object.assign({}, output, { scale }) : output);
    }
    return reflowed(next, name, before);
  }
  return next;
}

// Why the layout cannot be applied, or '' when it can.
export function problem(outputs) {
  const active = outputs.filter(output => output.enabled);
  if (active.length === 0) return 'no-display';
  const rects = active.map(rect);
  for (let i = 0; i < rects.length; i++)
    for (let j = i + 1; j < rects.length; j++)
      if (overlaps(rects[i], rects[j])) return 'overlap';
  return '';
}

export function sameLayout(a, b) {
  if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false;
  const keys = ['enabled', 'width', 'height', 'x', 'y', 'transform', 'vrr'];
  return a.every(output => {
    const other = b.find(item => item.name === output.name);
    return other && keys.every(key => output[key] === other[key])
      && Math.abs(output.refresh - other.refresh) < 0.05 && Math.abs(output.scale - other.scale) < 0.005;
  });
}

function luaString(value) {
  return '"' + String(value).replace(/\\/g, '\\\\').replace(/"/g, '\\"').replace(/\n/g, ' ') + '"';
}

function scaleText(scale) {
  return String(Math.round(Number(scale) * 1e6) / 1e6);
}

// The hyprctl argument list that applies one output.
export function command(output, usingLua) {
  const mode = output.width + 'x' + output.height + '@' + Number(output.refresh).toFixed(2);
  const position = output.x + 'x' + output.y;
  if (usingLua) {
    const fields = output.enabled
      ? ['output = ' + luaString(output.name), 'mode = ' + luaString(mode), 'position = ' + luaString(position),
        'scale = ' + scaleText(output.scale), 'transform = ' + Number(output.transform), 'vrr = ' + Number(output.vrr)]
      : ['output = ' + luaString(output.name), 'disabled = true'];
    return ['hyprctl', 'eval', 'hl.monitor({ ' + fields.join(', ') + ' })'];
  }
  const value = output.enabled
    ? [output.name, mode, position, scaleText(output.scale), 'transform', String(Number(output.transform)), 'vrr', String(Number(output.vrr))].join(',')
    : output.name + ',disable';
  return ['hyprctl', 'keyword', 'monitor', value];
}

// Enabled outputs first, so a display that is switched off never leaves the session without one.
export function commands(outputs, usingLua) {
  return outputs.slice().sort((a, b) => Number(b.enabled) - Number(a.enabled)).map(output => command(output, usingLua));
}

// ---- profiles (displays.json) ----

export function profileKey(outputs) {
  return Array.from(new Set(outputs.map(output => output.id || output.name))).sort().join(' + ');
}

function storedOutput(output) {
  return { enabled: !!output.enabled, width: output.width, height: output.height, refresh: output.refresh,
    x: output.x, y: output.y, scale: output.scale, transform: output.transform, vrr: output.vrr };
}

export function validStoredOutput(value) {
  if (!isObject(value) || typeof value.enabled !== 'boolean') return false;
  const whole = key => Number.isInteger(value[key]);
  return whole('width') && whole('height') && value.width > 0 && value.height > 0 && value.width <= 16384 && value.height <= 16384
    && typeof value.refresh === 'number' && value.refresh > 0 && value.refresh < 1000
    && whole('x') && whole('y') && Math.abs(value.x) <= 65536 && Math.abs(value.y) <= 65536
    && typeof value.scale === 'number' && value.scale >= 0.25 && value.scale <= 4
    && transforms.includes(value.transform) && vrrValues.includes(value.vrr);
}

export function validProfiles(value) {
  if (!isObject(value)) return false;
  const entries = Object.entries(value);
  return entries.length <= maxProfiles && entries.every(([key, profile]) => key.length > 0 && key.length <= 1024
    && isObject(profile) && isObject(profile.outputs) && Object.keys(profile.outputs).length <= 16
    && Object.values(profile.outputs).every(validStoredOutput)
    && (profile.saved === undefined || typeof profile.saved === 'string'));
}

// The profiles after keeping `outputs`; the oldest profile goes once there are too many.
export function withProfile(profiles, outputs, savedAt) {
  const next = Object.assign({}, isObject(profiles) ? profiles : {});
  const stored = {};
  for (const output of outputs) stored[output.id || output.name] = storedOutput(output);
  next[profileKey(outputs)] = { saved: String(savedAt || ''), outputs: stored };
  const keys = Object.keys(next);
  if (keys.length > maxProfiles) {
    keys.sort((a, b) => String(next[a].saved).localeCompare(String(next[b].saved)));
    for (const key of keys.slice(0, keys.length - maxProfiles)) delete next[key];
  }
  return next;
}

// The outputs as the saved profile for this set of displays wants them, or null when there is none.
// A saved mode the display no longer offers keeps the current mode.
export function fromProfile(profiles, outputs) {
  if (!isObject(profiles)) return null;
  const profile = profiles[profileKey(outputs)];
  if (!isObject(profile) || !isObject(profile.outputs)) return null;
  const next = outputs.map(output => {
    const stored = profile.outputs[output.id || output.name];
    if (!validStoredOutput(stored)) return output;
    const offered = output.modes.some(mode => mode.width === stored.width && mode.height === stored.height
      && Math.abs(mode.refresh - stored.refresh) < 0.05);
    const size = offered ? { width: stored.width, height: stored.height, refresh: stored.refresh }
      : { width: output.width, height: output.height, refresh: output.refresh };
    return Object.assign({}, output, size, { enabled: stored.enabled, x: stored.x, y: stored.y,
      scale: stored.scale, transform: stored.transform, vrr: stored.vrr });
  });
  if (problem(next)) return null;
  return normalized(next);
}
