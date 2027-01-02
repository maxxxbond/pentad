const MAX_HISTORY = 100;
const MAX_ACTIONS = 8;
const DEFAULT_TIMEOUT = 7000;
const DEFAULT_POPUP_LIMIT = 3;
// An identical notification inside this window replaces the earlier card and counts as a repeat.
const REPEAT_WINDOW = 5 * 60 * 1000;
// Interactive notifications outlive their popup so the center can still act or reply on them.
const MAX_RETAINED = 24;
const OFFLINE = { wireId: null, sender: null, actions: [], reply: null };
// `focus` is automatic Do not disturb (logic/notification-focus.mjs): never saved, and critical
// notifications still pop up while it holds. A record it kept off the screen is marked `held`; when it
// ends, effects.summary (optional) gets heldSummary() of the unread ones, and showSummary() puts one
// card for them on screen.
const EMPTY_STATE = { status: 'starting', dnd: false, focus: false, focusReason: '', history: [], popups: [], unread: 0 };
const isObject = (value) => value !== null && typeof value === 'object' && !Array.isArray(value);
const bounded = (value, max) => String(value || '').slice(0, max);
const hintString = (hints, key) => typeof hints[key] === 'string' ? hints[key] : '';
const hintBoolean = (hints, key) => hints[key] === true;
const urgency = (hints) => hints.urgency === 2 ? 'critical' : hints.urgency === 0 ? 'low' : 'normal';
const newestFirst = (a, b) => b.receivedAt - a.receivedAt || a.key.localeCompare(b.key);
const interactive = (record) => record.actions.length > 0 || record.reply !== null;
// Only file images survive a restart; pixmap URLs from the server die with the native object.
const persistentImage = (image) => /^file:\/\//.test(image) ? image : '';
const sameContent = (a, b) => (a.localKey || '') === (b.localKey || '') && a.app === b.app && a.desktopEntry === b.desktopEntry && a.title === b.title
  && a.body === b.body && a.urgency === b.urgency && a.image === b.image
  && JSON.stringify(a.actions) === JSON.stringify(b.actions) && (a.reply === null) === (b.reply === null);

function normalizeActions(values) {
  const seen = new Set(), actions = [];
  for (let i = 0; i + 1 < values.length && actions.length < MAX_ACTIONS; i += 2) {
    const key = bounded(values[i], 128), label = bounded(values[i + 1], 80);
    if (!key || seen.has(key)) continue;
    seen.add(key);
    actions.push({ key, label });
  }
  return actions;
}

export function parseNotificationArchive(input) {
  if (!isObject(input) || input.schemaVersion !== 1 || typeof input.dnd !== 'boolean'
    || !Array.isArray(input.records) || input.records.length > MAX_HISTORY) return null;
  const records = [], keys = new Set();
  for (const candidate of input.records) {
    if (!isObject(candidate) || typeof candidate.key !== 'string' || !candidate.key
      || candidate.key.length > 256 || keys.has(candidate.key)
      || typeof candidate.app !== 'string' || candidate.app.length > 80
      || typeof candidate.desktopEntry !== 'string' || candidate.desktopEntry.length > 512
      || typeof candidate.category !== 'string' || candidate.category.length > 512
      || typeof candidate.icon !== 'string' || candidate.icon.length > 512
      || typeof candidate.title !== 'string' || candidate.title.length > 160
      || typeof candidate.body !== 'string' || candidate.body.length > 4096
      || !Number.isFinite(candidate.receivedAt)
      || !['low', 'normal', 'critical'].includes(candidate.urgency)
      || typeof candidate.transient !== 'boolean' || typeof candidate.resident !== 'boolean'
      || typeof candidate.read !== 'boolean'
      || (candidate.image !== undefined && (typeof candidate.image !== 'string' || candidate.image.length > 512))) return null;
    keys.add(candidate.key);
    records.push({ key: candidate.key, wireId: null, sender: null, app: candidate.app,
      desktopEntry: candidate.desktopEntry, category: candidate.category, icon: candidate.icon,
      image: persistentImage(candidate.image || ''),
      title: candidate.title, body: candidate.body, receivedAt: candidate.receivedAt,
      urgency: candidate.urgency, transient: candidate.transient, resident: candidate.resident,
      read: candidate.read, actions: [], reply: null, repeat: 1 });
  }
  return { schemaVersion: 1, dnd: input.dnd, records: records };
}

