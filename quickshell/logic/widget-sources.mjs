// Widgets installed from a git link (Settings → Widgets → From a link).
//
// tools/pentad_widgets.py clones the repository and returns every manifest it finds; this module
// checks them with the same validation the registry uses before anything is copied, and words the
// helper's failure reasons.

import { parseLayout } from './layout-share.mjs';
import { validateManifest } from './plugin-manifest.mjs';

const isObject = value => value !== null && typeof value === 'object' && !Array.isArray(value);

export function validLink(value) {
  return typeof value === 'string' && /^https:\/\/[A-Za-z0-9.-]+(?::\d+)?\/\S+$/.test(value.trim()) && value.trim().length <= 500;
}

// A GitHub-style page link (…/tree/<branch>/<folder>) → the repository, the branch and the folder.
export function parseLink(value) {
  const text = String(value || '').trim();
  // Split off the query and fragment before decoding, so an encoded folder
  // name (including spaces, '#' or '?') still matches the helper's path.
  const page = text.split(/[?#]/, 1)[0];
  const match = /^(https:\/\/gitlab\.com\/[^\s]+?)\/-\/tree\/([^/\s]+)(?:\/(\S+?))?\/?$/.exec(page)
    || /^(https:\/\/codeberg\.org\/[^/\s]+\/[^/\s]+)\/src\/branch\/([^/\s]+)(?:\/(\S+?))?\/?$/.exec(page)
    || /^(https:\/\/(?:github\.com|gitlab\.com|codeberg\.org)\/[^/\s]+\/[^/\s]+)\/(?:-\/)?tree\/([^/\s]+)(?:\/(\S+?))?\/?$/.exec(page);
  if (match) {
    try {
      return { url: match[1].replace(/\.git$/, ''), ref: decodeURIComponent(match[2]), path: decodeURIComponent(match[3] || '') };
    } catch (_) {
      return { url: '', ref: '', path: '' };
    }
  }
  return { url: text.replace(/\/+$/, ''), ref: '', path: '' };
}

// The helper's inspect reply → candidates the page can offer; `installed` is the catalog
// ({ id: { builtin } }) so a built-in id or a hand-made widget is reported instead of installed.
export function candidatesFrom(reply, catalog, wantedPath) {
  if (!isObject(reply) || reply.ok !== true || !Array.isArray(reply.widgets)) return [];
  const known = isObject(catalog) ? catalog : {};
  return reply.widgets
    .filter(item => isObject(item) && isObject(item.manifest) && typeof item.path === 'string')
    .filter(item => !wantedPath || item.path === wantedPath)
    .map(item => {
      const result = validateManifest(item.manifest);
      const id = typeof item.manifest.id === 'string' ? item.manifest.id : '';
      const existing = Object.prototype.hasOwnProperty.call(known, id) ? known[id] : null;
      const problem = !result.ok ? 'invalid-manifest' : existing && existing.builtin ? 'builtin' : '';
      return {
        path: item.path,
        id,
        name: typeof item.manifest.name === 'string' ? item.manifest.name : id,
        version: typeof item.manifest.version === 'string' ? item.manifest.version : '',
        errors: result.ok ? [] : result.errors.slice(0, 3),
        problem,
        installed: !!existing && !existing.builtin,
      };
    });
}

// The shared layouts the helper found (pentad-layout.json): [{ path, name, ok, errors, layout }],
// checked here like the manifests; the page works out what is still missing from the catalog.
export function layoutsFrom(reply) {
  if (!isObject(reply) || reply.ok !== true || !Array.isArray(reply.layouts)) return [];
  return reply.layouts
    .filter(item => isObject(item) && typeof item.path === 'string')
    .map(item => {
      const parsed = parseLayout(item.layout);
      const name = parsed.ok ? parsed.layout.name : isObject(item.layout) && typeof item.layout.name === 'string' ? item.layout.name : 'Layout';
      return { path: item.path, name, ok: parsed.ok, errors: parsed.ok ? [] : parsed.errors.slice(0, 3), layout: parsed.ok ? parsed.layout : null };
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
    offline: 'Could not reach the server.',
    timeout: 'Downloading took too long.',
    'no-git': 'Installing from a link needs git.',
    'no-widget': 'No Pentad widget (manifest.json) in that repository.',
    'invalid-manifest': 'The widget\'s manifest is not valid.',
    builtin: 'A built-in widget already uses this name.',
    exists: 'This widget is already installed.',
    'exists-local': 'A widget with this name was added by hand. Remove its folder first.',
    'too-large': 'The widget is too large.',
    symlink: 'The widget contains links to other files.',
    expired: 'Look the link up again.',
    'not-installed': 'This widget was not installed from a link.',
    'catalog-update': 'Update this package from Catalog.',
  }[reason] || 'Something went wrong.';
}
