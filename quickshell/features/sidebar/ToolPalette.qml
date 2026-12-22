pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools

PentadPopup {
    id: root
    required property var sidebar
    required property var services
    required property var entries
    required property var favorites
    required property var recent
    required property var describeTool
    required property var toolSymbol
    property Item restoreItem: null
    property Item dragRow: null
    property point lastPointer: Qt.point(-1, -1)
    readonly property alias searchField: find
    signal toolChosen(string toolId)
    popupType: Popup.Item
    modal: true
    dim: false
    padding: Metrics.space3
    // Derive the labels and aliases only while the launcher is open, not when the
    // drawer preloads. Searching here never writes to the Ask Pentad draft.
    readonly property var available: visible ? entries.filter(entry => entry.manifest.tool.execution !== 'ai') : []
    readonly property var searchable: !find.text.trim() ? available : available.map(entry => {
        const manifest = entry.manifest;
        const tool = manifest.tool;
        const name = root.t(manifest.name);
        return { manifest: Object.assign({}, manifest, { name,
            tool: Object.assign({}, tool, { keywords: (tool.keywords || []).concat(
                [manifest.name, root.t(tool.category, { context: 'tool category' }), root.describeTool(manifest)]) }) }) };
    })
    readonly property var rows: !find.text.trim()
        ? Tools.catalogRows(available, { sectioned: true })
        : Tools.catalogRows(Tools.searchTools(searchable, find.text, { favorites, recent }))
    function t(source, args) { return services.text(source, args); }
    function openFrom(button) {
        restoreItem = button;
        open();
    }
    function dismiss(restore) {
        if (!restore) restoreItem = null;
        close();
    }
    function launch(index) {
        if (index < 0 || index >= rows.length) return;
        const id = rows[index].manifest.id;
        dismiss(false);
        toolChosen(id);
    }
    function move(delta) {
        if (!resultList.count) return;
        resultList.currentIndex = Math.max(0, Math.min(resultList.count - 1, resultList.currentIndex + delta));
        resultList.positionViewAtIndex(resultList.currentIndex, ListView.Contain);
    }
    function pickPointer(index, position) {
        // Scrolling can replace the item under a stationary mouse. Keep the
        // keyboard selection until the pointer actually moves again.
        if (position.x === lastPointer.x && position.y === lastPointer.y) return;
        lastPointer = position;
        resultList.currentIndex = index;
    }
    onAboutToShow: {
        lastPointer = Qt.point(-1, -1);
        find.clear();
    }
    onOpened: {
        resultList.currentIndex = rows.length > 0 ? 0 : -1;
        resultList.positionViewAtBeginning();
        find.forceActiveFocus(Qt.ShortcutFocusReason);
    }
    onClosed: {
        const button = restoreItem;
        restoreItem = null;
        if (button && button.visible && button.enabled)
            button.forceActiveFocus(Qt.TabFocusReason);
    }

    Shortcut {
        sequence: 'Ctrl+F'
        enabled: root.visible
        onActivated: {
            find.forceActiveFocus(Qt.ShortcutFocusReason);
            find.selectAll();
        }
    }

    contentItem: Item {
        // Accept entry through the padding/header so a file manager keeps sending moves when
        // the pointer later reaches a row. A release in empty space does not launch anything.
        DropArea {
            anchors { fill: parent; margins: -root.padding }
            onEntered: function(drag) { root.sidebar.offer(drag, root.sidebar.generalAccepts(root.sidebar.dragInfo(drag))); }
            onDropped: function(drop) { drop.accepted = false; }
        }
        Item {
            id: heading
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: Metrics.controlMedium
            PentadText {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter; leftMargin: Metrics.space1 }
                text: root.t('All tools')
                role: 'section'
                color: Theme.tokens.textStrong
                font.weight: Font.DemiBold
            }
            PentadButton {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                objectName: 'sidebar-tool-palette-close'
                width: Metrics.controlSmall
                controlHeight: Metrics.controlSmall
                restFill: 'transparent'
                iconSource: Qt.resolvedUrl('../../assets/icons/material/media/close-symbolic.svg')
                iconSize: Metrics.panelIcon
                accessibleName: root.t('Close')
                onClicked: root.dismiss(true)
                Keys.onReturnPressed: event => { if (!event.isAutoRepeat) root.dismiss(true); }
                Keys.onEnterPressed: event => { if (!event.isAutoRepeat) root.dismiss(true); }
            }
        }
        PentadTextField {
            id: find
            objectName: 'sidebar-tool-palette-search'
            anchors { top: heading.bottom; topMargin: Metrics.space2; left: parent.left; right: parent.right }
            fill: Theme.tokens.surfaceOverlay
            placeholderText: root.t('Find a tool or action…')
            accessibleName: root.t('Search tools by name, category or keyword')
            Keys.onDownPressed: root.move(1)
            Keys.onUpPressed: root.move(-1)
            Keys.onReturnPressed: event => { if (!event.isAutoRepeat) root.launch(resultList.currentIndex); }
            Keys.onEnterPressed: event => { if (!event.isAutoRepeat) root.launch(resultList.currentIndex); }
            Keys.onEscapePressed: root.dismiss(true)
            onTextChanged: {
                resultList.currentIndex = root.rows.length ? 0 : -1;
                resultList.positionViewAtBeginning();
            }
        }
        ListView {
            id: resultList
            objectName: 'sidebar-tool-palette-results'
            anchors { top: find.bottom; topMargin: Metrics.space2; bottom: parent.bottom; left: parent.left; right: parent.right }
            clip: true
            model: root.rows
            spacing: Metrics.space1
            boundsBehavior: Flickable.StopAtBounds
            section.property: 'section'
            section.delegate: Item {
                required property string section
                width: resultList.width
                height: Metrics.controlSmall
                PentadText {
                    anchors { left: parent.left; leftMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                    text: root.t(parent.section, { context: 'tool category' })
                    role: 'caption'
                    color: Theme.tokens.textMuted
                    font.weight: Font.Medium
                }
            }
            onCountChanged: if (count && currentIndex < 0) currentIndex = 0
            ScrollBar.vertical: ScrollBar {
                id: scrollBar
                policy: ScrollBar.AsNeeded
                implicitWidth: Metrics.space2
                contentItem: Rectangle {
                    implicitWidth: Metrics.space1
                    implicitHeight: Metrics.controlMedium
                    radius: Metrics.radiusPill
                    color: scrollBar.pressed ? Theme.tokens.accent
                        : scrollBar.hovered ? Theme.tokens.textFaint : Theme.tokens.layerHandle
                    opacity: scrollBar.active ? 1 : 0
                }
            }
            delegate: AbstractButton {
                id: row
                required property var modelData
                required property int index
                readonly property var manifest: modelData.manifest
                readonly property bool networkDependent: manifest.tool.execution === 'network'
                readonly property string description: root.describeTool(manifest)
                readonly property bool highlighted: root.dragRow ? root.dragRow === row : ListView.isCurrentItem && find.activeFocus
                objectName: 'sidebar-tool-palette-row-' + manifest.id
                width: ListView.view.width - Metrics.space1
                height: Math.max(Metrics.controlLarge, lines.implicitHeight + 2 * Metrics.space1)
                padding: 0
                hoverEnabled: true
                // The search field owns Up/Down + Enter; don't add 15 stops to Tab.
                focusPolicy: Qt.NoFocus
                Accessible.name: root.t(manifest.name)
                Accessible.description: networkDependent
                    ? [description, root.t('Uses network')].filter(Boolean).join(' · ') : description
                onClicked: root.launch(index)
                onPressed: resultList.currentIndex = index
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton
                    cursorShape: Qt.PointingHandCursor
                    onPositionChanged: mouse => root.pickPointer(row.index, mapToItem(null, mouse.x, mouse.y))
                }
                // Keep the modal list under the pointer. A drag previews a row; only a release
                // routes the file to it. An ordinary click/keyboard activation still launches empty.
                DropArea {
                    id: rowDrop
                    objectName: 'sidebar-tool-palette-drop-' + row.manifest.id
                    anchors.fill: parent
                    onEntered: function(drag) {
                        root.sidebar.offer(drag, root.sidebar.toolAccepts(row.manifest.id, root.sidebar.dragInfo(drag)));
                    }
                    onContainsDragChanged: {
                        if (containsDrag) root.dragRow = row;
                        else if (root.dragRow === row) root.dragRow = null;
                    }
                    function receive(drop) {
                        const accepted = root.sidebar.dropOnTile(drop, { toolId: row.manifest.id }, rowDrop);
                        if (accepted) root.dismiss(false);
                        return accepted;
                    }
                    onDropped: drop => rowDrop.receive(drop)
                }
                background: ContinuousSurface {
                    fill: row.down ? Theme.tokens.layerPressed
                        : row.highlighted ? Theme.tokens.layerHover : 'transparent'
                    extent: Metrics.radiusSmall
                }
                contentItem: Item {
                    PentadIcon {
                        id: glyph
                        anchors { left: parent.left; leftMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                        source: Qt.resolvedUrl('../../assets/icons/material/' + root.toolSymbol(row.manifest.id) + '-symbolic.svg')
                        pixelSize: Metrics.panelIcon
                        color: Theme.tokens.textMuted
                        Accessible.ignored: true
                    }
                    Column {
                        id: lines
                        anchors {
                            left: glyph.right; leftMargin: Metrics.space2
                            right: networkMark.visible ? networkMark.left : parent.right; rightMargin: Metrics.space2
                            verticalCenter: parent.verticalCenter
                        }
                        PentadText {
                            width: parent.width
                            text: row.Accessible.name
                            color: Theme.tokens.textStrong
                            font.weight: Font.Medium
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            Accessible.ignored: true
                        }
                        PentadText {
                            width: parent.width
                            text: row.description
                            role: 'caption'
                            color: Theme.tokens.textMuted
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            Accessible.ignored: true
                        }
                    }
                    PentadIcon {
                        id: networkMark
                        objectName: 'sidebar-tool-network'
                        anchors { right: parent.right; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                        visible: row.networkDependent
                        source: Qt.resolvedUrl('../../assets/icons/material/network/public-symbolic.svg')
                        pixelSize: Metrics.panelIcon
                        color: Theme.tokens.textMuted
                        Accessible.ignored: true
                        HoverHandler { id: networkHover }
                        PentadToolTip {
                            visible: networkHover.hovered
                            text: root.t('Uses network')
                        }
                    }
                }
            }
        }
        PentadText {
            anchors { top: find.bottom; topMargin: Metrics.space4; left: parent.left; right: parent.right }
            visible: !resultList.count
            text: root.t(find.text.trim() ? 'No tools found' : 'No tools yet.')
            horizontalAlignment: Text.AlignHCenter
            color: Theme.tokens.textMuted
        }
    }
}