// Reserve room for the shadow only where it fits. The same geometry drives the native surface,
// its scroll viewport and the physical-pixel rectangle used to blur notifications in saved clips.
export function notificationPopupFrame(outputWidth, outputHeight, belowBar, naturalHeight, shadowRoom, deviceScale = 1) {
  function safe(n) { return Number.isFinite(n) ? Math.max(0, n) : 0; }
  const w = safe(outputWidth), h = safe(outputHeight), room = safe(shadowRoom);
  const margin = Math.min(16, w / 2);
  const card = Math.min(360, w - 2 * margin);
  const side = Math.min(room, (w - card) / 2);
  const cardTop = Math.min(h, safe(belowBar) + 12);
  const top = Math.min(room, cardTop);
  const body = Math.min(safe(naturalHeight), Math.max(0, h - cardTop - 12));
  const bottom = Math.min(room, Math.max(0, h - cardTop - body));
  const width = card + 2 * side, height = top + body + bottom;
  const x = Math.max(0, Math.min(w - width, w - card - margin - side)), y = cardTop - top;
  const scale = Number.isFinite(deviceScale) && deviceScale > 0 ? deviceScale : 1;
  // Include all of the shadow/reveal, and never shrink the previous 408px corner on a wide output.
  const privacyLeft = Math.floor(Math.max(0, Math.min(x, w - 408)) * scale);
  return { x, y, width, height, side, top, bottom, body,
    privacy: { x: privacyLeft, y: 0, width: Math.ceil(w * scale) - privacyLeft,
      height: Math.ceil(Math.min(h, Math.max(y + height, cardTop + body + 16)) * scale) } };
}

// Card looks: a compact toast, a large title, a single line that opens on hover, and a source header.
export const notificationStyles = ['toast', 'bold', 'line', 'source'];
// Folded stacks in the center: a deck that counts itself on the icon, or a list of the next notifications.
export const stackStyles = ['deck', 'list'];

// Popup duration (seconds), how many popups fit on screen, the card look and the folded stack look,
// from the interface document.
export function popupPolicy(preferences) {
  const value = isObject(preferences) ? preferences : {};
  const seconds = Number.isInteger(value.notificationTimeout) ? Math.max(2, Math.min(30, value.notificationTimeout)) : DEFAULT_TIMEOUT / 1000;
  const limit = Number.isInteger(value.notificationPopups) ? Math.max(1, Math.min(5, value.notificationPopups)) : DEFAULT_POPUP_LIMIT;
  const style = notificationStyles.includes(value.notificationStyle) ? value.notificationStyle : notificationStyles[0];
  const stack = stackStyles.includes(value.notificationStack) ? value.notificationStack : stackStyles[0];
  return { timeout: seconds * 1000, limit, style, stack };
}

// The unread notifications automatic Do not disturb kept off the screen: how many, the apps that
// sent the most of them (three at most) and how many other apps sent the rest.
export function heldSummary(records) {
  const held = (Array.isArray(records) ? records : []).filter((record) =>
    isObject(record) && record.held === true && record.read !== true);
  const counts = new Map();
  held.forEach((record) => {
    const app = String(record.app || '').trim() || 'Unknown app';
    counts.set(app, (counts.get(app) || 0) + 1);
  });
  const apps = Array.from(counts.entries()).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
    .map((entry) => entry[0]);
  return { count: held.length, apps: apps.slice(0, 3), more: Math.max(0, apps.length - 3) };
}

// Whether a popup may show while Do not disturb lets important ones through: an important app or
// person ("through") or a critical notification.
export function passesDnd(record) {
  return isObject(record) && (record.through === true || record.urgency === 'critical');
}

