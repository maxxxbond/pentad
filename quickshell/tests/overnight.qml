import QtQuick
import Quickshell
import Quickshell.Io
import "../services"
import "../logic/i18n.mjs" as I18nLogic

// The overnight service against fake power, audio, notifications and config. The runner puts
// recording stand-ins for systemd-inhibit, loginctl, python3, openrgb, timeout, hyprctl and notify-send on
// a PATH that holds nothing else; their calls land in $XDG_STATE_HOME/overnight-calls.log.
ShellRoot {
    id: root
    readonly property string stateHome: Quickshell.env("XDG_STATE_HOME") || ""
    property var checks: []
    property bool finished: false
    property int step: 0
    property int waited: 0
    property int mark: 0
    property int requestMark: 0
    property double stopAt: 0
    property bool reconnected: false
    property var instance: null

    function check(name, passed, detail) {
        checks.push({ name: name, passed: passed === true, detail: detail || "" });
    }
    function finish() {
        if (finished) return;
        finished = true;
        if (instance) instance.destroy();
        console.log("PENTAD_TEST " + JSON.stringify({
            status: checks.length > 0 && checks.every(function(item) { return item.passed; }) ? "pass" : "fail",
            checks: checks
        }));
        Qt.quit();
    }

    QtObject {
        id: fakePower
        property string actual: "balanced"
        property bool busyOnce: false
        property int serial: 0
        property var requests: []
        readonly property var profileState: ({ kind: "ready", value: {
            profiles: ["power-saver", "balanced", "performance"], actual: actual, pending: false } })
        signal commandFinished(string requestId, var result)
        function setProfile(profile) {
            const id = "power-" + (++serial);
            const busy = busyOnce;
            busyOnce = false;
            requests = requests.concat([profile]);
            Qt.callLater(function() {
                if (!busy) fakePower.actual = profile;
                fakePower.commandFinished(id, busy ? { ok: false, reason: "busy" } : { ok: true, value: profile });
            });
            return id;
        }
    }
    QtObject {
        id: fakeAudio
        property bool muted: false
        property int serial: 0
        readonly property var state: ({ kind: "ready", value: { output: { id: "10", muted: muted } } })
        signal commandFinished(string requestId, var result)
        function setMuted(kind, value) {
            const id = "audio-" + (++serial);
            Qt.callLater(function() {
                fakeAudio.muted = value;
                fakeAudio.commandFinished(id, { ok: true, muted: value });
            });
            return id;
        }
    }
    QtObject {
        id: fakeNotifications
        property bool restoreComplete: true
        property bool useLocal: false
        property var local: ({})
        property int offers: 0
        property int setupRoutes: 0
        function offerLocal(id, spec, callback) {
            if (!useLocal) return false;
            offers++;
            local = Object.assign({}, local, { [id]: { spec, callback } });
            return true;
        }
        function withdrawLocal(id) {
            const next = Object.assign({}, local); delete next[id]; local = next; return true;
        }
        property var state: ({ status: "available", dnd: false })
        function setDnd(enabled) { state = Object.assign({}, state, { dnd: enabled }); }
    }
    QtObject {
        id: fakeConfig
        property var saved: []
        signal commandFinished(string id, var result)
        property var documents: ({ interface: { language: "en" }, layout: { barTools: { overnight: {
            end: "08:00", openrgb: { start: "Night", end: "Day" }, commands: { start: "fans quiet", end: "fans auto" } } } } })
        function save(name, value) {
            saved = saved.concat([{ name: name, value: value }]);
            const next = Object.assign({}, documents);
            next[name] = value;
            documents = next;
            const id = "config-" + saved.length;
            Qt.callLater(function() { fakeConfig.commandFinished(id, {ok:true}); });
            return id;
        }
    }
    QtObject {
        id: fakeSession
        readonly property string sessionId: "7"
    }
    QtObject {
        id: fakeServices
        property var power: fakePower
        property var session: fakeSession
        property var audio: fakeAudio
        property var notifications: fakeNotifications
        property var config: fakeConfig
        property var lighting: QtObject { function openSetup() { fakeNotifications.setupRoutes++; return true; } }
        function text(source, args) { return I18nLogic.english.text(source, args); }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }

    Component {
        id: overnightComponent
        Overnight {}
    }
    Component {
        id: writerComponent
        FileView {
            preload: false
            blockWrites: true
            printErrors: false
        }
    }
    FileView {
        id: reader
        blockAllReads: true
        printErrors: false
    }
    function read(path) {
        reader.path = path;
        reader.reload();
        return reader.text();
    }
    function write(path, text) {
        // Assigned after creation, so the FileView sees the path before the write.
        const writer = writerComponent.createObject(root);
        writer.path = path;
        writer.setText(text);
        writer.destroy();
    }
    function dir(name) { return stateHome + "/" + name; }
    function create(name, extra) {
        if (instance) instance.destroy();
        mark = calls().length;
        instance = overnightComponent.createObject(root, Object.assign({ services: fakeServices, stateRoot: dir(name) }, extra || {}));
        waited = 0;
    }
    // Calls of the fake programs, each a list of words; `since` skips the ones before a mark.
    function calls() {
        return read(stateHome + "/overnight-calls.log").split("\n").filter(Boolean).map(function(line) { return line.split("\t"); });
    }
    function callsSince() { return calls().slice(mark); }
    function find(list, program) { return list.filter(function(call) { return call[0] === program; }); }
    function state(name) {
        const text = read(dir(name) + "/overnight.json");
        try { return text ? JSON.parse(text) : null; } catch (error) { return "invalid"; }
    }
    function seed(name, endsAt, applied) {
        write(dir(name) + "/overnight.json", JSON.stringify({ version: 1, startedAt: Date.now() - 3600000, endsAt: endsAt,
            prior: { profile: "balanced", muted: false, dnd: false, razer: [] }, applied: applied }));
    }
    function settled() { return !!instance && instance.recovered && instance.phase === "idle" && !instance.pending; }

    // One step per tick; a step that waits returns early until its condition holds or it times out.
    function wait(condition, name) {
        if (condition) return true;
        if (++waited < 160) return false;
        check(name + "-timed-out", false, JSON.stringify({ phase: instance ? instance.phase : "", calls: callsSince() }));
        finish();
        return false;
    }
    function advance() {
        waited = 0;
        step++;
    }

    Timer {
        interval: 50
        repeat: true
        running: true
        onTriggered: root.tick()
    }

    function tick() {
        if (finished) return;
        if (step === 0) {
            write(stateHome + "/inhibit-mode", "ok");
            fakePower.busyOnce = true;
            create("night");
            advance();
        } else if (step === 1) {
            if (!wait(instance.recovered, "first-load")) return;
            check("idle-without-state-file", instance.phase === "idle" && !instance.active);
            check("start-accepted", instance.start("07:00") === true && instance.pending);
            advance();
        } else if (step === 2) {
            if (!wait(instance.phase === "active", "start")) return;
            const list = callsSince();
            const inhibit = find(list, "systemd-inhibit");
            check("inhibitor-blocks-sleep-until-the-end", inhibit.length === 1 && inhibit[0].indexOf("--what=sleep") > 0
                && inhibit[0].indexOf("--mode=block") > 0 && inhibit[0].indexOf('echo ready; exec sleep "$1"') > 0
                && /^\d+$/.test(inhibit[0][inhibit[0].length - 1]) && instance.inhibitProcess.running && instance.inhibitHeld,
                JSON.stringify(inhibit));
            const setpriv = find(list, "setpriv");
            check("inhibitor-dies-with-the-shell", setpriv.length === 1 && setpriv[0][1] === "--pdeathsig" && setpriv[0][2] === "KILL"
                && setpriv[0][3] === "systemd-inhibit", JSON.stringify(setpriv));
            check("busy-power-profile-is-retried-once", JSON.stringify(fakePower.requests) === '["power-saver","power-saver"]'
                && fakePower.actual === "power-saver", JSON.stringify(fakePower.requests));
            check("output-muted-and-dnd-on", fakeAudio.muted && fakeNotifications.state.dnd === true);
            const sets = find(list, "python3").filter(function(call) { return call[1] === "set"; });
            check("generic-provider-owns-the-night", sets.length === 0 && find(list, "python3").length === 1 && find(list,"python3")[0][1] === "probe",
                JSON.stringify(list));
            check("openrgb-night-profile", JSON.stringify(find(list, "openrgb")) === '[["openrgb","--profile","Night"]]');
            const programs = list.map(function(call) { return call[0]; });
            check("screen-locked-right-after-the-block", programs.indexOf("loginctl") === programs.indexOf("systemd-inhibit") + 1
                && JSON.stringify(find(list, "loginctl")) === '[["loginctl","lock-session","7"]]', JSON.stringify(programs));
            check("user-start-command-with-timeout", JSON.stringify(find(list, "timeout")) === '[["timeout","10","sh","-c","fans quiet"]]');
            const saved = state("night");
            check("state-file-records-prior-and-applied", !!saved && saved.version === 1 && saved.endsAt === instance.endsAt
                && JSON.stringify(saved.prior) === '{"profile":"balanced","muted":false,"dnd":false,"razer":[]}'
                && JSON.stringify(saved.applied) === '{"profile":"power-saver","muted":true,"dnd":true,"razer":false,"openrgb":true,"command":true}',
                JSON.stringify(saved));
            const remembered = fakeConfig.saved.length === 1 ? fakeConfig.saved[0].value.barTools.overnight : null;
            check("menu-choice-is-remembered", !!remembered && remembered.end === "07:00" && remembered.openrgb.start === "Night");
            check("ends-at-the-next-seven", instance.endsAt > Date.now() && instance.endsAt - Date.now() <= 86400000
                && new Date(instance.endsAt).getHours() === 7 && new Date(instance.endsAt).getMinutes() === 0);
            advance();
        } else if (step === 3) {
            let list = callsSince();
            if (!wait(find(list, "notify-send").length > 0, "summary")) return;
            if (!reconnected) {
                // A monitor that drops off and comes back while dark is powered off over DDC.
                reconnected = true;
                check("dark-after-the-displays-go-off", instance.dark === true);
                instance.hyprlandEvent("monitorremoved", "DP-1");
                instance.hyprlandEvent("monitoradded", "HDMI-A-9");
                instance.hyprlandEvent("monitoradded", "DP-1");
                return;
            }
            const ddcSets = find(list, "ddcutil").filter(function(call) { return call.indexOf("setvcp") > 0; });
            if (!wait(ddcSets.length > 0, "ddc-off")) return;
            check("reconnected-monitor-is-powered-off-over-ddc", JSON.stringify(ddcSets) === '[["ddcutil","--bus","9","--noverify","setvcp","D6","4"]]'
                && find(list, "ddcutil").filter(function(call) { return call[1] === "detect"; }).length === 1
                && JSON.stringify(instance.ddcOff) === '["9"]', JSON.stringify(find(list, "ddcutil")));
            list = list.filter(function(call) { return call[0] !== "ddcutil"; });
            const order = list.map(function(call) { return call[0]; });
            check("displays-off-last", order.indexOf("hyprctl") > order.lastIndexOf("timeout")
                && JSON.stringify(find(list, "hyprctl")) === '[["hyprctl","dispatch","hl.dsp.dpms({ action = \\"disable\\" })"]]',
                JSON.stringify(order));
            check("summary-names-the-end", JSON.stringify(find(list, "notify-send")) === '[["notify-send","-a","Pentad","--","Overnight mode on until 07:00"]]',
                JSON.stringify(find(list, "notify-send")));
            // The user's own change during the night wins over the restore.
            fakePower.actual = "performance";
            mark = calls().length;
            stopAt = Date.now();
            // Input after the quiet means someone is up: the monitor comes back and the night ends.
            instance.activity();
            check("wake-stops-the-night", instance.phase === "stopping" && !instance.dark && instance.ddcOff.length === 0);
            const stopping = state("night");
            check("stop-marks-the-night-ended", !!stopping && stopping.endsAt > 0 && stopping.endsAt <= Date.now(), JSON.stringify(stopping));
            advance();
        } else if (step === 4) {
            if (!wait(instance.phase === "idle", "stop")) return;
            // systemd-inhibit ignores SIGINT; only SIGTERM ends it without the 5 s SIGKILL fallback.
            check("stop-releases-the-block-promptly", Date.now() - stopAt < 3000, String(Date.now() - stopAt));
            const ddcOn = find(callsSince(), "ddcutil");
            check("wake-powers-the-monitor-on", JSON.stringify(ddcOn) === '[["ddcutil","--bus","9","--noverify","setvcp","D6","1"]]',
                JSON.stringify(ddcOn));
            const list = callsSince().filter(function(call) { return call[0] !== "ddcutil"; });
            const order = list.map(function(call) { return call[0] + (call[0] === "python3" ? ":" + call[1] : ""); });
            check("restore-runs-in-reverse-order", JSON.stringify(order) === '["timeout","openrgb"]', JSON.stringify(list));
            check("restore-runs-end-command-and-own-day-profile", JSON.stringify(list[0]) === '["timeout","10","sh","-c","fans auto"]'
                && JSON.stringify(list[1]) === '["openrgb","--profile","Day"]', JSON.stringify(list));
            check("user-changed-profile-is-kept", fakePower.actual === "performance" && fakePower.requests.length === 2,
                JSON.stringify(fakePower.requests));
            check("mute-and-dnd-restored", !fakeAudio.muted && fakeNotifications.state.dnd === false);
            check("inhibitor-released-and-state-cleared", !instance.inhibitProcess.running && state("night") === null
                && !instance.active && instance.endsAt === 0);
            advance();
        } else if (step === 5) {
            // A restart in the middle of the night holds the block for the time that is left.
            fakePower.actual = "power-saver";
            fakeAudio.muted = true;
            fakeNotifications.setDnd(true);
            seed("restart", Date.now() + 2500, { profile: "power-saver", muted: true, dnd: true, razer: false, openrgb: false, command: false });
            create("restart");
            advance();
        } else if (step === 6) {
            if (!wait(instance.phase === "active", "restart")) return;
            const inhibit = find(callsSince(), "systemd-inhibit");
            const seconds = inhibit.length === 1 ? Number(inhibit[0][inhibit[0].length - 1]) : 0;
            check("restart-reacquires-for-the-remaining-time", seconds >= 1 && seconds <= 3, JSON.stringify(inhibit));
            check("restart-changes-nothing", JSON.stringify(callsSince().map(function(call) { return call[0]; })) === '["setpriv","systemd-inhibit"]'
                && fakePower.requests.length === 2, JSON.stringify(callsSince()));
            advance();
        } else if (step === 7) {
            if (!wait(instance.phase === "idle", "end-timer")) return;
            check("end-timer-restores", fakePower.actual === "balanced" && !fakeAudio.muted && fakeNotifications.state.dnd === false,
                JSON.stringify({ profile: fakePower.actual, muted: fakeAudio.muted, dnd: fakeNotifications.state.dnd }));
            check("end-timer-clears-state", state("restart") === null && !instance.inhibitProcess.running);
            check("end-without-failures-sends-nothing", find(callsSince(), "notify-send").length === 0, JSON.stringify(callsSince()));
            advance();
        } else if (step === 8) {
            // A state file whose end passed while the shell was down is undone at once.
            fakePower.actual = "power-saver";
            fakeAudio.muted = true;
            seed("expired", Date.now() - 60000, { profile: "power-saver", muted: true, dnd: null, razer: false, openrgb: false, command: false });
            create("expired");
            advance();
        } else if (step === 9) {
            if (!wait(settled() && fakePower.actual === "balanced", "expired")) return;
            check("expired-state-restores-without-blocking-sleep", find(callsSince(), "systemd-inhibit").length === 0
                && !fakeAudio.muted && fakeNotifications.state.dnd === false, JSON.stringify(callsSince()));
            check("expired-state-is-cleared", state("expired") === null);
            advance();
        } else if (step === 10) {
            // When sleep cannot be blocked the mode aborts before changing anything.
            write(stateHome + "/inhibit-mode", "fail");
            requestMark = fakePower.requests.length;
            create("refused");
            advance();
        } else if (step === 11) {
            if (!wait(instance.recovered, "refused-load")) return;
            check("refused-start-accepted", instance.start("08:00") === true);
            advance();
        } else if (step === 12) {
            if (!wait(settled() && find(callsSince(), "notify-send").length > 0, "refused")) return;
            const list = callsSince();
            const programs = list.map(function(call) { return call[0] + (call[0] === "python3" ? ":" + call[1] : ""); });
            check("refused-inhibitor-applies-nothing", JSON.stringify(programs) === '["python3:probe","setpriv","systemd-inhibit","notify-send"]'
                && fakePower.actual === "balanced" && fakePower.requests.length === requestMark && !fakeAudio.muted
                && fakeNotifications.state.dnd === false, JSON.stringify(list));
            check("refused-inhibitor-is-reported", find(list, "notify-send")[0][4] === "Overnight mode not turned on");
            check("refused-inhibitor-clears-state", state("refused") === null && !instance.active);
            // The block is granted, then lost while the steps still run: the night is undone.
            write(stateHome + "/inhibit-mode", "drop");
            fakePower.busyOnce = true;
            create("dropped");
            advance();
        } else if (step === 13) {
            if (!wait(instance.recovered, "dropped-load")) return;
            check("dropped-start-accepted", instance.start("08:00") === true);
            advance();
        } else if (step === 14) {
            if (!wait(settled() && find(callsSince(), "notify-send").length > 0, "dropped")) return;
            const list = callsSince();
            const notices = find(list, "notify-send");
            check("lost-block-undoes-the-night", fakePower.actual === "balanced" && !fakeAudio.muted
                && fakeNotifications.state.dnd === false && state("dropped") === null && !instance.active,
                JSON.stringify({ profile: fakePower.actual, muted: fakeAudio.muted, dnd: fakeNotifications.state.dnd }));
            check("lost-block-is-reported", notices.length === 1 && notices[0][4] === "Overnight mode off"
                && notices[0][5] === "The sleep block ended" && find(list, "hyprctl").length === 0, JSON.stringify(notices));
            write(stateHome + "/inhibit-mode", "ok");
            write(dir("broken") + "/overnight.json", "{broken");
            create("broken");
            advance();
        } else if (step === 15) {
            if (!wait(instance.recovered && read(dir("broken") + "/overnight.json.broken") !== "", "broken")) return;
            check("broken-state-is-kept-aside", read(dir("broken") + "/overnight.json.broken") === "{broken"
                && read(dir("broken") + "/overnight.json") === "" && instance.phase === "idle");
            check("broken-state-is-reported", find(callsSince(), "notify-send").length === 1
                && find(callsSince(), "systemd-inhibit").length === 0, JSON.stringify(callsSince()));
            // A refused lock keeps the displays on, so the unlocked screen is not left dark.
            write(stateHome + "/lock-mode", "fail");
            create("unlocked");
            advance();
        } else if (step === 16) {
            if (!wait(instance.recovered, "unlocked-load")) return;
            check("unlocked-start-accepted", instance.start("08:00") === true);
            advance();
        } else if (step === 17) {
            const list = callsSince();
            if (!wait(instance.phase === "active" && find(list, "notify-send").length > 0, "unlocked")) return;
            const notices = find(list, "notify-send");
            check("failed-lock-keeps-displays-on", find(list, "loginctl").length === 1 && find(list, "hyprctl").length === 0,
                JSON.stringify(list));
            check("failed-lock-is-named", notices.length === 1 && /^Skipped: screen not locked/.test(notices[0][5] || ""),
                JSON.stringify(notices));
            check("failed-lock-keeps-the-night", instance.inhibitHeld && fakeAudio.muted, JSON.stringify(list));
            write(stateHome + "/lock-mode", "ok");
            instance.stop();
            advance();
        } else if (step === 18) {
            if (!wait(instance.phase === "idle", "unlocked-stop")) return;
            check("unlocked-night-restores", !fakeAudio.muted && state("unlocked") === null);
            create("preview", { preview: true });
            check("preview-is-unavailable", !instance.available && instance.start("08:00") === false
                && instance.toggle() === false && !instance.pending);
            advance();
        } else if (step === 19) {
            check("preview-writes-nothing", read(dir("preview") + "/overnight.json") === "" && callsSince().length === 0);
            create("preview", {});
            fakeNotifications.useLocal = true;
            instance.phase = "active";
            instance.endsAt = Date.now() + 60000;
            instance.current = { startedAt: Date.now() };
            instance.lightingProblems = {openrgb:"OpenRGB not installed"};
            instance.problems = ["OpenRGB not installed"];
            instance.summary(); instance.summary();
            const notice = fakeNotifications.local["overnight-lighting"];
            check("lighting-summary-deduplicated", fakeNotifications.offers === 1 && Object.keys(fakeNotifications.local).length === 1
                && notice.spec.title === "Night lighting incomplete" && notice.spec.actions[0].label === "Set up lighting");
            notice.callback("another-action"); notice.callback("setup");
            check("lighting-summary-action-routes-only-setup", fakeNotifications.setupRoutes === 1);
            const before = JSON.stringify(instance.current);
            check("lighting-opt-out-is-next-night-only", instance.selectLightingProvider("none")
                && instance.lightingProvider === "none" && JSON.stringify(instance.current) === before
                && Object.keys(fakeNotifications.local).length === 0);
            finish();
        }
    }
}
