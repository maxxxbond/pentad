// Client side of the Pentad worker protocol v1 (tools/pentad_worker.py), described in
// docs/development/worker.md.
// One UTF-8 JSON object per line in each direction. The QML adapter (Worker.qml) owns the
// Process, the 5 s hello timer and the restart timer; this model owns ids, queueing before
// hello, callbacks keyed by id and the restart/backoff decision. It never touches a process:
// it is given write(line) (the line already ends in a newline) and is fed receive(line).
//
// Every request gets exactly one onResult call with a plain object:
//   { ok: true, value, cached? }  or  { ok: false, reason, message? }
// including `service-stopped` when the worker dies, `cancelled` and `unavailable`.
// Callbacks only ever receive plain JSON objects (no arrays at the top level of a signal).

export const WORKER_PROTOCOL = 1;
export const WORKER_REQUEST_LIMIT = 1024 * 1024;
export const WORKER_HELLO_TIMEOUT_MS = 5000;
export const WORKER_BACKOFF_MS = [1000, 2000, 4000, 8000, 16000, 30000];
export const WORKER_CRASH_LIMIT = 5;
export const WORKER_CRASH_WINDOW_MS = 120000;
// A worker that went unavailable or into a crash loop gets one fresh start per window, on a user-initiated call.
export const WORKER_RECOVERY_MS = 30000;
export const WORKER_DEFAULT_TIMEOUT_MS = 120000;
export const WORKER_LLM_TIMEOUT_MS = 600000;
// Ops of protocol v1: what accepts() answers for before the worker has said hello.
export const WORKER_OPS = [
  'file.run', 'image.ocr', 'image.barcode', 'pdf.text', 'ocr.languages', 'text.translate',
  'llm.chat', 'llm.embed', 'llm.models', 'llm.loaded', 'llm.warm', 'secret.status', 'secret.store', 'secret.clear',
  'system.vram', 'worker.stats', 'worker.clear-cache'
];

const isPlain = value => !!value && typeof value === 'object' && !Array.isArray(value);
const fail = (reason, message) => ({ ok: false, reason, message: message || '' });
const beforeDispatch = (reason, message) => ({ ok: false, reason, message: message || '', notDispatched: true });

export function canFallbackFileRun(result) {
  return isPlain(result) && result.ok === false
    && Object.prototype.hasOwnProperty.call(result, 'notDispatched') && result.notDispatched === true
    && (result.reason === 'unavailable' || result.reason === 'unsupported');
}

// A beforeSend guard is a trusted host-local synchronous decision, not a wire field,
// capability grant or provider call. Only fixed Result reasons are allowed through; do not
// propagate callback messages, exception contents, arbitrary fields or fallback markers.
const guardReasons = new Set([
  'unavailable', 'device-removed', 'denied', 'timeout', 'unsupported', 'conflict', 'io',
  'safe-mode', 'preview', 'superseded', 'invalid-response', 'service-missing', 'service-stopped',
  'cancelled', 'busy', 'invalid-input'
]);
const invalidGuard = () => fail('denied', 'request authorization check failed');
function dispatchAuthorization(guard) {
  try {
    const value = guard();
    if (!isPlain(value)) return invalidGuard();
    if ('then' in value) {
      // Reject promises/thenables without awaiting or invoking an arbitrary then method.
      // Consume rejection of a real Promise (including a cross-realm one) without propagating it.
      if (typeof Promise === 'function') {
        try { Promise.prototype.then.call(value, undefined, () => {}); } catch (error) {}
      }
      return invalidGuard();
    }
    const keys = Object.keys(value);
    const ok = Object.getOwnPropertyDescriptor(value, 'ok');
    if (!ok || !ok.enumerable || !Object.prototype.hasOwnProperty.call(ok, 'value')) return invalidGuard();
    if (keys.length === 1 && ok.value === true) return { ok: true };
    const reason = Object.getOwnPropertyDescriptor(value, 'reason');
    if (keys.length === 2 && ok.value === false && reason && reason.enumerable
        && Object.prototype.hasOwnProperty.call(reason, 'value') && guardReasons.has(reason.value))
      return fail(reason.value, 'request denied before dispatch');
  } catch (error) { /* authorization errors fail closed, without exposing error contents */ }
  return invalidGuard();
}

