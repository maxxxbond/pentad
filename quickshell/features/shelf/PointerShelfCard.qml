pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/pointer-shelf.mjs" as Model
import "../../logic/spotlight-providers.mjs" as Clips
import "../../logic/stash-view.mjs" as StashLogic
import "../sidebar"

// The face of the shelf at the pointer (services/PointerShelf.qml, logic/pointer-shelf.mjs).
//
// target: a capsule that takes what is held. stack: what this shelf has collected, as one card;
// dragging it carries all of it, a click opens the list. list: the newest of the Stash, or of the
// clipboard history, with a switch between the two. Everything dropped here is kept in the Stash.
Item {
    id: root
    required property var services
    readonly property var pointerShelf: services.pointerShelf
    readonly property var shelf: services.shelf
    readonly property string mode: pointerShelf.mode
    readonly property bool writable: !!shelf && shelf.ready && shelf.writable
    readonly property bool held: dropArea.containsDrag
    property var pendingRequests: []
    property string message: ''
    // The clipboard history, newest first; null until it has been read.
    property var clips: null
    property string copiedId: ''
    signal closeRequested

    implicitWidth: mode === 'target' || mode === 'probe' ? target.width : Model.CARD_WIDTH
    implicitHeight: mode === 'target' || mode === 'probe' ? target.height : mode === 'stack' ? stack.height : list.height

    function failureMessage(reason) {
        return StashLogic.stashFailureText(reason, services.i18n) || services.text('Could not add this to Stash.');
    }
    // Routed like every other Stash surface (DropLogic.shelfDropRequest).
    function receiveDrop(drop) {
        if (!root.writable) {
            drop.accepted = false;
            return false;
        }
        const offer = DropLogic.readShelfOffer(drop);
        const request = offer.ok ? DropLogic.shelfDropRequest(offer.offer) : null;
        const requestId = request ? root.shelf[request.method](request.uris || request.offer) : '';
        if (!requestId) {
            drop.accepted = false;
            root.message = root.failureMessage('');
            return false;
        }
        root.pendingRequests = root.pendingRequests.concat([requestId]);
        root.message = '';
        drop.accept(Qt.CopyAction);
        return true;
    }
    function keepClipboard() {
        const requestId = root.writable ? root.shelf.pasteClipboard() : '';
        if (requestId)
            root.pendingRequests = root.pendingRequests.concat([requestId]);
    }
    function loadClips() {
        root.services.spotlight.request({ operation: 'clipboard-list' }, function (result) {
            root.clips = result && result.ok ? String(result.text || '').split('\n').map(Clips.parseCliphistLine).filter(item => item !== null).slice(0, Model.CLIPBOARD_ROWS) : [];
        });
    }
    function copyClip(id) {
        root.services.spotlight.request({ operation: 'copy-clip', id: id }, function (result) {
            if (!result || !result.ok)
                return;
            root.copiedId = id;
            copied.restart();
        });
    }
    readonly property bool clipsShown: mode === 'list' && pointerShelf.tab === 'clipboard'
    onClipsShownChanged: if (clipsShown)
        loadClips()
    Component.onCompleted: if (clipsShown)
        loadClips()

    Timer {
        id: copied
        interval: 600
        onTriggered: root.closeRequested()
    }
    Connections {
        target: root.shelf
        function onCommandFinished(requestId, result) {
            if (root.pendingRequests.indexOf(requestId) < 0)
                return;
            root.pendingRequests = root.pendingRequests.filter(id => id !== requestId);
            root.message = result && result.ok ? '' : root.failureMessage(result ? result.reason : '');
            // A refused drop has nothing to stack: the list says why.
            if (root.message !== '' && root.mode !== 'stack')
                root.pointerShelf.event('list');
        }
    }
    // Under every face, so the probe sees a drag wherever it enters and the stack takes more.
    DropArea {
        id: dropArea
        anchors.fill: parent
        onEntered: drag => {
            drag.accepted = root.writable && root.services.toolWorkspace.exports === 0 && DropLogic.supportsShelfOffer(drag.formats);
            if (!drag.accepted)
                return;
            drag.accept(Qt.CopyAction);
            root.pointerShelf.event('drag');
        }
        onDropped: drop => root.receiveDrop(drop)
    }

    // ---- target ----
    ContinuousSurface {
        id: target
        objectName: 'pointer-shelf-target'
        visible: root.mode === 'target'
        width: targetRow.implicitWidth + 2 * Metrics.space4
        height: Metrics.controlLarge
        capsule: true
        clipContent: false
        fill: root.held ? Theme.tokens.accent : Theme.tokens.surface
        Row {
            id: targetRow
            anchors.centerIn: parent
            spacing: Metrics.space2
            PentadIcon {
                anchors.verticalCenter: parent.verticalCenter
                source: Qt.resolvedUrl('../../assets/icons/material/screenshot/inventory-2-symbolic.svg')
                pixelSize: Metrics.exposedIcon
                color: root.held ? Theme.tokens.onAccent : Theme.tokens.textMuted
            }
            PentadText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.held ? root.services.text('Release here') : root.services.text('Keep in Stash')
                font.weight: Font.Medium
                color: root.held ? Theme.tokens.onAccent : Theme.tokens.textStrong
            }
        }
    }

    // ---- stack ----
    ContinuousSurface {
        id: stack
        objectName: 'pointer-shelf-stack'
        visible: root.mode === 'stack'
        width: Model.CARD_WIDTH
        height: stackColumn.height + 2 * Metrics.space2
        extent: Metrics.radiusPopover
        clipContent: false
        fill: Theme.tokens.surface
        edge: root.held ? Theme.tokens.accent : 'transparent'
        edgeWidth: Metrics.focusRing
        readonly property int count: root.pointerShelf.collected.length
        Column {
            id: stackColumn
            x: Metrics.space2
            y: Metrics.space2
            width: parent.width - 2 * Metrics.space2
            spacing: Metrics.space1
            Item {
                width: parent.width
                height: Metrics.controlLarge + Metrics.space1
                // The sheets behind the well say there is more than one thing in it.
                Repeater {
                    model: Math.min(2, Math.max(0, stack.count - 1))
                    delegate: ContinuousSurface {
                        required property int index
                        x: (index + 1) * 3
                        y: well.y - (index + 1) * 3
                        width: well.width
                        height: well.height
                        z: -1 - index
                        extent: Metrics.radiusCard - 2
                        fill: Theme.tokens.layerWell
                        opacity: 1 - (index + 1) * 0.3
                    }
                }
                ContinuousSurface {
                    id: well
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.controlLarge
                    height: Metrics.controlLarge
                    extent: Metrics.radiusCard - 2
                    fill: Theme.tokens.surfaceOverlay
                    PentadIcon {
                        anchors.centerIn: parent
                        source: Qt.resolvedUrl('../../assets/icons/material/screenshot/inventory-2-symbolic.svg')
                        pixelSize: Metrics.statusIcon
                        color: Theme.tokens.text
                    }
                }
                Column {
                    anchors.left: well.right
                    anchors.leftMargin: Metrics.space3
                    anchors.right: stackButtons.left
                    anchors.rightMargin: Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    PentadText {
                        width: parent.width
                        text: root.services.plural(stack.count, '{count} item', '{count} items')
                        font.weight: Font.Medium
                        color: Theme.tokens.textStrong
                        wrapMode: Text.WordWrap
                    }
                    PentadText {
                        width: parent.width
                        text: root.held ? root.services.text('Release to add') : root.pointerShelf.dragUris.length > 1 ? root.services.text('Drag to move all') : root.pointerShelf.dragUris.length === 1 ? root.services.text('Drag to move it') : root.services.text('Kept in Stash')
                        role: 'caption'
                        color: Theme.tokens.textMuted
                        wrapMode: Text.WordWrap
                    }
                }
                // Dragging the card carries everything it holds; a click opens the list.
                FileDragSource {
                    services: root.services
                    uris: root.pointerShelf.dragUris
                    onActivated: root.pointerShelf.event('list')
                }
                Row {
                    id: stackButtons
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space1
                    PentadButton {
                        objectName: 'pointer-shelf-open-stash'
                        width: Metrics.controlSmall
                        controlHeight: Metrics.controlSmall
                        iconSize: Metrics.panelIcon
                        variant: 'quiet'
                        iconSource: Qt.resolvedUrl('../../assets/icons/material/stash/open-in-new-symbolic.svg')
                        accessibleName: root.services.text('Open Stash')
                        onClicked: {
                            root.services.stash.show();
                            root.closeRequested();
                        }
                    }
                    PentadButton {
                        objectName: 'pointer-shelf-close'
                        width: Metrics.controlSmall
                        controlHeight: Metrics.controlSmall
                        iconSize: Metrics.panelIcon
                        variant: 'quiet'
                        iconSource: Qt.resolvedUrl('../../assets/icons/material/media/close-symbolic.svg')
                        accessibleName: root.services.text('Close')
                        onClicked: root.closeRequested()
                    }
                }
            }
            PentadText {
                x: Metrics.space1
                width: parent.width - 2 * Metrics.space1
                visible: root.message !== ''
                text: root.message
                role: 'caption'
                color: Theme.tokens.error
                wrapMode: Text.WordWrap
            }
        }
    }

    // ---- list ----
    ContinuousSurface {
        id: list
        objectName: 'pointer-shelf-list'
        visible: root.mode === 'list'
        width: Model.CARD_WIDTH
        height: listColumn.height + 2 * Metrics.space2
        extent: Metrics.radiusPopover
        clipContent: false
        fill: Theme.tokens.surface
        Column {
            id: listColumn
            x: Metrics.space2
            y: Metrics.space2
            width: parent.width - 2 * Metrics.space2
            spacing: Metrics.space2
            Item {
                width: parent.width
                height: Metrics.controlMedium
                PentadSegmented {
                    objectName: 'pointer-shelf-tabs'
                    anchors.left: parent.left
                    anchors.right: listClose.left
                    anchors.rightMargin: Metrics.space2
                    height: parent.height
                    segmentMinimumWidth: 0
                    fill: Theme.tokens.surfaceRaised
                    accessibleName: root.services.text('Shelf')
                    options: [{
                            value: 'stash',
                            label: root.services.text('Stash')
                        }, {
                            value: 'clipboard',
                            label: root.services.text('Clipboard')
                        }]
                    value: root.pointerShelf.tab
                    onActivated: value => root.pointerShelf.tab = value
                }
                PentadButton {
                    id: listClose
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.controlSmall
                    controlHeight: Metrics.controlSmall
                    iconSize: Metrics.panelIcon
                    variant: 'quiet'
                    iconSource: Qt.resolvedUrl('../../assets/icons/material/media/close-symbolic.svg')
                    accessibleName: root.services.text('Close')
                    onClicked: root.closeRequested()
                }
            }
            PentadText {
                x: Metrics.space1
                width: parent.width - 2 * Metrics.space1
                visible: root.message !== ''
                text: root.message
                role: 'caption'
                color: Theme.tokens.error
                wrapMode: Text.WordWrap
            }
            Loader {
                width: parent.width
                active: root.mode === 'list' && root.pointerShelf.tab === 'stash'
                visible: active
                sourceComponent: StashQuick {
                    services: root.services
                    readOnly: false
                    onCloseRequested: root.closeRequested()
                }
            }
            Column {
                id: clipColumn
                objectName: 'pointer-shelf-clipboard'
                width: parent.width
                visible: root.clipsShown
                spacing: Metrics.space1
                PentadText {
                    x: Metrics.space1
                    width: parent.width - 2 * Metrics.space1
                    visible: root.clips !== null && root.clips.length === 0
                    text: root.services.text('Nothing in the clipboard history yet.')
                    color: Theme.tokens.textMuted
                    wrapMode: Text.WordWrap
                    topPadding: Metrics.space2
                    bottomPadding: Metrics.space2
                }
                Repeater {
                    model: root.clips ? root.clips.length : 0
                    delegate: ContinuousSurface {
                        id: clip
                        required property int index
                        readonly property var entry: root.clips[index]
                        readonly property string kind: Clips.clipboardKind(entry)
                        readonly property bool done: root.copiedId === entry.id
                        objectName: 'pointer-shelf-clip-' + index
                        width: clipColumn.width
                        height: Math.max(Metrics.controlLarge, clipText.height + 2 * Metrics.space2)
                        extent: Metrics.radiusPopover - Metrics.space2
                        clipContent: false
                        fill: clipHover.hovered || activeFocus ? Theme.tokens.layerHover : 'transparent'
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: clipText.text
                        Accessible.onPressAction: root.copyClip(entry.id)
                        Keys.onReturnPressed: root.copyClip(entry.id)
                        Keys.onSpacePressed: root.copyClip(entry.id)
                        HoverHandler {
                            id: clipHover
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler {
                            onTapped: root.copyClip(clip.entry.id)
                        }
                        PentadIcon {
                            id: clipIcon
                            x: Metrics.space3
                            anchors.verticalCenter: parent.verticalCenter
                            source: Qt.resolvedUrl('../../assets/icons/material/' + (clip.done ? 'controls/check-symbolic.svg' : clip.kind === 'image' ? 'tools/image-symbolic.svg' : clip.kind === 'link' ? 'tools/link-symbolic.svg' : clip.kind === 'path' ? 'tools/folder-open-symbolic.svg' : 'screenshot/content-copy-symbolic.svg'))
                            pixelSize: Metrics.panelIcon
                            color: clip.done ? Theme.tokens.accent : Theme.tokens.textMuted
                        }
                        PentadText {
                            id: clipText
                            anchors.left: clipIcon.right
                            anchors.leftMargin: Metrics.space3
                            anchors.right: parent.right
                            anchors.rightMargin: Metrics.space3
                            anchors.verticalCenter: parent.verticalCenter
                            text: clip.done ? root.services.text('Copied') : clip.entry.preview
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            elide: Text.ElideRight
                        }
                    }
                }
                PentadButton {
                    objectName: 'pointer-shelf-keep-clipboard'
                    width: parent.width
                    text: root.services.text('Keep the clipboard in Stash')
                    requestedEnabled: root.writable
                    onClicked: root.keepClipboard()
                }
            }
        }
    }
}
