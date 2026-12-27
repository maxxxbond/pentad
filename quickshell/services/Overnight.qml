pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell.Io
import Quickshell.Wayland
import "../logic/overnight.mjs" as Night
import "../logic/bar-tools.mjs" as Tools

// Overnight mode keeps the PC running but quiet and dark until a morning time, then puts back what
// it changed. The sleep inhibitor is the one guarantee; every other step is best effort. The state
// file is written before anything changes, so a restarted shell can hold or finish the night.
QtObject {
    id: root
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    property bool preview: false
    property bool safeMode: false
    property var services: null
    property string stateRoot: services && services.config ? services.config.stateRoot : ""
    readonly property string statePath: stateRoot ? stateRoot + "/overnight.json" : ""
    readonly property bool available: !preview && !safeMode && statePath !== ""
    readonly property var power: services ? services.power : null
    readonly property var audio: services ? services.audio : null
    readonly property var notifications: services ? services.notifications : null
    readonly property var session: services ? services.session : null
    readonly property var settings: {
        const config = services ? services.config : null;
        const tools = config && config.documents && config.documents.layout ? config.documents.layout.barTools : null;
        return tools && tools.overnight ? tools.overnight : Tools.barToolsDefaults.overnight;
    }
    // idle, starting, active or stopping.
    property string phase: "idle"
    property bool recovered: false
    property bool recovering: false
    property bool waitingForServices: false
    property int readyTicks: 0
    property double endsAt: 0
    // The state document while the mode is on; its `applied` part is what a stop undoes.
    property var current: null
    property var queue: []
    property var step: null
    property var problems: []
    // Latest lighting-specific result survives the end of the night, until the next check.
    property var lightingProblems: ({})
    property string lastSummary: ""
    property bool lightingNotice: false
    property string lightingNoticeText: ""
    property string lightingPolicyRequest: ""
    property bool lightingPolicyError: false
    property Connections lightingConfigResult: Connections {
        target: root.services?.config || null
        ignoreUnknownSignals: true
        function onCommandFinished(id, result) {
            if (id !== root.lightingPolicyRequest || !id) return;
            root.lightingPolicyError = !result || result.ok !== true;
            root.lightingPolicyRequest = "";
        }
    }
    onLightingProblemsChanged: if (lightingNotice && phase !== "starting") refreshLightingNotice()
    function unresolvedLighting() {
        return ["razer", "openrgb"].filter(key => lightingEnabled(key) && lightingProblems[key]
            && (key !== "razer" || lightingProvider === "razer" || problems.includes(lightingProblems[key])))
            .map(key => tr(lightingProblems[key]));
    }
    function refreshLightingNotice() {
        const skipped = unresolvedLighting();
        if (!notifications || typeof notifications.offerLocal !== "function") return false;
        if (!skipped.length) {
            if (lightingNotice) notifications.withdrawLocal("overnight-lighting");
            lightingNotice = false;
            lightingNoticeText = "";
            return false;
        }
        const body = skipped.join(" · ") + (phase === "active" ? " · " + endLabel(endsAt) : "");
        if (lightingNotice && lightingNoticeText === body) return true;
        lightingNotice = notifications.offerLocal("overnight-lighting", {
            title: tr("Night lighting incomplete"), body, icon: "dialog-information",
            actions: [{ key: "setup", label: tr("Set up lighting") }], quiet: true
        }, function(key) { if (key === "setup" && services?.lighting) services.lighting.openSetup(); });
        if (lightingNotice) lightingNoticeText = body;
        return lightingNotice;
    }
    property bool checkingRazer: false
    property var lightingInventory: Night.unknownLightingInventory
    property var nightLighting: ({adapter:"none", required:false, problem:""})
    property var nightLightingSettings: null
    property bool checkingLighting: false
    readonly property string lightingProvider: settings.lighting?.provider || "auto"
    readonly property string razerEvidence: Night.razerEvidence(lightingInventory)
    function lightingEnabled(provider) {
        return provider === "razer" || provider === "openrgb"
            ? lightingProvider === "auto" || lightingProvider === provider : false;
    }
    function selectLightingProvider(provider) {
        if (!available || lightingPolicyRequest || !["auto","openrgb","razer","none"].includes(provider)) return false;
        const config = services ? services.config : null;
        const layout = config?.documents?.layout;
        if (!layout || typeof config.save !== "function") return false;
        // Future nights only. current.applied and prior still own the exact existing restore plan.
        lightingPolicyError = false;
        lightingPolicyRequest = config.save("layout", Object.assign({}, layout, { barTools: Object.assign({}, layout.barTools,
            { overnight: Object.assign({}, settings, { lighting: {provider} }) }) }));
        if (!lightingPolicyRequest) lightingPolicyError = true;
        return !!lightingPolicyRequest;
    }
    onLightingProviderChanged: if (lightingNotice) refreshLightingNotice()
    function inspectLighting() {
        if (!available || checkingLighting || phase === "starting" || phase === "stopping") return false;
        checkingLighting = true;
        run(Night.lightingProbeCommand(settings), "lighting-check", 5000);
        return true;
    }
    function lightingProblem(provider, label) {
        lightingProblems = Object.assign({}, lightingProblems, { [provider]: label });
        if (label) problem(label);
    }
    function checkRazer() {
        if (!available || checkingRazer || phase === "starting" || phase === "stopping"
            || !(lightingProvider === "razer" || razerEvidence === "present")) return false;
        checkingRazer = true;
        run(Night.razerReadCommand(), "razer-check", 5000);
        return true;
    }
    property var stopNotice: null
    property bool inhibitStarted: false
    // Set by the inhibitor's `ready` line: logind granted the block and it is still held.
    property bool inhibitHeld: false
    property bool inhibitWaiting: false
    property bool inhibitStopping: false
    property int inhibitSeconds: 0
    property bool writeFailed: false
    // The displays stay on when the lock failed, so an unlocked screen is not left dark.
    property bool lockFailed: false
    // Set once the displays went dark for the night; a wake or a stop clears it.
    property bool dark: false
    // The idle monitor reports quiet first; only input after that counts as someone at the desk.
    property bool sawIdle: false
    // Outputs that came back while dark, waiting for their DDC bus, and the buses powered off.
    property var ddcPending: []
    property var ddcOff: []
    readonly property bool active: phase === "active" || phase === "stopping"
    readonly property bool pending: phase === "starting" || phase === "stopping" || waitingForServices
        || (available && !recovered)

    function tr(source, args) { return services && typeof services.text === "function" ? services.text(source, args) : source; }
    function endLabel(at) {
        return at > 0 ? tr("until {time}", { time: Qt.formatTime(new Date(at), "HH:mm") })
            : tr("until turned off");
    }
    function profileValue() {
        const state = power ? power.profileState : null;
        return state && state.kind === "ready" ? state.value : null;
    }
    function currentProfile() { const value = profileValue(); return value ? value.actual : ""; }
    function currentMuted() {
        const state = audio ? audio.state : null;
        return state && state.kind === "ready" && state.value.output ? state.value.output.muted === true : null;
    }
    // DND is only known once the notification archive is restored; before that it reads as off.
    function currentDnd() {
        const state = notifications ? notifications.state : null;
        return state && typeof state.dnd === "boolean" && notifications.restoreComplete === true ? state.dnd : null;
    }
    function servicesReady() {
        return !!profileValue() && !!audio && audio.state.kind === "ready"
            && !!notifications && notifications.restoreComplete === true;
    }

    function toggle() {
        if (phase === "active") return stop();
        return start(settings.end);
    }

    function start(choice) {
        if (!available || !recovered || phase !== "idle") return false;
        const end = Night.overnightEnds.indexOf(choice) >= 0 ? choice : settings.end;
        remember(end);
        const now = Date.now();
        // Freeze the adapter selection for this night before launching the read-only probe.
        // Changes from the setup card are for the next night, even if a probe is still running.
        nightLightingSettings = JSON.parse(JSON.stringify(settings));
        phase = "starting";
        problems = [];
        lightingProblems = {};
        lastSummary = "";
        lightingNoticeText = "";
        lockFailed = false;
        current = { version: 1, startedAt: now, endsAt: Night.endTimestamp(end, now),
            prior: { profile: currentProfile(), muted: currentMuted(), dnd: currentDnd(), razer: [] },
            applied: { profile: "", muted: null, dnd: null, razer: false, openrgb: false, command: false } };
        endsAt = current.endsAt;
        if (nightLightingSettings.lighting?.provider === "none") {
            nightLighting = ({adapter:"none", required:false, problem:""});
            plan([]);
        } else run(Night.lightingProbeCommand(nightLightingSettings), "lighting-probe", 5000);
        return true;
    }

    // The menu choice becomes the default for the next click.
    function remember(end) {
        const config = services ? services.config : null;
        if (!config || typeof config.save !== "function" || settings.end === end || !config.documents.layout) return;
        const layout = config.documents.layout;
        config.save("layout", Object.assign({}, layout, { barTools: Object.assign({}, layout.barTools,
            { overnight: Object.assign({}, settings, { end: end }) }) }));
    }

    // `label` is English; it is translated when the problems are shown.
    function problem(label) { if (label && !problems.includes(label)) problems = problems.concat([label]); }

    // Called with the openrazer reading; plans the night, saves it and only then blocks sleep.
    function plan(razer) {
        const prior = current.prior;
        prior.razer = razer || [];
        const profiles = profileValue() ? profileValue().profiles : [];
        const applied = current.applied;
        if (!prior.profile || profiles.indexOf("power-saver") < 0)
            problem("no power saver profile");
        else if (prior.profile !== "power-saver") applied.profile = "power-saver";
        if (prior.muted === null) problem("no audio output");
        else if (!prior.muted) applied.muted = true;
        if (prior.dnd === null) problem("Do not disturb unavailable");
        else if (!prior.dnd) applied.dnd = true;
        applied.openrgb = nightLighting.adapter === "openrgb" && !nightLighting.problem
            && !!Night.openrgbCommand(nightLightingSettings?.openrgb?.start);
        // Existing recovery documents may contain both legacy steps, but no new plan may.
        applied.razer = nightLighting.adapter === "razer" && prior.razer.length > 0;
        applied.command = !!Night.userCommand(settings.commands.start);
        // The planned changes are saved first; a restore only undoes what still holds its value.
        // The file is read back, because a failed atomic commit is not reported as an error.
        const text = Night.serializeState(current);
        if (!writeState(text) || readState() !== text) {
            abort(tr("Could not write the state file"));
            return;
        }
        if (!acquire()) abort(tr("A previous sleep block has not ended yet"));
    }

    function writeState(text) {
        writeFailed = false;
        stateFile.setText(text);
        return !writeFailed;
    }

    function readState() {
        stateFile.reload();
        return stateFile.text();
    }

    // A process left from a start that timed out must end first, or a second inhibitor would leak.
    function acquire() {
        if (inhibitProcess.running) return false;
        inhibitSeconds = Night.remainingSeconds(endsAt, Date.now());
        inhibitStarted = false;
        inhibitHeld = false;
        inhibitWaiting = true;
        inhibitProcess.running = true;
        return true;
    }

    // Sleep could not be blocked: nothing has changed yet, so only the state file goes.
    function abort(reason) {
        writeState("");
        current = null;
        endsAt = 0;
        queue = [];
        phase = "idle";
        notify(tr("Overnight mode not turned on"), reason);
    }

    function inhibitConfirmed() {
        if (!inhibitWaiting) return;
        inhibitWaiting = false;
        inhibitHeld = true;
        if (recovering) {
            recovering = false;
            phase = "active";
            armEnd();
            return;
        }
        if (phase !== "starting") return;
        const applied = current.applied;
        // The lock comes first: it is the step that matters when someone sits down at the desk.
        const steps = [{ step: "lock" }];
        if (applied.profile) steps.push({ step: "profile", value: applied.profile });
        if (applied.muted) steps.push({ step: "muted", value: true });
        if (applied.dnd) steps.push({ step: "dnd", value: true });
        if (applied.razer) steps.push({ step: "razer", value: current.prior.razer.map(function(entry) {
            return { serial: entry.serial, brightness: 0 };
        }) });
        if (applied.openrgb) steps.push({ step: "openrgb", value: nightLightingSettings.openrgb.start });
        if (applied.command) steps.push({ step: "command", value: settings.commands.start });
        queue = steps;
        next();
    }

    function inhibitExited() {
        const held = inhibitHeld;
        inhibitStarted = false;
        inhibitHeld = false;
        if (inhibitStopping) {
            inhibitStopping = false;
            finishStop();
        } else if (inhibitWaiting) {
            inhibitWaiting = false;
            if (recovering) {
                recovering = false;
                phase = "active";
                stopNotice = "Could not block sleep";
                stopWhenReady();
            } else abort(tr("Could not block sleep (systemd-inhibit)"));
        } else if (!held) {
            return;
        } else if (phase === "starting") {
            // The steps finish first; finishStart sees the lost block and undoes them.
            stopNotice = "The sleep block ended";
        } else if (phase === "active") {
            stopNotice = Night.isExpired(endsAt, Date.now()) ? null
                : "The sleep block ended";
            stop();
        }
    }

    function stop() {
        if (phase !== "active" || !current) return false;
        wakeDisplays();
        phase = "stopping";
        waitingForServices = false;
        readyTimer.stop();
        endTimer.stop();
        problems = [];
        // A restart in the middle of the stop finds an ended night and finishes it; the plan is idempotent.
        writeState(Night.serializeState(Object.assign({}, current, { endsAt: Date.now() })));
        const now = { profile: currentProfile(), muted: currentMuted(), dnd: currentDnd() };
        const applied = current.applied;
        if (applied.profile && !now.profile) problem("power profile");
        if (applied.muted !== null && now.muted === null) problem("sound");
        if (applied.dnd !== null && now.dnd === null) problem("Do not disturb mode");
        queue = Night.restorePlan(current, now, settings);
        next();
        return true;
    }

    // After a restart the other services need a moment before their values can be compared.
    function stopWhenReady() {
        waitingForServices = true;
        readyTicks = 0;
        readyTimer.restart();
    }

    function release() {
        // systemd-inhibit ignores SIGINT; SIGTERM ends it and, through it, its child.
        if (inhibitStarted && inhibitProcess.running) {
            inhibitStopping = true;
            inhibitProcess.signal(15);
        } else finishStop();
    }

    function finishStop() {
        writeState("");
        current = null;
        endsAt = 0;
        phase = "idle";
        if (lightingNotice || unresolvedLighting().length) refreshLightingNotice();
        const failed = problems.map(function(item) { return tr(item); });
        const notice = stopNotice;
        stopNotice = null;
        if (failed.length || notice)
            notify(tr("Overnight mode off"), [notice ? tr(notice) : ""]
                .concat(failed.length ? [tr("Not restored: {items}", { items: failed.join(", ") })] : [])
                .filter(Boolean).join(". "));
    }

    function finishStart() {
        // The final document drops the steps that did not apply, so a stop leaves them alone.
        writeState(Night.serializeState(current));
        phase = "active";
        if (!inhibitHeld || !inhibitProcess.running) {
            if (!stopNotice) stopNotice = "The sleep block ended";
            stop();
            return;
        }
        armEnd();
        dpmsDelay.interval = Math.max(0, current.startedAt + 1000 - Date.now());
        dpmsDelay.restart();
    }

    function summary() {
        const skipped = problems.map(function(item) { return tr(item); });
        const title = tr("Overnight mode on {end}", { end: endLabel(endsAt) });
        const body = skipped.length ? tr("Skipped: {items}", { items: skipped.join("; ") }) : "";
        const stamp = JSON.stringify([current?.startedAt, endsAt, problems.slice().sort()]);
        if (lastSummary === stamp) return;
        lastSummary = stamp;
        if (refreshLightingNotice()) {
            // Do not hide unrelated failures, especially a failed lock.
            const lightingLabels = Object.values(lightingProblems);
            const other = problems.filter(label => !lightingLabels.includes(label)).map(label => tr(label));
            if (other.length) notify(title, tr("Skipped: {items}", { items: other.join("; ") }));
        } else notify(title, body);
    }

    // Runs the queued steps one at a time; the start and the stop share it.
    function next() {
        if (phase !== "starting" && phase !== "stopping") return;
        if (!queue.length) {
            step = null;
            if (phase === "starting") finishStart();
            else release();
            return;
        }
        step = Object.assign({ retried: false, requestId: "" }, queue[0]);
        queue = queue.slice(1);
        perform();
    }

    function perform() {
        const name = step.step;
        stepDeadline.restart();
        if (name === "profile") step.requestId = power ? power.setProfile(step.value) : "";
        else if (name === "muted") step.requestId = audio && typeof audio.setMuted === "function" ? audio.setMuted("output", step.value) : "";
        else if (name === "dnd") {
            if (notifications) notifications.setDnd(step.value);
            stepDone(currentDnd() === step.value, "");
            return;
        } else if (name === "lock") {
            run(Night.lockCommand(session ? session.sessionId : "", session ? session.shellRoot : ""), "step", 5000);
            return;
        } else if (name === "razer") {
            run(Night.razerSetCommand(step.value), "step", 5000);
            return;
        } else if (name === "openrgb" || name === "command") {
            const argv = name === "openrgb" ? Night.openrgbCommand(step.value) : Night.userCommand(step.value);
            if (argv) run(argv, "step", name === "openrgb" ? 20000 : 12000);
            else stepDone(name === "command", "");
            return;
        }
        if (!step.requestId) stepDone(false, "unavailable");
    }

    function requestFinished(requestId, result) {
        if (!step || !step.requestId || step.requestId !== requestId) return;
        // Power rejects a second operation while one is in flight; it gets one more try.
        if (!result.ok && result.reason === "busy" && !step.retried) {
            step.retried = true;
            step.requestId = "";
            retryTimer.restart();
            return;
        }
        stepDone(result.ok === true, result.reason || "");
    }

    function stepDone(ok, reason) {
        if (!step) return;
        stepDeadline.stop();
        retryTimer.stop();
        const name = step.step;
        step = null;
        if (!ok) {
            const starting = phase === "starting";
            const labels = {
                lock: "screen not locked",
                profile: starting ? "power profile not changed" : "power profile",
                muted: starting ? "sound not muted" : "sound",
                dnd: starting ? "Do not disturb not turned on" : "Do not disturb mode",
                razer: starting ? "Razer lighting not turned off" : "Razer lighting",
                openrgb: reason === "missing" ? "OpenRGB not installed"
                    : starting ? "OpenRGB profile not applied" : "OpenRGB profile",
                command: starting ? "start command failed" : "end command"
            }[name];
            if (name === "razer" || name === "openrgb") lightingProblem(name, labels);
            else problem(labels);
            if (name === "lock") lockFailed = true;
            else if (starting) {
                const applied = current.applied;
                if (name === "profile") applied.profile = "";
                else if (name === "muted" || name === "dnd") applied[name] = null;
                else applied[name] = false;
            }
        }
        next();
    }

    function armEnd() {
        endTimer.stop();
        if (phase !== "active" || endsAt === 0) return;
        const left = endsAt - Date.now();
        if (left <= 0) {
            stop();
            return;
        }
        // Short hops keep the end on time when the wall clock jumps.
        endTimer.interval = Math.max(1, Math.min(left, 60000));
        endTimer.start();
    }

    // A monitor that reconnected while dark is lit again by Hyprland; DDC powers it off instead.
    function hyprlandEvent(name, data) {
        const output = Night.addedMonitor(name, data);
        if (!output || !dark || phase !== "active") return;
        if (!ddcPending.some(function(entry) { return entry.output === output; }))
            ddcPending = ddcPending.concat([{ output: output, tries: 0 }]);
        // The monitor needs a moment after the hotplug before it answers on DDC.
        ddcDelay.restart();
    }

    function ddcDetected(code, output) {
        if (!dark || phase !== "active") {
            ddcPending = [];
            return;
        }
        const waiting = [];
        for (const entry of ddcPending) {
            const bus = code === 0 ? Night.parseDdcBus(output, entry.output) : null;
            if (bus) {
                if (ddcOff.indexOf(bus) < 0) ddcOff = ddcOff.concat([bus]);
                run(Night.ddcPowerCommand(bus, false), "notice", 10000);
            } else if (entry.tries < 2) waiting.push({ output: entry.output, tries: entry.tries + 1 });
        }
        ddcPending = waiting;
        if (waiting.length) ddcDelay.restart();
    }

    // Input after the quiet means someone is up: the displays come back and the night ends.
    function activity() {
        if (!dark) return;
        if (!stop()) wakeDisplays();
    }

    // Hyprland turns DPMS back on by itself on input; DDC-powered-off monitors need their own call.
    function wakeDisplays() {
        dark = false;
        sawIdle = false;
        ddcDelay.stop();
        ddcPending = [];
        for (const bus of ddcOff) run(Night.ddcPowerCommand(bus, true), "notice", 10000);
        ddcOff = [];
    }

    function notify(title, body) {
        run(["notify-send", "-a", "Pentad", "--", title].concat(body ? [body] : []), "notice", 5000);
    }

    function run(argv, purpose, limit) {
        const worker = workerComponent.createObject(root, { argv: argv, purpose: purpose, limit: limit });
        if (!worker) {
            workerDone(null, purpose, -1, "");
            return;
        }
        worker.running = true;
    }

    function finishWorker(worker, code, started) {
        if (worker.settled) return;
        worker.settled = true;
        worker.deadline.stop();
        const purpose = worker.purpose;
        const output = worker.stdout.text;
        worker.destroy();
        workerDone(started, purpose, code, output);
    }

    function workerDone(started, purpose, code, output) {
        if (purpose === "lighting-probe" || purpose === "lighting-check") {
            lightingInventory = code === 0 ? Night.parseLightingInventory(output) : Night.unknownLightingInventory;
            if (purpose === "lighting-check") {
                checkingLighting = false;
                return;
            }
            if (phase !== "starting" || !current) return;
            nightLighting = Night.chooseLightingAdapter(nightLightingSettings || settings, lightingInventory);
            if (nightLighting.problem) lightingProblem("openrgb", nightLighting.problem);
            if (nightLighting.adapter === "razer") run(Night.razerReadCommand(), "razer-read", 5000);
            else plan([]);
        } else if (purpose === "razer-read") {
            if (phase !== "starting" || !current) return;
            const razer = code === 0 ? Night.parseRazer(output) : null;
            if (!razer && nightLighting.required) lightingProblem("razer", code === 8 ? "OpenRazer not installed" : "OpenRazer unavailable");
            else if (!razer) lightingProblems = Object.assign({}, lightingProblems,
                {razer:code === 8 ? "OpenRazer not installed" : "OpenRazer unavailable"});
            plan(razer);
        } else if (purpose === "razer-check") {
            checkingRazer = false;
            const razer = code === 0 ? Night.parseRazer(output) : null;
            lightingProblems = Object.assign({}, lightingProblems, { razer: razer
                ? (razer.length ? "" : "No adjustable Razer lighting") : code === 8 ? "OpenRazer not installed" : "OpenRazer unavailable" });
        } else if (purpose === "step") stepDone(code === 0, started ? "exit" : "missing");
        else if (purpose === "ddc-detect") ddcDetected(code, output);
    }

    function recover(text) {
        if (recovered) return;
        recovered = true;
        const parsed = Night.parseState(text);
        if (!parsed.ok) {
            run(["mv", "-f", statePath, statePath + ".broken"], "notice", 5000);
            notify(tr("Overnight mode: the state file is damaged"),
                tr("It was kept as overnight.json.broken"));
            return;
        }
        if (!parsed.value) return;
        current = parsed.value;
        endsAt = current.endsAt;
        if (Night.isExpired(endsAt, Date.now())) {
            phase = "active";
            stopWhenReady();
        } else {
            phase = "starting";
            recovering = true;
            acquire();
        }
    }

    // Reads and writes are synchronous and writes atomic, so the file is on disk before the step it
    // describes.
    property FileView stateFile: FileView {
        path: root.available ? root.statePath : ""
        preload: false
        blockAllReads: true
        blockWrites: true
        atomicWrites: true
        watchChanges: false
        printErrors: false
        onSaveFailed: root.writeFailed = true
    }
    Component.onCompleted: if (available) recover(stateFile.text())
    property Process inhibitProcess: Process {
        command: Night.inhibitCommand(root.inhibitSeconds)
        stdout: SplitParser {
            onRead: function(line) { if (line.trim() === Night.inhibitReady) root.inhibitConfirmed(); }
        }
        onStarted: root.inhibitStarted = true
        onExited: root.inhibitExited()
        onRunningChanged: if (!running && root.inhibitWaiting && !root.inhibitStarted) root.inhibitExited()
    }
    property Timer inhibitStartDeadline: Timer {
        interval: 8000
        running: root.inhibitWaiting
        onTriggered: {
            if (!root.inhibitWaiting) return;
            // Not started means no pid yet; terminating is safe where a signal would not be.
            if (root.inhibitStarted) root.inhibitProcess.signal(9);
            else root.inhibitProcess.running = false;
            root.inhibitExited();
        }
    }
    property Timer inhibitStopDeadline: Timer {
        interval: 5000
        running: root.inhibitStopping
        onTriggered: if (root.inhibitProcess.running) root.inhibitProcess.signal(9)
    }
    property Timer endTimer: Timer {
        repeat: false
        onTriggered: {
            if (root.phase === "active" && Night.isExpired(root.endsAt, Date.now())) root.stop();
            else root.armEnd();
        }
    }
    property Timer readyTimer: Timer {
        interval: 250
        repeat: true
        onTriggered: {
            root.readyTicks++;
            if (!root.servicesReady() && root.readyTicks < 40) return;
            root.readyTimer.stop();
            root.waitingForServices = false;
            root.stop();
        }
    }
    property Timer retryTimer: Timer {
        interval: 1000
        onTriggered: if (root.step && !root.step.requestId) root.perform()
    }
    property Timer stepDeadline: Timer {
        interval: 25000
        onTriggered: root.stepDone(false, "timeout")
    }
    property Timer dpmsDelay: Timer {
        onTriggered: {
            if (root.phase !== "active") return;
            if (!root.lockFailed) {
                root.run(Night.dpmsOffCommand(), "notice", 5000);
                root.sawIdle = false;
                root.dark = true;
            }
            root.summary();
        }
    }
    property Timer ddcDelay: Timer {
        interval: 3000
        onTriggered: if (root.dark && root.ddcPending.length) root.run(Night.ddcDetectCommand(), "ddc-detect", 15000)
    }
    property Connections hyprlandEvents: Connections {
        target: root.compositor
        function onRawEvent(event) { root.hyprlandEvent(event ? event.name : "", event ? event.data : ""); }
    }
    // Enabled only while dark, so the shell does not watch input the rest of the time.
    property IdleMonitor wakeWatch: IdleMonitor {
        enabled: root.dark
        timeout: 10
        respectInhibitors: false
        onIsIdleChanged: {
            if (isIdle) root.sawIdle = true;
            else if (root.sawIdle) root.activity();
        }
    }
    property Connections powerResults: Connections {
        target: root.power
        ignoreUnknownSignals: true
        function onCommandFinished(requestId, result) { root.requestFinished(requestId, result); }
    }
    property Connections audioResults: Connections {
        target: root.audio
        ignoreUnknownSignals: true
        function onCommandFinished(requestId, result) { root.requestFinished(requestId, result); }
    }
    property Component workerComponent: Component {
        Process {
            id: worker
            required property var argv
            required property string purpose
            required property int limit
            property bool settled: false
            property bool startedOnce: false
            command: argv
            stdout: StdioCollector {}
            property Timer deadline: Timer {
                interval: worker.limit
                running: true
                onTriggered: {
                    if (worker.startedOnce && worker.running) worker.signal(9);
                    else worker.running = false;
                    root.finishWorker(worker, -1, worker.startedOnce);
                }
            }
            onStarted: startedOnce = true
            onExited: function(code, status) { root.finishWorker(worker, code, true); }
            onRunningChanged: if (!running && !startedOnce) root.finishWorker(worker, -1, false)
        }
    }
}
