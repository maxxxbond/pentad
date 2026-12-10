pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import "../logic/phone.mjs" as Rules

// The phone link through KDE Connect (tools/pentad_phone.py over busctl).
//
// One reading at start-up tells the activity menu whether a phone is around; after that the list is read
// only while a consumer holds it (`acquire`/`release`), every ten seconds. Without KDE Connect the state
// stays unavailable and nothing else runs. Preview mode shows a sample phone and never starts a process.
QtObject {
    id: root
    property var config
    property bool preview: false
    property bool safeMode: false
    // False while the shell is still starting; see Config.settled.
    property bool settled: true

    property var state: preview ? Rules.sampleState() : ({ kind: 'unavailable', reason: 'starting', devices: [] })
    readonly property var primary: Rules.primaryDevice(state)
    property var consumers: ({})
    readonly property bool acquired: Object.keys(consumers).length > 0
    property bool reading: false
    readonly property string helperPath: config && config.helperPath ? config.helperPath.replace(/pentad-files\.py$/, 'pentad_phone.py') : ''
    readonly property bool active: !preview && !safeMode && helperPath !== ''

    function acquire(id) {
        if (!id || consumers[id]) return;
        const next = Object.assign({}, consumers);
        next[id] = true;
        consumers = next;
        refresh();
    }
    function release(id) {
        if (!id || !consumers[id]) return;
        const next = Object.assign({}, consumers);
        delete next[id];
        consumers = next;
    }

    function request(payload, done) {
        if (!root.active) {
            Qt.callLater(() => done({ ok: false, reason: root.preview ? 'preview' : 'unavailable' }));
            return;
        }
        const component = Qt.createComponent('SystemRequest.qml');
        const worker = component.status === Component.Ready
            ? component.createObject(root, { helperPath: root.helperPath, payload: payload, timeout: 20000 }) : null;
        if (!worker) {
            Qt.callLater(() => done({ ok: false, reason: 'unavailable' }));
            return;
        }
        worker.finished.connect(function (reply) {
            let result = null;
            try { result = JSON.parse(reply); } catch (error) {}
            done(result && typeof result === 'object' ? result : { ok: false, reason: 'io' });
        });
        worker.running = true;
    }

    function refresh() {
        if (!root.active || root.reading) return;
        root.reading = true;
        root.request({ operation: 'list' }, function (reply) {
            root.reading = false;
            root.state = Rules.parseList(reply);
        });
    }

    // done(result) gets { ok, reason }; actions on a sample phone answer as if they worked.
    function run(operation, deviceId, extra, done) {
        const finish = typeof done === 'function' ? done : function () {};
        if (root.preview) { Qt.callLater(() => finish({ ok: true })); return; }
        root.request(Object.assign({ operation: operation, device: deviceId }, extra || {}), finish);
    }
    // Asks KDE Connect to look for devices again, then reads the list after it had time to answer.
    function discover() {
        if (!root.active) return;
        root.request({ operation: 'discover' }, function () { rediscovered.restart(); });
    }
    property Timer rediscovered: Timer {
        interval: 3000
        onTriggered: root.refresh()
    }
    function ring(deviceId, done) { run('ring', deviceId, null, done); }
    function sendClipboard(deviceId, done) { run('clipboard', deviceId, null, done); }
    function share(deviceId, uris, done) {
        const checked = Rules.shareableUris(uris);
        if (!checked.ok) {
            Qt.callLater(() => (typeof done === 'function' ? done : function () {})({ ok: false, reason: 'invalid-urls' }));
            return;
        }
        run('share', deviceId, { urls: checked.uris }, done);
    }

    property Timer poll: Timer {
        interval: Rules.REFRESH_MS
        repeat: true
        running: root.active && root.acquired
        onTriggered: root.refresh()
    }
    // The start-up reading waits for the config, which carries the helper path, and for the
    // shell to settle.
    onActiveChanged: if (active && settled) refresh()
    onSettledChanged: if (active && settled) refresh()
    Component.onCompleted: if (active && settled) refresh()
}
