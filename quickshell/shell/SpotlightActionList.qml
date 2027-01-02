pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../logic/spotlight-presentation.mjs' as Presentation

ListView {
    id: list
    objectName: 'spotlight-action-list'
    required property var services
    required property var keyLabel
    required property var capture
    property string category: ''
    property bool busy: false
    readonly property bool rtl: Qt.application.layoutDirection === Qt.RightToLeft
    signal chosen(var receipt)
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    highlightRangeMode: ListView.NoHighlightRange
    keyNavigationEnabled: false
    reuseItems: true
    ScrollBar.vertical: ScrollBar { id: scrollbar; policy: ScrollBar.AsNeeded }
    onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
    function indexAtScenePoint(point) {
        const local = mapFromItem(null, point);
        if (!contains(local) || (scrollbar.visible && scrollbar.contains(scrollbar.mapFromItem(null, point)))) return -1;
        const index = indexAt(local.x + contentX, local.y + contentY);
        const item = index >= 0 ? itemAtIndex(index) : null;
        return item && item.actionContains(point) ? index : -1;
    }
    function provenance(row) {
        return !row.ownerId ? '' : row.ownerId + (row.fields?.includes('path') ? ' · ' + services.text('File path')
            : row.fields?.includes('desktopId') ? ' · ' + services.text('App ID') : '');
    }
    function glyph(row) {
        const icon = ({
            primary: category === 'clipboard' ? 'tools/input-symbolic.svg' : 'stash/open-in-new-symbolic.svg',
            details: 'screenshot/visibility-symbolic.svg',
            reveal: 'tools/folder-open-symbolic.svg',
            'copy-path': 'screenshot/content-copy-symbolic.svg', copy: 'screenshot/content-copy-symbolic.svg',
            paste: 'tools/input-symbolic.svg', delete: 'tools/delete-symbolic.svg',
            pin: 'stash/push-pin-symbolic.svg', 'new-window': 'stash/open-in-new-symbolic.svg',
            'launch-profiles': 'tools/lock-symbolic.svg', 'find-package': 'media/search-symbolic.svg'
        })[row.id] || 'tools/extension-symbolic.svg';
        return Qt.resolvedUrl('../assets/icons/material/' + icon);
    }
    delegate: Item {
        id: entry
        required property var modelData
        required property int index
        readonly property string detail: list.provenance(modelData)
        readonly property bool divided: index > 0 && Presentation.actionGroup(modelData, list.category)
            !== Presentation.actionGroup(list.model[index - 1], list.category)
        readonly property int gap: divided ? Metrics.space2 + 1 : 0
        width: list.width
        height: gap + (detail ? 47 : 34)
        function actionContains(point) { return action.contains(action.mapFromItem(null, point)); }
        Rectangle {
            visible: entry.divided
            x: Metrics.space2; width: Math.max(0, parent.width - 2 * x)
            y: Math.floor(entry.gap / 2); height: 1
            color: Theme.tokens.layerTrack
        }
        ItemDelegate {
            id: action
            readonly property bool selected: entry.index === list.currentIndex
            property var pressedRow: null
            objectName: 'spotlight-menu-action-' + entry.modelData.id
            y: entry.gap; width: parent.width; height: parent.height - y
            hoverEnabled: true; focusPolicy: Qt.NoFocus
            Accessible.name: entry.modelData.label
            Accessible.description: entry.detail
            Accessible.selectable: true
            Accessible.selected: selected
            Accessible.onPressAction: { const exact = list.capture(entry.modelData); if (exact) list.chosen(exact); }
            enabled: !list.busy
            leftPadding: Metrics.space2; rightPadding: Metrics.space2; topPadding: 0; bottomPadding: 0
            onPressed: pressedRow = list.capture(entry.modelData)
            onCanceled: pressedRow = null
            onClicked: { const exact = pressedRow; pressedRow = null; if (exact) list.chosen(exact); }
            HoverHandler { cursorShape: action.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
            contentItem: Item {
                readonly property int glyphSlot: width >= 100 ? 24 : 0
                readonly property int trailing: shortcut.visible ? shortcut.width + Metrics.space2 : 0
                readonly property int textRoom: Math.max(0, width - glyphSlot - trailing)
                PentadIcon {
                    id: icon
                    objectName: 'spotlight-action-icon-' + entry.modelData.id
                    x: list.rtl ? parent.width - 18 : 2
                    anchors.verticalCenter: parent.verticalCenter
                    visible: parent.glyphSlot > 0
                    pixelSize: Metrics.panelIcon
                    source: list.glyph(entry.modelData)
                    color: entry.modelData.id === 'delete' ? Theme.tokens.error : Theme.tokens.textMuted
                }
                Column {
                    x: list.rtl ? parent.trailing : parent.glyphSlot
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.textRoom
                    PentadText {
                        objectName: 'spotlight-action-label-' + entry.modelData.id
                        width: parent.width
                        text: entry.modelData.label
                        color: entry.modelData.id === 'delete' ? Theme.tokens.error : action.selected ? Theme.tokens.text : Theme.tokens.textStrong
                        textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                    }
                    PentadText {
                        width: parent.width
                        visible: !!entry.detail; text: entry.detail
                        role: 'caption'; color: Theme.tokens.textMuted
                        textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                    }
                }
                Row {
                    id: shortcut
                    objectName: 'spotlight-action-keycaps-' + entry.modelData.id
                    x: list.rtl ? 0 : parent.width - width
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property var parts: String(entry.modelData.shortcut || '').split('+').filter(Boolean)
                    visible: parts.length > 0 && implicitWidth + parent.glyphSlot + 58 < parent.width
                    spacing: Metrics.space1
                    Repeater {
                        model: shortcut.parts
                        Rectangle {
                            required property string modelData
                            width: Math.max(18, label.implicitWidth + 8); height: 20; radius: Metrics.radiusSmall
                            color: Theme.tokens.layerWell
                            PentadText {
                                id: label
                                anchors.centerIn: parent
                                text: list.keyLabel(parent.modelData)
                                role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                            }
                        }
                    }
                }
            }
            background: ContinuousSurface {
                x: Metrics.space1; y: 1; width: Math.max(0, action.width - 2 * x); height: Math.max(0, action.height - 2 * y)
                extent: Metrics.radiusRow; clipContent: false
                visible: action.selected
                fill: Theme.tokens.layerSelected
            }
        }
        ListView.onPooled: action.pressedRow = null
    }
}
