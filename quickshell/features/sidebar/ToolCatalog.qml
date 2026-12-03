pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools
import '../../logic/file-tools.mjs' as Files

Item {
    id: root
    required property var sidebar
    readonly property var state: sidebar.toolState
    readonly property var entries: sidebar.visibleTools
    // At rest the catalog reads as sections under pinned tiles and recent results; any filter flattens it.
    readonly property bool resting: !state.searchQuery && state.catalogView === 'all' && !state.catalogCategory && !state.pendingInput
    readonly property var rows: Tools.catalogRows(entries, { sectioned: resting })
    readonly property var pendingTiles: state.pendingInput ? Files.quickActions(state.pendingInput.value || [], sidebar.toolIds) : []
    readonly property var pinned: resting ? Tools.pinnedTools(sidebar.toolEntries, state.favorites, state.recent)
        .map(entry => ({ toolId: entry.manifest.id, label: root.t(entry.manifest.name), symbol: sidebar.toolSymbol(entry.manifest.id), purpose: root.t(sidebar.toolPurpose(entry.manifest)) })) : []
    readonly property var history: resting && sidebar.services.fileTools ? sidebar.services.fileTools.history : []
    readonly property var categories: Tools.orderedCategories(sidebar.toolEntries.map(entry => entry.manifest.tool.category))
    readonly property alias listView: results
    readonly property alias searchField: search
    property bool keyboardSelection: false
    // Something is dragged over the drawer: the drop plan takes the whole catalog, with only the
    // tools that take the input (DropPlanView).
    readonly property bool dragging: !!sidebar.dragHover.mime
    // The tools are a sheet under the info widgets. At rest it shows the search and the pinned
    // tiles; it opens over the widgets for the whole catalog, and stays open while it is in use.
    property bool expanded: false
    readonly property bool open: !sidebar.hasGlance || expanded || !resting || search.activeFocus || !!search.text
    // Over the widgets: the sheet is open or the drop plan is shown.
    readonly property bool covering: open || dragging
    readonly property real restingHeight: sidebar.hasGlance ? sheetTop.implicitHeight + restingTools.implicitHeight : height
    objectName: 'sidebar-catalog'

    function collapse() {
        expanded = false;
        state.searchQuery = '';
        state.catalogView = 'all';
        state.catalogCategory = '';
        search.focus = false;
    }
    // Filter chips: the views, then the categories. One is chosen at a time.
    readonly property var chipModel: [{ id: 'all', kind: 'view', text: t('All', { context: 'tool view' }) }]
        .concat(state.favorites.length || state.catalogView === 'favorites' ? [{ id: 'favorites', kind: 'view', text: t('Favorites') }] : [])
        .concat(state.recent.length || state.catalogView === 'recent' ? [{ id: 'recent', kind: 'view', text: t('Recent') }] : [])
        .concat(categories.map(category => ({ id: category, kind: 'category', text: t(category, { context: 'tool category' }) })))
    function chipChecked(chip) {
        return chip.kind === 'category' ? state.catalogCategory === chip.id : !state.catalogCategory && state.catalogView === chip.id;
    }
    function chooseChip(chip) {
        if (chip.kind === 'category') {
            state.catalogView = 'all';
            state.catalogCategory = state.catalogCategory === chip.id ? '' : chip.id;
        } else {
            state.catalogCategory = '';
            state.catalogView = chip.id;
        }
    }
    function resetFilters() {
        state.searchQuery = '';
        state.catalogView = 'all';
        state.catalogCategory = '';
        search.forceActiveFocus();
    }
    function moveSelection(delta) {
        if (!results.count) return;
        keyboardSelection = true;
        results.currentIndex = Math.max(0, Math.min(results.count - 1, results.currentIndex + delta));
        results.positionViewAtIndex(results.currentIndex, ListView.Contain);
    }
    function openCurrent() {
        if (results.currentIndex >= 0 && results.currentIndex < rows.length) openTool(rows[results.currentIndex].manifest.id);
    }
    function openTool(id) {
        // Stored relative to the list origin: the pinned/recent header gives the list a negative originY.
        state.catalogScrollY = results.contentY - results.originY;
        state.selectTool(id, !!sidebar.toolState.pendingInput);
    }
    function t(source, args) { const services = sidebar.services; return services && typeof services.text === 'function' ? services.text(source, args) : source; }
    function plural(count, one, other) {
        const services = sidebar.services;
        if (services && typeof services.plural === 'function') return services.plural(count, one, other);
        return (count === 1 ? one : other).replace('{count}', String(count));
    }
    function description(manifest) { return t(sidebar.toolPurpose(manifest)); }
    function symbol(id) { return sidebar.toolSymbol(id); }
    onVisibleChanged: if (visible) Qt.callLater(function() {
        results.contentY = Math.max(results.originY, Math.min(results.originY + state.catalogScrollY,
            results.originY + Math.max(0, results.contentHeight - results.height)));
    });
    Shortcut {
        sequence: 'Ctrl+F'
        enabled: root.visible
        onActivated: { root.expanded = true; search.forceActiveFocus(); search.selectAll(); }
    }
    component Glyph: PentadIcon {
        property string symbol: ''
        source: symbol ? Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg') : ''
        pixelSize: Metrics.statusIcon
        color: Theme.tokens.textMuted
        Accessible.ignored: true
    }
    // The drop plan replaces the catalog while something is dragged over the drawer.
    DropPlanView {
        objectName: 'sidebar-drop-plan'
        anchors.fill: parent
        z: 2
        sidebar: root.sidebar
        active: root.dragging
    }
    Item {
        id: sheet
        objectName: 'sidebar-tool-sheet'
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: root.covering ? root.height : root.restingHeight
        Behavior on height { enabled: root.sidebar.hasGlance; PentadSpatialAnimation {} }
        clip: true
        opacity: root.dragging ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { PentadEffectsAnimation { speed: 'fast' } }
        Column {
            id: sheetTop
            width: parent.width
            spacing: Metrics.space2
            // The grip that opens the sheet over the widgets and closes it again.
            Item {
                id: grip
                objectName: 'sidebar-sheet-grip'
                visible: root.sidebar.hasGlance
                width: parent.width
                height: 20
                Accessible.role: Accessible.Button
                Accessible.name: root.open ? root.t('Show widgets') : root.t('Show all tools')
                Rectangle {
                    anchors.centerIn: parent
                    width: 36; height: 4
                    radius: Metrics.radiusPill
                    color: gripArea.containsMouse ? Theme.tokens.textMuted : Theme.tokens.outline
                    Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                }
                MouseArea {
                    id: gripArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.open ? root.collapse() : root.expanded = true
                }
            }
            PentadTextField {
                id: search
                objectName: 'sidebar-tool-search'
                width: parent.width
                placeholderText: root.t('Find a tool or action…')
                accessibleName: root.t('Search tools by name, category or keyword')
                leftPadding: 48; rightPadding: 40
                background: ContinuousSurface {
                    objectName: 'sidebar-search-surface'
                    fill: search.activeFocus ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
                    extent: Metrics.radiusSmall
                    Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                }
                text: root.state.searchQuery
                onTextChanged: root.state.searchQuery = text
                Glyph { x: 14; anchors.verticalCenter: parent.verticalCenter; symbol: 'media/search' }
                SidebarButton {
                    visible: !!search.text
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter; rightMargin: Metrics.space1 }
                    width: 32; text: ''; accessibleName: root.t('Clear search')
                    background: ContinuousSurface { fill: parent.visualFocus || parent.hovered ? Theme.tokens.surfaceOverlay : 'transparent'; extent: Metrics.radiusSmall }
                    Glyph { anchors.centerIn: parent; symbol: 'media/close'; pixelSize: Metrics.panelIcon }
                    onClicked: { root.state.searchQuery = ''; search.forceActiveFocus(); }
                }
                Keys.onDownPressed: root.moveSelection(1)
                Keys.onUpPressed: root.moveSelection(-1)
                Keys.onReturnPressed: root.openCurrent()
                Keys.onEnterPressed: root.openCurrent()
                Keys.onEscapePressed: function(event) {
                    if (text) root.state.searchQuery = '';
                    else if (root.sidebar.hasGlance && root.open) root.collapse();
                    else event.accepted = false;
                }
            }
        }
        // At rest: the pinned tools and the way into the whole catalog.
        Column {
            id: restingTools
            objectName: 'sidebar-resting-tools'
            anchors { left: parent.left; right: parent.right; top: sheetTop.bottom }
            topPadding: Metrics.space3
            spacing: Metrics.space1
            opacity: root.open ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { PentadEffectsAnimation {} }
            Grid {
                objectName: 'sidebar-resting-pinned'
                width: parent.width
                columns: 2; rowSpacing: 8; columnSpacing: 8
                Repeater {
                    model: root.pinned
                    delegate: QuickTile {
                        required property var modelData
                        width: (restingTools.width - 8) / 2
                        sidebar: root.sidebar
                        tile: modelData
                        description: modelData.purpose
                    }
                }
            }
            AbstractButton {
                id: allTools
                objectName: 'sidebar-all-tools'
                width: parent.width; height: 40
                hoverEnabled: true
                padding: 0
                Accessible.name: root.t('Show all tools')
                onClicked: root.expanded = true
                background: Item {}
                contentItem: Item {
                    PentadText {
                        x: 4; anchors.verticalCenter: parent.verticalCenter
                        text: root.t('All tools', { context: 'tool view' })
                        color: allTools.hovered || allTools.visualFocus ? Theme.tokens.text : Theme.tokens.textMuted
                        font.weight: Font.Medium
                    }
                    PentadText {
                        anchors { right: well.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                        text: String(root.sidebar.toolEntries.length)
                        role: 'caption'; color: Theme.tokens.textMuted; font.features: ({ tnum: 1 })
                    }
                    Rectangle {
                        id: well
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: 28; height: 28
                        radius: Metrics.radiusPill
                        color: allTools.hovered || allTools.visualFocus ? Theme.tokens.layerPressed : Theme.tokens.layerHover
                        PentadChevron {
                            anchors.centerIn: parent
                            direction: 'up'
                            opticallyCentred: true
                            pixelSize: Metrics.chevronIcon
                            color: allTools.hovered || allTools.visualFocus ? Theme.tokens.text : Theme.tokens.textMuted
                            engaged: allTools.hovered || allTools.visualFocus
                        }
                    }
                }
            }
        }
        // Open: filters, the list and the file chooser.
        Item {
            id: openTools
            objectName: 'sidebar-open-tools'
            anchors { left: parent.left; right: parent.right; top: sheetTop.bottom; topMargin: Metrics.space3; bottom: parent.bottom }
            opacity: root.open ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { PentadEffectsAnimation {} }
            transform: Translate {
                y: root.open ? 0 : 16
                Behavior on y { PentadSpatialAnimation {} }
            }
            ListView {
                id: chips
                objectName: 'sidebar-filter-chips'
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: Metrics.controlSmall
                orientation: ListView.Horizontal
                spacing: Metrics.space2
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.chipModel
                delegate: PentadChip {
                    required property var modelData
                    objectName: 'sidebar-chip-' + modelData.id
                    text: modelData.text
                    checked: root.chipChecked(modelData)
                    onToggled: root.chooseChip(modelData)
                }
            }
            // Chips that do not fit fade out at the edge instead of being cut through a word.
            component EdgeFade: Rectangle {
                property bool trailing: true
                width: 40
                height: chips.height
                anchors.top: chips.top
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(Theme.tokens.surface, trailing ? 0 : 1) }
                    GradientStop { position: 1; color: Qt.alpha(Theme.tokens.surface, trailing ? 1 : 0) }
                }
                Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
            }
            EdgeFade { anchors.right: chips.right; opacity: chips.atXEnd ? 0 : 1 }
            EdgeFade { trailing: false; anchors.left: chips.left; opacity: chips.atXBeginning ? 0 : 1 }
            Item {
                id: countRow
                anchors { left: parent.left; right: parent.right; top: chips.bottom; topMargin: visible ? 12 : 0 }
                visible: !!root.state.pendingInput || !!root.state.searchQuery
                height: visible ? (inputSummary.visible ? inputSummary.implicitHeight + 4 : 18) : 0
                PentadText {
                    visible: !inputSummary.visible
                    text: root.state.searchQuery ? root.plural(root.entries.length, '{count} tool found', '{count} tools found')
                        : root.plural(root.entries.length, '{count} tool', '{count} tools')
                    role: 'caption'; color: Theme.tokens.textMuted; font.features: ({ tnum: 1 })
                }
                PentadText {
                    id: inputSummary
                    visible: !!root.state.pendingInput
                    width: parent.width - cancelInput.width - 8
                    text: root.t('Compatible with: {types}', { types: root.sidebar.pendingTypes })
                    role: 'caption'; color: Theme.tokens.accent; maximumLineCount: 2; elide: Text.ElideRight
                }
                SidebarButton {
                    id: cancelInput
                    visible: !!root.state.pendingInput
                    anchors.right: parent.right
                    text: root.t('Cancel'); controlHeight: 28
                    onClicked: root.state.clearIngress()
                }
            }
        ListView {
            id: results
            objectName: 'sidebar-tool-results'
            anchors { top: countRow.bottom; topMargin: Metrics.space1; left: parent.left; right: parent.right; bottom: catalogFooter.top; bottomMargin: Metrics.space3 }
            clip: true
            model: root.rows
            spacing: Metrics.space1
            section.property: root.resting ? 'section' : ''
            section.delegate: Item {
                required property string section
                width: results.width
                height: 32
                PentadText {
                    x: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: Metrics.space1
                    text: root.t(parent.section, { context: 'tool category' })
                    role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                }
            }
            header: Column {
                width: results.width
                spacing: Metrics.space2
                topPadding: Metrics.space3
                bottomPadding: root.pendingTiles.length || root.pinned.length || root.history.length ? 4 : 0
                Grid {
                    objectName: 'sidebar-pending-actions'
                    visible: root.pendingTiles.length > 0
                    width: parent.width
                    columns: 2; rowSpacing: 8; columnSpacing: 8
                    Repeater {
                        model: root.pendingTiles
                        delegate: QuickTile {
                            required property var modelData
                            width: (results.width - 8) / 2
                            sidebar: root.sidebar
                            tile: modelData
                        }
                    }
                }
                PentadText {
                    visible: root.pinned.length > 0
                    x: 14; height: 20
                    verticalAlignment: Text.AlignBottom
                    text: root.t('Pinned', { context: 'tool view' })
                    role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                }
                Grid {
                    objectName: 'sidebar-pinned'
                    visible: root.pinned.length > 0
                    width: parent.width
                    columns: 2; rowSpacing: 8; columnSpacing: 8
                    Repeater {
                        model: root.pinned
                        delegate: QuickTile {
                            required property var modelData
                            width: (results.width - 8) / 2
                            sidebar: root.sidebar
                            tile: modelData
                            description: modelData.purpose
                        }
                    }
                }
                Column {
                    visible: root.history.length > 0
                    width: parent.width
                    spacing: Metrics.space1
                    PentadText { x: 14; text: root.t('Recent results'); role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted }
                    ListView {
                        objectName: 'sidebar-recent-results'
                        width: parent.width; height: 56
                        orientation: ListView.Horizontal
                        spacing: Metrics.space2
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: root.history
                        delegate: Item {
                            id: recentItem
                            required property var modelData
                            width: 56; height: 56
                            Accessible.role: Accessible.Button
                            Accessible.name: root.t('Open {name}', { name: modelData.name })
                            FileThumb {
                                id: recentThumb
                                anchors.fill: parent
                                services: root.sidebar.services
                                uri: recentItem.modelData.uri
                                mimeType: recentItem.modelData.mimeType || ''
                                kind: recentItem.modelData.kind || 'file'
                                radius: Metrics.radiusMedium
                                scale: recentDrag.pressed ? 0.97 : 1
                            }
                            FileDragSource {
                                id: recentDrag
                                services: root.sidebar.services
                                uris: [recentItem.modelData.uri]
                                onActivated: Qt.openUrlExternally(recentItem.modelData.uri)
                            }
                            PentadToolTip { visible: recentDrag.containsMouse && !recentDrag.exporting; text: recentItem.modelData.name }
                        }
                    }
                }
            }
            boundsBehavior: Flickable.StopAtBounds
            reuseItems: true
            currentIndex: -1
            onModelChanged: { currentIndex = count ? 0 : -1; root.keyboardSelection = false; }
            Keys.onDownPressed: root.moveSelection(1)
            Keys.onUpPressed: root.moveSelection(-1)
            Keys.onReturnPressed: root.openCurrent()
            Keys.onEnterPressed: root.openCurrent()
            ScrollBar.vertical: ScrollBar {
                id: resultsBar
                policy: ScrollBar.AsNeeded
                implicitWidth: 8
                contentItem: Rectangle {
                    implicitWidth: 4
                    implicitHeight: 36
                    radius: Metrics.radiusPill
                    color: resultsBar.pressed ? Theme.tokens.accent
                        : resultsBar.hovered ? Theme.tokens.textFaint : Theme.tokens.layerHandle
                    opacity: resultsBar.active ? 1 : 0
                    Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                    Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
                }
            }
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property var manifest: modelData.manifest
                readonly property bool engaged: launch.hovered || launch.visualFocus || favoriteAction.hovered || favoriteAction.visualFocus
                readonly property bool favorite: root.state.favorites.indexOf(manifest.id) >= 0
                objectName: 'sidebar-tool-' + manifest.id
                width: results.width
                height: 56
                ContinuousSurface {
                    anchors.fill: parent
                    objectName: 'sidebar-row-surface'
                    fill: launch.down ? Theme.tokens.layerPressed
                        : launch.visualFocus || root.keyboardSelection && row.ListView.isCurrentItem ? Theme.tokens.surfaceOverlay
                        : launch.hovered || favoriteAction.hovered ? Theme.tokens.layerHover : 'transparent'
                    Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                    extent: Metrics.radiusMedium
                }
                Button {
                    id: launch
                    objectName: 'sidebar-launch-' + row.manifest.id
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: favoriteAction.left; rightMargin: Metrics.space1 }
                    hoverEnabled: true
                    Accessible.name: root.t(row.manifest.name)
                    Accessible.description: root.description(row.manifest) + '. ' + root.t(row.manifest.tool.execution, { context: 'tool execution' })
                    background: Item {}
                    contentItem: Item {
                        // The same 32 px well as the pinned tiles; the glyph stays on the 14 px line.
                        Rectangle {
                            id: rowWell
                            x: Metrics.space2; anchors.verticalCenter: parent.verticalCenter
                            width: 32; height: 32; radius: Metrics.radiusMedium
                            color: Theme.tokens.layerWell
                        }
                        Glyph { anchors.centerIn: rowWell; symbol: root.symbol(row.manifest.id); color: Theme.tokens.textStrong }
                        Item {
                            x: 48; width: parent.width - 56; height: parent.height
                            PentadText {
                                id: toolName
                                y: Math.round((parent.height - height - purpose.height) / 2)
                                width: Math.min(implicitWidth, parent.width - (executionBadge.visible ? executionBadge.implicitWidth + 8 : 0))
                                text: root.t(row.manifest.name); color: launch.visualFocus ? Theme.tokens.text : Theme.tokens.textStrong; font.weight: Font.Medium; wrapMode: Text.NoWrap; elide: Text.ElideRight
                            }
                            PentadText {
                                id: executionBadge
                                visible: row.manifest.tool.execution !== 'local'
                                anchors { left: toolName.right; leftMargin: Metrics.space2; baseline: toolName.baseline }
                                text: row.manifest.tool.execution === 'ai' ? root.t('AI') : root.t('Web')
                                role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap
                            }
                            // What the tool does, so the list answers "which one?" without opening each.
                            PentadText {
                                id: purpose
                                anchors.top: toolName.bottom
                                width: parent.width
                                text: root.description(row.manifest)
                                role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap; elide: Text.ElideRight
                            }
                        }
                    }
                    padding: 0
                    // The Basic style adds 2 px on each side unless told otherwise; rows align to the glyph line.
                    horizontalPadding: 0
                    scale: down ? 0.97 : 1
                    Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.press } }
                    onClicked: root.openTool(row.manifest.id)
                }
                SidebarButton {
                    id: favoriteAction
                    objectName: 'sidebar-favorite-' + row.manifest.id
                    anchors { right: parent.right; rightMargin: Metrics.space3; verticalCenter: parent.verticalCenter }
                    width: 32; text: ''; accessibleName: row.favorite ? root.t('Remove favorite {name}', { name: root.t(row.manifest.name) }) : root.t('Favorite {name}', { name: root.t(row.manifest.name) })
                    background: ContinuousSurface { fill: favoriteAction.visualFocus || favoriteAction.hovered ? Theme.tokens.surfaceOverlay : 'transparent'; extent: Metrics.radiusSmall }
                    // Only pinned tools show their star at rest; others reveal it on hover or keyboard focus.
                    Glyph {
                        anchors.centerIn: parent; symbol: 'tools/star'; pixelSize: Metrics.panelIcon
                        opacity: row.favorite || row.engaged ? 1 : 0
                        Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
                        color: row.favorite ? Theme.tokens.accent
                            : favoriteAction.hovered || favoriteAction.visualFocus ? Theme.tokens.textStrong : Theme.tokens.textFaint
                    }
                    onClicked: root.state.toggleFavorite(row.manifest.id)
                }
            }
            Column {
                visible: results.count === 0
                anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: Metrics.space6 }
                spacing: Metrics.space3
                PentadText { width: parent.width; text: root.state.pendingInput ? root.t('No compatible tools found') : root.t('No tools found'); role: 'section'; horizontalAlignment: Text.AlignHCenter; Accessible.role: Accessible.StaticText }
                SidebarButton { objectName: 'sidebar-reset-filters'; anchors.horizontalCenter: parent.horizontalCenter; text: root.t('Reset filters'); onClicked: root.resetFilters() }
            }
        }
        Column {
            id: catalogFooter
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            spacing: Metrics.space2
            PentadText { visible: !!root.sidebar.ingressError; width: parent.width; text: root.sidebar.ingressError; role: 'caption'; color: Theme.tokens.error }
            SidebarButton { visible: !!root.sidebar.fileReadRequestId; text: root.t('Cancel file read'); onClicked: root.sidebar.services.fileInput.cancel(root.sidebar.fileReadRequestId) }
            Button {
                id: fileImport
                objectName: 'sidebar-choose-files'
                width: parent.width; height: 56
                enabled: !root.sidebar.fileReadRequestId && !(root.sidebar.services.filePicker && root.sidebar.services.filePicker.busy)
                hoverEnabled: true
                padding: 0; horizontalPadding: 0
                scale: down ? 0.97 : 1
                Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.press } }
                Accessible.name: root.t('Choose files')
                Accessible.description: root.t('Choose local files to find a compatible tool. You can also drop text, links or files here.')
                PentadToolTip {
                    visible: fileImport.hovered || fileImport.visualFocus
                    text: fileImport.Accessible.description
                }
                onClicked: root.sidebar.chooseFiles('', [], '')
                HoverHandler { cursorShape: Qt.PointingHandCursor; enabled: fileImport.enabled }
                background: ContinuousSurface {
                    extent: Metrics.radiusCard
                    objectName: 'sidebar-import-surface'
                    fill: fileImport.down ? Theme.tokens.layerPressed
                        : root.sidebar.dragHover.mime || fileImport.visualFocus ? Theme.tokens.surfaceOverlay
                        : fileImport.hovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
                    Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                }
                contentItem: Item {
                    Rectangle {
                        id: importWell
                        x: Metrics.space2; anchors.verticalCenter: parent.verticalCenter
                        width: 32; height: 32; radius: Metrics.radiusMedium
                        color: Theme.tokens.layerWell
                    }
                    Glyph {
                        anchors.centerIn: importWell
                        symbol: root.sidebar.dragHover.mime ? 'tools/input' : 'tools/folder-open'
                        color: Theme.tokens.textStrong
                    }
                    Column {
                        x: 48; width: parent.width - 84
                        anchors.verticalCenter: parent.verticalCenter
                        PentadText {
                            objectName: 'sidebar-import-label'
                            width: parent.width
                            text: root.sidebar.dragHover.mime ? root.t('Release to find a tool') : root.t('Choose files')
                            font.weight: Font.Medium; color: fileImport.visualFocus ? Theme.tokens.text : Theme.tokens.textStrong; wrapMode: Text.NoWrap; elide: Text.ElideRight
                        }
                        PentadText {
                            visible: !root.sidebar.dragHover.mime
                            width: parent.width
                            text: root.t('or drop files, text or a link here')
                            role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap; elide: Text.ElideRight
                        }
                    }
                    BusyIndicator {
                        id: importBusy
                        anchors { right: parent.right; rightMargin: Metrics.space3; verticalCenter: parent.verticalCenter }
                        width: 20; height: 20
                        running: !!root.sidebar.fileReadRequestId || !!(root.sidebar.services.filePicker && root.sidebar.services.filePicker.busy)
                        visible: running
                        Accessible.name: root.t('Reading files')
                    }
                    Glyph {
                        visible: !importBusy.running
                        anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                        symbol: 'media/arrow-forward'; pixelSize: Metrics.panelIcon
                    }
                }
                DropArea {
                    id: importDrop
                    anchors.fill: parent
                    onEntered: function(drag) { root.sidebar.offer(drag, root.sidebar.generalAccepts(root.sidebar.enterDrag(drag, importDrop))); }
                    onPositionChanged: function(drag) { root.sidebar.trackDrag(drag, importDrop); }
                    onExited: root.sidebar.leaveDrag()
                    onDropped: function(drop) { root.sidebar.dropOnTile(drop, null, importDrop); }
                }
            }
        }
        }
    }
}
