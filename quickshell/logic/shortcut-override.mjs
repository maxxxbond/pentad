// A user-confirmed runtime takeover is deliberately separate from the automatic
// shortcut planner. The compositor has no compare-and-swap unbind or arbitrary
// Lua callback recovery API. Never guess an origin/config file or evaluate an
// external command as Lua. Only a single, freshly matched key can be displaced.
import { canonical, bindCombo, hyprKeys, ownerOf, findAction, describe, occupancy } from './hotkeys.mjs';

const plainKey = /^[a-zA-Z0-9_]{1,32}$/;
const flags = ['locked','mouse','release','repeat','repeating','longPress','long_press','non_consuming','transparent','ignore_mods','ignoreMods','catchAll','catch_all','dont_inhibit','dontInhibit','allow_input_capture','auto_consuming','drag','click','submap_universal'];
const clean = value => String(value || '').replace(/[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]/g, ' ').trim().slice(0, 120);
function stable(value) {
  if (Array.isArray(value)) return value.map(stable);
  if (!value || typeof value !== 'object') return value;
  const out=Object.create(null);
  for(const key of Object.keys(value).sort()) out[key]=stable(value[key]);
  return out;
}
export function fingerprint(raw) {
  const value=JSON.stringify(stable(raw));
  return value && value.length<=8192 ? value : '';
}

