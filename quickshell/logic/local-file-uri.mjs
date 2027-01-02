// A local path as a file:/// URI, percent-encoded except slash separators.
export function fileUri(path) {
  const value = String(path);
  // Only the encodeURIComponent unescaped set and slash can pass unchanged.
  // Encode the whole string otherwise and restore only real slash separators:
  // a literal "%2F" has already become "%252F" and is not decoded.
  // A malformed surrogate still throws from encodeURIComponent.
  return 'file://' + (/[^A-Za-z0-9!'.()*_~\/-]/.test(value)
    ? encodeURIComponent(value).replace(/%2F/g, '/') : value);
}
