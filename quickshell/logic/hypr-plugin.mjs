// What Settings shows for an optional Hyprland plugin (services/DragMotion.qml, tools/pentad_hypr_plugin.py).
//
// phase: 'off' (nothing loaded), 'working' (building or loading), 'on' (loaded), 'failed' (a reply
// with a reason). A "crashed" failure is kept apart: the plugin is not loaded again on its own, and
// the person decides with Try again.

export const HEALTHY_AFTER_MS = 60000;

export const idle = () => ({ phase: 'off', reason: '', detail: '' });
export const working = () => ({ phase: 'working', reason: '', detail: '' });

export function fromReply(reply) {
  if (reply && reply.ok === true) return { phase: reply.state === 'on' ? 'on' : 'off', reason: '', detail: '' };
  const reason = reply && typeof reply.reason === 'string' && reply.reason ? reply.reason : 'io';
  const detail = reply && typeof reply.detail === 'string' ? reply.detail : '';
  return { phase: 'failed', reason, detail };
}

// The English line under the switch; QML passes it through the catalog.
const REASONS = {
  'no-hyprland': 'Hyprland is not running, so the plugin cannot load.',
  'no-source': 'The plugin source is missing from this copy of Pentad.',
  'no-cmake': 'Building it needs CMake. Install cmake and try again.',
  'no-compiler': 'Building it needs a C++ compiler. Install gcc or clang and try again.',
  'no-headers': 'Building it needs the Hyprland headers (pkg-config hyprland). They come with the hyprland package.',
  'build-failed': 'The plugin did not build against this Hyprland version.',
  'load-failed': 'Hyprland refused to load the plugin. If Hyprland was just updated, log out and back in.',
  crashed: 'Hyprland stopped soon after the plugin loaded, so it stays off for now.',
  timeout: 'Building took too long and was stopped.',
};

export function statusText(status) {
  if (!status) return '';
  if (status.phase === 'working') return 'Building and loading the plugin…';
  if (status.phase === 'on') return 'Running in Hyprland.';
  if (status.phase === 'failed') return REASONS[status.reason] || 'Something went wrong while loading the plugin.';
  return '';
}

// Try again makes sense after a failure the person can fix, and after a crash, which needs their word.
export const canRetry = (status) => !!status && status.phase === 'failed' && status.reason !== 'no-hyprland';
export const isError = (status) => !!status && status.phase === 'failed';
