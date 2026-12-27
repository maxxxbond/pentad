import { overnightEnds } from './bar-tools.mjs';
import { lockCommand as sessionLockCommand } from './session-actions.mjs';
import { parseDdcBus } from './brightness.mjs';

export { overnightEnds, parseDdcBus };

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const defaultEnd = '08:00';

// Epoch ms of the next local occurrence of the chosen time, strictly after nowMs; 0 means no end.
export function endTimestamp(choice, nowMs) {
  if (choice === 'none') return 0;
  const [hours, minutes] = (overnightEnds.includes(choice) ? choice : defaultEnd).split(':').map(Number);
  const end = new Date(nowMs);
  end.setHours(hours, minutes, 0, 0);
  if (end.getTime() <= nowMs) end.setDate(end.getDate() + 1);
  return end.getTime();
}

export const remainingSeconds = (endsAt, nowMs) => endsAt === 0 ? 0 : Math.max(1, Math.ceil((endsAt - nowMs) / 1000));
export const isExpired = (endsAt, nowMs) => endsAt > 0 && nowMs >= endsAt;

// systemd-inhibit starts its child only once logind granted the lock, so the child's `ready` line
// confirms the block. setpriv (util-linux), when present, kills the inhibitor if the shell dies;
// systemd-inhibit then ends its child too.
export const inhibitReady = 'ready';
const deathSignal = 'if command -v setpriv >/dev/null 2>&1; then exec setpriv --pdeathsig KILL "$@"; fi; exec "$@"';

export function inhibitCommand(seconds) {
  const length = Number.isInteger(seconds) && seconds > 0 && seconds <= 86400 ? String(seconds) : 'infinity';
  return ['sh', '-c', deathSignal, 'overnight', 'systemd-inhibit', '--what=sleep', '--mode=block', '--who=Pentad',
    '--why=Overnight mode', 'sh', '-c', `echo ${inhibitReady}; exec sleep "$1"`, 'overnight', length];
}

// A small read-only inventory. USB/HID vendor IDs are evidence of presence, never
// a compatibility claim. No bus scan, module load, server start or device write.
const lightingProbe = `import json, os, re, shutil, sys
from pathlib import Path
vendors = set()
complete = True
try:
    usb = Path("/sys/bus/usb/devices")
    hid = Path("/sys/bus/hid/devices")
    complete = usb.is_dir() and hid.is_dir()
    for path in list(usb.glob("*/idVendor"))[:512]:
        try:
            code = path.read_text().strip().lower()
            if re.fullmatch(r"[0-9a-f]{4}", code):
                vendors.add(code)
        except OSError:
            complete = False
    for path in list(hid.iterdir())[:512]:
        match = re.match(r"[0-9a-fA-F]{4}:([0-9a-fA-F]{4}):", path.name)
        if match:
            vendors.add(match.group(1).lower())
except OSError:
    complete = False
profiles = "unknown"
try:
    cfg = Path(os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config"))
    names = sys.argv[1:3]
    if cfg.is_absolute() and len(names) == 2 and all(re.fullmatch(r"[A-Za-z0-9_ .-]{1,64}", n) for n in names):
        count = sum((cfg / "OpenRGB" / (name if name.lower().endswith(".orp") else name + ".orp")).is_file() for name in names)
        profiles = ("none", "partial", "pair")[count]
except OSError:
    pass
print(json.dumps({"openrgb": shutil.which("openrgb") is not None, "vendors": sorted(vendors)[:64],
                  "complete": complete, "profiles": profiles}))`;

export const unknownLightingInventory = Object.freeze({openrgb: null, vendors: [], complete: false, profiles: 'unknown'});
export const lightingProbeCommand = config => ['python3', '-I', '-c', lightingProbe,
    config?.openrgb?.start || '', config?.openrgb?.end || ''];
