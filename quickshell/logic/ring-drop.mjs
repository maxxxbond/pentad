// Temporary pieces only. Never pass a drop through the ordinary command or shortcut runner.
import { SLOTS, MAX_GROUP, GEOMETRY, chosen, slotAngle, subAngle } from './ring.mjs';
import { quickActions } from './file-tools.mjs';
import { dropPlan, dropPreview } from './drop-plan.mjs';
import { parseUriList, toolSymbol } from './tool-catalog.mjs';

function piece(label, symbol, target) {
  return Object.assign({ kind: 'drop', label, icon: 'material/' + symbol + '-symbolic.svg' }, target);
}

export function dropSlots(configured, actions, entries, items, stash, routes) {
  const plan = dropPlan(items, entries);
  const names = new Map(entries.map(entry => [entry.manifest.id, entry.manifest.name]));
  const tools = new Set(plan.tools);
  const placed = new Set();
  const result = Array(SLOTS).fill(null);
  const keep = piece('Keep in Stash', 'screenshot/inventory-2', { stash: true });
  const browse = piece('Tools', 'tools/extension', { toolId: '' });
  const tool = id => piece(names.get(id), toolSymbol(id), { toolId: id });

  // Preserve the directions of pinned tools, including tools inside a group.
  function pinned(item) {
    if (!item) return null;
    if (item.kind === 'group') {
      const children = item.items.map(pinned).filter(Boolean);
      if (children.length === 1 && (children[0] === browse || children[0] === keep)) return children[0];
      return children.length ? Object.assign({}, item, { items: children }) : null;
    }
    if (item.kind !== 'action') return null;
    if (item.id === 'stash' || item.id === 'shelf') return stash ? keep : null;
    if (item.id === 'tools') return browse;
    const action = actions.find(entry => entry.id === item.id);
    if (!action || !tools.has(action.tool)) return null;
    placed.add(action.tool);
    return tool(action.tool);
  }
  for (let i = 0; i < SLOTS; i++) result[i] = pinned(configured[i]);
  function add(item) {
    const index = result.indexOf(null);
    if (index >= 0) result[index] = item;
  }
  const contains = piece => result.some(item => item === piece || (item && item.items && item.items.includes(piece)));
  if (stash && !contains(keep)) add(keep);
  if (!contains(browse)) add(browse);
  for (const route of routes)
    if (route.enabled) add(piece(route.text, 'phone/phonelink-ring', { send: route.action, device: route.device, translated: true }));
  if (plan.unknown) return result;

  function actionPiece(tile) {
    const preview = dropPreview(items, { kind: 'action', tile });
    return piece(tile.label, tile.symbol, { toolId: tile.toolId, preset: tile, hint: preview.release });
  }
  const quick = plan.best.filter(tile => tile.actionId && tools.has(tile.toolId));
  const ranked = Array.from(new Set(quick.map(tile => tile.toolId).concat(plan.tools)));
  // Leave room for the tools themselves when sending destinations take up extra places.
  const remaining = ranked.filter(id => !placed.has(id));
  const spare = Math.max(0, result.filter(item => !item).length - remaining.length);
  for (const tile of quick.slice(0, spare)) add(actionPiece(tile));
  for (const id of remaining) add(tool(id));

  // Expand only first-ring destinations. A configured group already owns its outer ring.
  return result.map(item => {
    if (!item || item.kind !== 'drop' || item.preset || item.toolId === undefined) return item;
    const children = item === browse ? ranked.slice(0, MAX_GROUP).map(tool)
      : quickActions(items, [item.toolId], MAX_GROUP).map(actionPiece);
    return children.length ? { kind: 'group', drop: item, items: children } : item;
  });
}

// A throw in a direction is fine for a shortcut, but files must land on the visible ring.
export function dropTarget(choice, slots, dx, dy) {
  const parent = slots[choice.slot];
  const item = choice.sub < 0 && parent?.drop ? parent.drop : chosen(choice, slots);
  const radius = Math.hypot(dx, dy);
  const outer = choice.sub >= 0;
  if (!item || item.kind !== 'drop' || radius < (outer ? GEOMETRY.subInner : GEOMETRY.inner)
      || radius > (outer ? GEOMETRY.subOuter : GEOMETRY.outer)) return null;
  const angle = outer ? subAngle(choice.slot, choice.sub, slots[choice.slot].items.length) : slotAngle(choice.slot);
  const half = outer ? GEOMETRY.subStep / 2 : Math.PI / SLOTS;
  const offset = Math.acos(Math.max(-1, Math.min(1, (dx * Math.cos(angle) + dy * Math.sin(angle)) / radius)));
  return offset <= half - Math.asin(GEOMETRY.gap / (2 * radius)) ? item : null;
}

// Read the offer again on release. Only validated values may outlive the native event.
export function toolInput(offer, item, outputId) {
  if (!offer.ok || !outputId || typeof item.toolId !== 'string') return null;
  const input = { outputId, targetId: item.toolId, preset: item.preset || null };
  if (offer.mime === 'text/uri-list') {
    const parsed = parseUriList(offer.value);
    if (!parsed.ok) return null;
    input.uris = parsed.items.map(entry => entry.uri || entry.value);
  } else input.text = offer.value;
  return input;
}