export function defaultTimeoutMs(op) {
  return typeof op === 'string' && op.indexOf('llm.') === 0 ? WORKER_LLM_TIMEOUT_MS : WORKER_DEFAULT_TIMEOUT_MS;
}

// Returns the line to write (with newline), or null when the request cannot be encoded
// or exceeds the 1 MiB request limit.
export function encodeRequest(id, op, payload, timeoutMs) {
  let body = '';
  try { body = JSON.stringify({ type: 'request', id, op, payload: payload === undefined ? {} : payload, timeoutMs }); } catch (error) { return null; }
  if (typeof body !== 'string' || utf8Length(body) > WORKER_REQUEST_LIMIT) return null;
  return body + '\n';
}

// The worker limits bytes, not UTF-16 code units: Cyrillic text is two bytes per character.
export function utf8Length(text) {
  let bytes = 0;
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    if (code < 0x80) bytes += 1;
    else if (code < 0x800) bytes += 2;
    else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) { bytes += 4; i++; }
    else bytes += 3;
  }
  return bytes;
}

export function encodeCancel(id) { return JSON.stringify({ type: 'cancel', id }) + '\n'; }
export function encodeShutdown() { return JSON.stringify({ type: 'shutdown' }) + '\n'; }

// Parses one worker line: { message } for a JSON object, { empty } for a blank line, { error } otherwise.
export function decodeLine(line) {
  if (typeof line !== 'string') return { error: true };
  const text = line.trim();
  if (!text) return { empty: true };
  let message = null;
  try { message = JSON.parse(text); } catch (error) { return { error: true }; }
  return isPlain(message) && typeof message.type === 'string' ? { message } : { error: true };
}

export function backoffMs(crashes) {
  const index = Math.max(0, Math.min(WORKER_BACKOFF_MS.length - 1, crashes - 1));
  return WORKER_BACKOFF_MS[index];
}

export class WorkerClient {
  // options: { write(line), now() }; now defaults to Date.now. An explicit false or a throw
  // from write means delivery is uncertain; a void return is normal for existing adapters.
  constructor(options) {
    const opts = options || {};
    this.writeLine = typeof opts.write === 'function' ? opts.write : () => {};
    this.clock = typeof opts.now === 'function' ? opts.now : () => Date.now();
    this.nextId = 1;
    this.entries = new Map();   // id -> { op, callbacks, beforeSend, checking, timeoutMs, line, sent }
    this.crashes = [];
    this.opSet = null;          // ops announced by the last hello
    this.retiring = false;
    this.transportGeneration = 0;
    // 'starting' also represents a scheduled retry during backoff, when no child exists.
    // Only the adapter's actual started() notification opens a handshake window.
    this.handshakeActive = false;
    this.stopDepth = 0;         // suppress lazy start during synchronous stop notification
    this.state = 'idle';        // idle | starting | ready | crash-loop | unavailable
    this.lastActivityMs = this.clock();
    this.downSinceMs = 0;       // when the state last became crash-loop or unavailable
  }

  get busyCount() { return this.entries.size; }

  // True when requests wait and no process is running or coming: the adapter should start one.
  get needsStart() { return this.stopDepth === 0 && this.state === 'idle' && this.entries.size > 0; }

  // Whether the worker takes this op: any v1 op while it can still start, the announced set when ready.
  accepts(op) {
    if (typeof op !== 'string') return false;
    if (this.state === 'crash-loop' || this.state === 'unavailable') return false;
    if (this.state === 'ready' && this.opSet) return this.opSet.has(op);
    return WORKER_OPS.indexOf(op) >= 0;
  }

