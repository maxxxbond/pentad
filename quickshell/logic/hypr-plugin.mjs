// What Settings shows for an optional Hyprland plugin (services/DragMotion.qml, tools/pentad_hypr_plugin.py).
//
// phase: 'off' (nothing loaded), 'working' (building or loading), 'on' (loaded), 'failed' (a reply
// with a reason). A "crashed" failure is kept apart: the plugin is not loaded again on its own, and
// the person decides with Try again.

export const HEALTHY_AFTER_MS = 60000;

export const idle = () => ({ phase: 'off', reason: '', detail: '' });
export const working = () => ({ phase: 'working', reason: '', detail: '' });

const INSTALL_PACKAGES = ['cmake', 'gcc', 'make', 'pkgconf'];
export const emptyDependencyPlan = () => ({ packages: [], canInstall: false, reason: '' });

export function dependencyPlanFromReply(reply) {
  const value = reply && reply.dependencyPlan;
  if (!value || !Array.isArray(value.packages) || typeof value.reason !== 'string'
      || value.packages.some(name => !INSTALL_PACKAGES.includes(name))
      || new Set(value.packages).size !== value.packages.length) return emptyDependencyPlan();
  return { packages: value.packages.slice(), canInstall: value.canInstall === true
      && value.reason === 'missing-tools' && value.packages.length > 0, reason: value.reason };
}

const DEPENDENCY_REASONS = {
  'missing-tools': 'Install the missing build tools to enable drag motion.',
  'no-pacman': 'Automatic installation is unavailable on this system. Install the build tools manually.',
  'unsupported-distro': 'Automatic installation is only available on supported Arch-based systems.',
  'no-pkexec': 'Automatic installation needs a system authorization service. Install the build tools manually.',
  'package-unavailable': 'The required tools are not available in the configured package repositories.',
  'no-headers': 'The Hyprland development headers are missing. Install headers matching your running Hyprland manually.',
  'headers-mismatch': 'The installed Hyprland headers do not match a supported running version. Check them manually and log out and back in if Hyprland was updated.',
  'dependency-check-failed': 'The build dependencies could not be verified. Check them manually.',
};

export const dependencyText = (plan) => plan && DEPENDENCY_REASONS[plan.reason] || '';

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
  'no-cmake': 'The CMake build tool is missing.',
  'no-compiler': 'A C++ compiler is missing.',
  'no-make': 'The Make build tool is missing.',
  'no-pkg-config': 'The pkg-config build tool is missing.',
  'no-headers': DEPENDENCY_REASONS['no-headers'],
  'headers-mismatch': DEPENDENCY_REASONS['headers-mismatch'],
  'dependency-check-failed': DEPENDENCY_REASONS['dependency-check-failed'],
  'install-denied': 'Installation canceled or authorization denied.',
  'install-failed': 'The system could not install the build tools.',
  'install-timeout': 'Installation timed out. Check the system package manager before trying again.',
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
