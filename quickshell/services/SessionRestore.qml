pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/session-restore.mjs" as Rules
import "../logic/spotlight-apps.mjs" as Apps
import "../logic/work-set.mjs" as WorkSet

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
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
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
    property string workSetStatus: ""
    property bool workSetBusy: false
    property var workSetPending: []
    property var workSetIdentities: []
    property var workSetApps: []
    property var workSetMoves: ({})
    property bool workSetIncomplete: false
    function settleWorkSet() {
        if (workSetPending.length || Object.keys(workSetMoves).length) return;
        workSetTimer.stop();
        workSetBusy = false;
        workSetApps = [];
        workSetIdentities = [];
        workSetStatus = workSetIncomplete ? t("Some work set apps could not be opened or placed") : t("Work set opened");
    }
    property Connections workSetCommands: Connections {
        target: root.hyprland
        function onCommandFinished(requestId, result) {
            if (!Object.prototype.hasOwnProperty.call(root.workSetMoves, requestId)) return;
            const next = Object.assign({}, root.workSetMoves);
            delete next[requestId];
            root.workSetMoves = next;
            if (!result?.ok) root.workSetIncomplete = true;
            root.settleWorkSet();
        }
    }
    readonly property bool workSetAvailable: root.active && root.hyprland && !root.restoring
    function overviewClients() {
        const sample = hyprland && typeof hyprland.currentOverviewSnapshot === "function"
            ? hyprland.currentOverviewSnapshot() : null;
        return sample?.kind === "ready" && Array.isArray(sample.value?.clients) ? sample.value.clients : null;
    }
    function saveWorkSet() {
        if (!workSetAvailable || workSetBusy) return false;
        const clients = overviewClients();
        const apps = Apps.indexApplications(DesktopEntries.applications.values);
        const entries = WorkSet.captureWorkSet(clients, apps);
        if (!entries.length) {
            workSetStatus = t("No apps available to save");
            return false;
        }
        workSetBusy = true;
        workSetStatus = "";
        request({ operation: "work-set-save", entries: entries }, reply => {
            workSetBusy = false;
            workSetStatus = reply.ok ? t("Work set saved") : t("Could not save work set");
        });
        return true;
    }
    function openWorkSet(beforeFocus) {
        if (!workSetAvailable || workSetBusy || !overviewClients()) return false;
        workSetBusy = true;
        workSetStatus = "";
        request({ operation: "work-set-load" }, reply => {
            if (!reply.ok) {
                workSetBusy = false;
                workSetStatus = t("Could not read work set");
                return;
            }
            const clients = overviewClients();
            if (!workSetAvailable || !clients) {
                workSetBusy = false;
                return;
            }
            const entries = WorkSet.cleanWorkSet(reply.entries);
            if (!entries.length) {
                workSetBusy = false;
                workSetStatus = t("No work set saved");
                return;
            }
            const apps = Apps.indexApplications(DesktopEntries.applications.values, entries.map(item => "app-" + item.desktopId));
            const plan = WorkSet.planWorkSet(entries, clients, apps);
            const now = Date.now();
            workSetApps = apps;
            workSetIncomplete = plan.missing.length > 0;
            workSetMoves = ({});
            workSetIdentities = clients.map(c => c.instanceId).filter(Boolean);
            workSetPending = plan.launch.map(item => ({ app: item.app, workspace: item.workspace, until: now + Rules.MATCH_WINDOW_MS }));
            if (workSetPending.length) {
                for (const item of workSetPending) Quickshell.execDetached(["gtk-launch", "--", item.app.id]);
                workSetTimer.start();
            } else {
                workSetBusy = false;
                workSetStatus = plan.missing.length ? t("Some work set apps are unavailable") : t("Work set apps are already open");
            }
            // Focus at most once; never move pre-existing windows. The Board must release its grab.
            if (plan.focus && typeof hyprland.focusWindow === "function") {
                if (typeof beforeFocus === "function") beforeFocus();
                hyprland.focusWindow(plan.focus);
            }
        });
        return true;
    }
    property Timer workSetTimer: Timer {
        interval: 500
        repeat: true
        onTriggered: {
            const clients = root.workSetAvailable ? root.overviewClients() : null;
            if (!clients) {
                stop();
                root.workSetPending = [];
                root.workSetMoves = ({});
                root.workSetApps = [];
                root.workSetIdentities = [];
                root.workSetBusy = false;
                root.workSetStatus = root.t("Could not arrange work set");
                return;
            }
            const now = Date.now();
            const expired = root.workSetPending.some(item => item.until <= now);
            const result = WorkSet.matchWorkSet(root.workSetPending, clients, root.workSetApps, root.workSetIdentities, now);
            for (const move of result.moves) {
                // Use the existing identity-checked silent window API rather than a raw dispatcher.
                const id = typeof root.hyprland.moveWindow === "function" ? root.hyprland.moveWindow(move.ref, move.workspace, null) : "";
                if (id) root.workSetMoves = Object.assign({}, root.workSetMoves, { [id]: now + 2500 });
                else root.workSetIncomplete = true;
            }
            root.workSetIdentities = result.claimed;
            root.workSetPending = result.keep;
            const remaining = ({});
            for (const id of Object.keys(root.workSetMoves)) {
                if (root.workSetMoves[id] > now) remaining[id] = root.workSetMoves[id];
                else root.workSetIncomplete = true;
            }
            root.workSetMoves = remaining;
            if (expired) root.workSetIncomplete = true;
            root.settleWorkSet();
        }
    }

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
        const values = root.compositor.toplevels ? root.compositor.toplevels.values : [];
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
        if (!root.active || root.workSetBusy || plan.apps.length === 0) return;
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
            if (typeof root.compositor.refreshToplevels === "function") root.compositor.refreshToplevels();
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
        target: root.active ? root.compositor.toplevels : null
        function onValuesChanged() { if (root.startupChecked) root.saveLater.restart(); }
    }
}