export function createNotificationController(sessionId, scheduler, effects) {
  let state = Object.assign({}, EMPTY_STATE);
  let summaryEnabled = true;
  let nextId = 1, disposed = false;
  const live = new Map(), ephemeral = new Map(), timers = new Map(), remaining = new Map(), deadlines = new Map();
  const presented = new Set(), hovered = new Set(), popupKeys = new Set();
  const openCenters = new Set(), visibleCenters = new Set();
  let popupTimeout = DEFAULT_TIMEOUT, popupLimit = DEFAULT_POPUP_LIMIT;
  // What the Do not disturb switch lets through (logic/notification-focus.mjs dndModes).
  let dndMode = 'important';
  let savedDnd = false, savedDndPaused = false;
  function syncDnd() {
    const enabled = savedDnd && !savedDndPaused;
    if (state.dnd === enabled) { publish(); return; }
    state = Object.assign({}, state, { dnd: enabled });
    if (enabled) policyDismiss(undefined, dndMode === 'important' ? passesDnd : null); else publish();
  }
  function publish() {
    if (disposed) return;
    const history = state.history.some((record, index, records) =>
      index > 0 && newestFirst(records[index - 1], record) > 0)
      ? state.history.slice().sort(newestFirst) : state.history;
    state = Object.assign({}, state, { history: history,
      unread: history.filter((record) => !record.read).length,
      popups: history.filter((record) => record.wireId !== null && popupKeys.has(record.key))
        .concat(Array.from(ephemeral.values())) });
    effects.changed(state);
  }
  function stopTimer(key) {
    const timer = timers.get(key);
    // Retire ownership first; even a queued callback must not affect a replacement.
    timers.delete(key);
    if (timer && timer.cancel) timer.cancel();
  }
  function update(key, patch) {
    state = Object.assign({}, state, { history: state.history.map((record) =>
      record.key === key ? Object.assign({}, record, patch) : record) });
  }
  function dropPopup(key, reason) {
    let id = null;
    live.forEach((record, liveId) => { if (record.key === key) id = liveId; });
    if (id === null) return false;
    stopTimer(key); live.delete(id); presented.delete(key); hovered.delete(key);
    remaining.delete(key); deadlines.delete(key); popupKeys.delete(key);
    if (ephemeral.has(key)) ephemeral.delete(key);
    else if (state.history.some(record => record.key === key && record.localKey))
      state = Object.assign({}, state, { history: state.history.filter(record => record.key !== key) });
    else update(key, OFFLINE);
    effects.closed(id, reason);
    return true;
  }
  // Hides a popup. Interactive records stay live for the center; everything else closes natively.
  function retirePopup(key, reason) {
    let record = null;
    live.forEach((item) => { if (item.key === key) record = item; });
    if (!record) return false;
    if (ephemeral.has(key) || !interactive(record)) return dropPopup(key, reason);
    stopTimer(key); presented.delete(key); hovered.delete(key);
    remaining.delete(key); deadlines.delete(key); popupKeys.delete(key);
    const retained = state.history.filter((item) => item.wireId !== null && !popupKeys.has(item.key));
    retained.slice(MAX_RETAINED).forEach((item) => dropPopup(item.key, 1));
    return true;
  }
  function timeout(key, delay) {
    stopTimer(key);
    const timer = { cancel: null };
    const duration = Math.max(0, delay);
    remaining.set(key, duration);
    deadlines.set(key, scheduler.monotonicNow() + duration);
    timers.set(key, timer);
    let cancel;
    try {
      cancel = scheduler.schedule(duration, function() {
        if (disposed || timers.get(key) !== timer) return;
        // The one-shot scheduler already owns completion of the fired timer.
        timers.delete(key);
        retirePopup(key, 1); publish();
      });
    } catch (error) {
      if (timers.get(key) === timer) {
        timers.delete(key);
        deadlines.delete(key);
      }
      throw error;
    }
    if (timers.get(key) === timer) timer.cancel = cancel;
    else if (cancel) cancel();
  }
  // Retires the popups on screen; with `keep`, those it returns true for stay.
  function policyDismiss(reason, keep) {
    const keys = Array.from(live.values()).filter((record) => popupKeys.has(record.key)
      && (presented.has(record.key) || record.urgency === 'critical') && !(keep && keep(record))).map((record) => record.key);
    keys.forEach((key) => retirePopup(key, reason === undefined ? 4 : reason));
    publish();
  }
  function allocateId() {
    for (let count = 0; count <= 0xffffffff; count++) {
      const id = nextId; nextId = nextId === 0xffffffff ? 1 : nextId + 1;
      if (!live.has(id)) return id;
    }
    throw new Error('Notification ID space is exhausted');
  }
  function capHistory() {
    while (state.history.length > MAX_HISTORY) {
      const oldest = state.history[state.history.length - 1];
      if (oldest.wireId !== null) dropPopup(oldest.key, 4);
      state = Object.assign({}, state, { history: state.history.filter((record) => record.key !== oldest.key) });
    }
  }
  function archiveLive(id, reason) {
    const record = live.get(id);
    if (!record) return false;
    dropPopup(record.key, reason);
    return true;
  }
  // Whether a new notification goes to the center without a popup.
  function quietNow(record) {
    return (state.dnd && !(dndMode === 'important' && passesDnd(record))) || record.quiet === true
      || (state.focus && !passesDnd(record));
  }
  // Whether automatic Do not disturb, and nothing else, keeps this record off the screen.
  function heldByFocus(record) {
    return state.focus && !state.dnd && record.quiet !== true && record.urgency !== 'critical'
      && record.through !== true && state.status === 'available' && openCenters.size === 0;
  }
  function hasLivePopup(key) { return popupKeys.has(key); }
  function liveRecord(key) {
    const record = state.history.find((item) => item.key === key) || ephemeral.get(key);
    return record && record.wireId !== null ? record : null;
  }
  return {
    read: function() { return state; },
    savedSwitch: function() { return savedDnd; },
    notify: function(input) {
      if (disposed) return 0;
      const existing = input.replacesId > 0 ? live.get(input.replacesId) : null;
      const now = scheduler.wallNow(), id = existing ? input.replacesId : allocateId();
      const record = { key: existing ? existing.key : String(sessionId) + '.' + id,
        wireId: id, sender: input.sender || null, app: bounded(input.app || 'Unknown app', 80),
        desktopEntry: bounded(hintString(input.hints, 'desktop-entry'), 512),
        category: bounded(hintString(input.hints, 'category'), 512), icon: bounded(input.icon, 512),
        image: bounded(input.image, 512),
        title: bounded(input.title, 160), body: bounded(input.body, 4096), receivedAt: now,
        urgency: urgency(input.hints), transient: hintBoolean(input.hints, 'transient'),
        resident: hintBoolean(input.hints, 'resident'), read: visibleCenters.size > 0,
        actions: normalizeActions(input.actions || []),
        reply: input.reply ? { placeholder: bounded(input.reply.placeholder, 80) } : null,
        repeat: existing ? existing.repeat : 1 };
      // This is an in-process service-only property, never read from native hints.
      if (typeof input.localKey === 'string' && input.localKey) record.localKey = input.localKey;
      // The user turned this app off: it never reaches the screen or the center.
      if (input.rule === 'off') {
        if (existing) {
          if (ephemeral.has(existing.key)) ephemeral.delete(existing.key);
          archiveLive(id, 4);
          state = Object.assign({}, state, { history: state.history.filter((item) => item.key !== existing.key) });
        } else effects.closed(id, 4);
        publish(); return id;
      }
      record.quiet = input.rule === 'quiet';
      if (input.rule === 'through') record.through = true;
      const repeated = existing || record.transient ? null : state.history.find((item) =>
        now - item.receivedAt <= REPEAT_WINDOW && sameContent(item, record));
      if (repeated) {
        record.repeat = repeated.repeat + 1;
        if (repeated.wireId !== null) archiveLive(repeated.wireId, 4);
        state = Object.assign({}, state, { history: state.history.filter((item) => item.key !== repeated.key) });
      }
      if (existing) {
        stopTimer(existing.key); presented.delete(existing.key); hovered.delete(existing.key); popupKeys.delete(existing.key);
        remaining.delete(existing.key); deadlines.delete(existing.key);
      }
      if (record.transient) {
        if (existing) {
          ephemeral.delete(existing.key);
          state = Object.assign({}, state, { history: state.history.filter((item) => item.key !== existing.key) });
        }
        const canPopupTransient = state.status === 'available' && !quietNow(record) && openCenters.size === 0;
        if (!canPopupTransient) { live.delete(id); effects.closed(id, 4); publish(); return id; }
        ephemeral.set(record.key, record); live.set(id, record); presented.add(record.key); popupKeys.add(record.key);
        const requestedTimeout = Number(input.expireTimeout);
        if (record.urgency !== 'critical' && requestedTimeout !== 0) {
          const delay = requestedTimeout < 0 || !Number.isFinite(requestedTimeout)
            ? popupTimeout : Math.min(requestedTimeout, 0x7fffffff);
          remaining.set(record.key, delay);
        }
        const visiblePopups = state.history.filter((item) => popupKeys.has(item.key))
          .concat(Array.from(ephemeral.values()));
        visiblePopups.slice(popupLimit).forEach((overflow) => dropPopup(overflow.key, 4));
        publish(); return id;
      }
      if (existing) ephemeral.delete(existing.key);
      const canPopup = state.status === 'available' && !quietNow(record) && openCenters.size === 0;
      if (!canPopup && heldByFocus(record)) record.held = true;
      state = Object.assign({}, state, { history: [record].concat(state.history.filter((item) => item.key !== record.key)) });
      live.set(id, record);
      if (!canPopup) {
        // Suppressed popups still reach the center; only interactive ones keep their native object.
        if ((state.status === 'available' || record.localKey) && interactive(record)) {
          retirePopup(record.key, 4); capHistory(); publish(); return id;
        }
        if (existing) dropPopup(existing.key, 4); else effects.closed(id, 4);
        update(record.key, OFFLINE);
        live.delete(id); capHistory(); publish(); return id;
      }
      presented.add(record.key); popupKeys.add(record.key);
      const requested = Number(input.expireTimeout);
      if (record.urgency !== 'critical' && requested !== 0) {
        const delay = requested < 0 || !Number.isFinite(requested) ? popupTimeout : Math.min(requested, 0x7fffffff);
        remaining.set(record.key, delay);
      }
      const visible = state.history.filter((item) => popupKeys.has(item.key))
        .concat(Array.from(ephemeral.values()));
      visible.slice(popupLimit).forEach((overflow) => retirePopup(overflow.key, 4));
      capHistory(); publish(); return id;
    },
    closeFromSender: function(id) {
      const record = live.get(id); if (!record) return false;
      archiveLive(id, 3);
      state = Object.assign({}, state, { history: state.history.filter((item) => item.key !== record.key) });
      publish(); return true;
    },
    dismiss: function(key) {
      const record = state.history.find((item) => item.key === key) || ephemeral.get(key); if (!record) return;
      if (record.wireId !== null) archiveLive(record.wireId, 2);
      state = Object.assign({}, state, { history: state.history.filter((item) => item.key !== key) });
      publish();
    },
    clearGroup: function(groupKey) {
      const remove = state.history.filter((record) => (record.desktopEntry || record.app.trim().toLowerCase() || 'unknown') === groupKey);
      remove.forEach((record) => { if (record.wireId !== null) archiveLive(record.wireId, 4); });
      const keys = new Set(remove.map((record) => record.key));
      state = Object.assign({}, state, { history: state.history.filter((record) => !keys.has(record.key)) });
      publish();
    },
    clearAll: function() {
      state.history.slice().forEach((record) => { if (record.wireId !== null) archiveLive(record.wireId, 4); });
      state = Object.assign({}, state, { history: [] }); publish();
    },
    invoke: function(key, actionKey) {
      const record = liveRecord(key);
      if (!record || !record.actions.some((action) => action.key === actionKey)) return false;
      const id = record.wireId; effects.action(id, actionKey);
      if (!record.resident) archiveLive(id, 2);
      publish(); return true;
    },
    reply: function(key, text) {
      const record = liveRecord(key), message = String(text || '').trim();
      if (!record || record.reply === null || !message) return false;
      const id = record.wireId; effects.reply(id, message.slice(0, 4096));
      if (!record.resident) archiveLive(id, 2);
      publish(); return true;
    },
    // Applies to popups that arrive afterwards; apps that ask for their own timeout keep it.
    setPopupPolicy: function(policy) {
      popupTimeout = policy.timeout;
      popupLimit = policy.limit;
    },
    setDnd: function(enabled) {
      savedDnd = enabled === true;
      syncDnd();
    },
    setSavedDndPaused: function(paused) {
      if (savedDndPaused === paused) return;
      savedDndPaused = paused === true;
      syncDnd();
    },
    // "important" lets important and critical notifications through the switch; "all" keeps every
    // popup off the screen. Turning to "all" while the switch is on clears what is still shown.
    setDndMode: function(mode) {
      const next = mode === 'all' ? 'all' : 'important';
      if (next === dndMode) return;
      dndMode = next;
      if (state.dnd && next === 'all') policyDismiss();
    },
    // Automatic Do not disturb: shown popups step aside like for the switch, except critical ones.
    setFocus: function(active, reason) {
      const focusReason = active ? String(reason || '') : '';
      if (state.focus === active && state.focusReason === focusReason) return;
      const starting = active && !state.focus, ending = !active && state.focus;
      const endedReason = state.focusReason;
      state = Object.assign({}, state, { focus: active, focusReason });
      if (ending) {
        const summary = heldSummary(state.history);
        if (state.history.some((record) => record.held))
          state = Object.assign({}, state, { history: state.history.map((record) => {
            if (!record.held) return record;
            const copy = Object.assign({}, record); delete copy.held; return copy;
          }) });
        publish();
        if (summaryEnabled && !state.dnd && summary.count > 0 && effects.summary)
          effects.summary(Object.assign({ reason: endedReason }, summary));
        return;
      }
      if (!starting) { publish(); return; }
      const keys = Array.from(live.values()).filter((record) => popupKeys.has(record.key)
        && presented.has(record.key) && record.urgency !== 'critical').map((record) => record.key);
      keys.forEach((key) => retirePopup(key, 4));
      publish();
    },
    // Whether the end of automatic Do not disturb reports what it held (focusSummary).
    setSummary: function(enabled) { summaryEnabled = enabled !== false; },
    // One card the shell writes itself (the summary after automatic Do not disturb): it never enters
    // the center, has no app behind it and replaces the previous one. Returns its key, or '' when
    // popups cannot show now.
    showSummary: function(input) {
      if (disposed || state.status !== 'available' || state.dnd || state.focus || openCenters.size) return '';
      ephemeral.forEach((record) => { if (record.summary) dropPopup(record.key, 4); });
      const id = allocateId(), values = isObject(input) ? input : {};
      const summaryCount = Number.isSafeInteger(values.summaryCount) ? Math.min(MAX_HISTORY, Math.max(0, values.summaryCount)) : 0;
      const record = { key: String(sessionId) + '.summary.' + id, wireId: id, sender: null,
        app: bounded(values.app || 'Pentad', 80), desktopEntry: '', category: '', icon: bounded(values.icon, 512),
        image: '', title: bounded(values.title, 160), body: bounded(values.body, 4096), receivedAt: scheduler.wallNow(),
        urgency: 'normal', transient: true, resident: false, read: true, actions: [], reply: null, repeat: 1,
        summary: true, summaryCount };
      ephemeral.set(record.key, record); live.set(id, record); presented.add(record.key); popupKeys.add(record.key);
      remaining.set(record.key, popupTimeout);
      const visible = state.history.filter((item) => popupKeys.has(item.key)).concat(Array.from(ephemeral.values()));
      visible.slice(popupLimit).forEach((overflow) => { if (overflow.key !== record.key) retirePopup(overflow.key, 4); });
      publish(); return record.key;
    },
    setCenterOpen: function(outputId, open) {
      if (open && openCenters.has(outputId)) return;
      if (open) openCenters.add(outputId);
      else { openCenters.delete(outputId); visibleCenters.delete(outputId); }
      if (openCenters.size && Array.from(live.values()).some((record) => popupKeys.has(record.key)
        && (presented.has(record.key) || record.urgency === 'critical'))) policyDismiss();
    },
    setCenterPresented: function(outputId, isPresented) {
      if (isPresented) {
        visibleCenters.add(outputId);
        if (!state.history.some((record) => !record.read)) return;
        state = Object.assign({}, state, { history: state.history.map((record) =>
          record.read ? record : Object.assign({}, record, { read: true })) });
        publish();
      } else visibleCenters.delete(outputId);
    },
    // Marks these records read: the notch sheet showed them (logic/important.mjs reads `read` as seen).
    markRead: function(keys) {
      const wanted = new Set((Array.isArray(keys) ? keys : []).map(String));
      if (!state.history.some((record) => !record.read && wanted.has(record.key))) return;
      state = Object.assign({}, state, { history: state.history.map((record) =>
        record.read || !wanted.has(record.key) ? record : Object.assign({}, record, { read: true })) });
      publish();
    },
    setPresented: function(key, isPresented) {
      if (!hasLivePopup(key)) return;
      if (!isPresented) {
        if (!presented.has(key)) return;
        presented.delete(key);
        const deadline = deadlines.get(key);
        if (deadline !== undefined) {
          remaining.set(key, Math.max(0, deadline - scheduler.monotonicNow()));
          deadlines.delete(key); stopTimer(key);
        }
        return;
      }
      const record = state.history.find((item) => item.key === key) || ephemeral.get(key);
      if (openCenters.size || (record ? quietNow(record) : state.dnd)) return;
      presented.add(key);
      if (record && record.urgency !== 'critical' && !hovered.has(key) && remaining.has(key) && !timers.has(key))
        timeout(key, remaining.get(key));
    },
    setHovered: function(key, isHovered) {
      if (!hasLivePopup(key)) return;
      if (isHovered) {
        hovered.add(key);
        if (timers.has(key)) {
          const deadline = deadlines.get(key);
          if (deadline !== undefined) remaining.set(key, Math.max(0, deadline - scheduler.monotonicNow()));
          stopTimer(key); deadlines.delete(key);
        }
      } else {
        hovered.delete(key);
        if (presented.has(key) && remaining.has(key)) timeout(key, remaining.get(key));
      }
    },
    senderLost: function(sender) {
      const matches = [];
      live.forEach((record, id) => { if (record.sender === sender) matches.push([id, record]); });
      matches.forEach((pair) => {
        const id = pair[0], record = pair[1]; stopTimer(record.key); live.delete(id);
        presented.delete(record.key); hovered.delete(record.key); remaining.delete(record.key); deadlines.delete(record.key); popupKeys.delete(record.key);
        if (ephemeral.has(record.key)) ephemeral.delete(record.key);
        else update(record.key, OFFLINE);
      });
      publish();
    },
    setStatus: function(status) {
      if (state.status === status) return;
      const unavailable = state.status === 'available' && status !== 'available';
      state = Object.assign({}, state, { status: status });
      if (unavailable) Array.from(live.values()).forEach(record => record.localKey ? retirePopup(record.key, 4) : archiveLive(record.wireId, 4));
      publish();
    },
    restore: function(archive) {
      const parsed = parseNotificationArchive(archive);
      if (!parsed) throw new TypeError('Invalid notification archive');
      savedDnd = parsed.dnd;
      state = Object.assign({}, state, { dnd: savedDnd && !savedDndPaused,
        history: parsed.records.filter((record) => !record.transient) });
      capHistory(); publish();
    },
    archive: function() {
      return { schemaVersion: 1, dnd: savedDnd,
        records: state.history.filter((record) => !record.transient && !record.localKey).slice(0, MAX_HISTORY).map((record) => {
          const copy = Object.assign({}, record, OFFLINE, { image: persistentImage(record.image) });
          delete copy.repeat;
          delete copy.quiet;
          delete copy.held;
          return copy;
        }) };
    },
    dispose: function() {
      if (disposed) return;
      disposed = true;
      const ownedTimers = Array.from(timers.values());
      timers.clear();
      ownedTimers.forEach(timer => { if (timer.cancel) timer.cancel(); });
      live.clear(); ephemeral.clear(); presented.clear(); hovered.clear(); popupKeys.clear();
      remaining.clear(); openCenters.clear(); visibleCenters.clear(); deadlines.clear();
    },
  };
}

