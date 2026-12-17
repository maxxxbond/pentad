import QtQuick

// Thumbnails and file icons for the sidebar tools, produced by the same helper as the Stash.
// Callers ask for URIs they show; the most recent 40 stay resolved.
QtObject {
    id: root
    required property string helperPath
    property var wanted: []
    readonly property var metadata: files.metadata
    // `again` reads the files once more even when they were asked for before: a tool can write a new file
    // under a name it used earlier, and the first answer (missing, or the old picture) would stay otherwise.
    function want(uris, again) {
        const asked = (uris || []).filter(uri => typeof uri === 'string' && uri.startsWith('file://'));
        const fresh = again ? asked : asked.filter(uri => root.wanted.indexOf(uri) < 0);
        if (!fresh.length) return;
        wanted = wanted.filter(uri => fresh.indexOf(uri) < 0).concat(fresh).slice(-40);
        files.entries = wanted.map(uri => ({ uri: uri }));
    }
    property ShelfFiles files: ShelfFiles { helperPath: root.helperPath }
}
