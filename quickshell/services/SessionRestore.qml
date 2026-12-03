pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../logic/session-restore.mjs" as Rules

// Session restore (interface.sessionRestore: "off", "ask" or "auto").
//
// While the shell runs, the apps that own windows and the workspace of each window are saved through
// tools/pentad_session.py a minute after the window list last changed, so the windows closing during a
// logout never overwrite the saved session. At start-up on an empty desktop (a fresh login), "ask" posts
// a notification with a Restore button and "auto" restores at once: each app's command starts again and
// its new windows move to the saved workspaces as they appear. That happens once per login: a Pentad
// restart later in the session does nothing, with or without windows open. Preview and safe mode never save or start anything.
QtObject {
    id: root
    property var config
    property var hyprland
    property var i18n
    property bool preview: false
    property bool safeMode: false

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property string modeValue: Rules.mode(documentValue.sessionRestore)
    readonly property string helperPath: config && config.helperPath ? config.helperPath.replace(/pentad-files\.py$/, 'pentad_session.py') : ''
    readonly property bool active: !preview && !safeMode && helperPath !== ''
    property bool startupChecked: false
    property var expected: []
    property var known: ({})
    property bool restoring: false

    function t(source, args) { return i18n && typeof i18n.text === "function" ? i18n.text(source, args) : source; }
    function plural(count, one, other) {
        return i18n && typeof i18n.plural === "function" ? i18n.plural(count, one, other) : (count === 1 ? one : other).replace("{count}", count);
    }

    function request(payload, done) {
        const component = Qt.createComponent("SystemRequest.qml");
        const worker = root.active && component.status === Component.Ready
            ? component.createObject(root, { helperPath: root.helperPath, payload: payload, timeout: 15000 }) : null;
        if (!worker) {
            Qt.callLater(() => done({ ok: false, reason: "unavailable" }));
            return;
        }
        worker.finished.connect(function (reply) {
            let result = null;
            try { result = JSON.parse(reply); } catch (error) {}
            done(result && typeof result === "object" ? result : { ok: false, reason: "io" });
        });
        worker.running = true;
    }

    function windows() {
        const values = Hyprland.toplevels ? Hyprland.toplevels.values : [];
        const list = [];
        for (let i = 0; i < values.length; i++) {
            const item = values[i];
            if (!item || !item.address) continue;
            const details = item.lastIpcObject || ({});
            list.push({ address: String(item.address), appClass: String(details.class || details.initialClass || "") });
        }
        return list;
    }

    function save() {
        if (!root.active || root.modeValue === "off" || root.restoring) return;
        root.request({ operation: "save" }, function () {});
    }

    function checkStartup() {
        if (root.startupChecked || !root.active) return;
        root.startupChecked = true;
        if (root.modeValue === "off") return;
        // Asked on every start, also with windows open: the helper answers with the session only the
        // first time in a login, so a later restart on an empty desktop does not offer it again.
        root.request({ operation: "load", once: true }, function (reply) {
            const plan = Rules.parsePlan(reply);
            if (!Rules.shouldOffer(root.modeValue, windows().length, plan)) return;
            if (root.modeValue === "auto") root.restore(plan);
            else root.offer(plan);
        });
    }

    property var pendingPlan: null
    function offer(plan) {
        root.pendingPlan = plan;
        const count = Rules.windowCount(plan);
        offerProcess.command = ["notify-send", "--app-name=Pentad", "--icon=view-restore", "--wait",
            "--expire-time=60000", "--action=restore=" + root.t("Restore"), "--", root.t("Restore last session?"),
            root.plural(count, "{count} window from your last session can open on its workspace.",
                "{count} windows from your last session can open on their workspaces.")];
        offerProcess.running = true;
    }
    property Process offerProcess: Process {
        stdout: StdioCollector {
            onStreamFinished: if (text.trim() === "restore" && root.pendingPlan) root.restore(root.pendingPlan)
        }
    }

    function restore(plan) {
        if (!root.active || plan.apps.length === 0) return;
        const seen = {};
        for (const window of windows()) seen[window.address] = true;
        root.known = seen;
        root.expected = Rules.expectations(plan, Date.now());
        root.restoring = true;
        for (const app of plan.apps) Quickshell.execDetached(app.command);
        matcher.restart();
    }

    function matchNew() {
        const now = Date.now();
        const fresh = [];
        const seen = Object.assign({}, root.known);
        for (const window of windows()) {
            if (seen[window.address] || !window.appClass) continue;
            seen[window.address] = true;
            fresh.push(window);
        }
        root.known = seen;
        const result = Rules.match(root.expected, fresh, now);
        for (const move of result.moves) {
            const selector = Rules.windowSelector(move.address);
            if (selector !== "" && root.hyprland && typeof root.hyprland.dispatchMove === "function")
                root.hyprland.dispatchMove(selector, move.workspace);
        }
        root.expected = result.expected;
        if (root.expected.length === 0) {
            root.restoring = false;
            matcher.stop();
        }
    }
    // While apps start, the window list is refreshed and read twice a second (class names arrive with the
    // IPC refresh); the matcher stops when every window has a home or the time is up.
    property Timer matcher: Timer {
        interval: 500
        repeat: true
        onTriggered: {
            if (typeof Hyprland.refreshToplevels === "function") Hyprland.refreshToplevels();
            root.matchNew();
        }
    }

    property Timer settle: Timer {
        interval: Rules.SETTLE_MS
        running: root.active && !root.startupChecked
        onTriggered: root.checkStartup()
    }
    property Timer saveLater: Timer {
        interval: Rules.SAVE_DELAY_MS
        onTriggered: root.save()
    }
    property Connections windowList: Connections {
        target: root.active ? Hyprland.toplevels : null
        function onValuesChanged() { if (root.startupChecked) root.saveLater.restart(); }
    }
}
