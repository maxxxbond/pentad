pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Dialogs
import qs.components
import qs.plugins
import qs.theme
import '../../logic/sidebar.mjs' as Sidebar
import '../../logic/tool-catalog.mjs' as ToolLogic
import '../../logic/drag-drop.mjs' as DropLogic
import '../../logic/file-tools.mjs' as Files
import '../../logic/drop-plan.mjs' as Plan
import '../../logic/i18n.mjs' as I18n

Item {
    id: root
    required property var services
    required property string outputId
    readonly property var placements: Sidebar.sidebarPlacements(root.services.config.documents.layout.widgets, root.services.plugins.catalog)
    readonly property var activePlacement: root.placements.find(item => item.moduleId === root.toolState.selectedTool) || null
    readonly property var activeInstanceId: root.activePlacement ? root.activePlacement.instanceId : 'sidebar-tool-' + root.toolState.selectedTool
    readonly property var visiblePlacements: root.placements.filter(item => item.moduleId !== root.toolState.selectedTool)
    readonly property var toolState: root.services.toolWorkspace
    readonly property var toolEntries: { root.services.plugins.revision; return ToolLogic.toolEntries(root.services.plugins.catalog); }
    readonly property string pendingTypes: root.toolState.pendingInput
        ? (root.toolState.pendingInput.value || []).map(item => item.name || item.mimeType || item.kind).join(', ')
        : ''
    readonly property var visibleTools: {
        let entries = ToolLogic.searchTools(root.toolEntries, root.toolState.searchQuery,
            { favorites: root.toolState.favorites, recent: root.toolState.recent,
              view: root.toolState.catalogView, category: root.toolState.catalogCategory });
        if (root.toolState.pendingInput && !root.toolState.pendingInput.targetId)
            entries = entries.filter(entry => root.toolState.pendingInput.compatibleIds.indexOf(entry.manifest.id) >= 0);
        return entries;
    }
    property string ingressError: ''
    property string fileReadRequestId: ''
    property var fileReadIntent: null
    property var dragHover: ({ compatibleIds: [], mime: '' })
    // Tool names in the interface language, for the drag plan and its preview.
    readonly property var toolNames: {
        const names = {};
        for (const entry of root.toolEntries) names[entry.manifest.id] = root.tr(entry.manifest.name);
        return names;
    }
    readonly property var toolSymbols: {
        const symbols = {};
        for (const entry of root.toolEntries) symbols[entry.manifest.id] = root.toolSymbol(entry.manifest.id);
        return symbols;
    }
    // While something is dragged over the catalog: its one-step targets, the tools that take it
    // and how many were left out (logic/drop-plan.mjs).
    readonly property var dropPlan: root.dragHover.mime
        ? Plan.dropPlan(root.dragHover.items || [], root.toolEntries, { symbols: root.toolSymbols, names: root.toolNames })
        : ({ best: [], tools: [], hidden: 0, unknown: false })
    // The target under the held item, as the header previews it: { kind: 'action', tile },
    // { kind: 'tool', toolId } or { kind: 'stash' }; its middle pulls the held card in.
    property var dragTarget: null
    property point dragTargetPoint: Qt.point(0, 0)
    // The Stash card stands at the top of the drawer, also during a drag.
    readonly property bool stashCardShown: stashSection.available
    readonly property bool stashWritable: !!root.services.shelf && root.services.shelf.ready && root.services.shelf.writable
    // The drawer is laid out as cards on its surface: the Stash, the info widgets and the tools. A card's
    // edge is 8 px in from the drawer and 8 px from the next card; its content is 16 px in, so the card's
    // corners (14 + 8) are concentric with the 14 px tiles and rows inside.
    readonly property real cardRadius: Metrics.radiusCard + Metrics.space2
    // The room the Stash card and the gap under it take above the widgets and the tools, measured from
    // the content line: its 8 px bottom padding, the gap and the next card's 8 px top padding.
    readonly property real stashBlock: stashSection.available ? stashSection.implicitHeight + Metrics.space5 : 0
    // Info widgets placed in the drawer; with none, the tools take the whole drawer.
    readonly property bool hasGlance: root.visiblePlacements.length > 0
    // The tools rest as a sheet at the bottom under info widgets. Without widgets nothing would fill
    // the middle, so the whole catalog follows the Stash card instead of leaving a gap above a sheet.
    readonly property bool sheetRests: root.hasGlance
    property string dragSignature: ''
    // The pointer of a drag over the drawer, in drawer coordinates, for the card that trails it.
    property point dragPoint: Qt.point(0, 0)
    // Where the last drop was released, in drawer coordinates: a refusal is explained right there.
    property point noticePoint: Qt.point(width / 2, 64)
    property bool droppedInput: false
    // A drop was released on the drawer and handled, taken or refused.
    signal dropHandled()
    readonly property bool dragOutActive: toolState.exports > 0
    readonly property var toolIds: toolEntries.map(entry => entry.manifest.id)
    width: 390
    implicitWidth: width
    implicitHeight: 760
    height: implicitHeight

    Rectangle { anchors.fill: parent; color: Theme.tokens.surface }
    // Catches drags anywhere in the drawer and switches it into drag mode: the catalog marks what
    // takes the input where it stands, and an open tool turns into one drop zone (DropActions).
    DropArea {
        id: entry
        objectName: 'sidebar-drag-mode-entry'
        anchors.fill: parent
        onEntered: function(drag) { root.offer(drag, root.generalAccepts(root.enterDrag(drag, entry))); }
        onPositionChanged: function(drag) { root.trackDrag(drag, entry); }
        onExited: root.leaveDrag()
        onDropped: function(drop) { root.dropOnTile(drop, null, entry); }
    }

    function tr(source, args) { return typeof root.services.text === 'function' ? root.services.text(source, args) : I18n.english.text(source, args); }
    function offer(drag, accepted) {
        drag.accepted = accepted;
        if (accepted) drag.accept(Qt.CopyAction);
    }

    function routeItems(items, targetId, preset) {
        const compatible = ToolLogic.compatibleTools(root.toolEntries, items).map(entry => entry.manifest.id);
        if (!compatible.length) {
            ingressError = 'No available tool accepts this input.';
            root.toolState.preset = null;
            return false;
        }
        if (targetId && compatible.indexOf(targetId) < 0) {
            ingressError = 'This tool does not accept: ' + items.map(item => item.mimeType || item.kind).join(', ');
            root.toolState.preset = null;
            return false;
        }
        if (preset && !Files.availableActions(targetId, items).some(action => action.id === preset.actionId)) {
            // The reader can disprove a filename-based hover guess. Never substitute another action.
            ingressError = root.tr('This action is unavailable right now.');
            root.toolState.preset = null;
            return false;
        }
        ingressError = '';
        root.toolState.preset = preset || null;
        if (targetId) root.toolState.selectTool(targetId, true);
        else root.toolState.selectedTool = '';
        root.toolState.receive(items, compatible, targetId || '');
        if (targetId) root.toolState.deliveryOutput = root.outputId;
        if (targetId) inputDelivery.restart();
        return true;
    }
    function dragInfo(drag) {
        const mime = DropLogic.offerMime(drag.formats);
        if (!mime || typeof drag.getDataAsString !== 'function') return { mime: mime, compatibleIds: [], items: [], quick: [] };
        const offer = DropLogic.readOffer(drag);
        if (!offer.ok && offer.reason === 'too-large') return { mime: '', compatibleIds: [], items: [], quick: [] };
        // Nothing to read yet: some sources hand their data over only on release, and the drop decides then.
        if (!offer.ok) return { mime: mime, compatibleIds: [], items: [], quick: [], deferredFileCheck: true };
        if (mime !== 'text/uri-list') {
            const item = ToolLogic.classifyText(offer.value);
            return { mime: mime, items: [item], quick: [],
                compatibleIds: ToolLogic.compatibleTools(root.toolEntries, [item]).map(entry => entry.manifest.id) };
        }
        const parsed = ToolLogic.parseUriList(offer.value);
        if (!parsed.ok) return { mime: '', compatibleIds: [], items: [], quick: [] };
        // File types are guessed from names while hovering; the reader confirms them after release.
        const items = Files.guessItems(parsed.items);
        return { mime: mime, items: items, quick: Files.quickActions(items, root.toolIds),
            compatibleIds: ToolLogic.compatibleTools(root.toolEntries, items).map(entry => entry.manifest.id),
            deferredFileCheck: parsed.items.some(item => item.kind === 'file') };
    }
    // Hover state survives moving between nested drop targets: leaving only clears it after a beat.
    // Every target under the pointer asks on every move, so the state changes only when the offer does.
    // `area` is the DropArea asking, so the pointer can be followed across nested targets.
    function enterDrag(drag, area) {
        hoverClear.stop();
        trackDrag(drag, area);
        const info = dragInfo(drag);
        // Another app moves its own picture with the pointer; a card of ours beside it would be a second one.
        info.external = !drag.source;
        const signature = [info.mime, info.external ? 1 : 0, info.deferredFileCheck ? 1 : 0, info.compatibleIds.join(','),
            info.items.map(item => (item.uri || item.name || '') + ':' + String(item.value || '').length).join(',')].join('|');
        if (signature !== dragSignature || !dragHover.mime) {
            dragSignature = signature;
            dragHover = info;
        }
        return dragHover;
    }
    function trackDrag(drag, area) {
        if (area && typeof drag.x === 'number' && typeof drag.y === 'number') dragPoint = area.mapToItem(root, drag.x, drag.y);
    }
    function leaveDrag() { hoverClear.restart(); }
    function clearDrag() {
        hoverClear.stop();
        dragSignature = '';
        dragHover = ({ compatibleIds: [], mime: '' });
        dragTarget = null;
    }
    // A target under the held item announces itself; leaving clears it only if it is still the one.
    function aimAt(target, area) {
        dragTarget = target;
        if (area) dragTargetPoint = area.mapToItem(root, area.width / 2, Math.min(area.height / 2, 40));
    }
    // One string per target, independent of how its object travelled through properties.
    function aimKey(target) {
        if (!target) return '';
        const tile = target.tile || {};
        const options = tile.options || {};
        return [target.kind, target.toolId || tile.toolId || '', tile.actionId || '',
            Object.keys(options).sort().map(key => key + '=' + options[key]).join(',')].join('|');
    }
    function aimAway(target) {
        if (dragTarget && target && aimKey(dragTarget) === aimKey(target)) dragTarget = null;
    }
    // A release on the Stash target keeps the offer there, as a drop on the Stash itself would.
    function dropOnStash(drop, area) {
        clearDrag();
        if (area && typeof drop.x === 'number' && typeof drop.y === 'number') noticePoint = area.mapToItem(root, drop.x, drop.y);
        droppedInput = true;
        ingressError = '';
        const shelf = root.services.shelf;
        const offer = root.stashWritable ? DropLogic.readShelfOffer(drop) : { ok: false };
        const request = offer.ok ? DropLogic.shelfDropRequest(offer.offer) : null;
        const requestId = request ? shelf[request.method](request.uris || request.offer) : '';
        if (requestId) {
            drop.accept(Qt.CopyAction);
            dropNotice = root.tr('Kept in Stash');
            noticeHold.restart();
        } else {
            drop.accepted = false;
            ingressError = root.tr('Could not keep this in Stash.');
        }
        dropHandled();
    }
    Timer { id: hoverClear; interval: 120; onTriggered: root.clearDrag() }
    // Some sources hand their data over only on release. Until then nothing is known about the
    // offer, so nothing is ruled out: every tool takes it and the reader decides after the drop.
    function dragUnknown(info) { return !!info && !!info.mime && !(info.items || []).length; }
    function toolAccepts(id, info) {
        if (!info || !info.mime) return false;
        return dragUnknown(info) || (info.compatibleIds || []).indexOf(id) >= 0;
    }
    // A drop that names no tool: it lands in the catalog, which then lists what can use it.
    function generalAccepts(info) {
        return !!info && !!info.mime && (dragUnknown(info) || !!info.deferredFileCheck || (info.compatibleIds || []).length > 0);
    }
    function tileAccepts(tile, info) {
        if (!tile || !info || !info.mime) return false;
        if (tile.actionId) return (info.quick || []).some(item => item.toolId === tile.toolId && item.actionId === tile.actionId);
        return toolAccepts(tile.toolId, info);
    }
    // A drop on a tile targets its tool and, for quick actions, preselects the action and options.
    // `area` is the DropArea that took it, so a refusal can be explained where it was released.
    function dropOnTile(drop, tile, area) {
        // Clearing the plan can destroy this delegate. Snapshot the destination, action and
        // release coordinates before changing it, and carry the preset with the file read.
        const id = tile ? tile.toolId : '';
        const preset = tile && tile.actionId ? { toolId: id, actionId: tile.actionId,
            options: Object.assign({}, tile.options || {}), run: !!tile.runs } : null;
        if (area && typeof drop.x === 'number' && typeof drop.y === 'number') noticePoint = area.mapToItem(root, drop.x, drop.y);
        const accepted = handleDrop(drop, id, preset);
        clearDrag();
        return accepted;
    }
    // Pressing a tile opens its tool; with pending input it delivers that input, as a drop would.
    function openTile(tile) {
        const pending = root.toolState.pendingInput;
        const deliver = !!pending && pending.compatibleIds.indexOf(tile.toolId) >= 0;
        root.toolState.preset = tile.actionId ? { toolId: tile.toolId, actionId: tile.actionId, options: tile.options || {} } : null;
        root.toolState.selectTool(tile.toolId, deliver);
        ingressError = '';
        if (deliver) inputDelivery.restart();
    }
    function toolName(id) {
        const entry = root.toolEntries.find(item => item.manifest.id === id);
        return entry ? entry.manifest.name : 'Tool';
    }
    function toolPurpose(manifest) {
        const purposes = {
            'pentad.json': 'Format and validate JSON',
            'pentad.text-cleaner': 'Clean whitespace and line breaks',
            'pentad.units': 'Convert length, mass, time and temperature',
            'pentad.qr': 'Turn text or a link into a QR code',
            'pentad.chat': 'Write, ask and explore with AI',
            'pentad.pdf': 'Compress, merge, split, rotate and protect PDFs',
            'pentad.images': 'Convert, resize, compress and clean photos',
            'pentad.image-text': 'Recognize text and read QR codes in images',
            'pentad.media': 'Compress video, make GIFs, convert and trim audio',
            'pentad.archive': 'Extract archives or pack files into ZIP and 7z',
            'pentad.checksum': 'Hash files and verify downloads',
            'pentad.translate': 'Translate text online',
            'pentad.codec': 'Base64, URL, HTML, hex and JWT',
            'pentad.timestamp': 'Convert Unix time and dates',
            'pentad.color': 'Convert HEX, RGB, HSL and OKLCH',
            'pentad.text-case': 'Change case, make slugs, count words',
            'pentad.yaml': 'Convert between YAML and JSON'
        };
        return purposes[manifest.id] || manifest.tool.category;
    }
    function toolSymbol(id) {
        return ({ 'pentad.json': 'tools/data-object', 'pentad.text-cleaner': 'media/format-align-left',
            'pentad.units': 'tools/straighten', 'pentad.qr': 'tools/qr-code-2', 'pentad.chat': 'tools/chat-bubble',
            'pentad.pdf': 'tools/picture-as-pdf', 'pentad.images': 'tools/image', 'pentad.image-text': 'ocr',
            'pentad.media': 'tools/movie', 'pentad.archive': 'tools/folder-zip', 'pentad.checksum': 'tools/fingerprint',
            'pentad.translate': 'translate', 'pentad.codec': 'tools/code', 'pentad.timestamp': 'tools/schedule',
            'pentad.color': 'tools/palette', 'pentad.text-case': 'tools/match-case', 'pentad.yaml': 'tools/data-array' })[id] || 'tools/extension';
    }
    function cancelFileRead() {
        const previous = fileReadRequestId;
        fileReadRequestId = '';
        fileReadIntent = null;
        if (previous && root.services.fileInput) root.services.fileInput.cancel(previous);
    }
    function loadUris(uris, targetId, preset) {
        const parsed = ToolLogic.parseUriList(uris.join('\n'));
        if (!parsed.ok) { ingressError = 'The selected files could not be read.'; return false; }
        const files = parsed.items.filter(item => item.kind === 'file');
        const other = parsed.items.filter(item => item.kind !== 'file');
        if (!files.length) return routeItems(other, targetId, preset);
        if (!root.services.fileInput) { ingressError = 'Local file reading is unavailable.'; return false; }
        cancelFileRead();
        const entry = targetId ? root.toolEntries.find(item => item.manifest.id === targetId) : null;
        const limit = entry ? entry.manifest.tool.maxBytes : 262144;
        fileReadIntent = { targetId: targetId || '', preset: preset || null, other: other };
        fileReadRequestId = root.services.fileInput.readUris(files.map(item => item.uri), limit);
        return !!fileReadRequestId;
    }
    function handleDrop(drop, targetId, preset) {
        // A new attempt: the reason of an earlier refusal no longer stands.
        ingressError = '';
        droppedInput = true;
        cancelFileRead();
        const accepted = takeDrop(drop, targetId, preset);
        if (accepted) drop.accept(Qt.CopyAction);
        else drop.accepted = false;
        dropHandled();
        return accepted;
    }
    function takeDrop(drop, targetId, preset) {
        const offer = DropLogic.readOffer(drop);
        if (!offer.ok) {
            ingressError = offer.reason === 'too-large' ? 'The dropped input exceeds the size limit.' : 'This data type is not supported.';
            return false;
        }
        if (offer.mime !== 'text/uri-list') return root.routeItems([ToolLogic.classifyText(offer.value)], targetId, preset);
        const parsed = ToolLogic.parseUriList(offer.value);
        if (!parsed.ok) {
            ingressError = parsed.reason === 'empty' ? root.tr('The drop was empty.')
                : 'Only local files and HTTP(S) URLs are supported.';
            return false;
        }
        if (parsed.items.some(item => item.kind === 'file'))
            return root.loadUris(parsed.items.map(item => item.kind === 'file' ? item.uri : item.value), targetId, preset);
        return root.routeItems(parsed.items, targetId, preset);
    }
    // A refused drop says why at the point of release, and keeps the reason in the drawer after that.
    onIngressErrorChanged: {
        if (ingressError) dropNotice = '';
        if (ingressError && droppedInput) noticeHold.restart();
        else if (!ingressError && !dropNotice) noticeHold.stop();
    }
    // A short confirmation at the point of release, such as a drop kept in the Stash.
    property string dropNotice: ''
    Timer { id: noticeHold; interval: 4000; onTriggered: root.dropNotice = '' }
    readonly property bool noticeShown: noticeHold.running && !!(ingressError || dropNotice)
    Item {
        x: root.noticePoint.x
        y: root.noticePoint.y
        width: 1; height: 1
        z: 30
        PentadHint {
            objectName: 'sidebar-drop-notice'
            text: root.ingressError || root.dropNotice
            shown: root.noticeShown
            delay: 0
        }
    }
    // PluginHost loads arbitrary widget components; every view is created for one instance.
    function receivingView(view) { return view && view.instanceId === root.activeInstanceId; }
    function applyIncoming(choice) {
        const pending = root.toolState.pendingInput;
        const id = root.toolState.selectedTool;
        if (!pending || !id || pending.compatibleIds.indexOf(id) < 0
            || (pending.targetId && pending.targetId !== id)
            || (root.toolState.deliveryOutput && root.toolState.deliveryOutput !== root.outputId)) return;
        const entry = root.toolEntries.find(item => item.manifest.id === id);
        // A Loader can briefly have no view or still expose the previous instance. onViewChanged
        // retries. Do not lose the action or append/replace choice before the recipient exists.
        if (!entry || !receivingView(activeTool.view)) {
            if (activeTool.diagnostic) ingressError = activeTool.diagnostic;
            return;
        }
        // A quick action works on what was just dropped; files picked with Add are appended.
        if (!choice && root.toolState.preset && root.toolState.preset.toolId === id) choice = 'replace';
        if (!choice && root.toolState.nextChoice) choice = root.toolState.nextChoice;
        root.toolState.nextChoice = '';
        if (ToolLogic.inputBytes(pending.value) > entry.manifest.tool.maxBytes) {
            ingressError = 'The combined input exceeds this tool’s limit.';
            return;
        }
        if (typeof activeTool.view.acceptInput !== 'function'
            || !activeTool.view.acceptInput(pending.value, choice || '')) {
            ingressError = 'This tool could not read the supplied input; its draft is unchanged.';
            root.toolState.preset = null;
            return;
        }
        root.toolState.clearIngress();
        ingressError = '';
    }

    Connections {
        target: root.services.fileInput || null
        function onCommandFinished(requestId, result) {
            if (requestId !== root.fileReadRequestId) return;
            const intent = root.fileReadIntent;
            root.fileReadRequestId = '';
            root.fileReadIntent = null;
            if (!result.ok) { root.ingressError = result.reason || 'Could not read selected files.'; return; }
            if (intent) root.routeItems(result.items.concat(intent.other), intent.targetId, intent.preset);
        }
    }
    Timer {
        id: inputDelivery
        interval: 0
        repeat: false
        onTriggered: {
            const pending = root.toolState.pendingInput;
            if (!pending || !root.toolState.selectedTool || pending.compatibleIds.indexOf(root.toolState.selectedTool) < 0) return;
            root.applyIncoming('');
        }
    }

    // The desktop's own chooser when available; Qt's dialog only as a fallback (fixtures, no helper).
    function chooseFiles(targetId, filters, choice) {
        const picker = root.services.filePicker;
        if (!picker) { fileDialog.open(); return; }
        picker.pick({ title: targetId ? root.tr('Choose files for {tool}', { tool: root.tr(toolName(targetId)) }) : root.tr('Choose files'), multiple: true,
            filters: (filters || []).map(filter => root.tr(filter)), targetId: targetId || '', choice: choice || '', outputId: root.outputId });
    }
    function consumePicked() {
        const picked = root.toolState.picked;
        if (!picked) return;
        root.toolState.picked = null;
        root.droppedInput = false;
        root.toolState.nextChoice = picked.targetId ? picked.choice || '' : '';
        if (!picked.targetId) root.toolState.selectedTool = '';
        root.loadUris(picked.uris, picked.targetId);
    }
    Connections {
        target: root.toolState
        function onPickedChanged() { if (root.toolState.picked) Qt.callLater(root.consumePicked); }
    }
    Component.onCompleted: Qt.callLater(root.consumePicked)
    function showCatalog() {
        root.toolState.selectedTool = '';
        root.ingressError = '';
    }
    FileDialog {
        id: fileDialog
        title: root.tr('Choose files for a sidebar tool')
        fileMode: FileDialog.OpenFiles
        onAccepted: {
            const parsed = ToolLogic.parseUriList(Array.from(selectedFiles).map(value => String(value)).join('\n'));
            if (!parsed.ok) { root.ingressError = 'The selected files could not be read.'; return; }
            root.droppedInput = false;
            root.toolState.selectedTool = '';
            root.loadUris(parsed.items.map(item => item.uri || item.value), '');
        }
    }
    // Only the resting strip takes layout space. Its sheet is a sibling above the chat and
    // does not move, rebuild or clear the feed, conversation or composer underneath it.
    StashCurtain {
        id: stashSection
        objectName: 'sidebar-stash'
        anchors { fill: parent; margins: Metrics.space4 }
        z: 2
        available: !!root.services.shelf && !!root.services.stash && !root.toolState.selectedTool
        services: root.services
        outputId: root.outputId
        radius: root.cardRadius
        onDragHoveredChanged: if (dragHovered) hoverClear.stop(); else root.leaveDrag()
        onOpening: catalog.heldOpen = catalog.open
        onClosed: catalog.heldOpen = false
    }
    ToolCatalog {
        id: catalog
        enabled: !stashSection.engaged
        sidebar: root
        visible: !root.toolState.selectedTool
        // The catalog always follows the one-line Stash: open, at rest and as the drop plan.
        anchors { fill: parent; margins: Metrics.space4 }
        anchors.topMargin: Metrics.space4 + root.stashBlock
        Behavior on anchors.topMargin { PentadSpatialAnimation {} }
    }
    Item {
        id: workspaceHeader
        visible: !!root.toolState.selectedTool
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Metrics.space4 }
        height: visible ? 34 : 0
        SidebarButton {
            id: backButton
            objectName: 'sidebar-back-to-tools'
            text: ''; width: 34; accessibleName: root.tr('Back to tools')
            background: ContinuousSurface { fill: backButton.down ? Theme.tokens.layerPressed : backButton.hovered || backButton.visualFocus ? Theme.tokens.surfaceOverlay : 'transparent'; extent: height / 2 }
            PentadIcon { anchors.centerIn: parent; source: Qt.resolvedUrl('../../assets/icons/material/media/arrow-back-symbolic.svg'); pixelSize: Metrics.statusIcon; color: Theme.tokens.textStrong }
            onClicked: root.showCatalog()
        }
        Column {
            anchors { left: backButton.right; leftMargin: Metrics.space2; right: workspaceFavorite.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
            PentadText {
                width: parent.width
                text: root.toolEntries.find(entry => entry.manifest.id === root.toolState.selectedTool)?.manifest.name || 'Tool'
                role: 'section'; solid: true; font.weight: Font.Medium; wrapMode: Text.NoWrap; elide: Text.ElideRight
            }
            PentadText {
                readonly property string execution: root.toolEntries.find(entry => entry.manifest.id === root.toolState.selectedTool)?.manifest.tool.execution || 'local'
                visible: execution !== 'local'
                text: execution === 'ai' ? 'AI' : 'Web'
                role: 'caption'; solid: true; color: Theme.tokens.textMuted
            }
        }
        SidebarButton {
            id: workspaceFavorite
            readonly property bool favorite: root.toolState.favorites.indexOf(root.toolState.selectedTool) >= 0
            anchors.right: parent.right; width: 34
            text: ''
            accessibleName: favorite ? root.tr('Unpin tool') : root.tr('Pin tool')
            background: ContinuousSurface { fill: workspaceFavorite.down ? Theme.tokens.layerPressed : workspaceFavorite.hovered || workspaceFavorite.visualFocus ? Theme.tokens.surfaceOverlay : 'transparent'; extent: height / 2 }
            PentadIcon {
                anchors.centerIn: parent
                source: Qt.resolvedUrl('../../assets/icons/material/tools/star-symbolic.svg')
                pixelSize: Metrics.panelIcon
                color: workspaceFavorite.favorite ? Theme.tokens.accent : Theme.tokens.text
                opacity: workspaceFavorite.favorite ? 1 : workspaceFavorite.hovered || workspaceFavorite.visualFocus ? 0.8 : 0.35
            }
            onClicked: root.toolState.toggleFavorite(root.toolState.selectedTool)
        }
    }
    PentadScrollView {
        id: mainScroll
        objectName: 'sidebar-tool-scroll'
        visible: !!root.toolState.selectedTool
        anchors { left: parent.left; right: parent.right; top: workspaceHeader.bottom; bottom: widgetSection.top; margins: Metrics.space4 }
        contentWidth: availableWidth
        contentHeight: content.implicitHeight
        Column {
            id: content
            width: mainScroll.availableWidth
            spacing: Metrics.space3
            Item {
                visible: !!root.toolState.selectedTool
                width: parent.width
                implicitHeight: activeContent.implicitHeight
                Column {
                    id: activeContent
                    width: parent.width
                    spacing: Metrics.space2
                    PluginHost {
                        id: activeTool
                        objectName: 'sidebar-active-tool'
                        width: parent.width
                        height: implicitHeight
                        instanceId: root.activeInstanceId
                        moduleId: root.toolState.selectedTool
                        settings: root.activePlacement ? root.activePlacement.settings : ({})
                        context: ({ slot: 'sidebar-left', outputId: root.outputId, compact: false, preview: root.services.preview })
                        services: root.services
                        registry: root.services.plugins
                        onViewChanged: inputDelivery.restart()
                    }
                    Row {
                        visible: !!root.toolState.pendingInput
                        width: parent.width; spacing: Metrics.space2
                        SidebarButton { text: 'Replace'; visible: !!root.ingressError; requestedEnabled: !!root.toolState.pendingInput && root.toolState.pendingInput.compatibleIds.indexOf(root.toolState.selectedTool) >= 0; onClicked: root.applyIncoming('replace') }
                        SidebarButton { text: 'Append'; visible: !!root.ingressError && !!activeTool.view && !!activeTool.view.canAppendInput; requestedEnabled: !!root.toolState.pendingInput; onClicked: root.applyIncoming('append') }
                        SidebarButton { text: 'Cancel'; onClicked: root.toolState.clearIngress() }
                    }
                    PentadText {
                        visible: !!root.ingressError || !!root.toolState.ingressMessage
                        width: parent.width
                        text: root.ingressError || root.toolState.ingressMessage
                        role: 'caption'; color: Theme.tokens.error; wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
    // Info widgets. Over the catalog they stand on top and the tools sheet rests below them; the
    // sheet covers them when it opens or something is dragged in. Beside an open tool they keep
    // a strip at the bottom.
    Column {
        id: widgetSection
        enabled: !stashSection.engaged
        readonly property bool toolMode: !!root.toolState.selectedTool
        readonly property bool covered: !toolMode && catalog.covering
        objectName: 'sidebar-glance'
        visible: root.hasGlance && opacity > 0
        // Widget cards line up with the Stash and tools cards, 8 px in from the drawer.
        anchors { left: parent.left; right: parent.right; leftMargin: Metrics.space2; rightMargin: Metrics.space2 }
        readonly property real restTop: stashSection.available ? Metrics.space4 + root.stashBlock - Metrics.space2 : Metrics.space2
        y: toolMode ? root.height - height - (visible ? 16 : 0) : restTop
        // Down to the gap above the resting tools card (its edge is 8 px above the sheet's content).
        height: !root.hasGlance ? 0 : toolMode ? Math.min(root.height * 0.32, widgetColumn.implicitHeight + 40)
            : Math.max(0, root.height - Metrics.space4 - catalog.restingHeight - Metrics.space2 - Metrics.space2 - restTop)
        spacing: Metrics.space3
        opacity: covered ? 0 : 1
        scale: covered ? 0.94 : 1
        transformOrigin: Item.Top
        Behavior on opacity { PentadEffectsAnimation {} }
        Behavior on scale { PentadSpatialAnimation {} }
        PentadText { id: widgetTitle; visible: widgetSection.toolMode; text: root.tr('Widgets'); role: 'section' }
        PentadScrollView {
            id: widgetScroll
            width: parent.width
            height: Math.max(0, widgetSection.height - (widgetTitle.visible ? 44 : 0))
            contentWidth: availableWidth
            contentHeight: widgetColumn.implicitHeight
            Column {
                id: widgetColumn
                width: widgetScroll.availableWidth
                spacing: Metrics.space3
                // A widget whose view asks to fill (`fillsHeight`, e.g. Chat: a conversation needs the
                // room) takes what the drawer has left under the others; the first such one only.
                // Repeater.itemAt does not notify: the revision makes these read the cards again.
                property int cardsRevision: 0
                readonly property real naturalHeight: {
                    cardsRevision;
                    let total = 0;
                    for (let i = 0; i < placementRepeater.count; i++) {
                        const card = placementRepeater.itemAt(i);
                        if (card) total += card.ownHeight + (i > 0 ? spacing : 0);
                    }
                    return total;
                }
                readonly property int fillIndex: {
                    cardsRevision;
                    for (let i = 0; i < placementRepeater.count; i++) {
                        const card = placementRepeater.itemAt(i);
                        if (card && card.fills) return i;
                    }
                    return -1;
                }
                readonly property real fillExtra: Math.max(0, widgetScroll.availableHeight - naturalHeight)
                Repeater {
                    id: placementRepeater
                    model: root.visiblePlacements
                    onItemAdded: widgetColumn.cardsRevision++
                    onItemRemoved: widgetColumn.cardsRevision++
                    delegate: PentadCard {
                        id: placementCard
                        required property var modelData
                        required property int index
                        readonly property real ownHeight: widget.implicitHeight + 24 + 2 * framePadding
                        readonly property bool fills: !!widget.view && widget.view.fillsHeight === true
                        objectName: 'sidebar-placement-' + modelData.instanceId
                        extent: root.cardRadius
                        // Outer margin narrows the card; inner padding adds to the card's own 12 px inset.
                        x: modelData.frame ? modelData.frame.margin : 0
                        width: widgetColumn.width - 2 * x
                        implicitHeight: ownHeight + (index === widgetColumn.fillIndex ? widgetColumn.fillExtra : 0)
                        readonly property real framePadding: modelData.frame ? modelData.frame.padding : 0
                        PluginHost {
                            id: widget
                            objectName: 'sidebar-widget-' + modelData.instanceId
                            x: 12 + placementCard.framePadding; y: 12 + placementCard.framePadding
                            width: placementCard.width - 24 - 2 * placementCard.framePadding
                            height: placementCard.height - 24 - 2 * placementCard.framePadding
                            instanceId: modelData.instanceId
                            moduleId: modelData.moduleId
                            settings: modelData.settings
                            context: ({ slot: 'sidebar-left', outputId: root.outputId, compact: false, preview: root.services.preview,
                                placementZone: modelData.zone, placementSize: modelData.size })
                            services: root.services
                            registry: root.services.plugins
                        }
                    }
                }
            }

        }
    }
    DropActions {
        anchors { left: parent.left; right: parent.right; top: workspaceHeader.bottom; bottom: widgetSection.top; margins: Metrics.space4 }
        anchors.bottomMargin: widgetSection.visible ? 16 : 20
        z: 20
        visible: !!root.dragHover.mime && !root.fileReadRequestId && !!root.toolState.selectedTool
        sidebar: root
    }
    // The held item trails the pointer across the drawer, above its tiles, and sinks in on the drop.
    DragFollower {
        anchors.fill: parent
        z: 30
        services: root.services
        active: !!root.dragHover.mime
        point: root.dragPoint
        attractor: root.dragTargetPoint
        pull: root.dragTarget && !Theme.tokens.reducedMotion ? 0.28 : 0
        items: root.dragHover.external ? [] : root.dragHover.items || []
    }
}
