pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import "../logic/updates.mjs" as Rules

// Pending system updates and Arch Linux news (tools/pentad_updates.py).
//
// The first check runs a while after start-up and then every three hours; `checkupdates` uses its own
// copy of the package databases, so checking never changes the system. `upgrade` opens a terminal with
// the AUR helper or pacman, where the person confirms; the next check runs once that window could have
// finished. Off Arch (no checkupdates) the state stays unavailable and the timer stops. Preview mode
// shows sample updates and never starts a process. On btrfs with snapper the upgrade takes a snapshot
// first, and `rollback` opens a terminal that goes back to it (the helper's docstring has the rules).
QtObject {
    id: root
    property var config
    property bool preview: false
    property bool safeMode: false
    // True while a game is open or Steam downloads (services.gameMode.holdBackground): a check that
    // falls due then waits, and runs a minute after the game closes.
    property bool held: false
    property bool checkWaiting: false

    property var state: preview ? Rules.sampleState(Date.now()) : ({ kind: 'unavailable', reason: 'starting', packages: [], news: [], checkedAt: 0, upgrader: 'pacman', error: '', rollback: { supported: false, snapshot: null } })
    readonly property var counts: Rules.counts(state)
    readonly property bool attention: Rules.hasAttention(state)
    property bool checking: false
    readonly property string helperPath: config && config.helperPath ? config.helperPath.replace(/pentad-files\.py$/, 'pentad_updates.py') : ''
    readonly property bool active: !preview && !safeMode && helperPath !== ''
    // Only a system without checkupdates stops the checks for good; a failed check (no network yet, a
    // locked database) is tried again on the next round.
    readonly property bool supported: Rules.keepsChecking(state)

    function request(payload, timeout, done) {
        if (!root.active) {
            Qt.callLater(() => done({ ok: false, reason: root.preview ? 'preview' : 'unavailable' }));
            return;
        }
        const component = Qt.createComponent('SystemRequest.qml');
        const worker = component.status === Component.Ready
            ? component.createObject(root, { helperPath: root.helperPath, payload: payload, timeout: timeout }) : null;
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

    function check() {
        if (!root.active || root.checking) return;
        if (root.held) { root.checkWaiting = true; return; }
        root.checking = true;
        root.request({ operation: 'check', news: true }, 180000, function (reply) {
            root.checking = false;
            root.state = Rules.parseCheck(reply, root.state, Date.now());
        });
    }

    // done(result) gets { ok, reason }; 'no-terminal' when no terminal emulator is installed.
    function upgrade(done) {
        const finish = typeof done === 'function' ? done : function () {};
        if (root.preview) { Qt.callLater(() => finish({ ok: true })); return; }
        root.request({ operation: 'upgrade' }, 10000, function (reply) {
            if (reply.ok === true) afterUpgrade.restart();
            finish(reply);
        });
    }

    // Opens the terminal that goes back to the snapshot taken before the last update; it asks once
    // more there. done(result) as for upgrade, plus 'no-snapshot' or 'rollback-unavailable'.
    function rollback(number, done) {
        const finish = typeof done === 'function' ? done : function () {};
        if (root.preview) { Qt.callLater(() => finish({ ok: false, reason: 'preview' })); return; }
        root.request({ operation: 'rollback', number: number }, 10000, finish);
    }

    onHeldChanged: if (!held && checkWaiting) afterHold.restart()
    property Timer afterHold: Timer {
        interval: 60 * 1000
        onTriggered: if (!root.held && root.checkWaiting) { root.checkWaiting = false; root.check(); }
    }
    property Timer first: Timer {
        interval: Rules.FIRST_CHECK_MS
        running: root.active
        onTriggered: root.check()
    }
    property Timer poll: Timer {
        interval: Rules.CHECK_MS
        repeat: true
        running: root.active && root.supported
        onTriggered: root.check()
    }
    // An upgrade usually takes a few minutes; check again then, and once more later for slow ones.
    property Timer afterUpgrade: Timer {
        interval: 5 * 60 * 1000
        onTriggered: { root.check(); lateUpgrade.restart(); }
    }
    property Timer lateUpgrade: Timer {
        interval: 20 * 60 * 1000
        onTriggered: root.check()
    }
}