export function parseLightingInventory(text) {
  let value;
  try { value = JSON.parse(text); } catch (_) { return unknownLightingInventory; }
  if (!isObject(value) || typeof value.openrgb !== 'boolean' || typeof value.complete !== 'boolean'
      || !Array.isArray(value.vendors) || value.vendors.length > 64
      || !value.vendors.every(id => typeof id === 'string' && /^[0-9a-f]{4}$/.test(id))
      || !['none', 'partial', 'pair', 'unknown'].includes(value.profiles)) return unknownLightingInventory;
  return {openrgb: value.openrgb, vendors: [...new Set(value.vendors)], complete: value.complete, profiles: value.profiles};
}
export function razerEvidence(inventory) {
  return inventory?.vendors?.includes('1532') ? 'present' : inventory?.complete === true ? 'not-detected' : 'unknown';
}
// These are documentation suggestions, not control adapters. Vendor IDs are only
// evidence that something from a manufacturer exists. No tool is installed or executed.
export const lightingVendors = Object.freeze([
  {id:'logitech', label:'Logitech', ids:['046d'], tools:[{name:'g810-led', detail:'Supported Logitech G keyboards', url:'https://github.com/MatMoul/g810-led'}]},
  {id:'corsair', label:'Corsair', ids:['1b1c'], tools:[
    {name:'ckb-next', detail:'Supported Corsair keyboards and mice', url:'https://github.com/ckb-next/ckb-next'},
    {name:'liquidctl', detail:'Supported RGB controllers (lighting only)', url:'https://github.com/liquidctl/liquidctl'}]},
  {id:'steelseries', label:'SteelSeries', ids:['1038'], tools:[{name:'rivalcfg', detail:'Supported SteelSeries mice', url:'https://github.com/flozz/rivalcfg'}]},
  {id:'nzxt', label:'NZXT', ids:['1e71'], tools:[{name:'liquidctl', detail:'Supported RGB controllers (lighting only)', url:'https://github.com/liquidctl/liquidctl'}]},
  {id:'board', label:'ASUS / MSI / Gigabyte', ids:['0b05','1462','1458'], tools:[{name:'OpenRGB', detail:'Supported motherboards and controllers', url:'https://openrgb.org/devices.html'}]},
  {id:'razer', label:'Razer', ids:['1532'], tools:[]}
].map(v => Object.freeze(Object.assign({}, v, {ids:Object.freeze(v.ids),
    tools:Object.freeze(v.tools.map(t=>Object.freeze(t)))}))));
export function lightingVendorSuggestions(inventory, selected = 'detected') {
  const ids = Array.isArray(inventory?.vendors) ? inventory.vendors : [];
  return lightingVendors.filter(v => selected === 'detected' ? v.ids.some(id=>ids.includes(id)) : selected === v.id)
    .map(v => Object.assign({}, v, {detected:v.ids.some(id=>ids.includes(id))}));
}
// One adapter owns lighting for a new night. A saved OpenRGB profile pair or an
// explicit selection counts as configured; default names alone do not. Razer is
// an optional read-only capability probe only when that vendor is actually seen.
export function chooseLightingAdapter(config, inventory) {
  const preferred = config?.lighting?.provider || 'auto';
  const custom = !!config?.openrgb && (config.openrgb.start !== 'Night' || config.openrgb.end !== 'Day');
  const genericConfigured = preferred === 'openrgb' || (preferred === 'auto' &&
      (custom || inventory.profiles === 'pair' || inventory.profiles === 'partial'));
  if (preferred === 'none') return {adapter:'none', required:false, problem:''};
  if (genericConfigured) {
    const problem = inventory.openrgb === false ? 'OpenRGB not installed'
        : inventory.openrgb !== true ? 'RGB availability could not be checked'
        : (inventory.profiles === 'partial' || (preferred === 'openrgb' && !custom && inventory.profiles === 'none')) ? 'OpenRGB profiles incomplete' : '';
    return {adapter:'openrgb', required:true, problem};
  }
  if (preferred === 'razer' || (preferred === 'auto' && razerEvidence(inventory) === 'present'))
    return {adapter:'razer', required:preferred === 'razer', problem:''};
  return {adapter:'none', required:false, problem:''};
}

// Read only: exit 8 is a proven missing Python client; 7 is unavailable/daemon failure.
const razerRead = `import json, sys
try:
    from openrazer.client import DeviceManager
except ModuleNotFoundError as e:
    if e.name in ("openrazer", "openrazer.client"):
        sys.exit(8)
    sys.exit(7)
except Exception:
    sys.exit(7)
try:
    devices = DeviceManager().devices
except Exception:
    sys.exit(7)
print(json.dumps([{"serial": d.serial, "brightness": d.brightness} for d in devices if d.has("brightness")]))`;

const razerSet = `import json, sys
try:
    from openrazer.client import DeviceManager
    devices = DeviceManager().devices
except Exception:
    sys.exit(7)
levels = {e["serial"]: max(0, min(100, float(e["brightness"]))) for e in json.loads(sys.argv[1])}
for d in devices:
    if d.serial in levels and d.has("brightness"):
        d.brightness = levels[d.serial]`;

