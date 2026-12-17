import QtQuick
import "../logic/live-lists.mjs" as LiveLists

// A value that follows a fast-changing source without flooding the views that read it.
// `value` takes the source's new content right away when the source has been quiet, then at most
// once per `interval` while it keeps changing, and only when the content really differs (fields
// in `skip` and live objects are not compared). An unchanged value keeps its identity, so lists
// built from it are not rebuilt. See logic/live-lists.mjs.
QtObject {
    id: root
    property var source
    property int interval: 200
    property var skip: []
    // Not a binding: it changes only through commit().
    property var value
    property string valueSignature: ""
    property bool pending: false
    property bool ready: false

    function commit() {
        pending = false;
        const next = LiveLists.signature(source, skip);
        if (next === valueSignature) return;
        valueSignature = next;
        value = source;
    }
    // Takes the source as it is now, without waiting (for a write the user just made).
    function flush() {
        gate.stop();
        commit();
    }
    onSourceChanged: {
        if (!ready) return;
        if (gate.running) { pending = true; return; }
        commit();
        gate.start();
    }
    Component.onCompleted: {
        valueSignature = LiveLists.signature(source, skip);
        value = source;
        ready = true;
    }
    property Timer gate: Timer {
        interval: root.interval
        repeat: false
        onTriggered: if (root.pending) { root.commit(); start(); }
    }
}