  // Returns the request id. onResult is called exactly once, possibly before this returns.
  // Optional beforeSend() is synchronous host-only policy: { ok: true } or
  // { ok: false, reason }. Rechecked immediately before each actual wire attempt.
  request(op, payload, options) {
    const opts = options || {};
    const id = this.nextId++;
    let hook;
    try { hook = opts.beforeSend; } catch (error) { hook = null; }
    const entry = {
      op,
      onProgress: typeof opts.onProgress === 'function' ? opts.onProgress : null,
      onPartial: typeof opts.onPartial === 'function' ? opts.onPartial : null,
      onResult: typeof opts.onResult === 'function' ? opts.onResult : null,
      timeoutMs: Number.isFinite(opts.timeoutMs) && opts.timeoutMs > 0 ? Math.floor(opts.timeoutMs) : defaultTimeoutMs(op),
      line: '',
      sent: false,
      beforeSend: typeof hook === 'function' ? hook : null,
      checking: false
    };
    this.lastActivityMs = this.clock();
    if (typeof op !== 'string' || !op) { this.settle(entry, fail('invalid-input', 'missing op')); return id; }
    if (payload !== undefined && !isPlain(payload)) { this.settle(entry, fail('invalid-input', 'payload must be an object')); return id; }
    if (hook !== undefined && typeof hook !== 'function') { this.settle(entry, invalidGuard()); return id; }
    if (this.state === 'crash-loop' || this.state === 'unavailable') { this.settle(entry, beforeDispatch('unavailable', this.state)); return id; }
    if (this.state === 'ready' && this.opSet && !this.opSet.has(op)) { this.settle(entry, beforeDispatch('unsupported', op)); return id; }
    entry.line = encodeRequest(id, op, payload, entry.timeoutMs);
    if (entry.line === null) { this.settle(entry, fail('invalid-input', 'request is larger than 1 MiB or not serializable')); return id; }
    this.entries.set(id, entry);
    if (this.state === 'ready' && !this.retiring) this.send(id, entry);
    return id;
  }

  // Queued requests settle at once as cancelled; sent ones get a cancel line and the worker's result.
  cancel(id) {
    const entry = this.entries.get(id);
    if (!entry) return false;
    if (!entry.sent) {
      this.entries.delete(id);
      this.settle(entry, fail('cancelled'));
      return true;
    }
    this.writeLine(encodeCancel(id));
    return true;
  }

  // The process is running: wait for hello. Returns the same shape as stopped().
  started() {
    if (this.state === 'crash-loop' || this.state === 'unavailable') return this.decision(false, 0);
    this.transportGeneration++;
    this.state = 'starting';
    this.handshakeActive = true;
    this.retiring = false;
    this.opSet = null;
    // stopped() already removes sent requests. Never erase dispatch provenance on a surviving
    // entry, even if an adapter reports started twice before reporting the previous stop.
    this.lastActivityMs = this.clock();
    return this.decision(false, 0);
  }

  // The 5 s hello timer fired. The adapter must kill the process (kill: true); no restart follows.
  helloTimedOut() {
    if (this.state !== 'starting' || !this.handshakeActive) return this.decision(false, 0);
    this.makeUnavailable();
    const out = this.decision(false, 0);
    out.kill = true;
    return out;
  }

  // The process ended. Returns { restart, delayMs, state }.
  stopped(nowMs) {
    // A duplicate stop notification from a lost-result callback has no replacement process
    // to stop. If a replacement did start, its non-idle state and generation distinguish it.
    if (this.stopDepth > 0 && (this.state === 'idle' || this.state === 'crash-loop' || this.state === 'unavailable'
        || (this.state === 'starting' && !this.handshakeActive)))
      return this.decision(false, 0);
    const generation = ++this.transportGeneration;
    const at = Number.isFinite(nowMs) ? nowMs : this.clock();
    this.lastActivityMs = at;
    this.opSet = null;
    // Invalidate the old handshake before any lost-result callback. A callback can start a
    // real replacement, whose new handshake must not be cleared by this old stop on return.
    this.handshakeActive = false;
    if (this.state === 'unavailable' || this.state === 'crash-loop') return this.decision(false, 0);
    const intentional = this.retiring;
    this.retiring = false;
    if (!intentional) {
      const kept = [];
      for (const time of this.crashes) if (at - time < WORKER_CRASH_WINDOW_MS) kept.push(time);
      kept.push(at);
      this.crashes = kept;
    }
    const crashLoop = !intentional && this.crashes.length >= WORKER_CRASH_LIMIT;
    // The old pipe is already gone. Fence it before any lost-result callback: new requests
    // queue (or fail pre-dispatch in a crash loop), and a stale hello cannot reopen this pipe.
    // The adapter gets exactly one normal restart/backoff decision *after* callbacks.
    this.state = crashLoop ? 'crash-loop' : 'idle';
    if (crashLoop) this.downSinceMs = at;
    // Sent requests are lost with the process and never replayed; queued ones survive.
    const lost = [];
    for (const [id, entry] of [...this.entries]) if (entry.sent) { this.entries.delete(id); lost.push(entry); }
    this.stopDepth++;
    try {
      for (const entry of lost) this.settle(entry, fail('service-stopped', 'worker stopped'));
      // A callback can start a replacement or explicitly recover/reset a crash loop. Do not
      // overwrite that newer lifecycle; if it is idle, still hand queued work to the adapter.
      if (this.transportGeneration !== generation)
        return this.decision(this.state === 'idle' && this.entries.size > 0, 0);
      if (intentional) return this.decision(this.entries.size > 0, 0);
      if (crashLoop) {
        this.failQueued('unavailable', 'crash-loop');
        if (this.transportGeneration !== generation)
          return this.decision(this.state === 'idle' && this.entries.size > 0, 0);
        return this.decision(false, 0);
      }
      const restart = this.entries.size > 0;
      this.state = restart ? 'starting' : 'idle';
      return this.decision(restart, backoffMs(this.crashes.length));
    } finally {
      this.stopDepth--;
    }
  }

