pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components

// Reviewing the picked area never copies it or opens a site. Only the single confirmation does.
ContinuousSurface {
    id: root
    required property var services
    property var engines: []
    property var selected: ({})
    readonly property int padding: Metrics.space2
    readonly property var chosen: engines.filter(engine => selected[engine.id] === true).map(engine => engine.id)
    readonly property real panelWidth: Math.min(288, Math.max(1, parent ? parent.width - 16 : 288))
    readonly property real fixedHeight: 2 * padding + grip.height + footer.height + action.height + 2 * Metrics.space2
    readonly property real listHeight: Math.max(0, Math.min(rows.height, (parent ? parent.height - 16 : 460) - fixedHeight))
    readonly property real panelHeight: fixedHeight + listHeight
    signal dragged(real x, real y)
    signal searchRequested(var ids)
    signal cancelRequested

    function resetChoice() {
        const first = {};
        for (const engine of engines)
            if (engine.preferred === true)
                first[engine.id] = true;
        selected = first;
        if (viewport)
            viewport.contentY = 0;
    }
    function toggle(id) {
        const next = Object.assign({}, selected);
        next[id] = !next[id];
        selected = next;
    }
    onEnginesChanged: resetChoice()
    onVisibleChanged: resetChoice()
    width: panelWidth
    height: panelHeight
    extent: Metrics.radiusCard
    fill: Theme.tokens.surface
    edge: Theme.tokens.layerWell
    clipContent: false

    Column {
        x: root.padding
        y: root.padding
        width: root.width - 2 * root.padding

        Item {
            id: grip
            width: parent.width
            height: Metrics.controlSmall
            Accessible.name: root.services.text('Move panel')
            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: Metrics.space1
                spacing: Metrics.space2
                PentadIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    source: Qt.resolvedUrl('../../assets/icons/material/image-search-symbolic.svg')
                    pixelSize: Metrics.exposedIcon
                    color: Theme.tokens.textMuted
                }
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.services.text('Search by image')
                }
            }
            MouseArea {
                id: gripArea
                property point grab: Qt.point(0, 0)
                anchors.fill: parent
                anchors.rightMargin: closeButton.width
                hoverEnabled: true
                preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPressed: function (mouse) { grab = mapToItem(root, mouse.x, mouse.y); }
                onPositionChanged: function (mouse) {
                    if (!pressed || !root.parent)
                        return;
                    const p = mapToItem(root.parent, mouse.x, mouse.y);
                    root.dragged(p.x - grab.x, p.y - grab.y);
                }
            }
            ScreenshotIconButton {
                id: closeButton
                objectName: 'image-search-cancel'
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                accessibleName: root.services.text('Cancel')
                iconSource: Qt.resolvedUrl('../../assets/icons/material/close-symbolic.svg')
                onClicked: root.cancelRequested()
            }
        }

        Flickable {
            id: viewport
            objectName: 'image-search-options'
            width: parent.width
            height: root.listHeight
            contentHeight: rows.height
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            interactive: contentHeight > height

            Column {
                id: rows
                width: viewport.width
                Repeater {
                    model: root.engines
                    delegate: Item {
                        id: row
                        required property var modelData
                        readonly property bool checked: root.selected[modelData.id] === true
                        readonly property string transfer: modelData.sendsImage
                            ? root.services.text('Auto-upload · {host}', { host: modelData.host })
                            : root.services.text('Open only · {host}', { host: modelData.host })
                        objectName: 'image-search-site-' + modelData.id
                        width: rows.width
                        height: Math.max(Metrics.controlSmall, labels.implicitHeight + 2 * Metrics.space1)
                        activeFocusOnTab: true
                        Accessible.role: Accessible.CheckBox
                        Accessible.name: row.modelData.name
                        Accessible.description: row.transfer
                        Accessible.checkable: true
                        Accessible.checked: row.checked
                        Accessible.focusable: true
                        Accessible.onPressAction: root.toggle(row.modelData.id)
                        Accessible.onToggleAction: root.toggle(row.modelData.id)
                        Keys.onSpacePressed: root.toggle(row.modelData.id)
                        Keys.onReturnPressed: root.toggle(row.modelData.id)
                        Keys.onEnterPressed: root.toggle(row.modelData.id)
                        onActiveFocusChanged: {
                            if (!activeFocus)
                                return;
                            if (y < viewport.contentY)
                                viewport.contentY = y;
                            else if (y + height > viewport.contentY + viewport.height)
                                viewport.contentY = y + height - viewport.height;
                        }
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 1
                            radius: Metrics.radiusSmall
                            color: row.activeFocus ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.accent, 0.24))
                                : rowArea.pressed || row.checked ? Theme.tokens.surfaceRaised
                                : rowArea.containsMouse ? Theme.tokens.surfaceOverlay : 'transparent'
                        }
                        Rectangle {
                            id: box
                            x: Metrics.space2
                            anchors.verticalCenter: parent.verticalCenter
                            width: 18
                            height: width
                            radius: Metrics.radiusSmall
                            color: row.checked ? Theme.tokens.accent : Theme.tokens.surfaceOverlay
                            PentadIcon {
                                anchors.centerIn: parent
                                visible: row.checked
                                source: Qt.resolvedUrl('../../assets/icons/material/controls/check-symbolic.svg')
                                pixelSize: 14
                                color: Theme.tokens.onAccent
                            }
                        }
                        Column {
                            id: labels
                            anchors.verticalCenter: parent.verticalCenter
                            x: box.x + box.width + Metrics.space2
                            width: row.width - x - transferIcon.width - 2 * Metrics.space2
                            PentadText {
                                width: parent.width
                                text: row.modelData.name
                                wrapMode: Text.Wrap
                            }
                            PentadText {
                                width: parent.width
                                text: row.transfer
                                role: 'caption'
                                color: Theme.tokens.textMuted
                                wrapMode: Text.Wrap
                            }
                        }
                        PentadIcon {
                            id: transferIcon
                            anchors.right: parent.right
                            anchors.rightMargin: Metrics.space2
                            anchors.verticalCenter: parent.verticalCenter
                            source: row.modelData.sendsImage ? Qt.resolvedUrl('../../assets/icons/material/media/cloud-upload-symbolic.svg')
                                : Qt.resolvedUrl('../../assets/icons/material/updates/open-in-new-symbolic.svg')
                            pixelSize: Metrics.exposedIcon
                            color: row.checked ? Theme.tokens.accent : Theme.tokens.textMuted
                        }
                        MouseArea {
                            id: rowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggle(row.modelData.id)
                        }
                    }
                }
            }
        }

        Item { width: 1; height: Metrics.space2 }
        PentadText {
            id: footer
            objectName: 'image-search-clipboard'
            width: parent.width
            role: 'caption'
            color: Theme.tokens.textMuted
            wrapMode: Text.Wrap
            text: root.services.text('Copies the selected area to the clipboard. Paste it yourself on open-only sites.')
        }
        Item { width: 1; height: Metrics.space2 }
        ScreenshotIconButton {
            id: action
            objectName: 'image-search-confirm'
            width: parent.width
            requestedEnabled: root.chosen.length > 0
            emphasized: enabled
            text: root.chosen.length ? root.services.text('Search with {count}', { count: root.chosen.length }) : root.services.text('Search')
            Accessible.description: footer.text
            iconSource: Qt.resolvedUrl('../../assets/icons/material/media/search-symbolic.svg')
            onClicked: {
                if (root.chosen.length)
                    root.searchRequested(root.chosen);
            }
        }
    }
}
