// The marks on vertical videos: which of them show and where, one layout for each way the picture
// fits the 9:16 frame. tools/pentad_clip_brand.py draws them and keeps the same rules (its
// TEMPLATES and valid_marks mirror the ones here; tests/quickshell/video-marks.test.mjs compares them).
//
// interface.videoMarks:
//   { version: 1, text: "<your own words>", crop: [item, ...], whole: [item, ...] }
// "crop" is the middle of the picture filling the frame; "whole" is the whole picture over a blurred
// copy of itself. Each list holds every kind once, in the order a stack of them is drawn:
//   { id: <KINDS>, on: bool, size: 's' | 'm' | 'l',
//     align: 'left' | 'center' | 'right', x: 0..1,      the mark's left edge, middle or right edge
//     valign: 'top' | 'center' | 'bottom', y: 0..1,     its top, middle or bottom
//     stick: '' | 'above' | 'below' }                   or right above or below a whole picture
// Marks with the same anchor stack in list order instead of covering each other.

export const FRAME = Object.freeze({ width: 1080, height: 1920, safeTop: 220, safeBottom: 1600, margin: 56, gap: 48 });
export const KINDS = Object.freeze(['logo', 'stamp', 'moment', 'caption', 'date', 'text', 'strip']);
export const SIZES = Object.freeze(['s', 'm', 'l']);
export const FITS = Object.freeze(['crop', 'whole']);
export const ALIGNS = Object.freeze(['left', 'center', 'right']);
export const VALIGNS = Object.freeze(['top', 'center', 'bottom']);
export const STICKS = Object.freeze(['', 'above', 'below']);
export const TEMPLATES = Object.freeze(['stamp', 'edge', 'none']);
export const TEXT_MAX = 40;
// How close, in frame pixels, a dragged mark has to come to an edge or a guide to settle on it.
export const SNAP = 40;

export const LABELS = Object.freeze({
  logo: 'Game logo', stamp: 'Pentad and system', moment: 'Game moment', caption: 'Caption',
  date: 'Date and time', text: 'Your text', strip: 'Film strip',
});

const W = FRAME.width, H = FRAME.height;
const LEFT = FRAME.margin, RIGHT = W - FRAME.margin, MIDDLE = W / 2;
// The header's line in a cropped frame, and the line a footer ends on.
const HEAD = FRAME.safeTop + 24, FOOT = FRAME.safeBottom - FRAME.gap;
const EDGE_LEFT = 96, STRIP_LEFT = 24;

const round = value => Math.round(value * 10000) / 10000;
function item(id, on, align, x, valign, y, stick = '') {
  return { id, on, size: 'm', align, x: round(x / W), valign, y: round(y / H), stick };
}

// The looks Pentad had before marks could be moved: the stamp, the film edge, and no mark at all (the
// person's caption still shows). `name` -> { crop, whole } lists.
function lists(name) {
  const stamp = name === 'stamp', edge = name === 'edge';
  const logoX = edge ? EDGE_LEFT : LEFT;
  const whole = [
    item('logo', stamp || edge, 'left', logoX, 'bottom', HEAD, 'above'),
    item('stamp', stamp, 'right', RIGHT, 'bottom', HEAD, 'above'),
    item('moment', stamp, 'center', MIDDLE, 'top', FOOT, 'below'),
    item('caption', true, 'center', MIDDLE, 'top', FOOT, 'below'),
    item('date', false, 'right', RIGHT, 'bottom', FRAME.safeBottom),
    item('text', false, 'center', MIDDLE, 'top', FRAME.safeTop),
    item('strip', edge, 'left', STRIP_LEFT, 'bottom', FRAME.safeBottom),
  ];
  const crop = [
    item('logo', stamp || edge, 'left', logoX, 'top', HEAD),
    item('stamp', stamp, 'right', RIGHT, 'top', HEAD),
    item('moment', stamp, 'center', MIDDLE, 'bottom', FOOT),
    item('caption', true, 'center', MIDDLE, 'bottom', FOOT),
    item('date', false, 'right', RIGHT, 'bottom', FRAME.safeBottom),
    item('text', false, 'center', MIDDLE, 'top', FRAME.safeTop),
    item('strip', edge, 'left', STRIP_LEFT, 'bottom', FRAME.safeBottom),
  ];
  return { crop, whole };
}

export function template(name, text = '') {
  const pick = TEMPLATES.includes(name) ? name : 'stamp';
  return Object.assign({ version: 1, text: cleanText(text) }, lists(pick));
}

// The layout for someone who chose a look before marks could be moved (interface.replayBrand).
export function fromBrand(brand) {
  return template(brand === 'edge' ? 'edge' : brand === 'off' ? 'none' : 'stamp');
}

export function cleanText(text) {
  return String(text ?? '').replace(/[\x00-\x1f\x7f]+/g, ' ').replace(/\s+/g, ' ').trim().slice(0, TEXT_MAX);
}

