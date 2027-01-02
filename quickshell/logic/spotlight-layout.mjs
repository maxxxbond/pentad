// Named, bounded layout preferences, independent of ranking/search and provider grants.
// Values are logical pixels; the host still uses its existing theme, scale and text tokens.
export const presentationDefaults = Object.freeze({ profile:'default', width:'preset', density:'preset',
  homeTiles:'preset', preview:'preset', surface:'theme', selection:'theme', corners:'theme' });
export const presentationChoices = Object.freeze({
  profile:Object.freeze(['default','minimal','gaming']),
  width:Object.freeze(['preset','compact','standard','wide']),
  density:Object.freeze(['preset','compact','standard','comfortable']),
  homeTiles:Object.freeze(['preset','0','3','4','6','8']),
  preview:Object.freeze(['preset','auto','hidden']),
  surface:Object.freeze(['theme','solid']),
  selection:Object.freeze(['theme','marked']),
  corners:Object.freeze(['theme','compact']),
});
const presets = Object.freeze({
  default:Object.freeze({ width:'standard',density:'standard',homeTiles:'6',preview:'auto' }),
  minimal:Object.freeze({ width:'compact',density:'compact',homeTiles:'0',preview:'hidden' }),
  gaming:Object.freeze({ width:'wide',density:'comfortable',homeTiles:'8',preview:'auto' }),
});
const widths = Object.freeze({ compact:560, standard:800, wide:960 });
const density = Object.freeze({
  compact:Object.freeze({rowHeight:40,tileHeight:84,tileIcon:40}),
  standard:Object.freeze({rowHeight:44,tileHeight:92,tileIcon:44}),
  comfortable:Object.freeze({rowHeight:52,tileHeight:100,tileIcon:48}),
});
export function parsePresentation(input) {
  if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error('Invalid Spotlight presentation');
  const result = Object.assign({}, presentationDefaults);
  for (const [key,value] of Object.entries(input)) {
    if (!Object.prototype.hasOwnProperty.call(presentationChoices,key) || !presentationChoices[key].includes(value))
      throw new Error('Invalid Spotlight presentation option');
    result[key]=value;
  }
  return result;
}
function safePresentation(input) {
  try { return parsePresentation(input || {}); } catch (_) { return presentationDefaults; }
}
// Independent stable keys keep appearance-only edits out of geometry and preview bindings.
export function presentationKeys(input) {
  const { profile,width,density,homeTiles,preview,surface,selection,corners }=safePresentation(input);
  return { layout:JSON.stringify({ profile,width,density,homeTiles,preview }),
    style:JSON.stringify({ surface,selection,corners }) };
}
export function resolveStyle(input) {
  const prefs=safePresentation(input);
  return { opaqueSurface:prefs.surface==='solid', markedSelection:prefs.selection==='marked',
    compactCorners:prefs.corners==='compact' };
}
export function resolvePresentation(input) {
  const prefs=safePresentation(input);
  const base=presets[prefs.profile];
  const pick=key=>prefs[key]==='preset' ? base[key] : prefs[key];
  return Object.assign({ maxWidth:widths[pick('width')], homeTiles:Number(pick('homeTiles')),
    preview:pick('preview')==='auto', sheetHeight:8*44+32 }, density[pick('density')]);
}
export function dockWidth(profile, screenWidth) {
  return Math.max(1,Math.min(profile.maxWidth, Math.max(0,Number.isFinite(screenWidth)?screenWidth:0)-32));
}
// Fit one row of tiles. On smaller outputs, remaining results stay in the same list.
// Keep the original six equal-width slots on default-sized outputs even with fewer results.
export function tileSlots(profile,bodyWidth) {
  return Math.max(0,Math.min(profile.homeTiles,Math.floor(Math.max(0,Number.isFinite(bodyWidth)?bodyWidth:0)/80)));
}
export function hasSidePreview(profile,bodyWidth) {
  return profile.preview && bodyWidth>=600;
}
