pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io
import qs.components
import qs.theme
import "../../logic/shelf.mjs" as ShelfLogic
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/stash-view.mjs" as StashLogic
import "../../logic/stash-actions.mjs" as StashActions
import "../../logic/drag-chip.mjs" as Chip
import "../../logic/quick-look.mjs" as Preview
import "../sidebar"

// The Stash: header, search, type filters, a time-ordered list and the composer. All state
// (query, filter, selection, draft, scroll, expanded days) lives in services.stash, so the
// overlay and the window frame show the same view. The list is virtual: sections are
// flattened into header, photo strip and row items for one ListView.
FocusScope {
    id: root
    required property var services
    // True in the overlay, which has no frame of its own; the toplevel window draws the surface.
    property bool framed: false
    // In the left panel the strip is already the header. It owns closing, and must never
    // hide or raise the user's independent Stash window.
    property string sidebarOutput: ''
    property Item previewArea: root
    readonly property bool inSidebar: sidebarOutput !== ''
    readonly property var stash: services.stash
    readonly property var shelf: services.shelf
    readonly property bool writable: shelf.ready && shelf.writable
    readonly property bool dragHovered: dropArea.containsDrag
    readonly property bool dropInvited: dragHovered && !stash.exporting
    readonly property var metadata: shelf.files.metadata
    readonly property var counts: StashLogic.typeCounts(shelf.entries, metadata)
    readonly property var sections: StashLogic.buildSections(shelf.entries, metadata,
        { query: stash.query, filter: stash.filter, now: now, tr: root.services.i18n })
    property var now: new Date()
    property var items: []
    property string signature: ''
    property bool rebuilding: false
    // The keyboard cursor inside a Shift range; the selection itself lives in services.stash.
    property string cursorId: ''
    property string messageReason: ''
    // The failed command was a paste or a copy, which have messages of their own.
    property bool messageClipboard: false
    readonly property string message: messageClipboard ? StashLogic.clipboardFailureText(messageReason, root.services.i18n)
        : StashLogic.stashFailureText(messageReason, root.services.i18n)
    // Ids of the paste and copy requests this view sent and has not heard back from.
    property var clipboardRequests: []
    property var copyChoice: null
    property var removalRequests: ({})
    property var failedRemovalIds: []
    property string openFailureId: ''
    property bool openFailureLocal: false
    // Ids in visual order for ↑/↓: the photos a strip shows, then the rows of each section.
    // One slot count for the strips and for ↑/↓, so the keyboard never lands on a photo behind "+N".
    readonly property real stripWidth: list.width - 12
    readonly property int stripSlots: Math.max(1, Math.floor((stripWidth + 4) / 68))
    readonly property var navigationOrder: {
        const order = [];
        for (const item of items) {
            if (item.kind === 'row') order.push(item.entry.id);
            else if (item.kind === 'strip') {
                const all = stash.expandedDays.indexOf(item.sectionId) >= 0 || item.photos.length <= stripSlots;
                item.photos.slice(0, all ? item.photos.length : stripSlots - 1).forEach(photo => order.push(photo.id));
            }
        }
        return order;
    }
    // The selection survives a filter or a search, but only the selected entries that are rendered
    // now take part in an action: delete, pin, open, copy, the menu and a drag-out.
    readonly property var visibleSelection: stash.selectedIds.filter(id => navigationOrder.indexOf(id) >= 0)
    onVisibleSelectionChanged: copyChoice = null
    readonly property alias itemMenu: contextMenu
    readonly property alias filePreview: quickLook
    readonly property var previewFiles: navigationOrder.map(id => {
        const entry = entryById(id);
        const info = infoFor(entry);
        return entry ? Preview.stashPreviewFile(entry, info, StashLogic.entryType(entry, info) === 'photo') : { id };
    })
    // "Send to": the paired phone through KDE Connect, or LocalSend, the way the send card goes
    // (Settings → Network → Sending files). The phone list is read only while the menu is open.
    readonly property var phoneService: services.phone || null
    readonly property var phone: phoneService ? phoneService.primary : null
    readonly property bool phoneAvailable: !!phoneService && phoneService.state.kind === 'ready'
    readonly property string phoneConsumer: 'stash-menu:' + (sidebarOutput || (framed ? 'window' : 'overlay'))
    readonly property string sendMethod: services.config && services.config.documents && services.config.documents.interface
        ? services.config.documents.interface.sendFiles || '' : ''
    property bool localSendInstalled: false
    property string localSendExecutable: 'localsend'
    // The outcome of the last send, shown under the list for a moment.
    property string sendNotice: ''
    property bool sendFailed: false
    signal closeRequested
    signal detachRequested

    implicitWidth: 520
    implicitHeight: scroller.y + Math.max(240, list.contentHeight) + 4 + bottomBar.height + 12
    onSectionsChanged: rebuildTimer.restart()
    Component.onCompleted: {
        rebuild();
        list.contentY = Math.max(0, stash.contentY);
    }
    Component.onDestruction: {
        rebuildTimer.stop(); dayTimer.stop(); sendNoticeTimer.stop();
        if (phoneService) phoneService.release(phoneConsumer);
    }

    function rebuild() {
        const flat = [];
        for (const section of sections) {
            flat.push({ kind: 'header', sectionId: section.id, title: section.title });
            if (section.photos.length) flat.push({ kind: 'strip', sectionId: section.id, photos: section.photos });
            for (const entry of section.rows) flat.push({ kind: 'row', sectionId: section.id, entry: entry });
        }
        const next = JSON.stringify(flat);
        if (next === signature) return;
        const y = list.contentY;
        rebuilding = true;
        signature = next;
        items = flat;
        list.forceLayout();
        list.contentY = Math.max(list.originY, Math.min(y, list.originY + list.contentHeight - list.height));
        rebuilding = false;
    }
    function entryById(id) { return shelf.entries.find(entry => entry.id === id) || null; }
    function infoFor(entry) {
        const uri = entry ? ShelfLogic.shelfLocalUri(entry) : '';
        return uri ? metadata[uri] : undefined;
    }
    function selectedEntries() { return shelf.entries.filter(entry => visibleSelection.indexOf(entry.id) >= 0); }
    function focusList() { listFocus.forceActiveFocus(); }
    function previewEntry(id, origin, reason) {
        if (!quickLook.showFile(id, origin, reason)) return false;
        if (visibleSelection.indexOf(id) < 0) selectEntry(id, Qt.NoModifier);
        return true;
    }
    function selectEntry(id, modifiers) {
        const order = navigationOrder;
        const index = order.indexOf(id);
        const extend = (modifiers & Qt.ControlModifier) !== 0;
        const anchor = order.indexOf(stash.selectionAnchor);
        if ((modifiers & Qt.ShiftModifier) && index >= 0 && anchor >= 0) {
            const range = order.slice(Math.min(index, anchor), Math.max(index, anchor) + 1);
            stash.selectedIds = extend ? Array.from(new Set(stash.selectedIds.concat(range))) : range;
        } else if (extend) {
            stash.selectedIds = stash.selectedIds.indexOf(id) >= 0 ? stash.selectedIds.filter(value => value !== id) : stash.selectedIds.concat([id]);
            stash.selectionAnchor = id;
        } else {
            stash.selectOnly(id);
        }
        cursorId = id;
    }
    function navigate(offset, modifiers) {
        const order = navigationOrder;
        if (!order.length) return;
        const current = stash.selectedIds.indexOf(cursorId) >= 0 ? cursorId : stash.selectedIds[stash.selectedIds.length - 1] || '';
        const index = order.indexOf(current);
        const next = order[index < 0 ? (offset > 0 ? 0 : order.length - 1) : Math.max(0, Math.min(order.length - 1, index + offset))];
        selectEntry(next, modifiers & Qt.ShiftModifier);
        const at = items.findIndex(item => item.kind === 'row' ? item.entry.id === next : item.kind === 'strip' && item.photos.some(photo => photo.id === next));
        if (at >= 0) list.positionViewAtIndex(at, ListView.Contain);
    }
    function openEntry(id) {
        const entry = entryById(id);
        if (!entry) return false;
        openFailureId = '';
        if (entry.kind === 'text') { notePopup.text = entry.text; notePopup.open(); return true; }
        const local = ShelfLogic.shelfLocalUri(entry);
        const info = infoFor(entry);
        if (handedOver(!(info && info.available === false) && Qt.openUrlExternally(local || entry.uri))) return true;
        openFailureLocal = !!local;
        openFailureId = id;
        return false;
    }
    function showFolder(id) {
        const uri = ShelfLogic.shelfLocalUri(entryById(id) || {});
        const ok = handedOver(!!uri && Qt.openUrlExternally(uri.slice(0, uri.replace(/\/+$/, '').lastIndexOf('/') + 1)));
        if (ok) openFailureId = '';
        return ok;
    }
    // Something opened in another app: the overlay would stay on top of it and keep the keyboard,
    // so it hides. A normal window stays where it is.
    function handedOver(opened) {
        if (opened && !inSidebar && stash.mode === 'overlay') stash.hide();
        return opened;
    }
    function noteSend(text, failed) {
        sendNotice = text;
        sendFailed = failed;
        sendNoticeTimer.restart();
    }
    function sendSelection(action) {
        const uris = StashActions.sendableUris(selectedEntries(), entry => infoFor(entry));
        if (action === 'send-localsend') {
            const parsed = ShelfLogic.localFilePaths(StashActions.localUris(uris));
            if (!localSendInstalled || !parsed.ok) { noteSend(services.text('Not sent'), true); return false; }
            Quickshell.execDetached([localSendExecutable].concat(parsed.paths));
            noteSend(services.text('Opened in LocalSend'), false);
            return true;
        }
        const target = phone;
        if (!phoneService || !target || !uris.length) { noteSend(services.text('Not sent'), true); return false; }
        const name = target.name;
        noteSend(services.text('Sending…'), false);
        phoneService.share(target.id, uris, function (result) {
            if (result && result.ok) root.noteSend(root.services.text('Sent to {name}', { name: name }), false);
            else root.noteSend(root.services.text('Could not send to {name}.', { name: name }), true);
        });
        return true;
    }
    function pinSelected() {
        const selected = selectedEntries();
        const pinned = !selected.every(entry => entry.pinned);
        selected.forEach(entry => shelf.pin(entry.id, pinned));
    }
    function trackClipboard(request) { if (request) clipboardRequests = clipboardRequests.concat([request]); }
    function copyEntry(id) { if (id) trackClipboard(shelf.copy(id)); }
    function copySelection(id) {
        copyChoice = null;
        const target = StashLogic.copyTarget(selectedEntries(), id);
        if (!target) return;
        if (target.kind === 'entry') copyEntry(target.id);
        else if (target.kind === 'files') trackClipboard(shelf.copyFiles(target.ids));
        else copyChoice = target;
    }
    function pasteClipboard() { clipboardRequests = clipboardRequests.concat([shelf.pasteClipboard()]); }
    function queueRemoval(ids) {
        if (!writable) return;
        const pending = Object.assign({}, removalRequests);
        const busy = Object.keys(pending).map(key => pending[key]);
        for (const id of ids) {
            if (!entryById(id) || busy.indexOf(id) >= 0) continue;
            const request = shelf.remove(id);
            if (request) {
                pending[request] = id;
                failedRemovalIds = failedRemovalIds.filter(failed => failed !== id);
            }
        }
        removalRequests = pending;
    }
    function removeSelected() { queueRemoval(selectedEntries().map(entry => entry.id)); }
    function toggleDay(id) {
        const days = stash.expandedDays;
        stash.expandedDays = days.indexOf(id) >= 0 ? days.filter(day => day !== id) : days.concat([id]);
    }
    function showContext(id, item, position, origin) {
        if (stash.selectedIds.indexOf(id) < 0) selectEntry(id, Qt.NoModifier);
        contextMenu.entryId = id;
        contextMenu.origin = origin;
        const point = item.mapToItem(root, position.x, position.y);
        contextMenu.popup(Math.max(0, Math.min(point.x, root.width - contextMenu.width)), point.y);
    }
    // Several selected items drag out together when the drag starts on one of them.
    function dragUrisFor(entry) {
        if (visibleSelection.indexOf(entry.id) < 0 || visibleSelection.length < 2) {
            const own = ShelfLogic.shelfDragUri(entry, infoFor(entry));
            return own ? [own] : [];
        }
        return selectedEntries().map(item => ShelfLogic.shelfDragUri(item, infoFor(item))).filter(uri => uri);
    }
    function receiveDrop(drop) {
        if (!writable || stash.exporting) { drop.accepted = false; return false; }
        const offer = DropLogic.readShelfOffer(drop);
        const request = offer.ok ? DropLogic.shelfDropRequest(offer.offer) : null;
        if (!stash.queueDrop(shelf, request)) { drop.accepted = false; return false; }
        drop.accept(Qt.CopyAction);
        return true;
    }
    // Letters match by key, by the physical key (evdev code + 8) or by the Cyrillic character on
    // the same key, so the shortcuts work on any layout.
    function physicalKey(event, scanCode, characters) {
        return event.nativeScanCode === scanCode || characters.some(character => event.text === character
            || event.key === character.toUpperCase().codePointAt(0));
    }
    function handleKey(event) {
        const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
        if (event.key === Qt.Key_Space && event.modifiers === Qt.NoModifier && listFocus.activeFocus) {
            const id = visibleSelection.includes(cursorId) ? cursorId : visibleSelection[visibleSelection.length - 1];
            event.accepted = !event.isAutoRepeat && previewEntry(id, listFocus);
            return;
        }
        if (event.key === Qt.Key_Escape) {
            if (stash.query && !inSidebar) stash.query = '';
            else root.closeRequested();
        } else if ((event.key === Qt.Key_Down || event.key === Qt.Key_Up) && !composer.input.activeFocus) {
            navigate(event.key === Qt.Key_Down ? 1 : -1, event.modifiers);
            focusList();
        } else if (search.activeFocus || composer.input.activeFocus) {
            return;
        } else if (!ctrl && physicalKey(event, 61, ['/', '.'])) search.forceActiveFocus();
        else if (ctrl && physicalKey(event, 55, ['v', 'м'])) pasteClipboard();
        else if (ctrl && physicalKey(event, 54, ['c', 'с'])) copySelection(cursorId);
        else if (!ctrl && physicalKey(event, 33, ['p', 'з']) && visibleSelection.length) pinSelected();
        else if (event.key === Qt.Key_Delete && visibleSelection.length) removeSelected();
        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && visibleSelection.length === 1) openEntry(visibleSelection[0]);
        else return;
        event.accepted = true;
    }
    Keys.onPressed: event => root.handleKey(event)

    Timer { id: rebuildTimer; interval: 30; onTriggered: root.rebuild() }
    Timer { id: sendNoticeTimer; interval: 2600; onTriggered: root.sendNotice = '' }
    // LocalSend is looked up each time the menu opens, so installing it needs no restart.
    Process {
        id: localSendProbe
        command: ['sh', '-c', 'command -v "$1" >/dev/null', 'pentad', root.localSendExecutable]
        onExited: code => root.localSendInstalled = code === 0
    }
    // Section titles follow the date; only a new day needs a rebuild.
    Timer {
        id: dayTimer
        interval: 60000
        repeat: true
        running: root.visible && (root.inSidebar || root.stash.visible)
        onTriggered: if (new Date().toDateString() !== root.now.toDateString()) root.now = new Date()
    }
    Connections {
        target: root.shelf
        function onCommandFinished(requestId, result) {
            if (Object.prototype.hasOwnProperty.call(root.removalRequests, requestId)) {
                const pending = Object.assign({}, root.removalRequests);
                const removed = pending[requestId];
                delete pending[requestId];
                root.removalRequests = pending;
                if (result?.ok) {
                    if (root.openFailureId === removed) root.openFailureId = '';
                    root.stash.selectedIds = root.stash.selectedIds.filter(id => id !== removed);
                    if (result.deleted === false && result.reason) {
                        root.messageReason = result.reason;
                        root.messageClipboard = false;
                    }
                } else if (root.entryById(removed) && root.failedRemovalIds.indexOf(removed) < 0) {
                    root.failedRemovalIds = root.failedRemovalIds.concat([removed]);
                }
                return;
            }
            const clipboard = root.clipboardRequests.indexOf(requestId) >= 0;
            if (clipboard) root.clipboardRequests = root.clipboardRequests.filter(id => id !== requestId);
            if (!result) return;
            if (result.ok) { root.messageReason = ''; return; }
            // Limits and clipboard failures are shown; anything else keeps the message as it is.
            const text = clipboard ? StashLogic.clipboardFailureText(result.reason, root.services.i18n)
                : StashLogic.stashFailureText(result.reason, root.services.i18n);
            if (text) { root.messageReason = result.reason; root.messageClipboard = clipboard; }
        }
        function onEntriesChanged() {
            const ids = root.stash.selectedIds.filter(id => !!root.entryById(id));
            if (ids.length !== root.stash.selectedIds.length) root.stash.selectedIds = ids;
            root.failedRemovalIds = root.failedRemovalIds.filter(id => !!root.entryById(id));
            if (root.openFailureId && !root.entryById(root.openFailureId)) root.openFailureId = '';
        }
    }
    DropArea {
        id: dropArea
        anchors.fill: parent
        // What is held over the Stash, for the card that trails the pointer.
        property var heldItems: []
        onEntered: drag => {
            drag.accepted = root.writable && !root.stash.exporting && DropLogic.supportsShelfOffer(drag.formats);
            if (drag.accepted) drag.accept(Qt.CopyAction);
            // Another app already moves its own picture with the pointer: no second card beside it.
            heldItems = drag.accepted && drag.source ? Chip.offerItems(drag) : [];
        }
        onExited: heldItems = []
        onDropped: drop => { heldItems = []; root.receiveDrop(drop); }
    }
    ContinuousSurface {
        anchors.fill: parent
        visible: root.framed
        fill: Theme.tokens.surface
        extent: Metrics.radiusPopover
    }
    Item { id: listFocus; objectName: 'stash-list-keys'; focus: true }

    Item {
        id: header
        visible: !root.inSidebar
        x: 12; y: visible ? 12 : 0; width: root.width - 24; height: visible ? 32 : 0
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space2
            PentadText { id: title; text: root.services.text('Stash'); role: 'section'; font.weight: Font.DemiBold; wrapMode: Text.NoWrap }
            PentadText {
                anchors.baseline: title.baseline
                text: root.shelf.entries.length || ''
                role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap
            }
        }
        Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space1
            PentadButton {
                objectName: 'stash-detach'
                width: 28; controlHeight: 28; iconSize: Metrics.panelIcon; focusPolicy: Qt.TabFocus
                iconSource: Qt.resolvedUrl('../../assets/icons/material/stash/' + (root.stash.mode === 'overlay' ? 'open-in-new' : 'close-fullscreen') + '-symbolic.svg')
                accessibleName: root.stash.mode === 'overlay' ? root.services.text('Open in a window') : root.services.text('Show as overlay')
                onClicked: root.detachRequested()
            }
            PentadButton {
                objectName: 'stash-close'
                width: 28; controlHeight: 28; iconSize: Metrics.panelIcon; focusPolicy: Qt.TabFocus
                iconSource: Qt.resolvedUrl('../../assets/icons/material/media/close-symbolic.svg')
                accessibleName: root.services.text('Close')
                onClicked: root.closeRequested()
            }
        }
    }
    PentadTextField {
        id: search
        objectName: 'stash-search'
        x: 12; y: header.y + header.height + 8; width: root.width - 24; height: 36
        leftPadding: 36
        text: root.stash.query
        onTextChanged: if (root.stash.query !== text) root.stash.query = text
        placeholderText: root.services.text('Search')
        PentadIcon {
            x: 12; anchors.verticalCenter: parent.verticalCenter
            source: Qt.resolvedUrl('../../assets/icons/material/media/search-symbolic.svg')
            color: Theme.tokens.textMuted
        }
    }
    // In a narrow sidebar or with longer translations the last chip wraps instead
    // of becoming an unreachable control beyond the right edge.
    Flow {
        id: filters
        x: 12; y: search.y + search.height + 8; width: root.width - 24
        spacing: Metrics.space1
        Repeater {
            model: [{ id: 'all', label: 'All' }, { id: 'file', label: 'Files' }, { id: 'photo', label: 'Photos' },
                { id: 'link', label: 'Links' }, { id: 'text', label: 'Text' }]
            delegate: AbstractButton {
                id: chip
                required property var modelData
                readonly property bool current: root.stash.filter === modelData.id
                readonly property int count: root.counts[modelData.id] || 0
                objectName: 'stash-filter-' + modelData.id
                height: 28
                leftPadding: root.inSidebar ? Metrics.space2 : Metrics.space3; rightPadding: leftPadding
                focusPolicy: Qt.TabFocus
                text: root.services.text(modelData.label)
                Accessible.name: text + ' ' + count
                Accessible.checked: current
                onClicked: root.stash.filter = modelData.id
                contentItem: Row {
                    spacing: Metrics.space1
                    PentadText { anchors.verticalCenter: parent.verticalCenter; text: chip.text; wrapMode: Text.NoWrap; color: chip.current ? Theme.tokens.text : Theme.tokens.textMuted }
                    PentadText { anchors.verticalCenter: parent.verticalCenter; visible: chip.count > 0; text: chip.count; role: 'caption'; wrapMode: Text.NoWrap; color: Theme.tokens.textMuted }
                }
                background: ContinuousSurface {
                    extent: height / 2
                    fill: chip.current ? Theme.tokens.surfaceOverlay : chip.hovered ? Qt.alpha(Theme.tokens.surfaceOverlay, 0.6) : Theme.tokens.surfaceRaised
                    edge: chip.visualFocus ? Theme.tokens.accent : 'transparent'
                    edgeWidth: Metrics.focusRing
                }
            }
        }
    }
    PentadScrollView {
        id: scroller
        x: 6; y: filters.y + filters.height + 8; width: root.width - 12
        height: Math.max(0, bottomBar.y - y - 4)
        opacity: root.dropInvited ? 0.22 : 1
        Behavior on opacity { NumberAnimation { duration: Motion.state } }
        ListView {
            id: list
            objectName: 'stash-list'
            clip: true
            model: root.items
            boundsBehavior: Flickable.StopAtBounds
            cacheBuffer: 240
            onContentYChanged: if (!root.rebuilding) root.stash.contentY = contentY
            delegate: Loader {
                id: slot
                required property var modelData
                required property int index
                width: ListView.view.width
                sourceComponent: modelData.kind === 'header' ? headerItem : modelData.kind === 'strip' ? stripItem : rowItem
                Component {
                    id: headerItem
                    Item {
                        height: slot.index === 0 ? 24 : 32
                        PentadText {
                            objectName: 'stash-section-' + slot.modelData.sectionId
                            x: Metrics.space2; anchors.bottom: parent.bottom; bottomPadding: Metrics.space2
                            text: slot.modelData.title
                            role: 'caption'; font.weight: Font.DemiBold; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap
                        }
                    }
                }
                Component {
                    id: stripItem
                    Item {
                        height: strip.implicitHeight + 4
                        StashPhotoStrip {
                            id: strip
                            objectName: 'stash-photo-strip-' + slot.modelData.sectionId
                            x: 6; width: root.stripWidth
                            slots: root.stripSlots
                            services: root.services
                            photos: slot.modelData.photos
                            metadata: root.metadata
                            expanded: root.stash.expandedDays.indexOf(slot.modelData.sectionId) >= 0
                            selectedIds: root.stash.selectedIds
                            onExpandRequested: root.toggleDay(slot.modelData.sectionId)
                            onActivated: (id, modifiers) => { root.selectEntry(id, modifiers); root.focusList(); }
                            onOpened: id => root.openEntry(id)
                            onPreviewRequested: (id, origin) => root.previewEntry(id, origin)
                            onContextRequested: (id, position, origin) => root.showContext(id, strip, position, origin)
                        }
                    }
                }
                Component {
                    id: rowItem
                    StashRow {
                        id: row
                        objectName: 'stash-row-' + slot.modelData.entry.id
                        services: root.services
                        entry: slot.modelData.entry
                        info: root.infoFor(slot.modelData.entry)
                        sectionId: slot.modelData.sectionId
                        selected: root.stash.selectedIds.indexOf(row.entry.id) >= 0
                        now: root.now
                        dragUris: root.dragUrisFor(row.entry)
                        onActivated: modifiers => { root.selectEntry(row.entry.id, modifiers); root.focusList(); }
                        onOpened: root.openEntry(row.entry.id)
                        onPreviewRequested: root.previewEntry(row.entry.id, row)
                        onContextRequested: position => root.showContext(row.entry.id, row, position, row)
                        onPinToggled: root.shelf.pin(row.entry.id, !row.entry.pinned)
                        onCopyRequested: root.copyEntry(row.entry.id)
                    }
                }
            }
        }
    }
    PentadText {
        anchors.centerIn: scroller
        visible: root.shelf.entries.length > 0 && root.items.length === 0
        text: root.services.text('Nothing found')
        color: Theme.tokens.textMuted
    }
    PentadFileDrop {
        objectName: 'stash-drop-zone'
        x: 12; y: scroller.y; width: root.width - 24; height: scroller.height
        readonly property bool shown: root.shelf.ready && root.shelf.entries.length === 0
            || root.dropInvited || root.stash.dropPending || root.stash.dropNotice !== ''
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Motion.state } }
        active: root.dropInvited
        phase: root.dropInvited ? 'idle' : root.stash.dropPending ? 'working'
            : root.stash.dropNotice !== '' ? 'done' : 'idle'
        fill: root.shelf.entries.length ? Qt.alpha(Theme.tokens.surfaceRaised, 0.94) : Theme.tokens.surfaceRaised
        activeFill: root.shelf.entries.length ? Qt.alpha(Theme.tokens.surfaceOverlay, 0.94) : Theme.tokens.surfaceOverlay
        title: root.dropInvited ? root.services.text('Release here')
            : root.stash.dropPending ? root.services.text('Adding…')
            : root.stash.dropNotice === 'added' ? root.services.text('Added to Stash')
            : root.stash.dropNotice === 'present' ? root.services.text('Already in Stash') : root.services.text('Drop here')
        hint: root.services.text('Files, links, images or text')
    }
    Column {
        id: bottomBar
        x: 12; width: root.width - 24
        y: root.height - height - 12
        spacing: Metrics.space2
        Row {
            width: parent.width
            visible: root.stash.failedDrops.length > 0
            spacing: Metrics.space2
            PentadText {
                width: Math.max(0, parent.width - dropRetry.width - parent.spacing)
                anchors.verticalCenter: parent.verticalCenter
                text: root.services.text('Could not add these items to Stash.')
                role: 'caption'; color: Theme.tokens.error; maximumLineCount: 2; elide: Text.ElideRight
                Accessible.role: Accessible.StaticText
            }
            PentadButton {
                id: dropRetry
                objectName: 'stash-drop-retry'
                controlHeight: Metrics.controlSmall
                text: root.services.text('Retry')
                requestedEnabled: root.writable && !root.stash.dropPending
                onClicked: if (root.stash.retryDrops(root.shelf)) root.focusList()
            }
        }
        Flow {
            width: parent.width
            visible: root.copyChoice !== null
            spacing: Metrics.space1
            PentadButton {
                objectName: 'stash-copy-current'
                controlHeight: Metrics.controlSmall
                text: root.services.text('Copy this item')
                onClicked: {
                    root.copyEntry(root.copyChoice.id);
                    root.copyChoice = null;
                    root.focusList();
                }
            }
            PentadButton {
                objectName: 'stash-copy-selected-files'
                visible: root.copyChoice !== null && root.copyChoice.ids.length > 0
                controlHeight: Metrics.controlSmall
                text: root.services.text('Copy selected files')
                onClicked: {
                    root.trackClipboard(root.shelf.copyFiles(root.copyChoice.ids));
                    root.copyChoice = null;
                    root.focusList();
                }
            }
        }
        Flow {
            width: parent.width
            visible: root.failedRemovalIds.length > 0 || root.openFailureId !== ''
            spacing: Metrics.space1
            PentadText {
                width: parent.width
                text: root.openFailureId !== '' ? root.services.text(root.openFailureLocal ? 'Could not open this file.' : 'Could not open this link.')
                    : root.services.text('Could not remove {count} from Stash.', { count: root.failedRemovalIds.length })
                objectName: 'stash-recovery-message'
                role: 'caption'; color: Theme.tokens.error; maximumLineCount: 2; elide: Text.ElideRight
            }
            PentadButton {
                objectName: 'stash-removal-retry'
                visible: root.openFailureId === '' && root.failedRemovalIds.length > 0
                controlHeight: Metrics.controlSmall
                text: root.services.text('Retry')
                requestedEnabled: root.writable
                onClicked: { root.queueRemoval(root.failedRemovalIds); root.focusList(); }
            }
            PentadButton {
                objectName: 'stash-open-failure-folder'
                visible: root.openFailureId !== '' && root.openFailureLocal
                controlHeight: Metrics.controlSmall
                text: root.services.text('Show folder')
                onClicked: root.showFolder(root.openFailureId)
            }
            PentadButton {
                objectName: 'stash-open-failure-copy'
                visible: root.openFailureId !== ''
                controlHeight: Metrics.controlSmall
                text: root.services.text(root.openFailureLocal ? 'Copy path' : 'Copy link')
                onClicked: {
                    if (root.openFailureLocal) root.trackClipboard(root.shelf.copyPath(root.openFailureId));
                    else root.copyEntry(root.openFailureId);
                    root.openFailureId = '';
                    root.focusList();
                }
            }
        }
        PentadText {
            objectName: 'stash-message'
            width: parent.width
            visible: root.message !== '' || root.sendNotice !== ''
            text: root.message || root.sendNotice
            role: 'caption'; color: root.message || root.sendFailed ? Theme.tokens.error : Theme.tokens.textMuted
            maximumLineCount: 2; elide: Text.ElideRight
        }
        StashComposer { id: composer; objectName: 'stash-composer'; width: parent.width; services: root.services; sidebarOutput: root.sidebarOutput }
    }
    // The held item trails the pointer over the Stash, above the list, and sinks in on the drop.
    DragFollower {
        anchors.fill: parent
        services: root.services
        active: root.dropInvited
        point: Qt.point(dropArea.drag.x, dropArea.drag.y)
        items: dropArea.heldItems
    }
    QuickLookPopup {
        id: quickLook
        parent: root.previewArea
        owner: root
        restoreFallback: listFocus
        services: root.services
        files: root.previewFiles
        horizontalNavigation: !!file?.grid
    }
    PentadMenu {
        id: contextMenu
        property string entryId: ''
        property Item origin
        // Opened at a click, not under an anchor: its bounds are window-local, which the cursor
        // poll's output coordinates never match, so leaving-by-pointer would close it at once.
        pointerDismiss: false
        width: 210
        onAboutToShow: {
            if (root.phoneService) root.phoneService.acquire(root.phoneConsumer);
            if (!localSendProbe.running) localSendProbe.running = true;
        }
        onAboutToHide: if (root.phoneService) root.phoneService.release(root.phoneConsumer)
        entries: {
            const entry = root.entryById(contextMenu.entryId);
            if (!entry) return [];
            const local = ShelfLogic.shelfLocalUri(entry), info = root.infoFor(entry);
            const result = [{ text: root.services.text('Open'), action: 'open', enabled: !(info && info.available === false) },
                { text: root.services.text(root.visibleSelection.length > 1 ? 'Copy selection' : 'Copy'), action: 'copy' },
                { text: entry.pinned ? root.services.text('Unpin') : root.services.text('Pin'), action: 'pin', enabled: root.writable }];
            if (Preview.previewUri(Preview.stashPreviewFile(entry, info, false)))
                result.splice(1, 0, { text: root.services.text('Preview'), action: 'preview' });
            if (local) result.push({ text: root.services.text('Show folder'), action: 'folder' });
            if (entry.kind === 'image' && !entry.localUri)
                result.push({ text: root.services.text('Download'), action: 'download', enabled: root.writable && !(root.shelf.downloads[entry.id] && root.shelf.downloads[entry.id].pending) });
            const selected = root.selectedEntries();
            const routes = StashActions.routeActions({
                uris: StashActions.sendableUris(selected, item => root.infoFor(item)),
                count: selected.length, phone: root.phone, phoneAvailable: root.phoneAvailable,
                method: root.sendMethod, localSendInstalled: root.localSendInstalled
            }, root.services.i18n);
            if (routes.length) result.push({ separator: true });
            for (const route of routes) result.push(route);
            result.push({ separator: true });
            // A clipboard image the Stash saved itself goes with its entry; everything else is a reference.
            result.push({ text: root.services.text('Remove'), action: 'remove', enabled: root.writable,
                description: entry.owned === true
                    ? root.services.text('Remove from Stash and delete the saved copy.')
                    : root.services.text('Remove the selection from Stash. Original files stay on disk.') });
            return result;
        }
        onActivated: entry => {
            if (entry.action === 'open') root.openEntry(contextMenu.entryId);
            else if (entry.action === 'preview') root.previewEntry(contextMenu.entryId, contextMenu.origin || listFocus, Qt.MouseFocusReason);
            else if (entry.action === 'copy') root.copySelection(contextMenu.entryId);
            else if (entry.action === 'pin') root.pinSelected();
            else if (entry.action === 'folder') root.showFolder(contextMenu.entryId);
            else if (entry.action === 'download') root.shelf.download(contextMenu.entryId);
            else if (entry.action === 'send-phone' || entry.action === 'send-localsend') root.sendSelection(entry.action);
            else if (entry.action === 'remove') root.removeSelected();
        }
    }
    Popup {
        id: notePopup
        property string text: ''
        x: 24; y: 64; width: root.width - 48
        height: Math.min(implicitHeight, root.height - 128)
        padding: Metrics.space4
        background: ContinuousSurface { fill: Theme.tokens.surfaceRaised; extent: Metrics.radiusCard }
        contentItem: PentadScrollView {
            TextArea {
                readOnly: true; selectByMouse: true
                text: notePopup.text; textFormat: TextEdit.PlainText; wrapMode: TextEdit.Wrap
                color: Theme.tokens.text; selectionColor: Theme.tokens.accent; selectedTextColor: Theme.tokens.surface
                font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textBody
                padding: 0; background: null
            }
        }
    }
}
