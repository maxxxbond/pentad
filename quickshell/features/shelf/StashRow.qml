import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import qs.components
import qs.theme
import "../sidebar"
import "../../logic/shelf.mjs" as ShelfLogic
import "../../logic/stash-view.mjs" as StashLogic
import "../../logic/quick-look.mjs" as Preview
import "../../logic/row-geometry.mjs" as RowGeometry

// One Stash entry as a 44 px row: a 32 px lead (a thumbnail of the photo, video or page, or a type
// badge until one exists), the title over a muted
// subtitle, and the time on the right. Hovered or selected, the time gives way to pin, copy and
// more without re-eliding the title; `compact` keeps the time. Files, web images and links drag out.
Control {
    id: row
    required property var services
    required property var entry
    required property var info
    required property string sectionId
    property bool selected: false
    property bool compact: false
    // A square on the island's shelf, the size of a photo there: the type's icon; the name is in the
    // tooltip and the accessible name.
    property bool chip: false
    property var now: new Date()
    // The row uses the compact shared grid; isolated chip/tile families keep their own surface.
    property real surfaceExtent: Metrics.radiusMedium
    // What a drag exports; the view passes the whole selection when this row is part of it.
    property var dragUris: dragUri ? [dragUri] : []
    readonly property string localUri: ShelfLogic.shelfLocalUri(entry)
    readonly property string dragUri: ShelfLogic.shelfDragUri(entry, info)
    readonly property string type: StashLogic.entryType(entry, info)
    readonly property var badge: StashLogic.typeBadge(entry, info)
    readonly property string thumbnail: StashLogic.previewSource(entry, info)
    readonly property string previewKind: StashLogic.previewKind(entry, info)
    readonly property bool narrowActions: grid.tailWidth < 3 * Metrics.controlSmall + 2 * Metrics.space1
    readonly property bool showActions: !compact && (selected || hover.hovered || activeFocus
        || pin.activeFocus || copy.activeFocus || more.activeFocus)
    readonly property alias exporting: pointer.exporting
    signal activated(int modifiers)
    readonly property bool previewable: !!Preview.previewUri(Preview.stashPreviewFile(entry, info, false))
    signal previewRequested
    signal opened
    signal contextRequested(point position)
    signal pinToggled
    signal copyRequested

    implicitHeight: chip ? Metrics.controlLarge : lines.implicitHeight
    implicitWidth: chip ? implicitHeight : 0
    focusPolicy: previewable ? Qt.TabFocus : Qt.NoFocus
    Keys.onPressed: event => {
        if (!row.activeFocus || event.modifiers !== Qt.NoModifier) return;
        if (event.key === Qt.Key_Space && row.previewable) {
            if (!event.isAutoRepeat) row.previewRequested();
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!event.isAutoRepeat) row.opened();
        } else return;
        event.accepted = true;
    }
    Accessible.role: Accessible.ListItem
    Accessible.name: lines.title
    Accessible.description: lines.subtitle
    Accessible.selected: row.selected

    PentadRowGeometry {
        id: grid
        availableWidth: row.width
        reservedTail: row.chip ? 0 : RowGeometry.stashTail(row.width, row.compact)
        rtl: row.mirrored
    }
    HoverHandler { id: hover }
    // Selection is fill; the keyboard-only edge remains a separate focus cue.
    ContinuousSurface {
        anchors.fill: parent
        extent: row.surfaceExtent
        edge: row.visualFocus ? Theme.tokens.accent : 'transparent'
        edgeWidth: Metrics.focusRing
        clipContent: false
        fill: row.chip ? (hover.hovered ? Qt.tint(Theme.tokens.surfaceOverlay, Theme.tokens.layerHover) : Theme.tokens.surfaceOverlay)
            : row.selected ? Theme.tokens.surfaceOverlay
            : hover.hovered ? Qt.alpha(Theme.tokens.surfaceOverlay, 0.55) : 'transparent'
    }
    // The drag source takes the left button only; the right button falls through to the handler.
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: (eventPoint, button) => row.contextRequested(eventPoint.position)
    }
    FileDragSource {
        id: pointer
        services: row.services
        uris: row.dragUris
        onClicked: mouse => {
            if (exporting) return;
            if (row.compact && row.previewable) row.forceActiveFocus(Qt.MouseFocusReason);
            row.activated(mouse.modifiers);
        }
        onDoubleClicked: row.opened()
        // The Stash ignores its own drag from the threshold on; the overlay lets input through only
        // while the native drag itself runs.
        onExportingChanged: row.services.stash.exporting = exporting
        onDraggingChanged: row.services.stash.dragging = dragging
    }
    // A row destroyed during the blocking drag never reports its end.
    Component.onDestruction: if (pointer.exporting) {
        row.services.stash.exporting = false;
        row.services.stash.dragging = false;
    }
    ContinuousSurface {
        id: lead
        objectName: "stash-content-lead"
        // A capsule's lead is its bare type icon; a row's is a tile with a preview or a badge.
        x: row.chip ? Math.round((row.width - width) / 2) : grid.leadX
        anchors.verticalCenter: parent.verticalCenter
        width: row.chip ? Metrics.panelIcon : grid.leadSize
        height: width
        // The same tile geometry is retained on every state.
        extent: row.chip ? Metrics.radiusTag : Math.max(Metrics.radiusTag, row.surfaceExtent - Metrics.space2)
        capsule: row.chip
        readonly property string tone: row.badge.tone
        fill: row.chip ? 'transparent' : preview.visible ? Theme.tokens.surfaceRaised
            : row.selected || hover.hovered ? Qt.tint(Theme.tokens.surfaceOverlay, Theme.tokens.layerHover)
            : tone === 'archive' || tone === 'neutral' ? Theme.tokens.surfaceRaised : Theme.tokens.surfaceOverlay
        Image {
            id: preview
            anchors.fill: parent
            visible: !row.chip && !!row.thumbnail && status === Image.Ready
            source: row.thumbnail
            sourceSize.width: 64
            sourceSize.height: 64
            fillMode: Image.PreserveAspectCrop
            // A page shows its first lines, not its middle.
            verticalAlignment: row.previewKind === 'page' ? Image.AlignTop : Image.AlignVCenter
            asynchronous: true
        }
        // A video's frame carries a small play mark, so it does not read as a photo.
        ContinuousSurface {
            anchors.centerIn: parent
            width: Metrics.panelIcon
            height: Metrics.panelIcon
            capsule: true
            clipContent: false
            visible: preview.visible && row.previewKind === 'video'
            fill: Qt.alpha(Theme.tokens.surface, 0.72)
            PentadIcon {
                anchors.centerIn: parent
                // A 2 px ring of the chip shows around the glyph.
                pixelSize: Metrics.panelIcon - 4
                source: Qt.resolvedUrl('../../assets/icons/material/media/play-arrow-symbolic.svg')
                color: Theme.tokens.text
            }
        }
        PentadIcon {
            anchors.centerIn: parent
            visible: !preview.visible && (row.chip || row.badge.text === '')
            pixelSize: Metrics.panelIcon
            source: Qt.resolvedUrl('../../assets/icons/material/' + (lead.tone === 'note' ? 'stash/sticky-note-2-symbolic.svg'
                : lead.tone === 'link' ? 'stash/link-symbolic.svg' : lead.tone === 'media' ? 'tools/image-symbolic.svg'
                : row.info && row.info.folder ? 'tools/folder-open-symbolic.svg' : 'media/description-symbolic.svg'))
            color: lead.tone === 'note' || lead.tone === 'link' ? Qt.alpha(Theme.tokens.accent, 0.95) : Theme.tokens.textMuted
        }
        PentadText {
            anchors.centerIn: parent
            width: parent.width - 4
            visible: !row.chip && !preview.visible && row.badge.text !== ''
            text: row.badge.text
            role: 'caption'
            font.weight: Font.DemiBold
            wrapMode: Text.NoWrap
            horizontalAlignment: Text.AlignHCenter
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 9
            color: lead.tone === 'archive' || lead.tone === 'neutral' ? Theme.tokens.textMuted : Theme.tokens.text
        }
    }
    PentadRowText {
        id: lines
        objectName: "stash-content-text-stack"
        rtl: row.mirrored
        visible: !row.chip
        x: grid.textX
        width: grid.textWidth
        height: parent.height
        title: row.entry.label || row.entry.uri
        subtitle: StashLogic.entrySubtitle(row.entry, row.info, { tr: row.services.i18n, home: Quickshell.env('HOME') || '' })
        subtitleElide: Text.ElideMiddle
    }
    Item {
        id: trailing
        objectName: "stash-content-tail"
        x: grid.tailX
        anchors.verticalCenter: parent.verticalCenter
        width: grid.tailWidth
        height: Metrics.controlSmall
        visible: !row.chip
        PentadText {
            id: time
            LayoutMirroring.enabled: false
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: row.mirrored ? Text.AlignLeft : Text.AlignRight
            elide: Text.ElideMiddle
            visible: !row.showActions
            role: 'caption'
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            text: StashLogic.rowTime(row.entry, row.sectionId, row.services.i18n, row.now)
        }
        Row {
            id: actions
            LayoutMirroring.enabled: false
            x: row.mirrored ? 0 : parent.width - width
            visible: row.showActions
            layoutDirection: row.mirrored ? Qt.RightToLeft : Qt.LeftToRight
            spacing: Metrics.space1
            PentadButton {
                id: pin
                visible: !row.narrowActions
                objectName: 'stash-row-pin'
                width: Metrics.controlSmall
                controlHeight: Metrics.controlSmall
                iconSize: Metrics.panelIcon
                iconSource: Qt.resolvedUrl('../../assets/icons/material/stash/push-pin-symbolic.svg')
                checked: row.entry.pinned === true
                accessibleName: row.entry.pinned ? row.services.text('Unpin') : row.services.text('Pin')
                focusPolicy: Qt.TabFocus
                onClicked: row.pinToggled()
            }
            PentadButton {
                id: copy
                visible: !row.narrowActions
                width: Metrics.controlSmall
                controlHeight: Metrics.controlSmall
                iconSize: Metrics.panelIcon
                iconSource: Qt.resolvedUrl('../../assets/icons/material/screenshot/content-copy-symbolic.svg')
                accessibleName: row.services.text('Copy')
                focusPolicy: Qt.TabFocus
                onClicked: row.copyRequested()
            }
            PentadButton {
                id: more
                width: Metrics.controlSmall
                controlHeight: Metrics.controlSmall
                iconSize: Metrics.panelIcon
                iconSource: Qt.resolvedUrl('../../assets/icons/material/stash/more-horiz-symbolic.svg')
                accessibleName: row.services.text('More actions')
                focusPolicy: Qt.TabFocus
                onClicked: row.contextRequested(more.mapToItem(row, 0, more.height))
            }
        }
    }
    PentadToolTip {
        visible: row.chip && hover.hovered
        text: lines.title
    }
}
