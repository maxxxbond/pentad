// Named UI consumers. A new snapshot notifies QML bindings; a duplicate is the same snapshot.
// Keep acquisition side effects in the caller: some services refresh on *each new* consumer.
function owns(owners, id) {
  return Object.prototype.hasOwnProperty.call(owners, id);
}

export function withConsumer(owners, id) {
  if (!id || owns(owners, id)) return owners;
  const next = Object.assign(Object.create(null), owners);
  next[id] = true;
  return next;
}

export function withoutConsumer(owners, id) {
  if (!id || !owns(owners, id)) return owners;
  const next = Object.assign(Object.create(null), owners);
  delete next[id];
  return next;
}

// One gate per adapter, for status reads only. A burst needs at most one trailing read.
// The caller applies the reply before finishing, then rechecks its own admission policy.
export function createReadGate() {
  let active = false;
  let pending = false;
  return {
    begin() {
      if (active) {
        pending = true;
        return false;
      }
      active = true;
      return true;
    },
    finish() {
      const followUp = pending;
      active = false;
      pending = false;
      return followUp;
    },
  };
}