  // Intentional stop (idle exit, shell shutdown): asks the worker to shut down; not a crash.
  // The adapter then closes the process and calls stopped() as usual.
  retire() {
    if (this.state === 'idle') return;
    this.transportGeneration++;
    this.retiring = true;
    if (this.state === 'ready') this.writeLine(encodeShutdown());
  }

  // Leaves crash-loop / unavailable, e.g. after the user asks to retry.
  reset() {
    // Healthy reset alone leaves the same transport generation. Leaving a down state or
    // clearing a retirement invalidates a decision tied to the previous lifecycle.
    if (this.retiring || this.state === 'crash-loop' || this.state === 'unavailable')
      this.transportGeneration++;
    this.crashes = [];
    this.retiring = false;
    if (this.state === 'crash-loop' || this.state === 'unavailable') {
      this.handshakeActive = false;
      this.state = 'idle';
    }
  }

  // Recovery for a user-initiated call: a worker that has been down for WORKER_RECOVERY_MS gets
  // one fresh start. Going down again restarts the wait, so there is one retry per window.
  // Returns true when the client left crash-loop / unavailable.
  recover(nowMs) {
    if (this.state !== 'crash-loop' && this.state !== 'unavailable') return false;
    const at = Number.isFinite(nowMs) ? nowMs : this.clock();
    if (at - this.downSinceMs < WORKER_RECOVERY_MS) return false;
    this.reset();
    return true;
  }

  // Feeds one stdout line. Returns { kill: true } when the process must be killed.
  receive(line) {
    const decoded = decodeLine(line);
    if (decoded.empty) return { kill: false };
    this.lastActivityMs = this.clock();
    if (decoded.error) return { kill: false };
    const message = decoded.message;
    if (message.type === 'hello') return this.hello(message);
    if (this.state !== 'ready') return { kill: false };
    const id = message.id;
    if (!Number.isInteger(id) || !this.entries.has(id)) return { kill: false };
    const entry = this.entries.get(id);
    // A worker has no authority over a queued, not-yet-attempted request, even if it guesses
    // its id while retiring or while a reentrant local authorization check is evaluating.
    if (!entry.sent) return { kill: false };
    if (message.type === 'progress') {
      if (entry.onProgress) this.guard(entry.onProgress, isPlain(message.data) ? message.data : {});
    } else if (message.type === 'partial') {
      if (entry.onPartial) this.guard(entry.onPartial, isPlain(message.chunk) ? message.chunk : {});
    } else if (message.type === 'result') {
      this.entries.delete(id);
      const result = message.result;
      // Wire data cannot grant permission to retry a potentially completed
      // write, even if a future worker erroneously includes this field.
      if (isPlain(result) && Object.prototype.hasOwnProperty.call(result, 'notDispatched')) delete result.notDispatched;
      this.settle(entry, isPlain(result) && typeof result.ok === 'boolean' ? result : fail('invalid-response', 'malformed result'));
    }
    return { kill: false };
  }

