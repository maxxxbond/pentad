import QtQuick
import '../logic/launch-profile-view.mjs' as LaunchProfiles
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import "../logic/notifications.mjs" as Policy
import "../logic/window-activation.mjs" as Activation
import "../logic/notification-focus.mjs" as Focus
import "../logic/important.mjs" as Important
import "../logic/sounds.mjs" as Sounds
import "../logic/i18n.mjs" as Words

QtObject {
    id: root
    required property var config
    // services.hyprland: automatic Do not disturb follows its fullscreen and screen-sharing flags.
    property var hyprland: null
    property var networkLinks: null
    property var applicationCatalog: []
    property bool preview: false
    property bool safeMode: false
    // Hides notification bodies in popups and the center; not persisted across sessions.
    property bool privacy: false
    // services.sounds: a new popup plays the notification sound (logic/sounds.mjs soundForNotification).
    property var sounds: null
    // services.i18n: the summary card after automatic Do not disturb is written in the shell's language.
    property var i18n: null
    property var state: ({ status: preview ? "unavailable" : "starting", dnd: false, history: [], popups: [], unread: 0 })
    property var controller: null
    property var nativeById: ({})
    property var policyToNative: ({})
    property var nativeIdToArchiveKey: ({})
    property var archiveKeyToNativeId: ({})
    property var programmaticClose: ({})
    property var actionClose: ({})
    property bool restoreComplete: false
    property bool persistenceDisabled: false
    property bool saveQueued: false
    property bool saving: false
    property int saveRevision: 0
    property int localRevision: 0
    property int serial: 0
    property int ownerProbeGeneration: 0
    property var ownerProbeProcess: null
    property var pendingRefresh: ({})
    property int monotonicElapsed: 0
    readonly property bool nativeEnabled: !preview && !safeMode
    property var pendingNotifications: []
    // Live, trusted callbacks from Pentad services. Not derived from app names,
    // notification hints, persisted archives, or action identifiers supplied by D-Bus.
    property var localOffers: ({})

    function offerLocal(id, spec, callback) {
        if (preview || safeMode || !controller || !restoreComplete || typeof id !== 'string'
                || !/^[a-z][a-z0-9:.-]{0,100}$/.test(id) || !spec || typeof callback !== 'function') return false;
        const actions = [];
        for (const action of spec.actions || []) {
            if (action && typeof action.key === 'string' && typeof action.label === 'string') actions.push(action.key, action.label);
        }
        if (!actions.length) return false;
        const previous = localOffers[id];
        const old = previous ? stateRecord(previous.wireId) : null;
        const wireId = controller.notify({ app: 'Pentad', localKey: id, replacesId: old ? old.wireId : 0,
            title: spec.title || '', body: spec.body || '', icon: spec.icon || 'dialog-information',
            rule: spec.quiet === true ? 'quiet' : 'normal', actions: actions, hints: {}, expireTimeout: -1 });
        const record = stateRecord(wireId);
        if (!record || record.localKey !== id || record.wireId === null) return false;
        localOffers = Object.assign({}, localOffers, { [id]: { wireId: wireId, key: record.key, callback: callback } });
        return true;
    }
    function withdrawLocal(id) {
        const offered = localOffers[id];
        if (!offered || !controller) return false;
        controller.dismiss(offered.key);
        return true;
    }
    function closeLocal(wireId) {
        const id = Object.keys(localOffers).find(key => localOffers[key].wireId === wireId);
        if (!id) return false;
        const next = Object.assign({}, localOffers); delete next[id]; localOffers = next;
        return true;
    }
    function invokeLocal(wireId, actionKey) {
        const id = Object.keys(localOffers).find(key => localOffers[key].wireId === wireId);
        if (!id) return false;
        const offered = localOffers[id], record = stateRecord(wireId);
        if (record && record.localKey === id && record.key === offered.key) {
            // Notification policy retires the clicked card first. Opening a settings
            // page can tear down the card/center and must not re-enter that policy.
            Qt.callLater(offered.callback, actionKey);
        }
        return true;
    }

    signal commandFinished(string requestId, var result)

    function wallNow() { return Date.now(); }
    function schedule(delayMs, callback) {
        const timer = timerFactory.createObject(root, { interval: Math.max(0, Math.ceil(delayMs)), callback: callback });
        timer.start();
        return function() { if (timer) { timer.stop(); timer.destroy(); } };
    }
    function setState(next) {
        state = next;
        localRevision++;
        queueSave();
    }
    function closeNative(policyId, reason) {
        const nativeId = policyToNative[String(policyId)];
        if (nativeId === undefined) return;
        const item = nativeById[String(nativeId)];
        if (!item || !item.object) return;
        programmaticClose = Object.assign({}, programmaticClose, { [String(nativeId)]: true });
        if (reason === 1) item.object.expire();
        else item.object.dismiss();
    }
    function invokeNative(policyId, actionKey) {
        const nativeId = policyToNative[String(policyId)];
        const item = nativeId === undefined ? null : nativeById[String(nativeId)];
        if (!item || !item.object) return;
        const actions = item.object.actions || [];
        for (let i = 0; i < actions.length; ++i) {
            if (actions[i].identifier === actionKey) {
                actionClose = Object.assign({}, actionClose, { [String(nativeId)]: true });
                actions[i].invoke();
                const nextAction = Object.assign({}, actionClose); delete nextAction[String(nativeId)]; actionClose = nextAction;
                return;
            }
        }
    }
    function replyNative(policyId, text) {
        const nativeId = policyToNative[String(policyId)];
        const item = nativeId === undefined ? null : nativeById[String(nativeId)];
        if (!item || !item.object || !item.object.hasInlineReply) return;
        actionClose = Object.assign({}, actionClose, { [String(nativeId)]: true });
        item.object.sendInlineReply(text);
        const nextAction = Object.assign({}, actionClose); delete nextAction[String(nativeId)]; actionClose = nextAction;
    }
    function clearMappings(nativeId) {
        const key = String(nativeId);
        const item = nativeById[key];
        if (!item) return;
        const nextNative = Object.assign({}, nativeById); delete nextNative[key]; nativeById = nextNative;
        const nextPolicy = Object.assign({}, policyToNative); delete nextPolicy[String(item.policyId)]; policyToNative = nextPolicy;
        const nextKeys = Object.assign({}, nativeIdToArchiveKey); delete nextKeys[key]; nativeIdToArchiveKey = nextKeys;
        const nextReverse = Object.assign({}, archiveKeyToNativeId); delete nextReverse[item.archiveKey]; archiveKeyToNativeId = nextReverse;
    }
    function capture(notification) {
        if (!notification) return;
        if (!controller || !restoreComplete) {
            if (!pendingNotifications.some(function(item) { return item.id === notification.id; }))
                pendingNotifications = pendingNotifications.concat([notification]);
            return;
        }
        controller.setStatus("available");
        const nativeId = String(notification.id);
        const previous = nativeById[nativeId];
        const actions = [];
        const nativeActions = notification.actions || [];
        for (let i = 0; i < nativeActions.length; ++i)
            actions.push(nativeActions[i].identifier, nativeActions[i].text);
        const hints = Object.assign({}, notification.hints || {}, {
            urgency: notification.urgency === NotificationUrgency.Critical ? 2
                : notification.urgency === NotificationUrgency.Low ? 0 : 1,
            transient: notification.transient === true,
            resident: notification.resident === true,
            "desktop-entry": notification.desktopEntry || "",
        });
        const nativeTimeout = Number(notification.expireTimeout);
        const expireTimeout = nativeTimeout < 0 ? -1 : nativeTimeout === 0 ? 0
            : Math.min(nativeTimeout, 0x7fffffff);
        const policyId = controller.notify({ app: notification.appName || "Unknown app",
            replacesId: previous ? previous.policyId : 0, icon: notification.appIcon || "",
            image: notification.image || "",
            reply: notification.hasInlineReply ? { placeholder: notification.inlineReplyPlaceholder || "" } : null,
            title: notification.summary || "", body: notification.body || "", actions: actions,
            hints: hints, expireTimeout: expireTimeout, sender: null,
            rule: root.ruleFor(notification, hints) });
        let record = stateRecord(policyId);
        if (!record) record = controller.read().popups.find(function(item) { return item.wireId === policyId; });
        if (!record) { clearMappings(notification.id); notification.dismiss(); return; }
        if (record.wireId !== policyId) {
            clearMappings(notification.id);
            notification.dismiss();
            return;
        }
        if (sounds) {
            const sound = Sounds.soundForNotification({ replaced: !!previous, urgency: hints.urgency,
                shown: controller.read().popups.some(function(popup) { return popup.key === record.key; }),
                suppress: hints["suppress-sound"] === true || hints["suppress-sound"] === 1 });
            if (sound) sounds.play(sound);
        }
        const item = { object: notification, policyId: policyId, archiveKey: record.key };
        const nextNative = Object.assign({}, nativeById, { [nativeId]: item }); nativeById = nextNative;
        policyToNative = Object.assign({}, policyToNative, { [String(policyId)]: notification.id });
        nativeIdToArchiveKey = Object.assign({}, nativeIdToArchiveKey, { [nativeId]: record.key });
        archiveKeyToNativeId = Object.assign({}, archiveKeyToNativeId, { [record.key]: notification.id });
    }
    // The level a new notification lands at (logic/notification-focus.mjs levelOf), as the rule the
    // controller reads: an app's own level, lifted to Important by the important list.
    function ruleFor(notification, hints) {
        const record = { desktopEntry: notification.desktopEntry || "", app: notification.appName || "",
            category: String(hints.category || ""), title: notification.summary || "", body: notification.body || "",
            urgency: hints.urgency === 2 ? "critical" : hints.urgency === 0 ? "low" : "normal" };
        return Focus.ruleOfLevel(Focus.levelOf(root.rules, record, root.callsThrough, Important.importance(record, root.importantSettings)));
    }
    function stateRecord(policyId) {
        const current = controller.read();
        return current.history.find(function(item) { return item.wireId === policyId; }) || null;
    }
    function nativeClosed(notification, reason) {
        const nativeId = String(notification.id), entry = nativeById[nativeId];
        if (!entry) return;
        clearMappings(notification.id);
        if (programmaticClose[nativeId] || actionClose[nativeId]) {
            const nextProgrammatic = Object.assign({}, programmaticClose); delete nextProgrammatic[nativeId]; programmaticClose = nextProgrammatic;
            const nextAction = Object.assign({}, actionClose); delete nextAction[nativeId]; actionClose = nextAction;
            return;
        }
        if (reason === NotificationCloseReason.CloseRequested) controller.closeFromSender(entry.policyId);
        else if (controller.read().history.some(function(item) { return item.wireId === entry.policyId; }))
            controller.closeFromSender(entry.policyId);
    }
    function refreshNative(notification) {
        if (!notification) return;
        const id = String(notification.id);
        if (!nativeById[id] || pendingRefresh[id]) return;
        const scheduled = Object.assign({}, pendingRefresh, { [id]: notification }); pendingRefresh = scheduled;
        Qt.callLater(function() {
            const current = root.pendingRefresh[id];
            if (!current) return;
            const next = Object.assign({}, root.pendingRefresh); delete next[id]; root.pendingRefresh = next;
            if (root.nativeById[id]) root.capture(current);
        });
    }
    function desktopEntry(id) {
        return Activation.exactDesktopEntry(id, key => DesktopEntries.byId(key));
    }
    function activationFor(record) {
        if (!record) return null;
        if (record.localKey) return null;
        // A live sender knows which document/chat to open. Never send a second competing focus.
        if (Policy.hasDefaultAction(record)) return { kind: 'default' };
        if (preview || safeMode) return null;
        return Activation.notificationTarget(record, Activation.liveWindows(hyprland?.activationSnapshot?.()),
            desktopEntry(record.desktopEntry), applicationCatalog);
    }
    function activateSource(record, manager, hostKey) {
        if (preview || safeMode) return false;
        const plan = activationFor(record);
        if (!plan) return false;
        const key = record.key, received = record.receivedAt;
        const run = function() {
            if (root.preview || root.safeMode) return;
            const now = root.state;
            const current = (now.history || []).find(r => r.key === key) || (now.popups || []).find(r => r.key === key);
            if (!current || current.receivedAt !== received || current.wireId !== record.wireId) return;
            const fresh = root.activationFor(current);
            if (!fresh || fresh.kind !== plan.kind) return;
            if (plan.kind === 'default') {
                if (!root.invoke(key, 'default')) return;
            } else if (plan.kind === 'focus') {
                if (fresh.ref.instanceId !== plan.ref.instanceId || fresh.ref.address !== plan.ref.address) return;
                if (!root.hyprland.activateWindow(fresh.ref)) return;
            } else {
                if (fresh.id !== plan.id) return;
                const entry = root.desktopEntry(current.desktopEntry);
                if (!entry || entry.id !== plan.id) return;
                if (root.networkLinks) {
                    root.networkLinks.launch(entry.id + ".desktop", function(reply) {
                        if (!reply.ok) {
                            root.reportAppRouteProblem(reply.reason);
                            return;
                        }
                        if (reply.standard && entry) entry.execute();
                        const state = root.state;
                        const latest = (state.history || []).find(r => r.key === key) || (state.popups || []).find(r => r.key === key);
                        if (latest && latest.receivedAt === received && latest.wireId === record.wireId) root.dismiss(key);
                    });
                    return;
                }
                entry.execute();
            }
            root.dismiss(key);
        };
        // Popup cards do not take focus. From the drawer, let its grab go before the app acts.
        if (manager) manager.afterHostHidden(hostKey, run);
        else run();
        return true;
    }
    function dismiss(key) { if (controller) controller.dismiss(key); }
    // Off the screen, still in the center.
    function clearGroup(groupKey) { if (controller) controller.clearGroup(groupKey); }
    function clearAll() { if (controller) controller.clearAll(); }
    function invoke(key, actionKey) { return controller ? controller.invoke(key, actionKey) : false; }
    function reply(key, text) { return controller ? controller.reply(key, text) : false; }
    // Popups never take keyboard focus, so a popup's reply opens the center, which consumes this request.
    property string replyRequest: ""
    // The automatic summary opens the inbox on its own output, even in a short right drawer.
    property string inboxRequest: ""
    property Timer inboxRequestExpiry: Timer { interval: 3000; onTriggered: root.inboxRequest = "" }
    function requestInbox(outputId) {
        if (!outputId) return;
        inboxRequest = outputId;
        inboxRequestExpiry.restart();
    }
    function takeInboxRequest(outputId) {
        if (!outputId || inboxRequest !== outputId) return false;
        inboxRequest = "";
        inboxRequestExpiry.stop();
        return true;
    }
    function requestReply(key) { replyRequest = String(key || ""); }
    function takeReplyRequest(key) {
        if (!key || replyRequest !== key) return false;
        replyRequest = "";
        return true;
    }
    function setDnd(enabled) {
        if (modeDnd !== 'leave') { manualDndRequested(enabled); return; }
        if (controller) controller.setDnd(enabled);
    }
    readonly property bool savedDnd: {
        const revision = localRevision;
        return revision >= 0 && controller ? controller.savedSwitch() : false;
    }
    property string modeDnd: 'leave'
    property bool modeDndPending: false
    signal manualDndRequested(bool enabled)
    function applyModeDnd(value) {
        modeDndPending = false;
        modeDnd = value.policy;
        if (!controller) return;
        controller.setSavedDndPaused(value.policy === 'off');
        controller.setDnd(value.saved);
    }
    // Modes must wait for a manual switch edit to reach the archive before committing its
    // journal. Use the same writer and queue; never race a notification-history save.
    function persistModeDnd(enabled) {
        if (saving || preview || safeMode || !restoreComplete || config.documentStates.notifications?.kind !== 'ready') return '';
        saveDebounce.stop();
        modeDndPending = true;
        saveQueued = true;
        saveArchive(enabled);
        return expectedSaveId;
    }
    function reportModeProblem(message) {
        if (!nativeEnabled || !controller || !message) return;
        controller.notify({ app: 'Pentad', title: words('Modes'), body: message,
            rule: 'through', actions: [], hints: {}, expireTimeout: -1 });
    }
    function reportAppRouteProblem(reason, profileLaunch) {
        if (!nativeEnabled || !controller) return;
        let body;
        if (reason === 'tailscale-profile') body = words('Check the isolated Tailscale profile and its launch permission.');
        else if (reason === 'tailscale-exit-node') body = words('The configured Tailscale exit node is unavailable.');
        else if (profileLaunch) body = LaunchProfiles.reasonText(reason, source => words(source));
        else return;
        controller.notify({ app: 'Pentad', title: words('Could not launch the app'), body: body,
            rule: 'through', actions: [], hints: {}, expireTimeout: -1 });
    }
    function setCenterOpen(outputId, open) {
        if (!controller) return;
        controller.setCenterOpen(outputId, open);
        // The center shows who serves notifications; refresh that if this shell is not the owner.
        if (open && state.status !== "available") startOwnerProbe();
    }
    function setCenterPresented(outputId, shown) { if (controller) controller.setCenterPresented(outputId, shown); }
    function setPresented(key, shown) { if (controller) controller.setPresented(key, shown); }
    // The notch sheet showed these important rows; their light goes out.
    function markRead(keys) { if (controller) controller.markRead(keys); }
    // Why a record is important (logic/important.mjs importance), or null.
    function importanceOf(record) { return Important.importance(record, importantSettings); }
    // "Mark as important" on a card: kind 'person' adds the sender, 'app' the app; on an important
    // record it takes the person, app or word that made it so off the list.
    function setImportant(record, important, kind) {
        if (preview || safeMode || !record) return false;
        const current = config.documents.interface || {};
        const next = important ? Important.markImportant(current.importantNotifications, record, kind)
            : Important.unmarkImportant(current.importantNotifications, record, importantSettings);
        return config.save("interface", Object.assign({}, current, { importantNotifications: next })) !== "";
    }
    function setHovered(key, hovered) { if (controller) controller.setHovered(key, hovered); }
    function recoverInvalidStorage() {
        if (config.documentStates.notifications.kind !== "invalid" && config.documentStates.notifications.kind !== "error") return false;
        persistenceDisabled = false;
        localRevision++;
        queueSave();
        return true;
    }
    function queueSave() {
        if (!restoreComplete || persistenceDisabled || preview || safeMode) return;
        saveQueued = true;
        saveDebounce.restart();
    }
    function saveArchive(enabled) {
        const modeWrite = typeof enabled === 'boolean';
        if (!saveQueued || saving || !controller || (!modeWrite && (persistenceDisabled || modeDndPending))) return;
        saveQueued = false; saving = true; saveRevision = localRevision;
        // After a conflict, retry the switch against the reloaded archive. The ordinary
        // history writer stays paused so its older copy cannot replace competing records.
        const archive = persistenceDisabled ? config.documents.notifications : controller.archive();
        const requestId = config.save("notifications", modeWrite ? Object.assign({}, archive, { dnd: enabled }) : archive);
        expectedSaveId = requestId;
    }
    function handleConfigResult(requestId, result) {
        if (requestId !== expectedSaveId) return;
        expectedSaveId = ""; saving = false;
        if (!result.ok) {
            if (result.reason === "invalid" || result.reason === "conflict") persistenceDisabled = true;
            else saveQueued = true;
        }
        if (saveQueued && !persistenceDisabled) saveDebounce.restart();
    }
    function loadArchive() {
        if (preview || safeMode) {
            controller.setStatus("unavailable");
            controller.restore({ schemaVersion: 1, dnd: false, records: [] });
            restoreComplete = true;
            drainPending();
            return;
        }
        const documentState = config.documentStates.notifications;
        if (!documentState || documentState.kind === "loading") return;
        if (documentState.kind === "invalid" || documentState.kind === "error") {
            persistenceDisabled = true;
            controller.setStatus("unavailable");
            restoreComplete = true;
            state = controller.read();
            drainPending();
            // Storage trouble is not an ownership verdict; restore the probed status once the server exists.
            if (serverLoader.item) startOwnerProbe();
            return;
        }
        controller.restore(config.documents.notifications);
        restoreComplete = true;
        state = controller.read();
        drainPending();
    }
    function drainPending() {
        const pending = pendingNotifications;
        pendingNotifications = [];
        pending.forEach(function(notification) { capture(notification); });
    }

    property string expectedSaveId: ""
    property Component timerFactory: Component {
        Timer { required property var callback; repeat: false; onTriggered: { callback(); destroy(); } }
    }
    property Connections configConnections: Connections {
        target: root.config
        function onDocumentChanged(name) { if (name === "notifications" && !root.restoreComplete) root.loadArchive(); }
        function onDocumentStatesChanged() { if (!root.restoreComplete) root.loadArchive(); }
        function onCommandFinished(requestId, result) { root.handleConfigResult(requestId, result); }
    }
    property Timer saveDebounce: Timer { interval: 250; repeat: false; onTriggered: root.saveArchive() }
    property Component ownerProbeWorker: Component {
        Process {
            id: process
            required property int generation
            property bool startedOnce: false
            property bool outputOverflow: false
            property string output: ""
            command: ["busctl", "--user", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus",
                "org.freedesktop.DBus", "GetConnectionUnixProcessID", "s", "org.freedesktop.Notifications"]
            stdout: SplitParser {
                splitMarker: ""
                onRead: function(chunk) { process.captureChunk(chunk); }
            }
            stderr: SplitParser { splitMarker: "" }
            property Timer deadline: Timer {
                interval: 1200
                running: false
                onTriggered: {
                    if (process.running) process.signal(9);
                    root.finishOwnerProbe(process, null);
                }
            }
            onStarted: { startedOnce = true; output = ""; outputOverflow = false; deadline.restart(); }
            onRunningChanged: if (!running && !startedOnce) root.finishOwnerProbe(process, null)
            onExited: function(code, exitStatus) {
                deadline.stop();
                if (code !== 0 || exitStatus !== 0 || outputOverflow) { root.finishOwnerProbe(process, null); return; }
                const match = /^\s*u\s+(\d+)\s*$/.exec(output);
                root.finishOwnerProbe(process, match ? Number(match[1]) : null);
            }
            function captureChunk(chunk) {
                if (output.length + String(chunk).length > 512) {
                    outputOverflow = true;
                    if (running) signal(9);
                    return;
                }
                output += String(chunk);
            }
        }
    }
    function finishOwnerProbe(worker, pid) {
        if (!worker) return;
        const current = ownerProbeProcess === worker && worker.generation === ownerProbeGeneration;
        if (ownerProbeProcess === worker) ownerProbeProcess = null;
        worker.deadline.stop();
        if (current && nativeEnabled && controller)
            controller.setStatus(pid === null ? "unavailable" : pid === Quickshell.processId ? "available" : "another-server");
        worker.destroy();
    }
    function startOwnerProbe() {
        if (!nativeEnabled || ownerProbeProcess || !controller) return;
        const worker = ownerProbeWorker.createObject(root, { generation: ++ownerProbeGeneration });
        if (!worker) { controller.setStatus("unavailable"); return; }
        ownerProbeProcess = worker;
        worker.running = true;
    }
    // Probed once when the server loads, then only while this shell does not own the name. Once it does,
    // nothing can take it: the native server registers without allowing replacement. Until then the name
    // can change hands with no native signal (the other daemon exits, the native server may take over), so
    // the slow re-check keeps the status honest; a delivered notification also proves ownership at once.
    property Timer ownerProbeTimer: Timer {
        interval: 60000
        repeat: true
        running: root.nativeEnabled && root.state.status !== "available"
        onTriggered: root.startOwnerProbe()
    }
    property Loader serverLoader: Loader {
        active: root.nativeEnabled
        sourceComponent: Component {
            NotificationServer {
                actionsSupported: true
                inlineReplySupported: true
                imageSupported: true
                bodyMarkupSupported: false
                bodyImagesSupported: false
                onNotification: function(notification) {
                    notification.tracked = true;
                    root.capture(notification);
                }
            }
        }
        onLoaded: Qt.callLater(function() { root.startOwnerProbe(); });
    }
    property Instantiator nativeWatches: Instantiator {
        model: root.serverLoader.item ? root.serverLoader.item.trackedNotifications : null
        delegate: Connections {
            required property var modelData
            target: modelData
            function onSummaryChanged() { root.refreshNative(modelData); }
            function onBodyChanged() { root.refreshNative(modelData); }
            function onAppNameChanged() { root.refreshNative(modelData); }
            function onAppIconChanged() { root.refreshNative(modelData); }
            function onUrgencyChanged() { root.refreshNative(modelData); }
            function onActionsChanged() { root.refreshNative(modelData); }
            function onHintsChanged() { root.refreshNative(modelData); }
            function onExpireTimeoutChanged() { root.refreshNative(modelData); }
            function onResidentChanged() { root.refreshNative(modelData); }
            function onTransientChanged() { root.refreshNative(modelData); }
            function onDesktopEntryChanged() { root.refreshNative(modelData); }
            function onImageChanged() { root.refreshNative(modelData); }
            function onHasInlineReplyChanged() { root.refreshNative(modelData); }
            function onInlineReplyPlaceholderChanged() { root.refreshNative(modelData); }
            function onClosed(reason) { root.nativeClosed(modelData, reason); }
        }
    }
    property var scheduler: ({ wallNow: function() { return root.wallNow(); },
        monotonicNow: function() { return root.monotonicElapsed; },
        schedule: function(delay, callback) { return root.schedule(delay, callback); } })
    property var effects: ({ changed: function(next) { root.setState(next); },
        closed: function(id, reason) { if (!root.closeLocal(id)) root.closeNative(id, reason); },
        action: function(id, key) { if (!root.invokeLocal(id, key)) root.invokeNative(id, key); },
        reply: function(id, text) { root.replyNative(id, text); },
        summary: function(held) { root.showHeldSummary(held); } })
    function words(source, args) { return i18n ? i18n.text(source, args) : Words.translate(null, source, args); }
    // The card after automatic Do not disturb (logic/notifications.mjs heldSummary): why it was on,
    // how many notifications it kept back. Sender names and contents stay in the inbox.
    function showHeldSummary(held) {
        if (!controller || !held || !(held.count > 0)) return;
        const titles = { "game": "While you played", "fullscreen": "While you were in full screen",
            "screen-share": "While you shared your screen", "focus-session": "While you focused" };
        controller.showSummary({ app: "Pentad",
            title: words(titles[held.reason] || "While Do not disturb was on"),
            summaryCount: held.count });
    }
    // Important notifications (logic/important.mjs): unread ones from listed people, apps and words,
    // calls and critical ones, as rows for the notch sheet and the light at the notch's end.
    readonly property var importantSettings: Important.importantSettings(config.documents.interface)
    readonly property var importantQueue: Important.importantQueue(state.history || [], importantSettings)
    readonly property var importantLight: Important.lightAllowed(importantSettings, state.dnd === true || state.focus === true)
        ? Important.importantLight(importantQueue) : Important.importantLight([])
    // While the screen is shared, important rows and the light carry no names, text or colours.
    readonly property bool importantHidden: !!hyprland && hyprland.screencasting === true && importantSettings.hideWhileSharing
    readonly property var importantRows: Important.sheetRowsFor(importantQueue, { sharing: importantHidden, settings: importantSettings })
    // Per-app rules and automatic Do not disturb (logic/notification-focus.mjs).
    readonly property var rules: config.documents.interface.notificationRules || ({})
    readonly property var focusSettings: Focus.focusSettings(config.documents.interface)
    // Calls ring through automatic Do not disturb (Settings → Games → Let calls through).
    readonly property bool callsThrough: config.documents.interface.gameCallsThrough !== false
    // True while a focus session runs (services.focusSessions); Services.qml binds it.
    property bool focusSession: false
    // True while game mode holds popups for a game that has the screen (services.gameMode).
    property bool gameMode: false
    // Minutes since local midnight, refreshed at each edge of the schedule.
    property int clockMinutes: root.minutesNow()
    // The reason the user switched automatic Do not disturb off for; see Focus.focusState.
    property string snoozed: ""
    readonly property var focus: Focus.focusState({ settings: focusSettings, minutes: clockMinutes,
        fullscreen: !!hyprland && hyprland.activeFullscreen === true,
        screenShare: !!hyprland && hyprland.screencasting === true, session: focusSession, game: gameMode, mode: modeDnd === 'on', snoozed: snoozed })
    onFocusChanged: {
        const kept = Focus.keepSnooze(root.snoozed, root.focus.reasons);
        if (kept !== root.snoozed) root.snoozed = kept;
        if (controller) controller.setFocus(root.focus.active, root.focus.reason);
    }
    onFocusSettingsChanged: {
        root.armScheduleClock();
        if (controller) { controller.setSummary(focusSettings.summary); controller.setDndMode(focusSettings.dndMode); }
    }
    function minutesNow() {
        const now = new Date();
        return now.getHours() * 60 + now.getMinutes();
    }
    function armScheduleClock() {
        root.clockMinutes = root.minutesNow();
        const delay = root.focusSettings.schedule
            ? Focus.nextScheduleChange(new Date(), root.focusSettings.from, root.focusSettings.to) : null;
        scheduleClock.stop();
        if (delay !== null) {
            scheduleClock.interval = Math.max(1000, delay + 500);
            scheduleClock.start();
        }
    }
    property Timer scheduleClock: Timer {
        repeat: false
        onTriggered: root.armScheduleClock()
    }
    // What the Do not disturb switches in the bar and the control center show and do: on while
    // either the switch or the automatic mode holds; switching off also pauses the automatic mode
    // until its reason ends.
    readonly property bool quiet: state.dnd === true || state.focus === true
    function toggleDnd(enabled) {
        if (!controller) return;
        if (!enabled && state.focus === true && modeDnd !== 'on') root.snoozed = root.focus.reason;
        if (modeDnd !== 'leave') { manualDndRequested(enabled); return; }
        controller.setDnd(enabled);
    }
    readonly property var popupPolicy: Policy.popupPolicy(config.documents.interface)
    onPopupPolicyChanged: if (controller) controller.setPopupPolicy(popupPolicy)
    // The card look; cards read it live, so a change in Settings restyles open popups and the center.
    readonly property string cardStyle: popupPolicy.style
    Component.onCompleted: {
        controller = Policy.createNotificationController(Quickshell.processId.toString(), scheduler, effects);
        controller.setPopupPolicy(popupPolicy);
        controller.setSummary(focusSettings.summary);
        controller.setDndMode(focusSettings.dndMode);
        controller.setFocus(focus.active, focus.reason);
        armScheduleClock();
        if (!restoreComplete) loadArchive();
    }
    property FrameAnimation monotonicClock: FrameAnimation {
        running: root.nativeEnabled && root.state.popups.length > 0
        onTriggered: root.monotonicElapsed += Math.max(0, Math.round(frameTime * 1000))
    }
    Component.onDestruction: if (controller) controller.dispose()
}