// Include same-combination records from other submaps and any ignore-modifier
// registration on its physical key. Unbind cannot distinguish their dispatcher.
export function matches(combo, binds) {
  const expected=canonical(combo);
  if(!expected)return [];
  const key=expected.split('+').pop();
  return (Array.isArray(binds)?binds:[]).filter(raw=>{
    const flat=bindCombo(Object.assign({},raw,{submap:''}));
    if(!flat)return false;
    return flat===expected || ((raw.ignore_mods===true || raw.ignoreMods===true || raw.catchAll===true) && flat.split('+').pop()===key);
  });
}
function uneventful(raw) {
  return raw && typeof raw.key==='string' && plainKey.test(raw.key) && (!raw.submap || raw.submap==='')
    && !flags.some(flag=>raw[flag]===true) && !raw.device && !raw.devices && !raw.keycode;
}
function recoverable(raw, usingLua) {
  // Only legacy plain binds whose dispatcher, argument and description can be
  // registered without interpolation, flags, a callback or a shell invocation.
  const neutral=['modmask','key','keycode','submap','description','dispatcher','arg','has_description','hasDescription','device','devices'].concat(flags);
  return !usingLua && uneventful(raw) && !Object.keys(raw).some(key=>neutral.indexOf(key)<0 && raw[key]!==false && raw[key]!==0 && raw[key]!=='' && raw[key]!==null)
    && ['exec','global'].indexOf(raw.dispatcher)>=0
    && typeof raw.arg==='string' && /^[a-zA-Z0-9_./:+@%=-]+(?: [a-zA-Z0-9_./:+@%=-]+)*$/.test(raw.arg)
    && raw.arg.length<=512 && (raw.description===undefined || (typeof raw.description==='string' && /^[\x20-\x7e]{0,100}$/.test(raw.description) && !/[,;\\]/.test(raw.description)));
}
export function candidate(id, combo, actions, binds, usingLua) {
  const action=findAction(actions,id), list=matches(combo,binds), raw=list.length===1 ? list[0] : null;
  const expected=canonical(combo), key=hyprKeys(expected);
  const details=list.map(entry=>{
    const dispatcher=clean(entry.dispatcher).replace(/^HL\.Dispatcher\((.*)\)$/,'$1');
    const opaque=/^(?:__lua$|lua$|HL\.(?:Dispatcher|Function)\()/.test(String(entry.dispatcher || '')) && /^\d+$/.test(String(entry.arg || ''));
    return {owner:clean(entry.description),dispatcher:dispatcher,argument:opaque?'':clean(entry.arg),reference:opaque?clean(entry.arg):'',opaque:opaque};
  });
  if(!action || action.fixed || action.pointer || !key || !raw || !uneventful(raw) || ownerOf(raw,actions)
      || !fingerprint(raw) || bindCombo(raw)!==expected)
    return {ok:false,combo:expected,details:details,reason:list.length>1?'multiple':'unsupported'};
  // An older Pentad global without a description may be recognized only by the
  // occupancy compatibility logic. Never displace it as a third-party bind.
  if ((occupancy([raw],actions)[expected]||[]).some(bind=>bind.owner))
    return {ok:false,combo:expected,details:details,reason:'unsupported'};
  return {ok:true,id:id,combo:expected,details:details,raw:Object.assign({},raw),stamp:fingerprint(raw),
    recoverable:recoverable(raw,usingLua),usingLua:usingLua===true};
}
function exactText(combo, rawKey) {
  const key=hyprKeys(combo);
  if(!key || !plainKey.test(rawKey))return '';
  return key.mods.concat([rawKey]).join(' + ');
}
export function unbindCommand(combo, raw, usingLua) {
  if(!raw || !uneventful(raw) || bindCombo(raw)!==canonical(combo))return [];
  const key=hyprKeys(combo), exact=exactText(combo,raw.key);
  if(!exact)return [];
  // The actual raw key spelling is used. If a Lua config used a different
  // modifier ordering/spelling, verification refuses rather than sweeping variants.
  return usingLua ? ['hyprctl','eval','hl.unbind('+JSON.stringify(exact)+')']
    : ['hyprctl','keyword','unbind',key.mods.join(' ')+','+raw.key];
}
export function bindCommand(id, combo, actions, usingLua) {
  const action=findAction(actions,id), key=hyprKeys(combo);
  if(!action || action.fixed || action.pointer || !key)return [];
  const description=describe(action);
  return usingLua ? ['hyprctl','eval','hl.bind('+JSON.stringify(key.mods.concat([key.key]).join(' + '))+', hl.dsp.global('+JSON.stringify('pentad:'+id)+'), { description = '+JSON.stringify(description)+' })']
    : ['hyprctl','keyword','bindd',key.mods.join(' ')+','+key.key+','+description+',global,pentad:'+id];
}
export function restoreCommand(value) {
  const raw=value && value.raw, key=value ? hyprKeys(value.combo) : null;
  if(!key || !raw || !recoverable(raw,value.usingLua) || fingerprint(raw)!==value.stamp)return [];
  return ['hyprctl','keyword',raw.description?'bindd':'bind',key.mods.join(' ')+','+raw.key+','+(raw.description?raw.description+',':'')+raw.dispatcher+','+raw.arg];
}
export function owned(id, combo, actions, binds) {
  const list=matches(combo,binds);
  return list.length===1 && ownerOf(list[0],actions)===id && uneventful(list[0]) ? list[0] : null;
}
export function exactPrevious(value, binds) {
  const list=matches(value.combo,binds);
  return list.length===1 && fingerprint(list[0])===value.stamp;
}

export function receipt(value, ownedRaw, prior, instance) {
  return {id:value.id,combo:value.combo,raw:value.raw,stamp:value.stamp,usingLua:value.usingLua,
    ownedStamp:ownedRaw ? fingerprint(ownedRaw) : '',prior:prior,instance:instance};
}
export function readReceipt(value, id, actions, instance) {
  let data;
  try { data=typeof value==='string'?JSON.parse(value):value; } catch (_) {return null;}
  if(!data || data.id!==id || data.instance!==instance || typeof data.usingLua!=='boolean'
    || typeof data.ownedStamp!=='string' || data.ownedStamp.length>8192 || !data.prior || typeof data.prior.explicit!=='boolean'
    || typeof data.prior.protected!=='boolean' || (data.prior.explicit && (typeof data.prior.value!=='string' || (data.prior.value && canonical(data.prior.value)!==data.prior.value))))return null;
  const checked=candidate(id,data.combo,actions,[data.raw],data.usingLua);
  return checked.ok && checked.stamp===data.stamp ? Object.assign({},checked,{ownedStamp:data.ownedStamp,prior:data.prior,instance:instance}) : null;
}