  hello(message) {
    // A delayed old hello during restart backoff is not a new process. Wait for started(),
    // then consume that handshake exactly once before considering the offered operations.
    if (this.state !== 'starting' || !this.handshakeActive) return { kill: false };
    this.handshakeActive = false;
    if (message.protocol !== WORKER_PROTOCOL) {
      this.makeUnavailable();
      return { kill: true };
    }
    const announced = new Set(Array.isArray(message.ops) ? message.ops.filter(op => typeof op === 'string') : []);
    const generation = ++this.transportGeneration;
    this.opSet = announced;
    this.state = 'ready';
    for (const [id, entry] of [...this.entries]) {
      // A callback or write may stop/replace the process or cancel a later queued entry.
      // Do not continue draining an old snapshot, or ever reclassify a sent entry as unsent.
      if (this.state !== 'ready' || this.opSet !== announced || this.transportGeneration !== generation) break;
      if (this.entries.get(id) !== entry || entry.sent || entry.checking) continue;
      if (!announced.has(entry.op)) { this.entries.delete(id); this.settle(entry, beforeDispatch('unsupported', entry.op)); }
      // A retire during start keeps queued work for the next process instead of losing it.
      else if (!this.retiring) this.send(id, entry);
    }
    return { kill: false };
  }

  send(id, entry) {
    if (this.entries.get(id) !== entry || entry.sent || entry.checking
        || this.state !== 'ready' || this.retiring) return;
    if (entry.beforeSend) {
      const generation = this.transportGeneration, announced = this.opSet;
      entry.checking = true;
      const decision = dispatchAuthorization(entry.beforeSend);
      entry.checking = false;
      // The guard may have cancelled this request, stopped/replaced the worker, or re-entered
      // hello. Never act on stale entry identities or on a previous transport generation.
      if (this.entries.get(id) !== entry || entry.sent) return;
      if (!decision.ok) {
        this.entries.delete(id);
        entry.line = '';
        entry.beforeSend = null;
        this.settle(entry, decision);
        return;
      }
      if (this.state !== 'ready' || this.retiring || this.transportGeneration !== generation || this.opSet !== announced) {
        // If a fresh hello already ran reentrantly it skipped this checking entry; settle it
        // safely rather than strand it or retry recursively. Otherwise keep unsent work for
        // the next hello, which will obtain a fresh authorization decision.
        if (this.state === 'ready' && !this.retiring) {
          this.entries.delete(id);
          entry.line = '';
          entry.beforeSend = null;
          this.settle(entry, fail('service-stopped', 'worker changed during authorization'));
        }
        return;
      }
    }
    entry.beforeSend = null;
    // Mark before writing: an exception or false may be reported after enqueue, so there is no
    // evidence the operation did not run. Erase a retained line that may contain a secret even
    // if writing throws. Never permit fallback or replay on an ambiguous delivery.
    entry.sent = true;
    const line = entry.line;
    entry.line = '';
    try {
      if (this.writeLine(line) === false) throw new Error('worker write failed');
    } catch (error) {
      // The transport can synchronously settle/stop the request before returning.
      if (this.entries.get(id) === entry) {
        this.entries.delete(id);
        this.settle(entry, fail('service-stopped', 'worker transport write failed'));
      }
    }
  }

  makeUnavailable() {
    this.transportGeneration++;
    this.handshakeActive = false;
    this.state = 'unavailable';
    this.downSinceMs = this.clock();
    this.failQueued('unavailable', 'worker unavailable');
  }

  failQueued(reason, message) {
    const all = [...this.entries.values()];
    this.entries.clear();
    // An in-progress authorization has no verdict yet. Never grant a fallback marker while
    // a local policy check is evaluating, even if a reentrant callback takes the worker down.
    for (const entry of all) this.settle(entry, entry.sent || entry.checking ? fail(reason, message) : beforeDispatch(reason, message));
  }

  settle(entry, result) {
    if (entry.onResult) this.guard(entry.onResult, result);
  }

  guard(callback, value) {
    try { callback(value); } catch (error) { /* a failing callback must not break the protocol loop */ }
  }

  decision(restart, delayMs) {
    return { restart: restart, delayMs: delayMs, state: this.state };
  }
}
