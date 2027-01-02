// Search hits are not a file read. Reuse the drag preview catalog, then let the
// sidebar's normal reader confirm the MIME and the user choose Run.
import { selectionUri } from './spotlight-providers.mjs';
import { fileToolIds, guessItems, quickActions, quickActionManifest, quickActionTiles } from './file-tools.mjs';
import { createActionRegistry } from './core/actions-v1.mjs';
import { toolEntries } from './tool-catalog.mjs';

export const providerId = 'pentad.tools';

function selectedFile(result) {
  const uri = selectionUri(result);
  const path = result?.preview?.path;
  if (!uri || result.id !== 'file-' + path || result.actions?.[0]?.id !== 'open-file'
      || result.actions[0].data?.path !== path) return null;
  return { uri, items: guessItems([{kind:'file', uri}]) };
}

function installedIds(catalog) {
  const installed = new Set(toolEntries(catalog).filter(entry => entry.builtin === true).map(entry => entry.manifest.id));
  return fileToolIds.filter(id => installed.has(id));
}

// Metadata-only discovery of the fixed built-in templates. Neither the registry
// nor its adapter can execute a tool; no selection reference, path, text or
// permission enters the index. Cache MIME compatibility, never availability.
let discovery = null;
function discoveryOffers(result, catalog) {
  const selected = selectedFile(result);
  if (!selected) return [];
  const installed = new Set(installedIds(catalog));
  if (!installed.size) return [];
  if (!discovery) {
    const registry = createActionRegistry();
    try {
      registry.replaceProvider(providerId, quickActionManifest(fileToolIds), {
        probe: () => ({state:'unsupported'}), invoke: () => ({ok:false,reason:'denied'})
      });
      discovery = {registry, tiles:quickActionTiles(fileToolIds), matches:new Map()};
    } catch (error) {
      // An invalid future manifest must not advertise actions or retry on every row.
      discovery = {registry:null};
    }
  }
  if (!discovery.registry) return [];
  const mimeType = selected.items[0].mimeType;
  if (!discovery.matches.has(mimeType)) {
    const rows = discovery.registry.query({surface:'context', selection:[{kind:'file', mimeType}], limit:100});
    const matched = new Set(rows.map(row => row.id));
    // The existing Shell curated order is a UI preference, not Core ranking.
    const tiles = discovery.tiles.filter(tile => matched.has(providerId + '/' + tile.portableId));
    if (discovery.matches.size >= 64) discovery.matches.clear();
    discovery.matches.set(mimeType, tiles);
  }
  // A removed built-in can never survive a cache hit, even for the same MIME.
  return discovery.matches.get(mimeType).filter(tile => installed.has(tile.toolId));
}

export function fileToolRows(result, {catalog, revision, token, text}) {
  if (!Number.isInteger(token?.session) || !Number.isInteger(token?.revision)) return [];
  const stamp = JSON.stringify([token.session, token.revision, result?.id]);
  return discoveryOffers(result, catalog).map(tile => ({
    id: providerId + '/' + tile.portableId, label: text('Set up: {action}', {action:text(tile.label)}),
    shortcut:'', glyph:tile.symbol + '-symbolic.svg', stamp, revision, fields:[]
  }));
}

// Construct a new request from the current trusted catalog; never accept an
// arbitrary preset, parameters or a URI supplied by a menu row or plugin.
export function fileToolInput(result, id, catalog, outputId) {
  if (!outputId || typeof id !== 'string' || !id.startsWith(providerId + '/')) return null;
  const selected = selectedFile(result);
  if (!selected) return null;
  const tile = quickActions(selected.items, installedIds(catalog), 100).find(entry => providerId + '/' + entry.portableId === id);
  if (!tile) return null;
  return { outputId, uris:[selected.uri], targetId:tile.toolId,
    preset:{toolId:tile.toolId,actionId:tile.actionId,options:Object.assign({},tile.options),run:false,confirmReplace:true} };
}
