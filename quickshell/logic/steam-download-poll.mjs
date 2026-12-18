// One Steam helper, two independent schedules. Game care may keep the computer awake even when the
// island is off. An island tick must not re-evaluate that policy or dilute the island's byte rate.
export function createSteamDownloadPoll() {
  const clients = Array.from({ length: 2 }, () => ({ period: 0, due: Infinity, generation: 0, waiting: false }));
  let source = '', flight = null, retryAt = Infinity;

  function demand(path, care, island, busy, at) {
    const changed = source !== path;
    source = path;
    const periods = [path && care ? 60000 : 0, path && island ? (busy ? 4000 : 30000) : 0];
    clients.forEach((c, i) => {
      const period = periods[i];
      if (!changed && period === c.period) return;
      if (changed || !c.period || !period) {
        ++c.generation; // No delivery from a previous helper or a disabled subscription.
        c.waiting = false;
        c.due = period ? at : Infinity;
      } else {
        c.due = at + period; // Qt resets a running timer when its interval changes.
      }
      c.period = period;
    });
  }

  function nextAt() {
    const next = Math.min(clients[0].due, clients[1].due, clients.some(c => c.waiting) ? retryAt : Infinity);
    return Number.isFinite(next) ? next : -1;
  }

  function tick(at, running) {
    // A missing executable need not emit an exit: let the next tick retry if no process is running.
    if (!running) flight = null;
    retryAt = Infinity;
    const due = clients.map(c => {
      if (!c.period || c.due > at) return !!(c.period && !running && c.waiting);
      // Preserve the phase; a delayed timer takes one fresh sample, never a burst of missed ones.
      c.due += (1 + Math.floor((at - c.due) / c.period)) * c.period;
      return true;
    });
    if (!due.some(Boolean)) return '';
    if (running) {
      clients.forEach((c, i) => {
        if (!due[i]) return;
        // A read already in flight for this subscription covers a slow tick, as before. But an
        // earlier read for another consumer must not turn a stale island sample into a sleep decision.
        if (!flight || !flight.deliver[i] || flight.generations[i] !== c.generation) c.waiting = true;
      });
      return '';
    }
    clients.forEach((c, i) => { if (due[i]) c.waiting = false; });
    flight = { generations: clients.map(c => c.generation), deliver: due };
    return source;
  }

  function finish(at) {
    const deliver = clients.map((c, i) =>
      !!(c.period && flight && flight.deliver[i] && flight.generations[i] === c.generation));
    // A follow-up is immediate but does not reschedule the subscriber's next periodic deadline.
    retryAt = clients.some(c => c.waiting) ? at : Infinity;
    flight = null;
    return { care: deliver[0], island: deliver[1] };
  }
  return { demand, nextAt, tick, finish };
}
