import QtQuick
import Quickshell
import Quickshell.Io
import qs.theme
import "../logic/appearance.mjs" as Appearance
import "../logic/terminal-theme.mjs" as TerminalTheme

// Tells apps (GTK, libadwaita, Qt through the desktop portal, browsers) whether Pentad is light or
// dark: once the saved theme is known, and whenever the appearance in effect changes, including an
// automatic switch. tools/pentad_appearance.py writes the GNOME interface settings; theme.appThemes
// = false (Settings → Appearance → Applications) leaves apps alone. Off in preview and safe mode.
// Terminals, their TUI apps, VS Code and Firefox get themes in the Pentad palette from
// tools/pentad_terminal_theme.py, written again whenever the colours change (an accent, a
// wallpaper palette), not only at a light or dark switch.
QtObject {
    id: root
    required property var services
    readonly property string appearance: Theme.config.appearance
    readonly property var config: services.config
    readonly property var document: config && config.documents.theme ? config.documents.theme : ({})
    readonly property bool wanted: document.appThemes !== false
    readonly property bool ready: !services.preview && !services.safeMode && !!config && !!config.documentStates.theme && config.documentStates.theme.kind === "ready"
    readonly property string helperPath: decodeURIComponent(Qt.resolvedUrl("../helpers/pentad_appearance.py").toString().replace(/^file:\/\//, ""))
    readonly property string terminalHelperPath: decodeURIComponent(Qt.resolvedUrl("../helpers/pentad_terminal_theme.py").toString().replace(/^file:\/\//, ""))
    // Latest desired appearance, independent of successful readback of the desktop setting.
    property var syncState: Appearance.appSyncInitial()
    readonly property string syncStatus: syncState.status
    readonly property string syncMessage: Appearance.appSyncMessage(syncState)
    readonly property string confirmedAppearance: syncState.confirmed
    property bool initialized: false
    property var currentWorker: null
    // Both terminal variants at once: kitty and fish switch between them on their own; kitty's
    // no-preference file follows the appearance in effect.
    readonly property string terminalFiles: ready && wanted ? root.filesFor(Theme.document, appearance) : ""
    property string terminalSent: ""

    function filesFor(document, appearance): string {
        try {
            return JSON.stringify(TerminalTheme.terminalThemeFiles(document, appearance));
        } catch (error) {
            return "";
        }
    }

    function syncTerminals(): void {
        if (!terminalFiles || terminalSent === terminalFiles)
            return;
        terminalSent = terminalFiles;
        Quickshell.execDetached(["python3", "-I", terminalHelperPath, terminalFiles]);
    }

    function sync(): void {
        if (!initialized) return;
        const next = Appearance.appSyncDesired(syncState, ready && wanted ? appearance : '');
        if (next !== syncState) {
            retryTimer.stop();
            syncState = next;
            // Cancel undispatched intent and never queue work while disabled. A write already
            // dispatched to gsettings may complete; the helper's inherited session lock fences it.
            if (!syncState.desired && currentWorker) currentWorker.cancel();
        }
        pump();
    }

    function pump(): void {
        if (!initialized || !ready || !wanted || currentWorker) return;
        const next = Appearance.appSyncBegin(syncState);
        if (next === syncState) return;
        syncState = next;
        const active = next.active;
        const command = Appearance.appCommand(document, active.appearance, helperPath, Number(Quickshell.processId));
        const worker = command ? workerFactory.createObject(root, {
            requestId: active.id, requestedAppearance: active.appearance, command: command
        }) : null;
        if (!worker) {
            finish(active.id, { ok: false, reason: 'transport' });
            return;
        }
        currentWorker = worker;
        worker.begin();
    }

    function finish(id, result): void {
        if (!syncState.active || syncState.active.id !== id) return;
        currentWorker = null;
        syncState = Appearance.appSyncFinish(syncState, id, result);
        if (syncState.status === 'waiting') {
            retryTimer.epoch = syncState.epoch;
            retryTimer.interval = Appearance.appSyncRetryDelays[syncState.attempts - 1];
            retryTimer.restart();
        }
        // The retiring Process has exited (or failed before a child existed); never start a second
        // instance in its signal callback. The next pump rechecks the live opt-in and latest epoch.
        Qt.callLater(root.pump);
    }

    property Timer retryTimer: Timer {
        property int epoch: -1
        onTriggered: {
            root.syncState = Appearance.appSyncRetry(root.syncState, epoch);
            root.pump();
        }
    }
    property Component workerFactory: Component {
        Process {
            id: job
            required property int requestId
            required property string requestedAppearance
            property bool startedOnce: false
            property bool settled: false
            property bool cancelled: false
            property bool timedOut: false
            stdout: StdioCollector {}
            stderr: StdioCollector {}
            function begin() {
                startDeadline.start();
                running = true;
            }
            function finalize(result) {
                if (settled) return;
                settled = true;
                startDeadline.stop();
                exitDeadline.stop();
                root.finish(requestId, result);
                destroy();
            }
            function cancel() {
                cancelled = true;
                if (running) running = false;
            }
            onStarted: {
                startedOnce = true;
                startDeadline.stop();
                exitDeadline.start();
                if (cancelled || !root.ready || !root.wanted) cancel();
            }
            onRunningChanged: if (!running && !startedOnce && !settled) Qt.callLater(function() {
                // No child started. Running false after a genuine start is not a reap signal.
                if (job && !job.running && !job.startedOnce && !job.settled && job.processId <= 0)
                    job.finalize({ ok: false, reason: job.cancelled ? 'cancelled' : 'transport' });
            })
            onExited: function(code, status) {
                const result = cancelled ? { ok: false, reason: 'cancelled' }
                    : timedOut ? { ok: false, reason: 'transport' }
                    : Appearance.appSyncReply(stdout.text, code, status, requestedAppearance);
                finalize(result);
            }
            property Timer startDeadline: Timer {
                interval: 5000
                onTriggered: {
                    if (job.startedOnce || job.settled) return;
                    job.timedOut = true;
                    if (job.processId > 0) {
                        job.signal(9);
                        exitDeadline.start();
                    } else {
                        job.running = false;
                        if (!job.running && job.processId <= 0)
                            job.finalize({ ok: false, reason: job.cancelled ? 'cancelled' : 'transport' });
                    }
                }
            }
            // GSettings calls each have a 5s deadline, plus the helper's bounded session lock.
            // A killed helper's already executing child retains that lock until it exits.
            property Timer exitDeadline: Timer {
                interval: 60000
                onTriggered: {
                    if (job.settled) return;
                    job.timedOut = true;
                    if (job.processId > 0) job.signal(9);
                    // Do not release the serial lane on timeout before a real exit.
                }
            }
        }
    }

    onAppearanceChanged: sync()
    onReadyChanged: sync()
    onWantedChanged: {
        terminalSent = "";
        sync();
    }
    onTerminalFilesChanged: syncTerminals()
    Component.onCompleted: {
        initialized = true;
        sync();
        syncTerminals();
    }
    Component.onDestruction: {
        initialized = false;
        retryTimer.stop();
        if (currentWorker) currentWorker.cancel();
    }
}