export const razerReadCommand = () => ['python3', '-c', razerRead];

export function parseRazer(stdout) {
  let list;
  try { list = JSON.parse(String(stdout)); } catch (error) { return null; }
  if (!Array.isArray(list)) return null;
  const entries = [];
  for (const item of list) {
    if (!isObject(item) || typeof item.serial !== 'string' || typeof item.brightness !== 'number' || !Number.isFinite(item.brightness)) return null;
    entries.push({ serial: item.serial, brightness: item.brightness });
  }
  return entries;
}

export const razerSetCommand = entries => ['python3', '-c', razerSet, JSON.stringify(entries.map(entry => ({
  serial: String(entry.serial), brightness: Math.max(0, Math.min(100, Number(entry.brightness) || 0)),
})))];

export const openrgbCommand = profile => typeof profile === 'string' && /^[\w .-]{1,64}$/.test(profile) ? ['openrgb', '--profile', profile] : null;

export const userCommand = text => typeof text === 'string' && text.trim() ? ['timeout', '10', 'sh', '-c', text] : null;

// The same lock as Super+L: logind and hypridle's lock_cmd, or Pentad's lock screen when no hypridle runs.
export const lockCommand = (sessionId, root) => sessionLockCommand(sessionId, root);

export const dpmsOffCommand = () => ['hyprctl', 'dispatch', 'hl.dsp.dpms({ action = "disable" })'];

// Some DisplayPort monitors drop their hotplug line once DPMS puts them to sleep and come back as a
// new output, which Hyprland lights again. Hyprland names that output in `monitoradded`.
export const addedMonitor = (name, data) => name === 'monitoradded' && typeof data === 'string' && /^[\w-]{1,32}$/.test(data) ? data : '';

export const ddcDetectCommand = () => ['ddcutil', 'detect', '--brief'];

// VCP D6 is the MCCS power mode: 1 on, 4 off. A monitor powered off this way keeps its link, so it
// neither wakes on the signal nor reconnects. Nothing is read back: an off monitor may not answer.
export const ddcPowerCommand = (bus, on) => /^\d{1,3}$/.test(String(bus))
  ? ['ddcutil', '--bus', String(bus), '--noverify', 'setvcp', 'D6', on ? '1' : '4'] : null;

export const serializeState = state => JSON.stringify(state);

const optionalBool = value => value === null || typeof value === 'boolean';
const validRazer = list => Array.isArray(list) && list.every(item => isObject(item) && typeof item.serial === 'string' && typeof item.brightness === 'number');

// { ok: true, value } for a state, { ok: true, value: null } for no state, { ok: false, reason } otherwise.
export function parseState(text) {
  if (text === undefined || text === null || !String(text).trim()) return { ok: true, value: null };
  let state;
  try { state = JSON.parse(String(text)); } catch (error) { return { ok: false, reason: 'not valid JSON' }; }
  if (!isObject(state)) return { ok: false, reason: 'not an object' };
  if (state.version !== 1) return { ok: false, reason: 'unsupported version' };
  if (!Number.isFinite(state.startedAt) || !Number.isFinite(state.endsAt) || state.endsAt < 0) return { ok: false, reason: 'invalid times' };
  const { prior, applied } = state;
  if (!isObject(prior) || typeof prior.profile !== 'string' || !optionalBool(prior.muted) || !optionalBool(prior.dnd) || !validRazer(prior.razer))
    return { ok: false, reason: 'invalid prior state' };
  if (!isObject(applied) || typeof applied.profile !== 'string' || !optionalBool(applied.muted) || !optionalBool(applied.dnd)
    || typeof applied.razer !== 'boolean' || typeof applied.openrgb !== 'boolean' || typeof applied.command !== 'boolean')
    return { ok: false, reason: 'invalid applied state' };
  return { ok: true, value: state };
}

// Ordered undo steps. A setting is only restored while it still holds what the mode applied.
export function restorePlan(state, current, config) {
  const { prior, applied } = state;
  const plan = [];
  if (applied.command && config.commands.end.trim()) plan.push({ step: 'command', value: config.commands.end });
  if (applied.openrgb) plan.push({ step: 'openrgb', value: config.openrgb.end });
  if (applied.razer) plan.push({ step: 'razer', value: prior.razer });
  for (const step of ['dnd', 'muted', 'profile'])
    if (applied[step] !== null && applied[step] !== '' && current[step] === applied[step]) plan.push({ step, value: prior[step] });
  return plan;
}
