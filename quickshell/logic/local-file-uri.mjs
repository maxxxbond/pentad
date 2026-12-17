// A local path as a file:/// URI, each segment percent-encoded.
export function fileUri(path) {
  return 'file://' + String(path).split('/').map(segment => encodeURIComponent(segment)).join('/');
}