export function notificationGroupKey(record) {
  return record.desktopEntry || record.app.trim().toLowerCase() || 'unknown';
}

export function groupNotifications(records) {
  const groups = new Map();
  records.forEach((record) => {
    const key = notificationGroupKey(record), group = groups.get(key) || [];
    group.push(record); groups.set(key, group);
  });
  return Array.from(groups.entries()).map(([key, items]) => {
    const sorted = items.slice().sort((a, b) => b.receivedAt - a.receivedAt);
    return { key: key, app: sorted[0].app, icon: sorted[0].icon, latestAt: sorted[0].receivedAt,
      unread: sorted.filter((item) => !item.read).length, records: sorted };
  }).sort((a, b) => b.latestAt - a.latestAt || a.key.localeCompare(b.key));
}

export function chooseNotificationOutput(outputs, focusedId) {
  if (!outputs.length) return null;
  const focused = focusedId && outputs.find((output) => output.id === focusedId || output.name === focusedId);
  return focused ? focused.id : outputs[0].id;
}

export function routeNotifications(records, outputs, focusedId, previous) {
  const valid = new Set(outputs.map((output) => output.id)), result = new Map();
  records.forEach((record) => {
    const prior = previous.get(record.key);
    result.set(record.key, prior && valid.has(prior) ? prior : chooseNotificationOutput(outputs, focusedId));
  });
  return result;
}

