// Only the toggles for which the bar and Spotlight have exactly the same effect. The callers own
// availability, capture mode and focus. Native services own admission and completion.
// true means recognized, not successful: a missing/busy service must not fall through to a desktop command.
export function dispatchSharedToggle(action, services) {
  const s = services || {};
  switch (action) {
    case 'dnd':
      if (s.notifications) s.notifications.toggleDnd(!s.notifications.quiet);
      break;
    case 'night':
      if (s.quickSettings) s.quickSettings.toggleNight();
      break;
    case 'bluetooth':
      if (s.quickSettings) s.quickSettings.toggleBluetooth();
      break;
    case 'airplane':
      if (s.quickSettings) s.quickSettings.toggleAirplane();
      break;
    case 'overnight':
      if (s.overnight) s.overnight.toggle();
      break;
    case 'privacy':
      if (s.notifications) s.notifications.privacy = !s.notifications.privacy;
      break;
    case 'saver': {
      const state = s.power && s.power.profileState;
      if (!state || state.kind !== 'ready') break;
      const profiles = state.value.profiles;
      const balanced = profiles.indexOf('balanced') >= 0 ? 'balanced' : profiles[0];
      s.power.setProfile(state.value.actual === 'power-saver' ? balanced : 'power-saver');
      break;
    }
    case 'focus': {
      const state = s.desktop && s.desktop.state && s.desktop.state.value;
      if (!state || !s.notifications) break;
      const entering = !state.focus;
      s.desktop.command('focus');
      s.notifications.setDnd(entering);
      break;
    }
    default:
      return false;
  }
  return true;
}
