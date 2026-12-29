import QtQuick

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
    function takeRequestedAction(id) {
        if (!requestedAction || requestedAction.toolId !== id) return '';
        const actionId = requestedAction.actionId;
        requestedAction = null;
        return actionId;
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
    function receive(value, compatibleIds, targetId) {
        deliveryOutput = '';
        if (!targetId) selectedTool = '';
        ingressMessage = '';
        pendingInput = { value: value, compatibleIds: compatibleIds, targetId: targetId || '' };
    }
    function clearIngress() { pendingInput = null; deliveryOutput = ''; }
}
