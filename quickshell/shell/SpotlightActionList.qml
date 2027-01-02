pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

ListView {
    id: list
    required property var services
    required property var keyLabel
    required property var capture
    property bool busy: false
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
        return indexAt(local.x + contentX, local.y + contentY);
    }
    function provenance(row) {
        return !row.ownerId ? '' : row.ownerId + (row.fields?.includes('path') ? ' · ' + services.text('File path')
            : row.fields?.includes('desktopId') ? ' · ' + services.text('App ID') : '');
    }
    delegate: ItemDelegate {
        id: action
        required property var modelData
        required property int index
        readonly property string detail: list.provenance(modelData)
        readonly property bool selected: index === list.currentIndex
        property var pressedRow: null
        objectName: 'spotlight-menu-action-' + modelData.id
        width: list.width; height: detail ? 47 : 34
        hoverEnabled: true; focusPolicy: Qt.NoFocus
        Accessible.name: modelData.label
        Accessible.selectable: true
        Accessible.selected: action.selected
        Accessible.description: detail
        Accessible.onPressAction: { const exact = list.capture(modelData); if (exact) list.chosen(exact); }
        enabled: !list.busy
        leftPadding: Metrics.space3; rightPadding: Metrics.space2; topPadding: 0; bottomPadding: 0
        onPressed: pressedRow = list.capture(modelData)
        onCanceled: pressedRow = null
        onClicked: { const exact = pressedRow; pressedRow = null; if (exact) list.chosen(exact); }
        ListView.onPooled: pressedRow = null
        HoverHandler { cursorShape: action.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
        contentItem: Item {
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, parent.width - (shortcut.visible ? shortcut.width + 12 : 0))
                PentadText {
                    width: parent.width
                    text: action.modelData.label
                    color: action.modelData.id === 'delete' ? Theme.tokens.error : action.selected ? Theme.tokens.text : Theme.tokens.textStrong
                    textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                }
                PentadText {
                    width: parent.width
                    visible: !!action.detail; text: action.detail
                    role: 'caption'; color: Theme.tokens.textMuted
                    textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                }
            }
            Rectangle {
                id: shortcut
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                visible: !!label.text
                width: Math.max(22, label.implicitWidth + 12); height: 20; radius: height / 2
                color: Theme.tokens.layerWell
                PentadText {
                    id: label
                    anchors.centerIn: parent
                    text: list.keyLabel(action.modelData.shortcut)
                    role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                }
            }
        }
        background: ContinuousSurface {
            x: Metrics.space1; y: x; width: action.width - 2 * x; height: action.height - 2 * y
            extent: Metrics.radiusLarge - 6; clipContent: false
            visible: action.selected
            fill: Theme.tokens.layerSelected
        }
    }
}
