pragma ComponentBehavior: Bound

import QtQuick
import "../logic/assistant-tool-runner.mjs" as Tools
import "../logic/file-tools.mjs" as Files
import "../logic/assistant-attachments.mjs" as Draft

// Local tool handoff for confirmed chat actions. Only the picker/drop supplies URIs.
QtObject {
    id: root
    required property bool preview
    required property bool safeMode
    property var workspace: null
    property var plugins: null
    property var fileInput: null
    property var filePicker: null
    property var jobService: null
    property var localize: null
    property var attachments: ({})
    property var draftLinks: ({})
    property var draftPickerRequest: null
    function draftKey(id) { return id || 'draft:first'; }

    function addDraftLink(id, value) {
        const key = draftKey(id);
        const link = Draft.draftLink(value);
        const links = draftLinks[key] || [];
        if (!link || !available) return 'invalid';
        if (links.includes(link)) return 'duplicate';
        if (links.length >= Draft.MAX_DRAFT_LINKS) return 'full';
        draftLinks = Object.assign({}, draftLinks, { [key]: links.concat(link) });
        return 'added';
    }
    function removeDraftLink(id, link) {
        const key = draftKey(id);
        const next = Object.assign({}, draftLinks);
        if (!next[key]) return;
        const remaining = next[key].filter(value => value !== link);
        if (remaining.length) next[key] = remaining;
        else delete next[key];
        draftLinks = next;
    }
    function clearDraftLinks(id) {
        const next = Object.assign({}, draftLinks);
        delete next[draftKey(id)];
        draftLinks = next;
    }
    function discardDraft(id) {
        clear(draftKey(id));
        clearDraftLinks(id);
        if (draftPickerRequest && draftPickerRequest.id === draftKey(id))
            draftPickerRequest = null;
    }
    function snapshotDraft(id) {
        const key = draftKey(id);
        return { files: (attachments[key] || []).slice(), links: (draftLinks[key] || []).slice() };
    }
    function restoreDraft(id, snapshot) {
        const key = draftKey(id);
        if (snapshot.files.length)
            attachments = Object.assign({}, attachments, { [key]: snapshot.files.slice() });
        if (snapshot.links.length)
            draftLinks = Object.assign({}, draftLinks, { [key]: snapshot.links.slice() });
    }
    function pickDraftFiles(id, outputId, done) {
        if (!available || !filePicker || filePicker.busy || !outputId) return false;
        const request = { id: draftKey(id) };
        draftPickerRequest = request;
        const started = filePicker.pick({
            title: t("Attach files"), multiple: true, outputId: outputId,
            done: function(result) {
                if (root.draftPickerRequest !== request) return;
                root.draftPickerRequest = null;
                if (result && result.cancelled) { done('cancelled'); return; }
                const picked = Tools.selectedToolUris(result && result.ok ? result.uris : []);
                if (!picked.length) { done('failed'); return; }
                const all = Array.from(new Set((root.attachments[request.id] || []).concat(picked)));
                if (all.length > 100) { done('full'); return; }
                done(root.attach(request.id, all) ? 'added' : 'failed');
            }
        });
        if (!started) draftPickerRequest = null;
        return started;
    }
    property var reads: ({})
    property var jobs: ({})
    readonly property bool available: !preview && !safeMode
        && !!workspace && !!plugins
    readonly property var catalog: available ? plugins.catalog : ({})

    function t(source, args) { return typeof localize === "function" ? localize(source, args) : source; }
    function attach(id, uris) {
        const picked = Tools.selectedToolUris(uris);
        if (!available || !id || !picked.length) return false;
        attachments = Object.assign({}, attachments, { [id]: picked });
        return true;
    }
    function clear(id) {
        const next = Object.assign({}, attachments);
        delete next[id];
        attachments = next;
    }
    function removeDraftFile(id, uri) {
        const key = draftKey(id);
        const before = attachments[key] || [];
        const next = before.filter(value => value !== uri);
        if (next.length === before.length) return false;
        if (next.length) attachments = Object.assign({}, attachments, { [key]: next });
        else clear(key);
        return true;
    }
    function find(query, id) { return Tools.searchAvailableTools(catalog, query, id); }
    function entry(id) { return Tools.findTool(catalog, id); }
    function plan(args) { return Tools.planLocalAction(catalog, args.id, args.action, args.options); }
    function open(id) {
        const tool = entry(id);
        if (!available || !tool) return false;
        workspace.selectTool(tool.manifest.id, false);
        return true;
    }
    function run(id, args, outputId, live, done) {
        const chosen = plan(args);
        if (!available || !chosen || !fileInput || !jobService || !jobService.enabled || !live())
            return false;
        const staged = attachments[id];
        if (staged && staged.length) return readSelected(id, args, staged, live, done, true);
        if (!filePicker || !outputId) return false;
        return filePicker.pick({
            title: t("Choose files"), multiple: chosen.action.max !== 1 && chosen.entry.manifest.tool.multiple, outputId: outputId,
            filters: (Files.dialogFilters[args.id] || []).map(filter => t(filter)),
            done: function(result) {
                if (!live()) return;
                if (result && result.cancelled) { done({ cancelled: true }); return; }
                if (!result || !result.ok || !root.readSelected(id, args, result.uris, live, done, false))
                    done({ ok: false, error: root.t("Could not read the chosen files.") });
            }
        });
    }
    function readSelected(id, args, value, live, done, staged) {
        const uris = Tools.selectedToolUris(value);
        const chosen = plan(args);
        if (!available || !chosen || !uris.length || !live()) return false;
        if (uris.length > Math.min(chosen.action.max || 100, chosen.entry.manifest.tool.maxItems)) return false;
        const request = fileInput.readUris(uris, chosen.entry.manifest.tool.maxBytes);
        if (!request) return false;
        reads = Object.assign({}, reads, { [request]: { id, args, uris, live, done, staged, value } });
        return true;
    }
    property Connections readEvents: Connections {
        target: root.fileInput || null
        function onCommandFinished(requestId, result) {
            const next = Object.assign({}, root.reads);
            const item = next[requestId];
            if (!item) return;
            delete next[requestId];
            root.reads = next;
            if (!item.live()) return;
            const spec = result && result.ok ? Tools.localToolJob(root.plan(item.args), result.items, item.uris) : null;
            if (!root.available || !root.jobService.enabled || !spec) {
                item.done({ ok: false, error: root.t("These files do not match the selected tool, or could not be read.") });
                return;
            }
            const job = root.jobService.start(spec);
            if (!job) { item.done({ ok: false, error: root.t("Could not start this tool.") }); return; }
            if (item.staged && root.attachments[item.id] === item.value) root.clear(item.id);
            root.jobs = Object.assign({}, root.jobs, { [job]: item });
        }
    }
    property Connections jobEvents: Connections {
        target: root.jobService || null
        function onJobFinished(id, result) {
            const next = Object.assign({}, root.jobs);
            const item = next[id];
            if (!item) return;
            delete next[id];
            root.jobs = next;
            if (!item.live()) return;
            if (result && result.ok)
                item.done({ ok: true, message: root.t("Done. See the result in Activity.") });
            else if (result && result.cancelled) item.done({ cancelled: true });
            else item.done({ ok: false, error: root.t("The tool did not finish. See Activity for details.") });
        }
    }
}
