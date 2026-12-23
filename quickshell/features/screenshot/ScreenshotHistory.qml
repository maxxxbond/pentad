pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/local-file-uri.mjs" as Files

// Saved captures beside the chosen area, newest first. The field searches the text recognised in
// the pictures and their file names. A click copies a capture back to the clipboard.
ContinuousSurface {
    id: root
    required property var services
    // The capture history service: `history`, `search(query)`, `recognizing`.
    required property var store
    property string query: ''
    readonly property int padding: Metrics.space2
    readonly property int columns: 3
    readonly property int visibleRows: 3
    // A cell is narrow, so the caption shows only a few characters around the found word.
    readonly property int snippetReach: 9
    readonly property real panelWidth: 392
    readonly property real cellWidth: Math.floor((panelWidth - 2 * padding - (columns - 1) * Metrics.space2) / columns)
    readonly property real thumbHeight: Math.round(cellWidth * 0.62)
    readonly property real cellHeight: thumbHeight + Metrics.controlSmall
    readonly property var results: {
        // Reading the history here makes the list follow new captures and freshly recognised text.
        const history = store ? store.history : null;
        return history ? store.search(query, snippetReach) : [];
    }
    readonly property int total: store && store.history ? store.history.entries.length : 0
    readonly property real listHeight: Math.max(1, Math.min(visibleRows, Math.ceil(results.length / columns))) * (cellHeight + Metrics.space2) - Metrics.space2
    readonly property real panelHeight: 2 * padding + grip.height + Metrics.space2 + field.height + Metrics.space2 + listHeight
    // Wanted top-left corner of the panel in the parent's coordinates.
    signal dragged(real x, real y)
    signal copyRequested(string path)
    signal openRequested(string path)
    signal closeRequested

    function focusSearch() {
        field.forceActiveFocus();
    }
    function caption(entry) {
        if (entry.match)
            return entry.match;
        return Qt.formatDateTime(new Date(entry.time), 'd MMM, HH:mm');
    }

    width: panelWidth
    height: panelHeight
    extent: Metrics.radiusCard
    fill: Theme.tokens.surface
    edge: Theme.tokens.layerWell
    clipContent: false
    onVisibleChanged: {
        if (!visible)
            query = '';
    }

    Item {
        id: grip
        x: root.padding
        y: root.padding
        width: root.width - 2 * root.padding
        height: Metrics.controlSmall
        Accessible.name: root.services.text('Move panel')
        PentadIcon {
            id: gripIcon
            x: Metrics.space1
            anchors.verticalCenter: parent.verticalCenter
            source: Qt.resolvedUrl('../../assets/icons/material/screenshot/history-symbolic.svg')
            pixelSize: Metrics.exposedIcon
            color: Theme.tokens.textMuted
        }
        PentadText {
            anchors.verticalCenter: parent.verticalCenter
            x: gripIcon.x + gripIcon.width + Metrics.space2
            text: root.services.text('Captures')
            color: Theme.tokens.textMuted
        }
        PentadText {
            anchors.verticalCenter: parent.verticalCenter
            x: closeButton.x - width - Metrics.space2
            visible: root.total > 0
            role: 'caption'
            font.features: ({
                    'tnum': 1
                })
            text: root.query ? root.results.length + ' / ' + root.total : root.total
            color: Theme.tokens.textMuted
        }
        MouseArea {
            property point grab: Qt.point(0, 0)
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: function (mouse) {
                grab = mapToItem(root, mouse.x, mouse.y);
            }
            onPositionChanged: function (mouse) {
                if (!pressed || !root.parent)
                    return;
                const p = mapToItem(root.parent, mouse.x, mouse.y);
                root.dragged(p.x - grab.x, p.y - grab.y);
            }
        }
        ScreenshotIconButton {
            id: closeButton
            x: parent.width - width
            anchors.verticalCenter: parent.verticalCenter
            iconSource: Qt.resolvedUrl('../../assets/icons/material/media/close-symbolic.svg')
            accessibleName: root.services.text('Close')
            onClicked: root.closeRequested()
        }
    }

    PentadTextField {
        id: field
        objectName: 'capture-history-search'
        x: root.padding
        y: grip.y + grip.height + Metrics.space2
        width: root.width - 2 * root.padding
        implicitHeight: Metrics.controlSmall
        capsule: true
        fill: Theme.tokens.surfaceRaised
        placeholderText: root.services.text('Search text in captures')
        text: root.query
        onTextEdited: root.query = text
        Keys.onEscapePressed: {
            if (root.query)
                root.query = '';
            else
                root.closeRequested();
        }
    }

    PentadText {
        visible: root.results.length === 0
        x: root.padding + Metrics.space1
        y: list.y
        width: list.width - 2 * Metrics.space1
        height: root.listHeight
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        color: Theme.tokens.textMuted
        text: root.total === 0 ? root.services.text('Saved captures appear here') : root.services.text('No capture has this text')
    }

    Flickable {
        id: list
        x: root.padding
        y: field.y + field.height + Metrics.space2
        width: root.width - 2 * root.padding
        height: root.listHeight
        contentHeight: grid.height
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        Grid {
            id: grid
            width: list.width
            columns: root.columns
            spacing: Metrics.space2
            Repeater {
                model: root.results
                delegate: Item {
                    id: cell
                    required property var modelData
                    readonly property bool hovered: cellArea.containsMouse || openButton.hovered
                    // Nothing here takes focus from a press, so focus on a cell came from the keyboard.
                    readonly property bool reached: activeFocus || openButton.activeFocus
                    property string lastPreviewPath: ''
                    // A preview can fail even though the original file can still be opened.
                    readonly property bool previewUnavailable: thumbnail.status === Image.Error
                        || thumbnail.status === Image.Null && !modelData.path
                    readonly property bool keepingPreview: thumbnail.status === Image.Loading && lastPreviewPath === modelData.path
                    readonly property bool previewPending: thumbnail.status === Image.Loading && !keepingPreview
                    readonly property string previewMessage: previewUnavailable ? root.services.text('Preview unavailable')
                        : previewPending ? root.services.text('Loading…') : ''
                    width: root.cellWidth
                    height: root.cellHeight
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: root.caption(modelData)
                    Accessible.description: [cell.previewMessage, root.services.text('Copy')].filter(Boolean).join('  ·  ')
                    Accessible.focusable: true
                    Accessible.onPressAction: root.copyRequested(modelData.path)
                    Keys.onReturnPressed: root.copyRequested(modelData.path)
                    Keys.onEnterPressed: root.copyRequested(modelData.path)
                    Keys.onSpacePressed: root.copyRequested(modelData.path)
                    Keys.onEscapePressed: root.closeRequested()
                    onReachedChanged: {
                        if (!reached)
                            return;
                        if (y < list.contentY)
                            list.contentY = y;
                        else if (y + height > list.contentY + list.height)
                            list.contentY = y + height - list.height;
                    }
                    Rectangle {
                        id: frame
                        width: parent.width
                        height: root.thumbHeight
                        radius: Metrics.radiusMedium
                        color: Theme.tokens.surfaceRaised
                        border.width: cell.activeFocus ? Metrics.focusRing : 1
                        border.color: cell.hovered || cell.activeFocus ? Theme.tokens.accent : Theme.tokens.layerWell
                        clip: true
                        Image {
                            id: thumbnail
                            anchors.fill: parent
                            anchors.margins: frame.border.width
                            source: Files.fileUri(cell.modelData.path)
                            sourceSize.width: 2 * root.cellWidth
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                            // Keep a decoded image during a refresh of this capture, never while
                            // showing the name and actions for a different file.
                            retainWhileLoading: true
                            visible: status === Image.Ready || cell.keepingPreview
                            onStatusChanged: if (status === Image.Ready) cell.lastPreviewPath = cell.modelData.path
                        }
                        PentadProgressRing {
                            objectName: 'capture-history-preview-pending'
                            anchors.centerIn: parent
                            visible: cell.previewPending
                            width: Metrics.statusIcon
                            height: width
                            Accessible.ignored: true
                        }
                        Column {
                            objectName: 'capture-history-preview-unavailable'
                            anchors.centerIn: parent
                            width: Math.max(0, frame.width - 2 * Metrics.space2)
                            spacing: Metrics.space1
                            visible: cell.previewUnavailable
                            PentadIcon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                source: Qt.resolvedUrl('../../assets/icons/material/screenshot/visibility-off-symbolic.svg')
                                pixelSize: Metrics.panelIcon
                                color: Theme.tokens.textMuted
                                Accessible.ignored: true
                            }
                            PentadText {
                                width: parent.width
                                role: 'caption'
                                color: Theme.tokens.textMuted
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                text: root.services.text('Unavailable')
                                Accessible.ignored: true
                            }
                        }
                    }
                    PentadText {
                        y: root.thumbHeight
                        width: parent.width
                        height: Metrics.controlSmall
                        verticalAlignment: Text.AlignVCenter
                        role: 'caption'
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                        color: cell.modelData.match ? Theme.tokens.text : Theme.tokens.textMuted
                        text: root.caption(cell.modelData)
                    }
                    MouseArea {
                        id: cellArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.copyRequested(cell.modelData.path)
                    }
                    ScreenshotIconButton {
                        id: openButton
                        visible: cell.hovered || cell.reached
                        x: frame.width - width - Metrics.space1
                        y: Metrics.space1
                        iconSource: Qt.resolvedUrl('../../assets/icons/material/stash/open-in-new-symbolic.svg')
                        accessibleName: root.services.text('Open')
                        onClicked: root.openRequested(cell.modelData.path)
                    }
                }
            }
        }
    }
}
