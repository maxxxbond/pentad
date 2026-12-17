pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../logic/focus-session.mjs" as Rules

// Focus sessions and screen time (logic/focus-session.mjs).
//
// start(minutes) runs a focus block: services.notifications counts it as an automatic Do not disturb
// reason, the island counts down, and a notification marks the end of the block and of the break after
// it. stop() ends either at once. The session lives in memory; a shell restart ends it.
//
// Screen time adds up, per day, how long each app had the focused window while someone was at the
// computer (input within three minutes, or an app keeping the screen awake). It is sampled every 30 s,
// written to $XDG_STATE_HOME/pentad/screen-time.json every five minutes, kept for 14 days and never leaves
// the machine. interface.screenTime = false stops counting. Preview and safe mode count nothing.
QtObject {
    id: root
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    property var config
    property var i18n
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property int focusLength: Rules.focusMinutes(documentValue.focusLength)
    readonly property bool countScreenTime: documentValue.screenTime !== false && !preview && !safeMode
    property var session: Rules.idleSession()
    property double now: Date.now()
    readonly property string phase: session.phase
    readonly property bool focusing: session.phase === "focus"
    readonly property int remaining: Rules.remainingSeconds(session, now)
    property var usage: ({})
    property bool dirty: false
    property double lastSample: 0
    property string lastApp: ""
    readonly property string stateRoot: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/pentad"

    function t(source, args) { return i18n && typeof i18n.text === "function" ? i18n.text(source, args) : source; }
    function plural(count, one, other) {
        return i18n && typeof i18n.plural === "function" ? i18n.plural(count, one, other) : (count === 1 ? one : other).replace("{count}", count);
    }
    function notify(title, body) {
        if (root.preview || root.safeMode) return;
        Quickshell.execDetached(["notify-send", "--app-name=Pentad", "--icon=alarm", "--", title, body]);
    }

    function start(minutes) {
        root.now = Date.now();
        root.session = Rules.startFocus(minutes === undefined ? root.focusLength : minutes, Rules.DEFAULT_BREAK, root.now);
    }
    function stop() { root.session = Rules.idleSession(); }
    function toggle() { if (root.phase === "idle") start(); else stop(); }

    property Timer ticker: Timer {
        interval: 1000
        repeat: true
        running: root.session.phase !== "idle"
        onTriggered: {
            root.now = Date.now();
            const next = Rules.advance(root.session, root.now);
            if (next.ended === "focus" && next.session.phase === "break")
                root.notify(root.t("Focus session done"), root.plural(next.session.breakMinutes,
                    "Take a {count}-minute break.", "Take a {count}-minute break."));
            else if (next.ended === "focus") root.notify(root.t("Focus session done"), root.t("Nice work."));
            else if (next.ended === "break") root.notify(root.t("Break is over"), root.t("Ready for the next session?"));
            if (next.session !== root.session) root.session = next.session;
        }
    }

    // Screen time.
    property IdleMonitor away: IdleMonitor {
        enabled: root.countScreenTime
        timeout: Rules.IDLE_SECONDS
        respectInhibitors: true
    }
    function activeApp() {
        const top = root.compositor.activeToplevel;
        if (!top) return "";
        const details = top.lastIpcObject || ({});
        return Rules.appKey(details.class || details.initialClass || "");
    }
    function sample() {
        const time = Date.now();
        if (root.lastSample > 0 && root.lastApp && !root.away.isIdle) {
            root.usage = Rules.addUsage(root.usage, Rules.dayKey(new Date(root.lastSample)), root.lastApp, (time - root.lastSample) / 1000);
            root.dirty = true;
        }
        root.lastSample = time;
        root.lastApp = root.away.isIdle ? "" : root.activeApp();
    }
    function flush() {
        if (!root.dirty || !root.countScreenTime) return;
        root.dirty = false;
        usageFile.setText(Rules.serializeUsage(root.usage));
    }
    function today() { return Rules.dayKey(new Date()); }
    function topApps(limit) { return Rules.topApps(root.usage, today(), limit); }
    function todayTotal() { return Rules.dayTotal(root.usage, today()); }

    property FileView usageFile: FileView {
        path: root.countScreenTime ? root.stateRoot + "/screen-time.json" : ""
        atomicWrites: true
        watchChanges: false
        printErrors: false
        onLoaded: root.usage = Rules.parseUsage(root.usageFile.text())
    }
    property Timer sampler: Timer {
        interval: 30000
        repeat: true
        running: root.countScreenTime
        triggeredOnStart: true
        onTriggered: root.sample()
    }
    property Timer flusher: Timer {
        interval: 5 * 60 * 1000
        repeat: true
        running: root.countScreenTime
        onTriggered: root.flush()
    }
    // Switching apps closes the running sample, so time lands on the app that had it.
    property Connections activeWindow: Connections {
        target: root.countScreenTime ? root.compositor : null
        function onActiveToplevelChanged() { root.sample(); }
    }
    onCountScreenTimeChanged: if (!countScreenTime) { lastSample = 0; lastApp = ""; }
    Component.onDestruction: { sample(); flush(); }
}
