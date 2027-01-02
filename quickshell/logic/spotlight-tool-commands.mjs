// Local setup descriptors only. No plugin-provided argv, path, parameters or
// network operation. The host resolves the exact descriptor again at activation.
import { toolEntries, toolSymbol } from './tool-catalog.mjs';
import { actionsFor, fileToolIds } from './file-tools.mjs';

const validId = value => typeof value === 'string' && /^[a-z][a-z0-9-]*(\.[a-z][a-z0-9-]*)*$/.test(value) && value.length <= 64;
function commandId(toolId, actionId = '') {
  return 'cmd-tool-' + toolId + (actionId ? '-' + actionId : '');
}

export function validToolCommand(command) {
  const run = command?.run;
  if (run?.kind !== 'tool-setup' || Object.keys(run).some(key => !['kind','toolId','actionId'].includes(key)) || !validId(run.toolId) || !run.toolId.startsWith('pentad.')
      || (run.actionId !== '' && !validId(run.actionId))) return false;
  if (run.actionId && (!fileToolIds.includes(run.toolId) || !actionsFor(run.toolId).some(action => action.id === run.actionId))) return false;
  return command.id === commandId(run.toolId, run.actionId);
}

// Reuse the installed sidebar catalog and its canonical operation definitions.
// An extension cannot use a manifest-provided command or claim builtin identity.
export function toolCommands(catalog, text = (s, args) => s.replace(/\{(\w+)\}/g, (_, key) => args?.[key] ?? '')) {
  const commands = [];
  for (const entry of toolEntries(catalog)) {
    const manifest = entry.manifest;
    if (entry.builtin !== true || !validId(manifest.id) || !manifest.id.startsWith('pentad.')) continue;
    const toolId = manifest.id, name = text(manifest.name), icon = 'asset:material/' + toolSymbol(toolId) + '-symbolic.svg';
    const keywords = Array.isArray(manifest.tool.keywords) ? manifest.tool.keywords.slice(0, 14) : [];
    const identityTerms = [toolId.slice(toolId.lastIndexOf('.')+1),name,manifest.name];
    const toolTerms = identityTerms.concat(keywords.map(word=>text(word)),keywords);
    commands.push({ id:commandId(toolId), title:text('Open {tool}', {tool:name}), subtitle:text('Tools'),
      icon, run:{kind:'tool-setup',toolId,actionId:''}, keywords:[name,manifest.name].concat(keywords), globalTerms:toolTerms, identityTerms });
    for (const action of actionsFor(toolId)) {
      const actionName = text(action.label), scope = action.id.includes('.') ? action.id.slice(0, action.id.lastIndexOf('.')) : action.id;
      const terms = [actionName,action.label,actionName+' '+name,action.label+' '+manifest.name,
        action.id.replace(/\./g,' '),actionName+' '+scope,scope+' '+actionName];
      commands.push({id:commandId(toolId,action.id),title:text('Set up {action} · {tool}', {action:actionName,tool:name}),
        subtitle:text('Tools'),icon,run:{kind:'tool-setup',toolId,actionId:action.id},
        keywords:[action.id,manifest.name].concat(terms), globalTerms:terms, toolTerms,
        actionTerms:[actionName,action.label,action.id.slice(action.id.lastIndexOf('.')+1)]});
    }
  }
  return commands;
}

// Row data is not authority: exactly one matching host-owned current descriptor.
export function resolveToolCommand(catalog, command) {
  if (!validToolCommand(command)) return null;
  const {toolId, actionId} = command.run;
  const entries = toolEntries(catalog).filter(entry => entry.builtin === true && entry.manifest.id === toolId);
  if (entries.length !== 1) return null;
  // Never forward the row object; build the narrow host request from its identity.
  return {kind:'tool-setup',toolId,actionId};
}

// A global tool launch must not consume input or replace the action of an
// existing file/result/job draft. The user can open the tool itself instead.
export function setupDraftFits(draft, actionId) {
  return !actionId || !draft || draft.actionId === actionId ||
    !(draft.files?.length || draft.result || draft.jobId);
}
