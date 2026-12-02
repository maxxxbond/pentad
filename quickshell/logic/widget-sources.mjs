// Widgets installed from a git link (Settings → Widgets → From a link).
//
// tools/pentad_widgets.py clones the repository and returns every manifest it finds; this module
// checks them with the same validation the registry uses before anything is copied, and words the
// helper's failure reasons.

import { validateManifest } from './plugin-manifest.mjs';

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

export function validLink(value) {
  return typeof value === 'string' && /^https:\/\/[A-Za-z0-9.-]+(?::\d+)?\/\S+$/.test(value.trim()) && value.trim().length <= 500;
}

// A GitHub-style page link (…/tree/<branch>/<folder>) → the repository, the branch and the folder.
export function parseLink(value) {
  const text = String(value || '').trim();
  const match = /^(https:\/\/(?:github\.com|gitlab\.com|codeberg\.org)\/[^/\s]+\/[^/\s]+?)(?:\.git)?\/(?:-\/)?tree\/([^/\s]+)(?:\/(\S+?))?\/?$/.exec(text);
  if (match) return { url: match[1], ref: match[2], path: match[3] || '' };
  return { url: text.replace(/\/+$/, ''), ref: '', path: '' };
}

// The helper's inspect reply → candidates the page can offer; `installed` is the catalog
// ({ id: { builtin } }) so a built-in id or a hand-made widget is reported instead of installed.
export function candidatesFrom(reply, catalog, wantedPath) {
  if (!isObject(reply) || reply.ok !== true || !Array.isArray(reply.widgets)) return [];
  const known = isObject(catalog) ? catalog : {};
  return reply.widgets
    .filter(item => isObject(item) && isObject(item.manifest))
    .filter(item => !wantedPath || item.path === wantedPath || item.path.endsWith('/' + wantedPath))
    .map(item => {
      const result = validateManifest(item.manifest);
      const id = typeof item.manifest.id === 'string' ? item.manifest.id : '';
      const existing = known[id];
      const problem = !result.ok ? 'invalid-manifest' : existing && existing.builtin ? 'builtin' : '';
      return {
        path: String(item.path || ''),
        id,
        name: typeof item.manifest.name === 'string' ? item.manifest.name : id,
        version: typeof item.manifest.version === 'string' ? item.manifest.version : '',
        errors: result.ok ? [] : result.errors.slice(0, 3),
        problem,
        installed: !!existing && !existing.builtin,
      };
    });
}

export function shortCommit(commit) {
  return typeof commit === 'string' ? commit.slice(0, 7) : '';
}

// Words for a helper failure, in English; the page translates them.
export function reasonText(reason) {
  return {
    'invalid-url': 'Enter an https:// link to a git repository.',
    'invalid-ref': 'That branch name is not valid.',
    'no-ref': 'That branch does not exist.',
    'not-found': 'No public repository at that link.',
    offline: 'The server could not be reached.',
    timeout: 'Downloading took too long.',
    'no-git': 'Installing from a link needs git.',
    'no-widget': 'No Pentad widget (manifest.json) in that repository.',
    'invalid-manifest': 'The widget’s manifest is not valid.',
    builtin: 'A built-in widget already uses this name.',
    exists: 'This widget is already installed.',
    'exists-local': 'A widget with this name was added by hand. Remove its folder first.',
    'too-large': 'The widget is too large.',
    symlink: 'The widget contains links to other files.',
    expired: 'Look the link up again.',
    'not-installed': 'This widget was not installed from a link.',
  }[reason] || 'Something went wrong.';
}
