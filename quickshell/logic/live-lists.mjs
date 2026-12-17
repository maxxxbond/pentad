// Live device and network lists without stalls.
//
// Native sources (BlueZ while it searches, NetworkManager while it scans, PipeWire while a level
// moves) change many times a second. A QML binding that rebuilds a list on every change hands the
// views a new array each time, and a Repeater over a new array destroys and recreates every row:
// with a few dozen nearby Bluetooth devices that is enough to keep the UI thread busy, so hover,
// animations and the back button stop answering. Two rules keep that work off the screen:
//   1. A service publishes a list only when its content really changed (`signature`), and at most a
//      few times a second (components/SettledValue.qml).
//   2. A view keeps its rows by key and only inserts, removes or moves the ones that changed
//      (`keyedSteps`, components/KeyedRows.qml); a row whose data changed updates in place.

// Live objects (QObject wrappers, functions) are left out of the comparison: they are handles, not data.
function plain(value) {
  if (value === null || typeof value !== 'object') return true;
  if (Array.isArray(value)) return true;
  const proto = Object.getPrototypeOf(value);
  if (proto !== Object.prototype && proto !== null) return false;
  // QML hands QObjects to JavaScript as ordinary-looking objects; their own toString gives them away.
  return value.toString === Object.prototype.toString || proto === null;
}

// A text that is equal for two values with equal content. Keys in `skip` are left out at any depth.
export function signature(value, skip) {
  const skipped = Array.isArray(skip) ? skip : [];
  return JSON.stringify(value === undefined ? null : value, function(key, item) {
    if (key !== '' && skipped.indexOf(key) >= 0) return undefined;
    if (typeof item === 'function') return undefined;
    if (key !== '' && !plain(item)) return undefined;
    return item;
  });
}

// The key of an item: its `id` (or another field), else the item itself when it is a string.
export function itemKey(item, field) {
  if (typeof item === 'string') return item;
  if (!item || typeof item !== 'object') return String(item);
  const value = item[field || 'id'];
  return value === undefined || value === null ? '' : String(value);
}

// Keys in order, each once: a repeated key keeps its first place.
export function uniqueKeys(items, field) {
  const seen = Object.create(null);
  const keys = [];
  for (const item of Array.isArray(items) ? items : []) {
    const key = itemKey(item, field);
    if (key === '' || seen[key]) continue;
    seen[key] = true;
    keys.push(key);
  }
  return keys;
}

// The fewest simple steps that turn the row keys `current` into `next`: removals first (from the
// end), then for each place either a move of a kept row or an insert of a new one. Applying them to
// a list model keeps every surviving row, so its delegate is not rebuilt.
export function keyedSteps(current, next) {
  const steps = [];
  const wanted = Object.create(null);
  for (const key of next) wanted[key] = true;
  const rows = current.slice();
  for (let i = rows.length - 1; i >= 0; i--) {
    if (!wanted[rows[i]]) { steps.push({ op: 'remove', index: i }); rows.splice(i, 1); }
  }
  for (let i = 0; i < next.length; i++) {
    if (rows[i] === next[i]) continue;
    const from = rows.indexOf(next[i], i + 1);
    if (from >= 0) {
      steps.push({ op: 'move', from, to: i });
      rows.splice(i, 0, rows.splice(from, 1)[0]);
    } else {
      steps.push({ op: 'insert', index: i, key: next[i] });
      rows.splice(i, 0, next[i]);
    }
  }
  return steps;
}

// Items by key, for a row that looks up its data by the key it was built for.
export function byKey(items, field) {
  const map = {};
  for (const item of Array.isArray(items) ? items : []) {
    const key = itemKey(item, field);
    if (key !== '' && !Object.prototype.hasOwnProperty.call(map, key)) map[key] = item;
  }
  return map;
}
