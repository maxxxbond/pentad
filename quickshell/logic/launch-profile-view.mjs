// Display only known profile types. The route helper owns validation and enforcement.
export const kinds = ['proxy', 'wireguard', 'tailscale', 'sandbox', 'vm'];
export function kindLabel(kind, t) {
  switch (kind) {
    case 'proxy': return t('Proxy · app dependent');
    case 'wireguard': return t('WireGuard VPN');
    case 'tailscale': return t('Tailscale exit node');
    case 'sandbox': return t('Offline sandbox');
    case 'vm': return t('Virtual machine console');
    default: return t('Unsupported profile');
  }
}
export function iconPath(kind) {
  switch (kind) {
    case 'proxy': return 'material/network/public-symbolic.svg';
    case 'wireguard': case 'tailscale': return 'material/network/vpn-lock-symbolic.svg';
    case 'sandbox': return 'material/shield-symbolic.svg';
    case 'vm': return 'material/devices/desktop-windows-symbolic.svg';
    default: return 'material/shield-symbolic.svg';
  }
}
export function reasonText(reason, t) {
  switch (reason) {
    case 'experimental-disabled': return t('Enable launch profiles in Settings.');
    case 'profile-missing': case 'profile-stale': case 'stale': case 'revision': case 'conflict':
      return t('Profile changed. Open the menu again.');
    case 'app-running': return t('Quit this app before changing its launch profile.');
    case 'process-list-unavailable': return t('Could not check running processes.');
    case 'tunnel': return t('WireGuard route unavailable.');
    case 'tailscale-dependencies': return t('Required Tailscale tools are missing.');
    case 'tailscale-launcher': return t('The trusted isolated launcher is not installed.');
    case 'tailscale-service': return t('The separate Tailscale service is not running.');
    case 'tailscale-permission': return t('Passwordless launch permission could not be verified.');
    case 'tailscale-enrollment': return t('Sign in to the separate Tailscale device.');
    case 'tailscale-exit-node-mismatch': return t('The isolated service uses a different exit node.');
    case 'tailscale-profile': return t('Check the isolated Tailscale profile and its launch permission.');
    case 'tailscale-exit-node': return t('The configured Tailscale exit node is unavailable.');
    case 'browser-unavailable': return t('A separate browser profile is unavailable for this app.');
    case 'browser-start-unconfirmed': return t('Could not confirm a separate browser started.');
    case 'sandbox-unavailable': return t('Sandbox requirements are missing.');
    case 'sandbox': return t('Could not start the sandbox.');
    case 'vm-unavailable': return t('VM console requirements are missing.');
    case 'vm-not-running': return t('The virtual machine is not running.');
    case 'vm': return t('Could not open the virtual machine console.');
    case 'unsupported': return t('This launch profile cannot open the selected app.');
    default: return t('Launch profile unavailable.');
  }
}
export function profileRows(routes, t, { appsOnly = false, running = false, separateBrowser = false } = {}) {
  if (!routes?.ok) return [];
  return Object.entries(routes.profiles || {}).filter(([id, profile]) =>
    /^[A-Za-z0-9_-]{1,64}$/.test(id) && kinds.includes(profile?.kind)
    && typeof profile.name === 'string' && profile.name.trim() && (!appsOnly || profile.kind !== 'vm')
  ).map(([id, profile]) => {
    const status = routes.profileStatus?.[id];
    // Only the native backend can positively establish browser support. A tunnel launch
    // then explicitly requests a fresh browser data directory, never a reused instance.
    const freshBrowser = appsOnly && separateBrowser === true && ['wireguard','tailscale'].includes(profile.kind);
    const occupied = appsOnly && running && !freshBrowser;
    const ready = routes.experimental === true && status?.ready === true && !occupied;
    const reason = occupied ? 'app-running' : !routes.experimental ? 'experimental-disabled' : status?.reason;
    return { id, reason, name: profile.name, kind: profile.kind, target: profile.target || '', ready, freshBrowser,
      label: kindLabel(profile.kind, t), detail: !ready ? reasonText(reason, t)
        : profile.kind === 'tailscale' && status?.exitVerified !== true
          ? t('Exit node will be checked at launch.')
          : freshBrowser ? t('New browser profile · no existing cookies') : '' };
  }).sort((a,b) => a.name.localeCompare(b.name) || a.id.localeCompare(b.id));
}

export function needsTailscaleSetup(rows) {
  return rows.some(row => row.kind === 'tailscale' && !row.ready
    && typeof row.reason === 'string' && row.reason.startsWith('tailscale-'));
}
