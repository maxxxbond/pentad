import "../logic/file-tools.mjs" as Files
import QtQuick
import "../logic/spotlight-tool-commands.mjs" as ToolCommands

QtObject {
    id: root
    property string selectedTool: ''
    property string searchQuery: ''
    property string catalogView: 'all'
    property string catalogCategory: ''
    property real catalogScrollY: 0
    property var drafts: ({})
    property var favorites: []
    property var recent: []
    property var pendingInput: null
    // Targeted drops belong to the receiving drawer, not another output's preloaded view.
    property string deliveryOutput: ''
    property string ingressMessage: ''
    // Set by a drop on a quick-action tile: the tool that receives the input selects this action.
    property var preset: null
    // Native drags of tool results currently in progress; the drawer stays open while any run.
    property int exports: 0
    // File chooser or Ring input waiting for its sidebar. An unplugged output must not
    // retain a drop indefinitely or deliver it when a screen with the same name returns.
    property var picked: null
    property Timer dropExpiry: Timer {
        interval: 3000
        running: !!root.picked && !!root.picked.outputId
        onTriggered: root.picked = null
    }
    // Replace/append decision for the next delivery to the selected tool (Add appends).
    property string nextChoice: ''
    // An action another surface asks the tool to show (Settings' "Marks on vertical videos"), without input.
    property var requestedAction: null
    function requestAction(toolId, actionId) {
        requestedAction = { toolId: toolId, actionId: actionId };
        selectTool(toolId, true);
    }
    property Timer setupExpiry: Timer {
        interval: 3000
        running: !!root.requestedAction && !!root.requestedAction.outputId
        onTriggered: root.requestedAction = null
    }
    function canRequestToolSetup(toolId, actionId) {
        return !picked && !pendingInput && !preset && !requestedAction && !requestedAssistantThread && exports === 0
            && ToolCommands.setupDraftFits(draftFor(toolId), actionId);
    }
    function requestToolSetup(toolId, actionId, outputId) {
        if (!outputId || !canRequestToolSetup(toolId, actionId)) return false;
        selectTool(toolId, true);
        if (actionId) requestedAction = { toolId, actionId, outputId };
        return true;
    }
    function takeRequestedAction(id, outputId, liveDraft) {
        if (!requestedAction || requestedAction.toolId !== id
                || (requestedAction.outputId && requestedAction.outputId !== outputId)) return '';
        const request = requestedAction;
        requestedAction = null;
        if (request.outputId && (picked || pendingInput || preset || requestedAssistantThread || exports > 0
                || !ToolCommands.setupDraftFits(draftFor(id), request.actionId)
                || !ToolCommands.setupDraftFits(liveDraft, request.actionId))) return '';
        return request.actionId;
    }
    function takePreset(id) {
        if (!preset || preset.toolId !== id) return null;
        const value = preset;
        preset = null;
        return value;
    }

    // An explicitly selected Spotlight assistant result opens a NEW draft on the owning
    // output. Do not overwrite any existing first-message, reply, file or tool drafts.
    property var requestedAssistantThread: null
    property Timer assistantRequestTimeout: Timer {
        interval: 3000
        onTriggered: root.requestedAssistantThread = null
    }
    onRequestedAssistantThreadChanged: if (requestedAssistantThread) assistantRequestTimeout.restart(); else assistantRequestTimeout.stop()
    function requestAssistantThread(id, output) {
        if (!id || !output || requestedAssistantThread) return false;
        selectedTool = '';
        requestedAssistantThread = { id: id, output: output };
        return true;
    }
    function takeAssistantThread(output) {
        if (!requestedAssistantThread || requestedAssistantThread.output !== output) return '';
        const id = requestedAssistantThread.id;
        requestedAssistantThread = null;
        return id;
    }

    // Built-in, explicitly selected results share the same ingress ownership.
    // No new service reference is exposed through the public widget object.
    property bool resultOffersEnabled: true
    function canOfferResult(outputId, sourceId) {
        return resultOffersEnabled && !!outputId && selectedTool === sourceId && !picked && !pendingInput
            && !preset && !requestedAction && !requestedAssistantThread && exports === 0;
    }
    function resultTargets(items, catalog, outputId, sourceId) {
        return canOfferResult(outputId, sourceId) ? Files.prepareResultHandoff(catalog, items).targets : [];
    }
    function stageResultOffer(input, outputId) {
        deliveryOutput = outputId;
        nextChoice = '';
        ingressMessage = '';
        searchQuery = '';
        catalogView = 'all';
        catalogCategory = '';
        catalogScrollY = 0;
        pendingInput = input;
        selectedTool = '';
        return true;
    }
    function offerResult(items, catalog, revision, outputId, sourceId) {
        if (!canOfferResult(outputId, sourceId) || !Number.isInteger(revision)) return false;
        const offer = Files.prepareResultHandoff(catalog, items);
        if (!offer.targets.length) return false;
        return stageResultOffer({value:offer.items, compatibleIds:offer.targets, targetId:'', resultRevision:revision}, outputId);
    }

    // QR already read the explicitly saved file and confirmed its exact format.
    // Keep that narrow eligibility check, but reuse the same state transition.
    function canOfferQrExport(outputId) {
        return canOfferResult(outputId, 'pentad.qr');
    }
    function offerQrExport(item, compatibleIds, format, outputId, revision) {
        if (!canOfferQrExport(outputId) || !item || !compatibleIds.length || !Number.isInteger(revision)) return false;
        return stageResultOffer({value:[item], compatibleIds, targetId:'', qrExportFormat:format, qrExportRevision:revision}, outputId);
    }

    // Counts showActivity() requests: every left panel turns to its Activity feed on a new one. A panel
    // built just after the request (the popup opens it) reads activityRequestedAt instead.
    property int activityRequest: 0
    property real activityRequestedAt: 0
    // Leaves the open tool and any search, and asks the left panel to show its Activity feed.
    function showActivity() {
        activityRequestedAt = Date.now();
        activityRequest++;
        selectedTool = '';
        searchQuery = '';
        catalogView = 'all';
        catalogCategory = '';
        catalogScrollY = 0;
    }
    function selectTool(id, preserveInput) {
        if (requestedAction?.outputId && requestedAction.toolId !== id) requestedAction = null;
        selectedTool = id;
        recent = [id].concat(recent.filter(function(value) { return value !== id; })).slice(0, 8);
        if (!preserveInput) pendingInput = null;
        ingressMessage = '';
    }
    function draftFor(id) { return Object.prototype.hasOwnProperty.call(drafts, id) ? drafts[id] : ''; }
    function setDraft(id, value) { drafts = Object.assign({}, drafts, { [id]: value }); }
    function toggleFavorite(id) {
        favorites = favorites.indexOf(id) >= 0 ? favorites.filter(function(value) { return value !== id; }) : favorites.concat([id]);
    }
    function receive(value, compatibleIds, targetId, localTextRevision) {
        deliveryOutput = '';
        if (!targetId) selectedTool = '';
        ingressMessage = '';
        const input = { value: value, compatibleIds: compatibleIds, targetId: targetId || '' };
        if (localTextRevision !== undefined) input.localTextRevision = localTextRevision;
        pendingInput = input;
    }
    function clearIngress() {
        // The confirmation belongs only to the pending input. Cancel (or a
        // successful delivery) cannot leave a preset/choice for a later file.
        pendingInput = null;
        deliveryOutput = '';
        preset = null;
        nextChoice = '';
        ingressMessage = '';
    }
}
