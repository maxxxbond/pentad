pragma ComponentBehavior: Bound
import QtQml
import "../logic/spotlight-contributions.mjs" as Contributions
import "../logic/spotlight-file-actions.mjs" as FileActions
import "../logic/spotlight-text-actions.mjs" as TextActions

QtObject {
    id: root
    required property var host
    required property var services
    readonly property var registry: services.plugins?.extensions || null
    readonly property bool active: host.visible && !host.pending && !host.choosingWindowsFor
        && !services.safeMode && !services.preview
    readonly property string targetId: host.selectedResult?.id || ''
    readonly property int policyRevision: registry?.revision ?? 0
    readonly property int toolRevision: services.plugins?.revision ?? 0
    readonly property bool fileToolsReady: active && !!services.fileInput && !!services.toolWorkspace
        && !services.toolWorkspace.picked && !services.toolWorkspace.pendingInput && !!services.popups
    readonly property bool textToolsReady: active && !!services.popups
        && !!services.toolWorkspace && services.toolWorkspace.canRequestToolSetup?.('', '') === true
    onToolRevisionChanged: ++selectionEpoch
    property int selectionEpoch: 0
    onTargetIdChanged: ++selectionEpoch
    property var sent: null
    onRegistryChanged: { ++selectionEpoch; sent = null; }
    onPolicyRevisionChanged: ++selectionEpoch
    onActiveChanged: { ++selectionEpoch; if (!active) sent = null; }

    // Cache only category metadata on demand. The snapshot is discarded on any
    // registry/availability/revision/items change or when Spotlight becomes inactive.
    // Read items as well as revision: updateItems publishes items before incrementing revision.
    readonly property var catalogForKind: active
        ? makeCatalog(registry, policyRevision, registry?.available, registry?.items) : null
    function makeCatalog(source, revision, available, items) {
        const cache = new Map();
        return function(kind, omitFieldRequests) {
            const key = kind + (omitFieldRequests ? ":category" : "");
            if (!cache.has(key)) cache.set(key, Contributions.displayCatalog(source, kind, omitFieldRequests));
            return cache.get(key);
        };
    }
    function rowsFor(result, fresh = false) {
        // Activation always resolves the current registry again, independent of display caches.
        const extensions = Contributions.rowsFor(result, { active, profileEnabled: host.launchProfilesEnabled,
            profileRevision: host.launchLinks?.routes?.revision, registry, registryEpoch: policyRevision, token: host.session.token(),
            text: source => services.text(source),
            catalogFor: fresh ? null : catalogForKind });
        const builtinFiles = fileToolsReady ? FileActions.fileToolRows(result, {catalog: services.plugins?.catalog,
            revision: toolRevision, token: host.session.token(), text: (source, args) => services.text(source, args)}) : [];
        const builtinText = textToolsReady ? TextActions.textToolRows(result, {catalog: services.plugins?.catalog,
            revision: toolRevision, token: host.session.token(), text: (source, args) => services.text(source, args)}) : [];
        return builtinFiles.concat(builtinText, extensions);
    }
    function arm(offered, at, selectOnPress) {
        if (!active || !['results', 'actions'].includes(host.page) || !offered || !Number.isInteger(at)) return null;
        const row = rowsFor(host.results[at], true).find(item => Contributions.sameOffer(item, offered));
        if (!row || (!selectOnPress && at !== host.selectedIndex)) return null;
        if (selectOnPress) host.selectedIndex = at;
        return { row, at, selection: selectionEpoch, registry: row.ownerId ? registry : null };
    }
    function invoke(receipt) {
        if (!receipt || !active || !['results', 'actions'].includes(host.page) || receipt.at !== host.selectedIndex
                || receipt.selection !== selectionEpoch) return false;
        const result = host.selectedResult;
        const row = rowsFor(result, true).find(item => Contributions.sameOffer(item, receipt.row));
        if (!row) return false;
        if (!row.ownerId) {
            if (row.id.startsWith(TextActions.prefix)) return host.openClipboardTool(result, row.id, row.revision);
            if (row.id.startsWith(FileActions.providerId + '/')) return host.openFileTool(result, row.id, row.revision);
            return row.id === 'launch-profiles' && host.showLaunchProfiles();
        }
        const context = Contributions.contextFor(row, result);
        if (!context || receipt.registry !== registry) return false;
        if (!registry.invokeAction(row.ownerId, row.actionId, context, row.revision)) {
            host.error = services.text('Action unavailable. Reopen the actions menu.');
            return false;
        }
        sent = { row, selection: selectionEpoch, token: host.session.token() };
        host.page = 'results';
        host.error = '';
        host.status = services.text('Sent to {extension}', { extension: row.ownerName });
        return true;
    }
    function choose(row) { return invoke(arm(row, host.selectedIndex, false)); }
    function enterKey(modifiers, repeat) {
        if (host.page === 'actions') {
            if (!repeat && modifiers === Qt.NoModifier) host.chooseMenuAction(host.actions[host.actionIndex]);
            return true;
        }
        if (host.page !== 'results') return false;
        if (repeat) return true;
        if (modifiers !== (Qt.ControlModifier | Qt.ShiftModifier)) return false;
        const row = rowsFor(host.selectedResult, true).find(item => item.shortcut === 'Ctrl+Shift+Enter');
        if (row) choose(row);
        // The reserved chord is inert when unavailable, not a normal Enter or a new window.
        return true;
    }

    property Connections completion: Connections {
        target: root.registry
        ignoreUnknownSignals: true
        function onActionFinished(ownerId, actionId, ok, reason) {
            const sent = root.sent;
            if (!sent || sent.row.ownerId !== ownerId || sent.row.actionId !== actionId) return;
            root.sent = null;
            if (!root.active || root.host.page !== 'results' || !root.host.session.current(sent.token)
                    || sent.selection !== root.selectionEpoch) return;
            root.host.status = ok ? root.services.text('Completed: {extension}', { extension: sent.row.ownerName }) : '';
            root.host.error = ok ? '' : root.services.text('Action failed: {extension}', { extension: sent.row.ownerName });
        }
    }
}
