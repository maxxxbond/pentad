pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/shelf.mjs" as ShelfLogic
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/stash-view.mjs" as StashLogic
import "../../logic/drag-chip.mjs" as Chip
import "../../logic/quick-look.mjs" as Preview
import "../sidebar"

// The Activity menu's Stash tab: drop something in, grab something recent out, or open the
// whole Stash. A drop zone, up to six newest photos, the three newest other entries and the
// "All of Stash" capsule. The whole tab takes drops the way the Stash window does; the bar's
// drag ingress hands its drops to receiveDrop() too.
Item {
    id: root
    required property var services
    property bool readOnly: true
    property Item previewArea: root
    // Also set by the bar's drag ingress when a drop it routes here is refused.
    property string message: ''
    property var pendingRequests: []
    property var now: new Date()
    readonly property var shelf: services.shelf
    readonly property var stash: services.stash
    readonly property var entries: shelf ? shelf.entries || [] : []
    readonly property var metadata: shelf && shelf.files ? shelf.files.metadata || ({}) : ({})
    readonly property bool writable: !readOnly && !!shelf && shelf.ready && shelf.writable
    // A row or photo of any Stash surface is being dragged out; it must not drop back in.
    readonly property bool exportInProgress: !!stash && stash.exporting === true
    readonly property bool dragHovered: dropArea.containsDrag
    readonly property bool dropInvited: dragHovered && !exportInProgress
    // A file is held over the bar or the activity panel: the zone opens and wakes before the pointer arrives.
    property bool dragAwake: false
    // The pointer is on the Stash tab, whose drop also lands here: the zone is the target, not a hint.
    property bool tabTargeted: false
    readonly property bool dropHere: dropInvited || tabTargeted && !exportInProgress
    readonly property bool dropHeld: dropHere || dragAwake && !exportInProgress
    // Presentation only: an unavailable/exporting target must never look ready to take a drop.
    readonly property bool stripDropVisible: strip && writable && dropHeld
    readonly property bool stripDropActive: stripDropVisible && dropHere
    readonly property var stripDropStyle: StashLogic.stashStripDropStyle(Theme.tokens)
    readonly property var latest: StashLogic.newestFirst(entries)
    readonly property var photos: latest.filter(entry => root.isPhoto(entry)).slice(0, 6)
    readonly property var rows: latest.filter(entry => !root.isPhoto(entry)).slice(0, 3)
    // Keep the photo shelf, but don't bury a newly dropped file, note or link under older photos.
    readonly property bool leadWithRow: photos.length > 0 && rows.length > 0 && rows[0].id === latest[0].id
    signal closeRequested
    // The left panel presents the full view in place. Other hosts retain their normal window.
    property bool openInline: false
    signal expandRequested()
    function openAll() {
        if (openInline) {
            expandRequested();
            return;
        }
        stash.show();
        closeRequested();
    }
    // On the island's sheet the Stash is a shelf: one row of the newest things, photos as bare
    // thumbnails and the rest as capsules, and a count that opens the whole Stash.
    property bool strip: false
    // In the left drawer the Stash is a card: a header with its name and the way into the whole
    // Stash takes the place of the full-width "All of Stash" capsule under the list.
    property bool headed: false
    readonly property int stripSize: openInline && !entries.length ? Metrics.controlSmall : Metrics.controlLarge
    readonly property int photoStride: stripSize + Metrics.space1
    // Leave room for both the localized label and the whole-Stash button before laying out
    // thumbnails. On narrower panels the button must not eat the last thumbnail.
    readonly property real stripRoom: width - shelfLabel.width - stripSize - 2 * Metrics.space2
    readonly property int stripPhotos: Math.max(0, Math.min(photos.length, 4, Math.floor(stripRoom / photoStride)))
    readonly property real stripChipRoom: stripRoom - (stripPhotos > 0 ? stripPhotos * photoStride + Metrics.space2 : 0)
    readonly property int stripChips: Math.max(0, Math.floor((stripChipRoom + Metrics.space2) / (stripSize + Metrics.space2)))
    readonly property var stripRows: latest.filter(entry => !root.isPhoto(entry)).slice(0, stripChips)

    readonly property var previewFiles: {
        const pictures = strip ? photos.slice(0, stripPhotos) : photos;
        const others = strip ? stripRows : rows;
        const describe = (entry, grid) => Preview.stashPreviewFile(entry, infoFor(entry), grid);
        const start = !strip && leadWithRow ? others.slice(0, 1) : [];
        return start.map(entry => describe(entry, false)).concat(pictures.map(entry => describe(entry, true)),
            others.slice(start.length).map(entry => describe(entry, false)));
    }

    implicitWidth: 392
    implicitHeight: strip ? stripSize : layout.implicitHeight
    onVisibleChanged: {
        if (visible)
            now = new Date();
        else
            message = '';
    }

    function infoFor(entry) {
        const uri = ShelfLogic.shelfLocalUri(entry);
        return uri ? metadata[uri] : undefined;
    }
    function isPhoto(entry) {
        return StashLogic.entryType(entry, infoFor(entry)) === 'photo';
    }
    function showContext(id, item, point, origin) {
        if (!Preview.previewUri(previewFiles.find(entry => entry.id === id))) return;
        contextMenu.entryId = id;
        contextMenu.origin = origin;
        const at = item.mapToItem(root, point.x, point.y);
        contextMenu.popup(at.x, at.y);
    }
    function failureMessage(reason) {
        return StashLogic.stashFailureText(reason, services.i18n) || services.text('Could not add this to Stash.');
    }
    // Routed like the Stash window: files as references, links, web images and text through the
    // content helper (DropLogic.shelfDropRequest).
    function receiveDrop(drop) {
        if (!writable || exportInProgress) {
            drop.accepted = false;
            return false;
        }
        const offer = DropLogic.readShelfOffer(drop);
        const request = offer.ok ? DropLogic.shelfDropRequest(offer.offer) : null;
        const requestId = request ? shelf[request.method](request.uris || request.offer) : '';
        if (!requestId) {
            drop.accepted = false;
            message = failureMessage('');
            return false;
        }
        pendingRequests = pendingRequests.concat([requestId]);
        message = '';
        drop.accept(Qt.CopyAction);
        return true;
    }
    // A note opens in the Stash, already selected; files and links open in their apps.
    function openEntry(id) {
        const entry = entries.find(item => item.id === id);
        if (!entry)
            return false;
        if (entry.kind === 'text') {
            stash.selectOnly(entry.id);
            root.openAll();
            return true;
        }
        const local = ShelfLogic.shelfLocalUri(entry);
        const info = infoFor(entry);
        if (readOnly || (local && info && info.available === false))
            return false;
        return Qt.openUrlExternally(local || entry.uri);
    }

    Connections {
        target: root.shelf || null
        function onCommandFinished(requestId, result) {
            if (root.pendingRequests.indexOf(requestId) < 0)
                return;
            root.pendingRequests = root.pendingRequests.filter(id => id !== requestId);
            root.message = result && result.ok ? '' : root.failureMessage(result ? result.reason : '');
        }
    }
    DropArea {
        id: dropArea
        anchors.fill: parent
        // What is held over the tab, for the card that trails the pointer.
        property var heldItems: []
        onEntered: drag => {
            drag.accepted = root.writable && !root.exportInProgress && DropLogic.supportsShelfOffer(drag.formats);
            if (drag.accepted)
                drag.accept(Qt.CopyAction);
            // Another app already moves its own picture with the pointer: no second card beside it.
            heldItems = drag.accepted && drag.source ? Chip.offerItems(drag) : [];
        }
        onExited: heldItems = []
        onDropped: drop => {
            heldItems = [];
            root.receiveDrop(drop);
        }
    }
    QuickLookPopup {
        id: quickLook
        parent: root.previewArea
        owner: root
        services: root.services
        files: root.previewFiles
        horizontalNavigation: root.strip || !!file?.grid
    }
    PentadMenu {
        id: contextMenu
        property string entryId: ''
        property Item origin
        pointerDismiss: false
        entries: [
            { text: root.services.text('Open'), action: 'open' },
            { text: root.services.text('Preview'), action: 'preview' }
        ]
        onActivated: entry => {
            if (entry.action === 'open') root.openEntry(entryId);
            else quickLook.showFile(entryId, origin, Qt.MouseFocusReason);
        }
    }

    Component {
        id: quickRow
        StashRow {
            id: row
            required property var modelData
            objectName: 'stash-quick-row-' + modelData.id
            width: root.width
            services: root.services
            entry: modelData
            info: root.infoFor(modelData)
            sectionId: 'recent'
            compact: true
            // In the drawer's card (radius 22, inset 8) the rows are 14 px, like the tiles.
            surfaceExtent: root.headed ? Metrics.radiusCard : Metrics.radiusPopover - 6
            now: root.now
            onOpened: root.openEntry(row.entry.id)
            onPreviewRequested: quickLook.showFile(row.entry.id, row)
            onContextRequested: point => root.showContext(row.entry.id, row, point, row)
        }
    }
    Column {
        id: layout
        width: root.width
        visible: !root.strip
        spacing: Metrics.space2
        Item {
            objectName: 'stash-quick-header'
            visible: root.headed
            width: parent.width
            height: Metrics.controlSmall
            // On the rows' lead line, so the name stands over the photos and thumbnails.
            PentadText {
                x: 6
                anchors.verticalCenter: parent.verticalCenter
                text: root.services.text('Stash')
                role: 'section'
                font.weight: Font.Medium
                color: Theme.tokens.textStrong
            }
            AbstractButton {
                id: openAll
                objectName: 'stash-quick-header-open-all'
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                height: Metrics.controlSmall
                width: openAllRow.implicitWidth + Metrics.space3 + Metrics.space1
                hoverEnabled: true
                padding: 0
                horizontalPadding: 0
                Accessible.name: root.services.text('All of Stash · ') + root.entries.length
                onClicked: root.openAll()
                background: ContinuousSurface {
                    capsule: true
                    fill: openAll.down ? Theme.tokens.layerPressed : openAll.hovered || openAll.visualFocus ? Theme.tokens.layerHover : 'transparent'
                }
                contentItem: Item {
                    Row {
                        id: openAllRow
                        x: Metrics.space3
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Metrics.space1
                        PentadText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.services.text('All')
                            role: 'caption'
                            font.weight: Font.Medium
                            color: openAll.hovered || openAll.visualFocus ? Theme.tokens.text : Theme.tokens.textMuted
                        }
                        PentadText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: String(root.entries.length)
                            role: 'caption'
                            color: Theme.tokens.textMuted
                            font.features: ({ tnum: 1 })
                        }
                        PentadChevron {
                            anchors.verticalCenter: parent.verticalCenter
                            direction: 'right'
                            color: openAll.hovered || openAll.visualFocus ? Theme.tokens.text : Theme.tokens.textMuted
                            engaged: openAll.hovered || openAll.visualFocus
                        }
                    }
                }
            }
        }
        // While a file is held it opens full height with its circle; as the empty tab's invitation it is
        // a short strip; at rest beside the Stash's content it takes no room.
        PentadFileDrop {
            id: zone
            objectName: 'stash-quick-drop-zone'
            readonly property bool shown: root.entries.length === 0 || root.dropHeld
            width: parent.width
            height: root.dropHeld ? 176 : shown ? 92 : 0
            visible: height > 0
            opacity: shown ? 1 : 0
            clip: true
            Behavior on height {
                enabled: !Theme.tokens.reducedMotion
                NumberAnimation {
                    duration: Motion.state
                    easing.type: Motion.easeStandard
                }
            }
            Behavior on opacity {
                enabled: !Theme.tokens.reducedMotion
                NumberAnimation {
                    duration: Motion.state
                    easing.type: Motion.easeStandard
                }
            }
            awake: root.dropHeld
            active: root.dropHere
            title: root.dropHere ? root.services.text('Release here') : root.services.text('Keep in Stash')
        }
        PentadText {
            objectName: 'stash-quick-message'
            width: parent.width
            visible: root.message !== ''
            text: root.message
            role: 'caption'
            color: Theme.tokens.error
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Repeater {
            model: root.strip || !root.leadWithRow ? [] : root.rows.slice(0, 1)
            delegate: quickRow
        }
        // Inset like the rows' leads, so photos and row thumbnails share one edge.
        StashPhotoStrip {
            id: quickPhotos
            objectName: 'stash-quick-photos'
            x: 6
            width: parent.width - 12
            visible: root.photos.length > 0
            services: root.services
            photos: root.photos
            metadata: root.metadata
            // Six photos fill the line exactly, so none wraps alone onto a second line.
            tileHeight: root.headed ? Math.floor((width + Metrics.space1) / 6 - Metrics.space1) : 56
            slots: 6
            focusTilesOnClick: true
            onPreviewRequested: (id, origin) => quickLook.showFile(id, origin)
            onContextRequested: (id, point, origin) => root.showContext(id, quickPhotos, point, origin)
            onOpened: id => root.openEntry(id)
        }
        Column {
            width: parent.width
            visible: root.rows.length > (root.leadWithRow ? 1 : 0)
            Repeater {
                model: root.strip ? [] : root.leadWithRow ? root.rows.slice(1) : root.rows
                delegate: quickRow
            }
        }
        PentadButton {
            objectName: 'stash-quick-open-all'
            visible: !root.headed
            width: parent.width
            text: root.services.text('All of Stash · ') + root.entries.length
            onClicked: root.openAll()
        }
    }
    Row {
        id: shelfRow
        objectName: 'stash-shelf'
        visible: root.strip && !root.stripDropVisible
        height: root.stripSize
        spacing: Metrics.space2
        Row {
            id: shelfLabel
            objectName: 'stash-shelf-label'
            height: parent.height
            spacing: Metrics.space2
            rightPadding: Metrics.space2
            PentadIcon {
                anchors.verticalCenter: parent.verticalCenter
                source: root.openInline ? Qt.resolvedUrl('../../assets/icons/pentad/stash-tray-symbolic.svg') : Qt.resolvedUrl('../../assets/icons/material/screenshot/inventory-2-symbolic.svg')
                pixelSize: Metrics.exposedIcon
                color: Theme.tokens.textMuted
                Accessible.ignored: !root.openInline
                Accessible.role: Accessible.StaticText
                Accessible.name: root.services.text('Stash')
            }
            PentadText {
                objectName: 'stash-shelf-title'
                visible: !root.openInline
                anchors.verticalCenter: parent.verticalCenter
                text: root.services.text('Stash')
                font.weight: Font.Medium
                renderType: Text.NativeRendering
            }
        }
        StashPhotoStrip {
            id: shelfPhotos
            objectName: 'stash-shelf-photos'
            anchors.verticalCenter: parent.verticalCenter
            visible: root.stripPhotos > 0
            width: root.stripPhotos * root.photoStride
            services: root.services
            photos: root.photos.slice(0, root.stripPhotos)
            metadata: root.metadata
            tileHeight: root.stripSize
            tileFill: Theme.tokens.surfaceOverlay
            slots: Math.max(1, root.stripPhotos)
            focusTilesOnClick: true
            onPreviewRequested: (id, origin) => quickLook.showFile(id, origin)
            onContextRequested: (id, point, origin) => root.showContext(id, shelfPhotos, point, origin)
            onOpened: id => root.openEntry(id)
        }
        Repeater {
            model: root.strip ? root.stripRows : []
            delegate: StashRow {
                id: chipRow
                required property var modelData
                objectName: 'stash-shelf-chip-' + modelData.id
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                width: implicitWidth
                services: root.services
                entry: modelData
                info: root.infoFor(modelData)
                sectionId: 'recent'
                compact: true
                chip: true
                now: root.now
                onOpened: root.openEntry(chipRow.entry.id)
                onPreviewRequested: quickLook.showFile(chipRow.entry.id, chipRow)
                onContextRequested: point => root.showContext(chipRow.entry.id, chipRow, point, chipRow)
            }
        }
        PentadText {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.entries.length === 0
            width: Math.max(0, root.width - shelfLabel.width - shelfRow.spacing)
            text: root.services.text('Drop files, links or text here')
            role: 'caption'
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }
    }
    // The rest of the Stash: a square like the others, with how many more there are.
    ContinuousSurface {
        id: moreButton
        objectName: 'stash-shelf-open-all'
        visible: root.strip && !root.stripDropVisible && root.entries.length > 0
        anchors.right: parent.right
        anchors.verticalCenter: shelfRow.verticalCenter
        width: shelfRow.height
        height: shelfRow.height
        extent: Metrics.radiusPopover - 6
        clipContent: false
        fill: moreHover.hovered ? Qt.tint(Theme.tokens.surfaceOverlay, Theme.tokens.layerHover) : Theme.tokens.surfaceOverlay
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: root.services.text('All of Stash · ') + root.entries.length
        Accessible.onPressAction: open()
        Keys.onReturnPressed: open()
        Keys.onEnterPressed: open()
        Keys.onSpacePressed: open()
        function open() { root.openAll(); }
        HoverHandler {
            id: moreHover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            onTapped: moreButton.open()
        }
        PentadToolTip {
            visible: moreHover.hovered
            text: moreButton.Accessible.name
        }
        readonly property int rest: root.entries.length - root.stripPhotos - root.stripRows.length
        PentadText {
            anchors.centerIn: parent
            visible: moreButton.rest > 0
            text: '+' + moreButton.rest
            font.weight: Font.Medium
            font.features: ({ tnum: 1 })
            renderType: Text.NativeRendering
        }
        PentadIcon {
            anchors.centerIn: parent
            visible: moreButton.rest <= 0
            source: Qt.resolvedUrl('../../assets/icons/material/window/arrow-forward-symbolic.svg')
            pixelSize: Metrics.panelIcon
            color: Theme.tokens.textMuted
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -Metrics.focusRing
            radius: Metrics.radiusPopover - 6 + Metrics.focusRing
            color: "transparent"
            border.width: Metrics.focusRing
            border.color: Theme.tokens.accent
            visible: moreButton.activeFocus
        }
    }
    // One coherent drop cue replaces (rather than overpaints) the previous shelf contents.
    // It is noninteractive, with the original DropArea retaining the complete strip geometry.
    Item {
        id: dropCue
        objectName: 'stash-strip-drop-cue'
        anchors.fill: parent
        visible: root.stripDropVisible
        readonly property string title: root.stripDropActive ? root.services.text('Release to Stash') : root.services.text('Keep in Stash')
        readonly property color ink: root.stripDropActive ? root.stripDropStyle.ink : Theme.tokens.text
        readonly property bool mirrored: Qt.application.layoutDirection === Qt.RightToLeft
        readonly property rect labelInk: inkMetrics.tightBoundingRect
        readonly property var geometry: StashLogic.stashStripCueGeometry(width, height,
            dropIcon.pixelSize, dropLabel.text ? labelInk.width : 0,
            Metrics.space2, mirrored)
        Accessible.role: Accessible.StaticText
        Accessible.name: title
        Accessible.ignored: !visible
        TextMetrics {
            id: cueMetrics
            font: dropLabel.font
            text: dropCue.title
            elide: Text.ElideRight
            elideWidth: Math.max(0, dropCue.width - 2 * Metrics.space2 - dropIcon.pixelSize - Metrics.space2)
        }
        TextMetrics { id: inkMetrics; font: dropLabel.font; text: dropLabel.text }
        PentadIcon {
            id: dropIcon
            objectName: 'stash-strip-drop-icon'
            x: dropCue.geometry.iconX
            y: dropCue.geometry.iconY
            source: Qt.resolvedUrl('../../assets/icons/pentad/stash-tray-symbolic.svg')
            pixelSize: Metrics.exposedIcon
            color: dropCue.ink
        }
        PentadText {
            id: dropLabel
            objectName: 'stash-strip-drop-label'
            text: cueMetrics.elidedText
            visible: text !== ''
            x: dropCue.geometry.labelInkX - inkMetrics.tightBoundingRect.x
            y: dropCue.geometry.centerY - inkMetrics.tightBoundingRect.height / 2 - inkMetrics.tightBoundingRect.y - baselineOffset
            font.weight: Font.Medium
            color: dropCue.ink
            wrapMode: Text.NoWrap
            renderType: Text.NativeRendering
            Accessible.ignored: true
        }
    }
    // The held item trails the pointer over the tab, above everything, and sinks in on the drop.
    DragFollower {
        anchors.fill: parent
        services: root.services
        active: root.dropInvited
        point: Qt.point(dropArea.drag.x, dropArea.drag.y)
        items: dropArea.heldItems
    }
}
