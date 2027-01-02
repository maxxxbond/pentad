import QtQuick
import QtQml
import Quickshell
import "../logic/overview.mjs" as Overview
import "../logic/overview-layout.mjs" as OverviewLayout
import "../logic/hyprland-preview.mjs" as HyprlandPreview
import "../logic/notification-focus.mjs" as NotificationFocus
import "../logic/app-menu.mjs" as AppMenuLogic
import "../logic/screencast.mjs" as ScreencastLogic

QtObject {
    id: root
    required property bool preview
    property bool safeMode: false
    // The compositor this session runs on (services/Compositor.qml). On Hyprland it hands out
    // Quickshell's own objects; elsewhere the same shape built from that compositor's IPC.
    required property var compositor
    // Not Hyprland: commands go through the compositor's own calls instead of a dispatch string.
    readonly property bool foreign: compositor.kind !== 'hyprland'
    property int serial: 0
    property var identityTracker: Overview.createOverviewIdentityTracker(128)
    // Set by the owner of live overview consumers (window navigation) while they need change
    // notifications. Without demand the overview model is only built when someone asks for it.
    property bool overviewDemanded: false
    // The last overview snapshot published while demanded. Imperative readers call
    // currentOverviewSnapshot() instead, which is fresh whether or not anything is demanded.
    property var nativeOverviewState: unavailableOverviewSnapshot()
    // Plain JS bookkeeping: mutating its fields never notifies, so the accessors below can run
    // inside a caller's binding without writing a property that binding depends on.
    property var overviewCache: ({ dirty: true, state: null, revision: 0, publishQueued: false,
        identityQueued: false, identities: { byAddress: ({}), mru: [] }, lastActiveInstanceId: '' })
    property var pendingCommands: []
    property int bootstrapRefreshAttempts: 0
    property int settleRefreshesLeft: 0
    property var settleSignature: null
    property var placementRun: null
    signal commandFinished(string requestId, var result)

    property Connections nativeConnections: Connections {
        target: root.compositor
        // Bursts are coalesced: identities and the overview model are rebuilt at most once per
        // event-loop turn, and title-only events never resync identities.
        function onRawEvent(event) {
            var name = event ? event.name : '';
            root.noteFocusEvent(name, event ? String(event.data || '') : '');
            if (Overview.nativeIdentityEvent(name)) root.scheduleIdentityRefresh();
            // The keyboard layout is independent of the window/desktop snapshot.
            if (name !== 'activelayout') root.invalidateOverview();
            if (Overview.nativeGeometryEvent(name)) root.refreshNavigationCatalog();
            else root.scheduleNativeRefresh();
        }
        function onActiveToplevelChanged() { root.scheduleIdentityRefresh(); }
    }
    property Connections modelConnections: Connections {
        target: root.compositor.toplevels
        function onValuesChanged() { root.scheduleIdentityRefresh(); }
    }
    property Connections workspaceConnections: Connections {
        target: root.compositor.workspaces
        function onValuesChanged() { root.scheduleIdentityRefresh(); }
    }
    property Connections monitorConnections: Connections {
        target: root.compositor.monitors
        function onValuesChanged() { root.scheduleIdentityRefresh(); }
    }

    // Whether the focused workspace shows a fullscreen window, and whether the screen or a window
    // is being shared. Automatic Do not disturb (services.notificationFocus) follows both.
    property bool activeFullscreen: false
    // A share only: the shell's own window previews start short capture sessions that Hyprland
    // reports as screencasts too, and they must not light "Sharing screen" (logic/screencast.mjs).
    property bool screencasting: false
    property var screencastState: null
    property Timer screencastSettle: Timer {
        onTriggered: root.updateScreencasting()
    }
    function updateScreencasting() {
        const now = Date.now();
        screencasting = ScreencastLogic.screencastSharing(screencastState, now)
            || (root.foreign && root.compositor.screencasting);
        const wait = ScreencastLogic.screencastSettleIn(screencastState, now);
        if (wait >= 0) {
            screencastSettle.interval = wait + 20;
            screencastSettle.restart();
        } else screencastSettle.stop();
    }
    property Connections focusedWorkspaceConnections: Connections {
        target: root.preview || root.foreign ? null : root.compositor.focusedWorkspace
        ignoreUnknownSignals: true
        function onHasFullscreenChanged() { root.readActiveFullscreen(); }
    }
    property Connections foreignScreencast: Connections {
        target: root.foreign && !root.preview ? root.compositor : null
        function onScreencastingChanged() { root.updateScreencasting(); }
    }
    property Connections focusedWorkspaceChange: Connections {
        target: root.preview ? null : root.compositor
        function onFocusedWorkspaceChanged() { root.readActiveFullscreen(); }
    }

    // The outputs whose shown workspace has a window covering the screen, on any monitor, focused or
    // not. Surfaces that would sit over such a window unmap there, so Hyprland can hand the window's
    // buffers straight to the display (direct scanout) and let a game tear.
    property var fullscreenOutputs: []

    // Hyprland sets the workspace flag and the "fullscreen" event for a maximised window as well. Only a
    // window that covers the screen counts here, and that is in the window's own state, which is read
    // again from Hyprland first: without a fullscreen window the answer is known at once, otherwise it
    // follows a moment later.
    function readActiveFullscreen() {
        if (preview) return;
        if (!anyShownFullscreen()) {
            fullscreenRead.stop();
            activeFullscreen = false;
            if (fullscreenOutputs.length) fullscreenOutputs = [];
            return;
        }
        compositor.refreshToplevels();
        fullscreenRead.restart();
    }
    function anyShownFullscreen() {
        const focused = compositor.focusedWorkspace;
        if (!focused || focused.hasFullscreen !== false) return true;
        const monitors = compositor.monitors.values;
        for (let i = 0; i < monitors.length; i++) {
            const shown = monitors[i] ? monitors[i].activeWorkspace : null;
            if (shown && shown.hasFullscreen !== false) return true;
        }
        return false;
    }
    function resolveFullscreenOutputs() {
        const monitors = [];
        const monitorValues = compositor.monitors.values;
        for (let i = 0; i < monitorValues.length; i++) {
            if (monitorValues[i]) monitors.push({ name: monitorValues[i].name, workspace: monitorValues[i].activeWorkspace });
        }
        const windows = [];
        const toplevels = compositor.toplevels.values;
        for (let j = 0; j < toplevels.length; j++) {
            if (toplevels[j]) windows.push({ workspace: toplevels[j].workspace, details: toplevels[j].lastIpcObject });
        }
        const names = NotificationFocus.fullscreenOutputs(monitors, windows);
        if (JSON.stringify(names) !== JSON.stringify(fullscreenOutputs)) fullscreenOutputs = names;
    }
    function resolveActiveFullscreen() {
        resolveFullscreenOutputs();
        var workspace = compositor.focusedWorkspace;
        if (workspace && workspace.hasFullscreen === false) { activeFullscreen = false; return; }
        if (!workspace) {
            var active = compositor.activeToplevel;
            activeFullscreen = !!active && NotificationFocus.coversScreen(active.lastIpcObject);
            return;
        }
        var toplevels = compositor.toplevels.values;
        var found = false;
        for (var i = 0; i < toplevels.length && !found; i++)
            found = !!toplevels[i] && toplevels[i].workspace === workspace
                && NotificationFocus.coversScreen(toplevels[i].lastIpcObject);
        activeFullscreen = found;
    }
    property Timer fullscreenRead: Timer {
        interval: 200
        onTriggered: root.resolveActiveFullscreen()
    }

    // Hyprland reports "fullscreen>>1|0" for the focused window and "screencast(v2)>>STATE,TYPE[,NAME]".
    function noteFocusEvent(name, data) {
        if (name === 'screencast' || name === 'screencastv2') {
            screencastState = ScreencastLogic.screencastEvent(screencastState, name, data, Date.now());
            updateScreencasting();
        } else if (name === 'fullscreen' || name === 'workspacev2' || name === 'focusedmonv2' || name === 'closewindow'
            || name === 'movewindowv2' || name === 'workspace' || name === 'openwindow' || name === 'state')
            Qt.callLater(root.readActiveFullscreen);
    }

    readonly property var state: preview ? ({ kind: 'ready', value: previewState })
        : (snapshot.outputs.length ? ({ kind: 'ready', value: snapshot })
            : ({ kind: 'unavailable', reason: 'disconnected' }))
    readonly property var previewState: previewStateForScreens(Quickshell.screens)
    readonly property var overviewSnapshot: preview
        ? ({ kind: 'ready', value: previewOverviewSnapshot }) : nativeOverviewState
    readonly property var previewOverviewSnapshot: previewOverviewForScreens(Quickshell.screens)
    readonly property var snapshot: preview ? previewState : nativeDesktopSnapshot()
    onSnapshotChanged: invalidateOverview()
    onOverviewDemandedChanged: if (overviewDemanded) queueOverviewPublish()

    property Timer confirmationTimer: Timer {
        interval: 16
        repeat: true
        running: root.pendingCommands.length > 0
        onTriggered: root.confirmPendingCommands()
    }

    property Timer bootstrapRefreshTimer: Timer {
        interval: 300
        repeat: true
        running: false
        onTriggered: {
            if (root.bootstrapRefreshAttempts >= 2) {
                stop();
                return;
            }
            root.bootstrapRefreshAttempts++;
            root.refreshNavigationCatalog();
            if (root.bootstrapRefreshAttempts >= 2) stop();
        }
    }
    // A move or retile is reported before Hyprland finishes placing the windows, so one
    // refresh can read the old geometry. A short settle burst re-reads it until two consecutive
    // reads agree, with at most three extra rounds.
    property Timer settleRefreshTimer: Timer {
        interval: 240
        repeat: true
        running: false
        onTriggered: root.settleRefreshTick()
    }
    // Each dispatch travels on its own socket, so ordered steps wait for the previous one to land.
    property Timer placementTimer: Timer {
        interval: 16
        repeat: true
        running: root.placementRun !== null
        onTriggered: root.advancePlacement()
    }
    property Timer nativeRefreshTimer: Timer {
        interval: 80
        repeat: false
        running: false
        onTriggered: {
            if (!root.preview) root.refreshNativeCatalogNow();
        }
    }

    Component.onCompleted: {
        refreshNativeIdentities();
        if (!preview) bootstrapRefreshTimer.start();
        readActiveFullscreen();
    }

    function nativeSequence(value) {
        return Overview.nativeSequenceToArray(value);
    }

    function scheduleNativeRefresh() {
        if (!preview && !nativeRefreshTimer.running && nativeToplevelMetadataIncomplete())
            nativeRefreshTimer.restart();
    }

    function refreshNavigationCatalog() {
        if (preview) return false;
        nativeRefreshTimer.restart();
        settleRefreshesLeft = 3;
        settleSignature = null;
        settleRefreshTimer.restart();
        return true;
    }

    function settleRefreshTick() {
        if (preview || settleRefreshesLeft <= 0) {
            settleRefreshTimer.stop();
            return;
        }
        var signature = Overview.nativeLayoutSignature(nativeClientRows().rows, nativeOutputs());
        if (signature === settleSignature) {
            settleRefreshesLeft = 0;
            settleRefreshTimer.stop();
            return;
        }
        settleSignature = signature;
        settleRefreshesLeft--;
        refreshNativeCatalogNow();
        if (settleRefreshesLeft <= 0) settleRefreshTimer.stop();
    }

    function refreshNativeCatalogNow() {
        if (preview) return;
        compositor.refreshMonitors();
        compositor.refreshWorkspaces();
        compositor.refreshToplevels();
    }

    function nativeToplevelMetadataIncomplete() {
        var values = compositor.toplevels.values;
        if (!values.length) return true;
        for (var i = 0; i < values.length; i++) {
            var details = values[i] ? values[i].lastIpcObject || ({ }) : ({ });
            var at = nativeSequence(details.at);
            var size = nativeSequence(details.size);
            if (at.length !== 2 || size.length !== 2) return true;
        }
        return false;
    }

    function canonicalAddress(value) {
        var address = String(value === undefined || value === null ? '' : value).trim().toLowerCase();
        if (address.indexOf('0x') === 0) address = address.slice(2);
        if (!/^[\da-f]{1,16}$/.test(address)) return '';
        return '0x' + address;
    }

    function numberOr(value, fallback) {
        return HyprlandPreview.numberOr(value, fallback);
    }

    function previewStateForScreens(screens) {
        return HyprlandPreview.previewStateForScreens(screens);
    }

    function previewOverviewForScreens(screens) {
        return HyprlandPreview.previewOverviewForScreens(screens);
    }

    function nativeOutputs() {
        var outputs = [];
        var monitors = compositor.monitors.values;
        for (var i = 0; i < monitors.length; i++) {
            var monitor = monitors[i];
            if (!monitor) continue;
            var scale = Number(monitor.scale);
            if (!(scale > 0) || !Number.isFinite(scale)) scale = 1;
            var details = monitor.lastIpcObject || ({ });
            var transform = numberOr(details.transform, 0);
            var reservedRaw = nativeSequence(details.reserved);
            var reserved = [];
            for (var side = 0; side < 4; side++)
                reserved.push(numberOr(reservedRaw[side], 0));
            var width = Number(monitor.width) / scale;
            var height = Number(monitor.height) / scale;
            if (transform % 2 !== 0) {
                var swap = width; width = height; height = swap;
            }
            outputs.push({ id: String(monitor.id), name: String(monitor.name || ''),
                x: numberOr(monitor.x, 0), y: numberOr(monitor.y, 0),
                width: Number.isFinite(width) && width > 0 ? width : 0,
                height: Number.isFinite(height) && height > 0 ? height : 0,
                scale: scale, transform: transform, reserved: reserved,
                activeWorkspaceId: monitor.activeWorkspace
                    ? workspaceIdForNative(monitor.activeWorkspace) : '' });
        }
        return outputs;
    }

    function workspaceIdForNative(workspace) {
        if (!workspace) return '';
        var name = String(workspace.name || '');
        return Number(workspace.id) < 0 || name.indexOf('special:') === 0 ? name : String(workspace.id);
    }

    function nativeWorkspaces(outputs) {
        var workspaces = [];
        var values = compositor.workspaces.values;
        for (var i = 0; i < values.length; i++) {
            var workspace = values[i];
            if (!workspace) continue;
            var id = workspaceIdForNative(workspace);
            var monitor = workspace.monitor ? String(workspace.monitor.name || '') : '';
            var apps = [];
            var windowValues = workspace.toplevels.values;
            for (var k = 0; k < windowValues.length; k++) {
                var window = windowValues[k];
                if (!window) continue;
                var details = window.lastIpcObject || ({ });
                var appClass = String(details.class || details.initialClass || '');
                var size = nativeSequence(details.size);
                apps.push({ appId: String(details.appId || appClass), appClass: appClass,
                    width: numberOr(size[0], 0), height: numberOr(size[1], 0),
                    pinned: details.pinned === true });
            }
            workspaces.push({ id: id, name: String(workspace.name || id), monitor: monitor,
                special: String(workspace.name || '').indexOf('special:') === 0,
                active: !!workspace.active, occupied: apps.some(function(app) { return !app.pinned; }),
                apps: apps });
        }
        return workspaces;
    }

    function nativeDesktopSnapshot() {
        var outputs = nativeOutputs();
        var workspaces = nativeWorkspaces(outputs);
        return { workspaces: workspaces, outputs: outputs,
            dynamicWorkspaces: !!(root.compositor.capabilities && root.compositor.capabilities.dynamicWorkspaces),
            focusedOutputId: compositor.focusedMonitor ? String(compositor.focusedMonitor.id) : '',
            activeTitle: compositor.activeToplevel ? String(compositor.activeToplevel.title || '') : '',
            activeClass: compositor.activeToplevel
                ? String((compositor.activeToplevel.lastIpcObject || ({ })).class || '') : '' };
    }

    function nativeClientRows(identitiesOnly) {
        var rows = [];
        var objects = [];
        var addresses = [];
        var toplevels = compositor.toplevels.values;
        for (var i = 0; i < toplevels.length; i++) {
            var toplevel = toplevels[i];
            if (!toplevel) continue;
            var address = canonicalAddress(toplevel.address);
            if (!address) continue;
            var details = identitiesOnly ? null : toplevel.lastIpcObject || ({ });
            var workspace = toplevel.workspace;
            if (!workspace) continue;
            objects.push(toplevel);
            addresses.push(address);
            if (identitiesOnly) continue;
            var workspaceId = workspaceIdForNative(workspace);
            rows.push({ address: address, workspace: { id: workspaceId },
                monitor: toplevel.monitor ? String(toplevel.monitor.name || '') : '',
                appId: details.appId || '', class: details.class || '', initialClass: details.initialClass || '',
                title: String(toplevel.title || details.title || ''),
                at: nativeSequence(details.at), size: nativeSequence(details.size),
                mapped: details.mapped, hidden: details.hidden, pinned: details.pinned,
                floating: details.floating, fullscreen: details.fullscreen,
                fullscreenClient: details.fullscreenClient,
                grouped: details.grouped !== undefined && details.grouped !== null
                    ? nativeSequence(details.grouped) : undefined,
                group: nativeSequence(details.group),
                focusHistoryID: typeof details.focusHistoryID === 'number' ? details.focusHistoryID : -1 });
        }
        return { rows: rows, objects: objects, addresses: addresses };
    }

    function buildNativeOverviewSnapshot(nativeData, revision) {
        var desktop = snapshot;
        var identityState = overviewCache.identities;
        var clients = Overview.normalizeOverviewClients(nativeData.rows, desktop.outputs);
        for (var j = 0; j < clients.length; j++)
            clients[j].instanceId = identityState.byAddress[clients[j].address] || '';
        var active = compositor.activeToplevel;
        var activeAddress = active ? canonicalAddress(active.address) : null;
        return { revision: revision, desktop: desktop, clients: clients,
            activeAddress: activeAddress, mru: identityState.mru.slice() };
    }

    function invalidateOverview() {
        if (preview) return;
        overviewCache.dirty = true;
        if (overviewDemanded) queueOverviewPublish();
    }

    function queueOverviewPublish() {
        if (preview || overviewCache.publishQueued) return;
        overviewCache.publishQueued = true;
        Qt.callLater(root.flushOverviewPublish);
    }

    function flushOverviewPublish() {
        overviewCache.publishQueued = false;
        if (!overviewDemanded) return;
        var next = currentOverviewSnapshot();
        if (next !== nativeOverviewState) nativeOverviewState = next;
    }

    function identitiesCover(addresses) {
        var known = overviewCache.identities.byAddress;
        for (var i = 0; i < addresses.length; i++)
            if (!known[addresses[i]]) return false;
        return true;
    }

    // Readiness for desktop actions is stricter than for painting the last known desktop.
    function activationSnapshot() {
        return preview || safeMode || compositor.activationReady === false ? unavailableOverviewSnapshot() : currentOverviewSnapshot();
    }

    // The overview model on demand, rebuilt only when something changed since the last build.
    function currentOverviewSnapshot() {
        if (preview) return overviewSnapshot;
        var cache = overviewCache;
        // A valuesChanged signal can precede both rawEvent and the deferred identity sync.
        // Never let an imperative click resolve a reused address from the previous snapshot.
        if (!cache.dirty && !cache.identityQueued && cache.state) return cache.state;
        var nativeData = nativeClientRows();
        if (cache.identityQueued || !identitiesCover(nativeData.addresses)) refreshNativeIdentities(nativeData);
        cache.dirty = false;
        cache.revision++;
        cache.state = snapshot.outputs.length
            ? ({ kind: 'ready', value: buildNativeOverviewSnapshot(nativeData, cache.revision) })
            : unavailableOverviewSnapshot();
        return cache.state;
    }

    function scheduleIdentityRefresh() {
        if (overviewCache.identityQueued) return;
        overviewCache.identityQueued = true;
        Qt.callLater(root.flushIdentityRefresh);
    }

    function flushIdentityRefresh() {
        if (overviewCache.identityQueued) refreshNativeIdentities();
    }

    function refreshNativeIdentities(nativeRows) {
        var cache = overviewCache;
        cache.identityQueued = false;
        // Identity refreshes have no use for row geometry, titles or grouping metadata.
        var nativeData = nativeRows || nativeClientRows(true);
        if (!compositor.monitors.values.length) {
            identityTracker.clear();
            cache.lastActiveInstanceId = '';
            cache.identities = ({ byAddress: ({}), mru: [] });
            invalidateOverview();
            return;
        }
        var tracked = identityTracker.sync(nativeData.objects, nativeData.addresses);
        var activeAddress = compositor.activeToplevel
            ? canonicalAddress(compositor.activeToplevel.address) : '';
        var activeInstanceId = '';
        for (var i = 0; i < nativeData.addresses.length; i++) {
            if (nativeData.addresses[i] === activeAddress) {
                activeInstanceId = tracked.instanceIds[i];
                break;
            }
        }
        if (activeInstanceId && activeInstanceId !== cache.lastActiveInstanceId) {
            identityTracker.activate(activeAddress);
            cache.lastActiveInstanceId = activeInstanceId;
            tracked = identityTracker.sync(nativeData.objects, nativeData.addresses);
        } else if (!activeInstanceId) {
            cache.lastActiveInstanceId = '';
        }
        var byAddress = ({ });
        for (var j = 0; j < nativeData.addresses.length; j++)
            byAddress[nativeData.addresses[j]] = tracked.instanceIds[j];
        cache.identities = ({ byAddress: byAddress, mru: tracked.mru.slice() });
        invalidateOverview();
    }

    function unavailableOverviewSnapshot() {
        return { kind: 'unavailable', reason: 'disconnected' };
    }

    function findClient(ref, currentSnapshot) {
        if (!ref || typeof ref !== 'object') return null;
        var address = canonicalAddress(ref.address);
        if (!address || typeof ref.instanceId !== 'string' || !ref.instanceId) return null;
        var clients = currentSnapshot && Array.isArray(currentSnapshot.clients) ? currentSnapshot.clients : [];
        for (var i = 0; i < clients.length; i++) {
            if (clients[i].address === address && clients[i].instanceId === ref.instanceId) return clients[i];
        }
        return null;
    }

    function workspaceSelector(workspace) {
        if (!workspace) return null;
        var id = String(workspace.id);
        var name = String(workspace.name || id);
        if (workspace.special) {
            var specialName = name.replace(/^special:/, '');
            return specialName && !/[\0\r\n,]/.test(specialName) ? 'special:' + specialName : null;
        }
        if (/^[1-9]\d{0,9}$/.test(id) && Number(id) <= 2147483647) return id;
        var trimmed = name.trim();
        return trimmed && !/[\0\r\n,]/.test(trimmed) ? 'name:' + trimmed : null;
    }

    function newRequestId(prefix) { return prefix + '-' + (++serial); }
    function finish(requestId, result) {
        Qt.callLater(function() { root.commandFinished(requestId, result); });
    }

    function completePending(requestId, result) {
        var found = false;
        var remaining = [];
        for (var i = 0; i < pendingCommands.length; i++) {
            if (pendingCommands[i].requestId === requestId) found = true;
            else remaining.push(pendingCommands[i]);
        }
        if (!found) return;
        pendingCommands = remaining;
        finish(requestId, result);
    }

    function confirmPendingCommands() {
        var now = Date.now();
        var current = currentOverviewSnapshot();
        for (var i = pendingCommands.length - 1; i >= 0; i--) {
            var pending = pendingCommands[i];
            if (current.kind !== 'ready' && current.reason === 'disconnected') {
                completePending(pending.requestId, { ok: false, reason: 'unavailable' });
                continue;
            }
            var focusedWorkspaceId = compositor.focusedWorkspace
                ? workspaceIdForNative(compositor.focusedWorkspace) : '';
            var result = Overview.confirmOverviewCommand(pending,
                current.kind === 'ready' ? current.value : null, focusedWorkspaceId, now);
            if (result) completePending(pending.requestId, result);
        }
    }

    function addPending(requestId, kind, data) {
        pendingCommands = pendingCommands.concat([Object.assign({ requestId: requestId, kind: kind,
            deadline: Date.now() + 1000 }, data)]);
    }

    function dispatch(luaCommand, legacyCommand) {
        compositor.dispatch(compositor.usingLua ? luaCommand : legacyCommand);
    }

    function focusWindow(ref, forceDispatch) {
        var requestId = newRequestId('focus');
        dispatchExactFocus(requestId, ref, forceDispatch);
        return requestId;
    }
    // Click handoffs care whether a command was *accepted*, not whether a request ID was
    // created for its eventual failure. Neither form retries a denied focus or changes workspace.
    function activateWindow(ref) {
        return dispatchExactFocus(newRequestId('focus'), ref, false);
    }
    function dispatchExactFocus(requestId, ref, forceDispatch) {
        if (preview) { finish(requestId, { ok: false, reason: 'preview' }); return false; }
        if (safeMode) { finish(requestId, { ok: false, reason: 'safe-mode' }); return false; }
        if (root.foreign && compositor.activationReady === false) { finish(requestId, { ok: false, reason: 'unavailable' }); return false; }
        var current = currentOverviewSnapshot();
        if (current.kind !== 'ready') { finish(requestId, { ok: false, reason: 'unavailable' }); return false; }
        var client = findClient(ref, current.value);
        if (!client) { finish(requestId, { ok: false, reason: 'device-removed' }); return false; }
        if (current.value.activeAddress === client.address && !forceDispatch) {
            finish(requestId, { ok: true }); return true;
        }
        var selector = 'address:' + client.address;
        try {
            if (root.foreign) {
                if (!compositor.focusWindow(client.address)) { finish(requestId, { ok: false, reason: 'unavailable' }); return false; }
            } else dispatch('hl.dsp.focus({ window = ' + JSON.stringify(selector) + ' })',
                'focuswindow ' + selector);
            addPending(requestId, 'focus', { address: client.address,
                ref: { address: client.address, instanceId: client.instanceId } });
            return true;
        } catch (error) {
            finish(requestId, { ok: false, reason: 'unavailable', detail: String(error) });
        }
        return false;
    }

    // The focused client as { address, class }, or null; read before an overlay takes the keyboard.
    function activeWindow() {
        var active = compositor.activeToplevel;
        var address = active ? canonicalAddress(active.address) : '';
        return address ? { address: address, class: String((active.lastIpcObject || ({ })).class || '') } : null;
    }

    // Presses a shortcut in one client, e.g. sendShortcut('CTRL', 'code:55', '0x1a2b') pastes there.
    function sendShortcut(mods, key, address) {
        var target = canonicalAddress(address);
        if (preview || safeMode || root.foreign || !target || !/^[A-Z ]*$/.test(mods) || !/^code:\d{1,3}$/.test(key)) return false;
        dispatch('hl.dsp.send_shortcut({ mods = ' + JSON.stringify(mods) + ', key = ' + JSON.stringify(key)
                + ', window = ' + JSON.stringify('address:' + target) + ' })',
            'sendshortcut ' + mods + ', ' + key + ', address:' + target);
        return true;
    }

    // One action of the bar's app menu on one window (logic/app-menu.mjs windowDispatch): float, pin,
    // move or close. Nothing happens in preview or safe mode, or for an unknown action or address.
    // Windows the shell kept out of screen sharing (Hyprland's no_screen_share, set from the app menu),
    // by address. The compositor does not report the property back, so the shell keeps the list; a
    // closed window drops out of `shareHiddenWindows`. Only Hyprland can do this at run time.
    readonly property bool canHideFromSharing: !preview && !safeMode && !foreign
    property var shareHidden: []
    readonly property var shareHiddenWindows: {
        if (!canHideFromSharing || !shareHidden.length) return [];
        const windows = Array.from(compositor.toplevels.values).filter(function(item) { return !!item; });
        const byAddress = ({});
        windows.forEach(function(item) {
            const address = canonicalAddress(item.address);
            if (address) byAddress[address] = String(item.title || (item.lastIpcObject && item.lastIpcObject.class) || '');
        });
        return AppMenuLogic.liveShareHidden(shareHidden, Object.keys(byAddress)).map(function(address) {
            return { address: address, label: byAddress[address] || address };
        });
    }
    function isShareHidden(address) {
        const target = canonicalAddress(address);
        return !!target && shareHiddenWindows.some(function(item) { return item.address === target; });
    }

    function windowAction(action, address) {
        if (preview || safeMode) return false;
        if (action && action.kind === 'share-hidden') {
            const target = canonicalAddress(address);
            const command = canHideFromSharing ? AppMenuLogic.windowDispatch(action, target) : null;
            if (!command) return false;
            dispatch(command[0], command[1]);
            shareHidden = AppMenuLogic.updateShareHidden(shareHiddenWindows.map(function(item) { return item.address; }),
                target, action.on === true);
            return true;
        }
        if (root.foreign) return compositor.windowAction(action, canonicalAddress(address));
        var command = AppMenuLogic.windowDispatch(action, canonicalAddress(address));
        if (!command) return false;
        dispatch(command[0], command[1]);
        return true;
    }

    function dispatchFocusWorkspace(id) {
        if (root.foreign) { compositor.focusWorkspace(id); return; }
        dispatch('hl.dsp.focus({ workspace = ' + JSON.stringify(String(id)) + ' })', 'workspace ' + id);
    }

    function dispatchMove(window, workspace) {
        dispatch('hl.dsp.window.move({ window = ' + JSON.stringify(window)
                + ', workspace = ' + JSON.stringify(workspace) + ', follow = false })',
            'movetoworkspacesilent ' + workspace + ',' + window);
    }

    // focus target -> preselect side -> silent move -> give back the destination monitor's
    // workspace -> restore focus. A step that never confirms times out instead of stalling.
    function advancePlacement() {
        var run = placementRun;
        if (!run) return;
        var now = Date.now();
        if (run.phase === 'focus') {
            var active = compositor.activeToplevel ? canonicalAddress(compositor.activeToplevel.address) : '';
            if (active !== run.plan.target && now - run.since < 400) return;
            dispatch('hl.dsp.layout(' + JSON.stringify('preselect ' + run.plan.direction) + ')',
                'layoutmsg preselect ' + run.plan.direction);
            run.phase = 'preselect'; run.since = now;
        } else if (run.phase === 'preselect') {
            if (now - run.since < 40) return;
            dispatchMove(run.window, run.workspace);
            refreshNavigationCatalog();
            run.phase = 'moved'; run.since = now;
        } else if (run.phase === 'moved') {
            var latest = currentOverviewSnapshot();
            var current = latest.kind === 'ready' ? latest.value : null;
            var moved = current ? current.clients.find(function(item) { return item.address === run.address; }) : null;
            if ((!moved || moved.workspaceId !== run.destinationId) && now - run.since < 600) return;
            if (run.plan.restoreWorkspaceId) dispatchFocusWorkspace(run.plan.restoreWorkspaceId);
            run.phase = 'restore'; run.since = now;
        } else {
            if (now - run.since < 40) return;
            if (run.plan.restoreFocusAddress)
                dispatch('hl.dsp.focus({ window = ' + JSON.stringify('address:' + run.plan.restoreFocusAddress) + ' })',
                    'focuswindow address:' + run.plan.restoreFocusAddress);
            else if (run.plan.restoreFocusWorkspaceId) dispatchFocusWorkspace(run.plan.restoreFocusWorkspaceId);
            placementRun = null;
        }
    }

    function moveWindow(ref, destinationId, point) {
        var requestId = newRequestId('move');
        if (preview) { finish(requestId, { ok: false, reason: 'preview' }); return requestId; }
        if (safeMode) { finish(requestId, { ok: false, reason: 'safe-mode' }); return requestId; }
        var current = currentOverviewSnapshot();
        if (current.kind !== 'ready') { finish(requestId, { ok: false, reason: 'unavailable' }); return requestId; }
        var client = findClient(ref, current.value);
        if (!client) { finish(requestId, { ok: false, reason: 'device-removed' }); return requestId; }
        if (client.pinned || client.grouped.length > 0) {
            finish(requestId, { ok: false, reason: 'unsupported' }); return requestId;
        }
        var destination = current.value.desktop.workspaces.find(function(item) {
            return item.id === String(destinationId);
        });
        var destinationKey = String(destinationId);
        var virtualNumeric = !destination && /^[1-9]\d{0,9}$/.test(destinationKey)
            && Number(destinationKey) <= 2147483647;
        if (!destination && !virtualNumeric) {
            finish(requestId, { ok: false, reason: 'unsupported' }); return requestId;
        }
        if (client.workspaceId === destinationKey) {
            finish(requestId, { ok: true }); return requestId;
        }
        var workspace = destination ? workspaceSelector(destination) : destinationKey;
        if (!workspace) { finish(requestId, { ok: false, reason: 'unsupported' }); return requestId; }
        var window = 'address:' + client.address;
        var placement = point && destination && !placementRun && !root.foreign
            ? OverviewLayout.dropPlacement(current.value.clients, client.address, destination.id, point) : null;
        var plan = placement ? Overview.placementPlan(current.value, client, destination.id, placement) : null;
        try {
            if (plan) {
                dispatch('hl.dsp.focus({ window = ' + JSON.stringify('address:' + plan.target) + ' })',
                    'focuswindow address:' + plan.target);
                placementRun = { phase: 'focus', since: Date.now(), plan: plan, window: window,
                    workspace: workspace, address: client.address, destinationId: destination.id };
            } else {
                if (root.foreign) compositor.moveWindow(client.address, destinationKey);
                else dispatchMove(window, workspace);
                refreshNavigationCatalog();
            }
            addPending(requestId, 'move', { ref: { address: client.address,
                instanceId: client.instanceId }, destinationId: destination ? destination.id : destinationKey,
                deadline: Date.now() + (plan ? 2000 : 1000) });
        } catch (error) {
            finish(requestId, { ok: false, reason: 'unavailable', detail: String(error) });
        }
        return requestId;
    }

    function activateOverviewWorkspace(id) {
        var requestId = newRequestId('workspace');
        if (preview) { finish(requestId, { ok: false, reason: 'preview' }); return requestId; }
        if (safeMode) { finish(requestId, { ok: false, reason: 'safe-mode' }); return requestId; }
        var current = currentOverviewSnapshot();
        if (current.kind !== 'ready') { finish(requestId, { ok: false, reason: 'unavailable' }); return requestId; }
        var workspace = current.value.desktop.workspaces.find(function(item) {
            return item.id === String(id);
        });
        var workspaceKey = String(id);
        var virtualNumeric = !workspace && /^[1-9]\d{0,9}$/.test(workspaceKey)
            && Number(workspaceKey) <= 2147483647;
        if (!workspace && !virtualNumeric) { finish(requestId, { ok: false, reason: 'unsupported' }); return requestId; }
        var selector = workspace ? workspaceSelector(workspace) : workspaceKey;
        if (!selector) { finish(requestId, { ok: false, reason: 'unsupported' }); return requestId; }
        if (workspace && compositor.focusedWorkspace
                && workspaceIdForNative(compositor.focusedWorkspace) === workspace.id) {
            finish(requestId, { ok: true }); return requestId;
        }
        try {
            if (root.foreign) compositor.focusWorkspace(workspaceKey);
            else dispatch('hl.dsp.focus({ workspace = ' + JSON.stringify(selector) + ' })',
                'workspace ' + selector);
            addPending(requestId, 'workspace', { destinationId: workspace ? workspace.id : workspaceKey });
        } catch (error) {
            finish(requestId, { ok: false, reason: 'unavailable', detail: String(error) });
        }
        return requestId;
    }

    function captureSourceFor(ref) {
        if (preview || safeMode) return null;
        // Overview views call this from bindings while navigation demands live publishing, so
        // the published snapshot is current; rebuilding here would write state mid-binding.
        var current = overviewSnapshot;
        var client = current.kind === 'ready' ? findClient(ref, current.value) : null;
        if (!client) return null;
        var toplevels = compositor.toplevels.values;
        for (var i = 0; i < toplevels.length; i++) {
            var toplevel = toplevels[i];
            if (toplevel && canonicalAddress(toplevel.address) === client.address
                    && client.instanceId === current.value.clients.find(function(row) {
                        return row.address === client.address;
                    }).instanceId) return toplevel.wayland || null;
        }
        return null;
    }

    function focusWorkspace(id) {
        var requestId = newRequestId('workspace-legacy');
        if (preview) {
            finish(requestId, { ok: false, reason: 'preview' });
            return requestId;
        }
        if (safeMode) {
            finish(requestId, { ok: false, reason: 'safe-mode' });
            return requestId;
        }
        var key = String(id);
        var numeric = /^-?\d+$/.test(key);
        numeric = numeric && Number.isSafeInteger(Number(key));
        var values = compositor.workspaces.values;
        var workspace = null;
        for (var i = 0; i < values.length; i++) {
            var special = Number(values[i].id) < 0 || String(values[i].name).indexOf('special:') === 0;
            if ((special && String(values[i].name) === key)
                    || (!special && numeric && String(values[i].id) === key)) {
                workspace = values[i];
                break;
            }
        }
        if (!numeric && !workspace) {
            finish(requestId, { ok: false, reason: 'unsupported' });
            return requestId;
        }
        if (root.foreign) compositor.focusWorkspace(workspace || key);
        else if (workspace) workspace.activate();
        else compositor.dispatch(compositor.usingLua
            ? 'hl.dsp.focus({ workspace = "' + key + '" })'
            : 'workspace ' + key);
        finish(requestId, { ok: true });
        return requestId;
    }
}