// The "default" action is the card click itself, so it never doubles as a button.
export function notificationButtons(record) {
  return record && record.wireId !== null ? record.actions.filter((action) => action.key !== 'default') : [];
}

export function hasDefaultAction(record) {
  return !!record && record.wireId !== null && record.actions.some((action) => action.key === 'default');
}

function sourceNames(record) {
  const names = new Set();
  const add = (value) => {
    const raw = String(value || '').trim().toLowerCase(), name = raw.replace(/\.desktop$/, '');
    if (!name) return;
    names.add(raw);
    names.add(name);
    // Reverse-DNS entries (org.telegram.desktop) often map to a short window class.
    const parts = name.split('.').filter((part) => part && part !== 'desktop');
    if (parts.length > 1) names.add(parts[parts.length - 1]);
  };
  add(record.desktopEntry);
  add(record.app);
  return names;
}

// The title leads unless it is missing or only repeats the app's name; then the body's first
// line leads and the rest becomes the detail.
// A notice says everything in its title: no detail, picture, app buttons or reply, and nothing urgent.
// The center and popups draw it as a one-line capsule instead of a full card.
export function isNotice(record) {
  if (!record || record.urgency === 'critical' || record.image || record.reply) return false;
  if (notificationButtons(record).length > 0) return false;
  return notificationText(record).detail === '';
}
// Cards without app buttons offer one Open button when the source can be reached: the app's own default
// action, or the desktop entry the shell can launch or focus. A notice stays a single line instead.
export function offersOpen(record) {
  if (!record || isNotice(record) || notificationButtons(record).length > 0) return false;
  return hasDefaultAction(record) || String(record.desktopEntry || '').trim() !== '';
}
export function notificationText(record) {
  const title = String(record.title || '').trim(), body = String(record.body || '').trim();
  if (title && !sourceNames(record).has(title.toLowerCase())) return { headline: title, detail: body };
  if (!body) return { headline: title || String(record.app || '').trim(), detail: '' };
  const lineBreak = body.indexOf('\n');
  return lineBreak < 0 ? { headline: body, detail: '' }
    : { headline: body.slice(0, lineBreak).trim(), detail: body.slice(lineBreak + 1).trim() };
}

// Compact relative time: "now", "5 min", "3 h", then a clock time today, "Yesterday" or a date.
export function formatNotificationTime(receivedAt, now, labels) {
  const text = labels || {};
  const delta = Math.max(0, now - receivedAt);
  const minute = 60 * 1000, hour = 60 * minute;
  if (delta < minute) return text.now || 'now';
  if (delta < hour) return Math.floor(delta / minute) + ' ' + (text.minutes || 'min');
  if (delta < 6 * hour) return Math.floor(delta / hour) + ' ' + (text.hours || 'h');
  const received = new Date(receivedAt), current = new Date(now);
  if (received.toDateString() === current.toDateString())
    return text.clock ? text.clock(received) : received.toTimeString().slice(0, 5);
  const yesterday = new Date(current.getFullYear(), current.getMonth(), current.getDate() - 1);
  if (received.toDateString() === yesterday.toDateString()) return text.yesterday || 'Yesterday';
  return text.date ? text.date(received) : received.toISOString().slice(0, 10);
}