const fraction = value => typeof value === 'number' && Number.isFinite(value) && value >= 0 && value <= 1;
function validItem(value) {
  return !!value && typeof value === 'object' && !Array.isArray(value) && KINDS.includes(value.id)
    && typeof value.on === 'boolean' && SIZES.includes(value.size) && ALIGNS.includes(value.align)
    && VALIGNS.includes(value.valign) && STICKS.includes(value.stick) && fraction(value.x) && fraction(value.y);
}
function validList(list) {
  return Array.isArray(list) && list.length === KINDS.length && list.every(validItem)
    && new Set(list.map(entry => entry.id)).size === KINDS.length;
}
export function validMarks(value) {
  return !!value && typeof value === 'object' && !Array.isArray(value) && value.version === 1
    && typeof value.text === 'string' && value.text.length <= TEXT_MAX && FITS.every(fit => validList(value[fit]));
}

export function fitKey(fit) { return fit === 'blur' || fit === 'whole' ? 'whole' : 'crop'; }

// The settings document's value, or the layout its older brand choice stands for.
export function marksOf(document) {
  const value = document && document.videoMarks;
  return validMarks(value) ? value : fromBrand(document && document.replayBrand);
}

export function itemOf(marks, fit, id) {
  const list = validMarks(marks) ? marks[fitKey(fit)] : [];
  return list.find(entry => entry.id === id) || null;
}

// A copy of `marks` with the item `id` of `fit` changed. Unknown keys and wrong values are ignored.
export function withItem(marks, fit, id, changes) {
  const base = validMarks(marks) ? marks : template('stamp');
  const key = fitKey(fit);
  const list = base[key].map(entry => {
    if (entry.id !== id) return entry;
    const next = Object.assign({}, entry);
    for (const name of ['on', 'size', 'align', 'x', 'valign', 'y', 'stick'])
      if (changes && changes[name] !== undefined) next[name] = changes[name];
    return validItem(next) ? next : entry;
  });
  return Object.assign({}, base, { [key]: list });
}

export function withText(marks, text) {
  const base = validMarks(marks) ? marks : template('stamp');
  return Object.assign({}, base, { text: cleanText(text) });
}

// One of the TEMPLATES for both fits, keeping the person's own words.
export function applyTemplate(marks, name) {
  return template(name, validMarks(marks) ? marks.text : '');
}

export function anyOn(marks, fit) {
  return validMarks(marks) && marks[fitKey(fit)].some(entry => entry.on);
}

// Where a mark dropped at `box` ({ x, y, width, height } in frame pixels) settles: snapped to the side
// margins, the middle, the edges of the free area short-video apps leave, or right against a whole
// picture (`picture` { top, height }; a cropped one fills the frame). Returns the item's position keys.
export function place(box, picture) {
  const width = Math.min(W, Math.max(1, box.width)), height = Math.min(H, Math.max(1, box.height));
  const left = Math.min(W - width, Math.max(0, box.x)), top = Math.min(H - height, Math.max(0, box.y));
  const right = left + width, bottom = top + height, middle = left + width / 2, centre = top + height / 2;
  let align, x;
  if (Math.abs(left - LEFT) <= SNAP) { align = 'left'; x = LEFT; }
  else if (Math.abs(right - RIGHT) <= SNAP) { align = 'right'; x = RIGHT; }
  else if (Math.abs(middle - MIDDLE) <= SNAP) { align = 'center'; x = MIDDLE; }
  else if (middle < W / 3) { align = 'left'; x = left; }
  else if (middle > W * 2 / 3) { align = 'right'; x = right; }
  else { align = 'center'; x = middle; }
  const picTop = picture && picture.height < H ? picture.top : 0;
  const picBottom = picture && picture.height < H ? picture.top + picture.height : H;
  const whole = picBottom - picTop < H;
  let valign, y, stick = '';
  if (whole && Math.abs(bottom - (picTop - FRAME.gap)) <= SNAP) { valign = 'bottom'; y = picTop - FRAME.gap; stick = 'above'; }
  else if (whole && Math.abs(top - (picBottom + FRAME.gap)) <= SNAP) { valign = 'top'; y = picBottom + FRAME.gap; stick = 'below'; }
  else if (Math.abs(top - FRAME.safeTop) <= SNAP) { valign = 'top'; y = FRAME.safeTop; }
  else if (Math.abs(bottom - FRAME.safeBottom) <= SNAP) { valign = 'bottom'; y = FRAME.safeBottom; }
  else if (centre < H / 3) { valign = 'top'; y = top; }
  else if (centre > H * 2 / 3) { valign = 'bottom'; y = bottom; }
  else { valign = 'center'; y = centre; }
  return { align, x: round(x / W), valign, y: round(y / H), stick };
}

// Where the picture sits in the frame: (top, height) in frame pixels, as pentad_clip_brand.picture_box.
export function pictureBox(fit, width, height) {
  if (fitKey(fit) !== 'whole' || !(width > 0) || !(height > 0)) return { top: 0, height: H };
  const shown = Math.min(H, Math.round(W * height / width / 2) * 2);
  return { top: Math.floor((H - shown) / 2), height: shown };
}

// The bands short-video apps cover with their own buttons and captions, in frame pixels, for shading.
export function coveredBands() {
  return [{ top: 0, height: FRAME.safeTop }, { top: FRAME.safeBottom, height: H - FRAME.safeBottom }];
}
