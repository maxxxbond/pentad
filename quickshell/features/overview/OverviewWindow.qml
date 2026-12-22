pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import qs.theme
import qs.components
import "../../logic/overview-layout.mjs" as Layout
import "../../logic/overview-presentation.mjs" as Presentation

Item {
    id: root
    required property var services
    required property var navigation
    property string outputId: String(navigation?.outputId || '')
    readonly property var snapshot: navigation?.snapshot || ({ desktop: { outputs: [], workspaces: [] }, clients: [] })
    readonly property var outputs: snapshot?.desktop?.outputs || []
    readonly property var workspaces: snapshot?.desktop?.workspaces || []
    readonly property var clients: snapshot?.clients || []
    readonly property var anchorOutput: outputs.find(o => String(o.id) === outputId) || outputs[0] || null
    readonly property int pageStart: Number(navigation?.pageStart) > 0 ? Number(navigation.pageStart)
        : Layout.overviewPage(Number(anchorOutput?.activeWorkspaceId)).start
    readonly property var pageIds: Layout.overviewPage(pageStart).ids
    readonly property var activeIds: outputs.map(o => String(o.activeWorkspaceId ?? '')).filter(id => id.length > 0)
    // The board: the workspaces in use as cards, the Play spaces in a column of their own.
    readonly property var board: Presentation.boardSpaces(workspaces, clients, activeIds)
    readonly property var workspaceIds: board.spaces.concat(board.games)
    readonly property var pinnedClients: clients.filter(c => c.pinned)
    readonly property string sceneWorkspaceId: String(navigation.selectedWindow?.workspaceId
        || navigation.selectedWorkspaceId || anchorOutput?.activeWorkspaceId || pageIds[0])
    readonly property var sceneClients: clientsFor(sceneWorkspaceId)
    // A workspace card shows its monitor's work area; a Play card takes the game window's shape.
    // While a window is dragged each section grows an empty field that opens a new workspace of its
    // kind: always one for ordinary workspaces, and one in Play when the window is a game.
    readonly property bool dragging: !!navigation.dragToken && navigation.moveState?.kind === 'dragging'
    readonly property var draggedClient: dragging
        ? clients.find(c => c.instanceId === navigation.dragToken?.ref?.instanceId) || null : null
    readonly property bool offerSpace: dragging
    readonly property bool offerPlay: dragging && Presentation.isGameWindow(draggedClient)
    readonly property var layout: Layout.overviewBoardLayout(width, height, {
        count: board.spaces.length, games: board.games.length, pinned: pinnedClients.length > 0,
        newSpace: offerSpace, newPlay: offerPlay,
        aspect: anchorAspect(), gameAspects: board.games.map(id => {
            const area = contentAreaFor(workspaceFor(id));
            return area.height / area.width;
        })
    })
    readonly property string status: navigation.error ? String(navigation.error)
        : navigation.moveState?.kind === 'moving' ? tr('Moving…')
        : navigation.pickerOpen ? tr('Choose a workspace to move to')
        : movedHere ? tr('Moved to ') + workspaceLabel(navigation.moveState.destinationId) : ''
    readonly property var hints: [
        { keys: ['←', '→'], label: tr('Window') },
        { keys: ['Ctrl', '←', '→'], label: tr('Workspace') },
        { keys: ['↵'], label: tr('Open') },
        { keys: ['Ctrl', 'M'], label: tr('Move') },
        { keys: ['Esc'], label: tr('Close') }
    ]
    readonly property var workSet: services.sessionRestore || null
    readonly property string footerStatus: root.status || (root.workSet?.workSetStatus || "")
    readonly property var captureIds: captureCandidates()
    readonly property bool moveHereAvailable: !!navigation.moveHereDestination && !!navigation.selectedWindow
        && (!navigation.query || matchesQuery(navigation.selectedWindow))
    readonly property bool movedHere: navigation.moveState?.kind === 'moved'
        && navigation.selectedWindow?.instanceId === navigation.moveState.ref?.instanceId
    focus: true
    Accessible.name: tr('Window overview')

    function tr(source, args) { return services.text(source, args); }
    function workspaceFor(id) {
        return workspaces.find(w => String(w.id) === String(id)) ||
            { id: String(id), name: String(id), monitor: anchorOutput?.name || '', virtual: true };
    }
    function workspaceLabel(id) {
        const workspace = workspaceFor(id);
        const name = workspace.name && String(workspace.name) !== String(id) ? String(workspace.name) : tr('workspace ') + id;
        return String(workspace.monitor || '') && workspace.monitor !== anchorOutput?.name ? name + ' · ' + workspace.monitor : name;
    }
    function clientsFor(id) { return clients.filter(c => String(c.workspaceId) === String(id) && !c.pinned); }
    function workareaFor(workspace) {
        const output = outputs.find(o => o.name === workspace?.monitor) || anchorOutput;
        if (!output) return { x: 0, y: 0, width: 1920, height: 1080 };
        if (output.workarea && output.workarea.width > 0 && output.workarea.height > 0) return output.workarea;
        const r = output.reserved || {};
        const left = Number(r.left ?? r[0] ?? 0) || 0;
        const top = Number(r.top ?? r[1] ?? 0) || 0;
        const right = Number(r.right ?? r[2] ?? 0) || 0;
        const bottom = Number(r.bottom ?? r[3] ?? 0) || 0;
        return { x: (Number(output.x) || 0) + left, y: (Number(output.y) || 0) + top,
            width: Math.max(1, (Number(output.width) || 1920) - left - right),
            height: Math.max(1, (Number(output.height) || 1080) - top - bottom) };
    }
    function anchorAspect() {
        const area = workareaFor(null);
        return area.width > 0 && area.height > 0 ? area.height / area.width : 9 / 16;
    }
    // A Play space is shown at the game window's own shape, so a 4:3 or windowed game fills its card.
    function contentAreaFor(workspace) {
        const area = workareaFor(workspace);
        const game = Presentation.isPlaySpace(workspace, clientsFor(workspace?.id))
            ? Presentation.workspaceGame(workspace, clientsFor(workspace?.id)) : null;
        const client = game && game.instanceId ? clients.find(c => c.instanceId === game.instanceId) : null;
        if (client && client.width > 0 && client.height > 0 && [client.x, client.y].every(Number.isFinite))
            return { x: client.x, y: client.y, width: client.width, height: client.height };
        return area;
    }
    function captureCandidates() {
        return Presentation.overviewCaptureIds(clients, sceneWorkspaceId, workspaceIds,
            navigation.selectedWindow?.instanceId, navigation.dragToken?.ref?.instanceId);
    }
    property real dragPointerY: -1
    function revealWorkspace() {
        if (root.dragging) return;
        const regular = root.board.spaces.indexOf(root.sceneWorkspaceId);
        const game = root.board.games.indexOf(root.sceneWorkspaceId);
        const slot = regular >= 0 ? root.layout.cells[regular] : game >= 0 ? root.layout.gameCells[game] : null;
        grid.contentY = Layout.overviewScrollToCell(root.layout, slot, grid.contentY);
    }
    onSceneWorkspaceIdChanged: Qt.callLater(revealWorkspace)
    onWidthChanged: Qt.callLater(revealWorkspace)
    onHeightChanged: Qt.callLater(revealWorkspace)
    onVisibleChanged: if (visible) Qt.callLater(revealWorkspace)
    Component.onCompleted: Qt.callLater(revealWorkspace)
    onDraggingChanged: if (!dragging) dragPointerY = -1
    function browseWorkspace(id) {
        if (navigation.dragToken) return;
        if (navigation.pickerOpen && navigation.selectedWindow) navigation.moveSelected(id);
        else navigation.selectWorkspace(id);
    }
    function browseRelative(direction) {
        const current = workspaceIds.indexOf(sceneWorkspaceId);
        const next = Math.max(0, Math.min(workspaceIds.length - 1, current + direction));
        if (workspaceIds[next]) browseWorkspace(workspaceIds[next]);
    }
    function selectRelative(direction) {
        if (navigation.dragToken) return;
        const matches = sceneClients;
        if (!matches.length) return;
        const current = matches.findIndex(c => c.instanceId === navigation.selectedWindow?.instanceId);
        const start = current < 0 ? (direction < 0 ? 0 : -1) : current;
        const match = matches[(start + direction + matches.length) % matches.length];
        navigation.selectWindow({ address: match.address, instanceId: match.instanceId });
    }
    function activateSelection() {
        if (navigation.dragToken) return;
        if (navigation.selectedWindow || navigation.selectedWorkspaceId) {
            navigation.activateSelected();
            return;
        }
        const match = sceneClients[0];
        if (match) {
            navigation.selectWindow({ address: match.address, instanceId: match.instanceId });
            navigation.activateSelected();
        } else navigation.activateWorkspace(sceneWorkspaceId);
    }
    // The new-workspace button: opens the lowest free workspace, or sends the picked window there.
    function openNewWorkspace() {
        if (navigation.dragToken) return;
        if (navigation.pickerOpen && navigation.selectedWindow) navigation.moveSelected(board.newId);
        else navigation.activateWorkspace(board.newId);
    }
    // Typing searches: a printable key extends the query, Backspace shortens it.
    function typeQuery(event) {
        if (event.key === Qt.Key_Backspace) {
            if (!navigation.query) return false;
            navigation.setQuery(navigation.query.slice(0, -1));
            return true;
        }
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return false;
        const typed = String(event.text || '');
        if (typed.length !== 1 || typed < ' ' || typed === '\x7f' || (typed === ' ' && !navigation.query)) return false;
        navigation.setQuery(navigation.query + typed);
        return true;
    }
    function matchesQuery(client) {
        const query = String(navigation.query || '').toLocaleLowerCase();
        return !!query && (String(client.title || '') + ' ' + String(client.appId || client.appClass || ''))
            .toLocaleLowerCase().includes(query);
    }
    Connections {
        target: root.navigation
        function onQueryChanged() {
            if (!root.navigation.query || root.navigation.dragToken) return;
            for (const id of root.workspaceIds) {
                const match = root.clientsFor(id).find(root.matchesQuery);
                if (match) {
                    root.navigation.selectWindow({ address: match.address, instanceId: match.instanceId });
                    return;
                }
            }
        }
        function onSelectedWindowChanged() {
            if (root.navigation.dragToken) return;
            const id = Number(root.navigation.selectedWindow?.workspaceId);
            if (Number.isSafeInteger(id) && id > 0) root.navigation.pageStart = Layout.overviewPage(id).start;
        }
        function onPageStartChanged() {
            if (root.navigation.dragToken || root.navigation.pickerOpen) return;
            const ids = Layout.overviewPage(root.navigation.pageStart).ids;
            const selected = String(root.navigation.selectedWindow?.workspaceId
                || root.navigation.selectedWorkspaceId || root.anchorOutput?.activeWorkspaceId || ids[0]);
            if (!ids.includes(selected)) root.navigation.selectWorkspace(ids[0]);
        }
    }
    // A gamepad moves and opens the selection the way the arrow keys and Enter do (services/Gamepad.qml).
    Connections {
        target: root.services.gamepad || null
        function onOverviewCommand(command) {
            if (command === 'accept') root.activateSelection();
            else if (command === 'previous' || command === 'next') root.selectRelative(command === 'previous' ? -1 : 1);
        }
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            navigation.dismissTop(); event.accepted = true;
        } else if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
            browseRelative(event.key === Qt.Key_Left ? -1 : 1); event.accepted = true;
        } else if ([Qt.Key_Up, Qt.Key_Left, Qt.Key_Down, Qt.Key_Right].includes(event.key)) {
            selectRelative(event.key === Qt.Key_Up || event.key === Qt.Key_Left ? -1 : 1); event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            activateSelection(); event.accepted = true;
        } else if (event.key === Qt.Key_M && event.modifiers === (Qt.ControlModifier | Qt.ShiftModifier)) {
            if (root.moveHereAvailable && !event.isAutoRepeat) root.navigation.moveHere();
            event.accepted = true;
        } else if (event.key === Qt.Key_M && (event.modifiers & Qt.ControlModifier)) {
            if (navigation.selectedWindow) navigation.openMovePicker();
            event.accepted = true;
        } else if (typeQuery(event)) event.accepted = true;
    }

    OverviewCaptures {
        id: captures
        services: root.services; clients: root.clients; captureIds: root.captureIds
    }
    ContinuousSurface {
        id: search
        objectName: 'overview-search'
        x: root.layout.search.x; y: root.layout.search.y
        width: root.layout.search.width; height: root.layout.search.height
        capsule: true
        fill: Theme.tokens.surfaceRaised
        PentadIcon {
            id: searchIcon
            visible: !root.moveHereAvailable || search.width >= 120
            x: Metrics.space4; anchors.verticalCenter: parent.verticalCenter
            pixelSize: Metrics.statusIcon
            source: Qt.resolvedUrl('../../assets/icons/material/media/search-symbolic.svg')
            color: Theme.tokens.textMuted
        }
        PentadText {
            id: searchText
            x: searchIcon.visible ? searchIcon.x + searchIcon.width + Metrics.space2 : Metrics.space3
            width: Math.max(0, (moveHere.visible ? moveHere.x - Metrics.space2 : parent.width - Metrics.space4) - x)
            anchors.verticalCenter: parent.verticalCenter
            text: root.navigation.query ? String(root.navigation.query) : root.tr('Type to find a window')
            textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
            color: root.navigation.query ? Theme.tokens.text : Theme.tokens.textMuted
        }
        PentadButton {
            id: moveHere
            objectName: 'overview-move-here'
            visible: root.moveHereAvailable && x >= searchText.x && controlHeight >= Metrics.statusIcon
            width: glyph ? controlHeight : implicitWidth
            requestedEnabled: visible
            anchors.right: parent.right; anchors.rightMargin: Metrics.space1
            anchors.verticalCenter: parent.verticalCenter
            controlHeight: Math.min(Metrics.controlMedium, Math.max(0, search.height - 2 * Metrics.space1))
            focusPolicy: Qt.NoFocus
            restFill: Theme.tokens.surfaceOverlay
            text: root.tr('Move here')
            leadingIcon: Qt.resolvedUrl('../../assets/icons/material/devices/desktop-windows-symbolic.svg')
            iconSource: search.width < 240 ? leadingIcon : ''
            Accessible.description: visible ? root.tr('Move {window} to {workspace}', {
                window: root.navigation.selectedWindow?.title || '',
                workspace: root.workspaceLabel(root.navigation.moveHereDestination)
            }) + ' · Ctrl+Shift+M' : ''
            PentadHint { text: moveHere.Accessible.description; shown: moveHere.visible && moveHere.hovered }
            // Don't retarget a held press when the keyboard selection or active workspace changes.
            property var intent: null
            onPressed: intent = { instance: root.navigation.selectedWindow?.instanceId,
                destination: root.navigation.moveHereDestination }
            onCanceled: intent = null
            onClicked: {
                const same = !intent || (intent.instance === root.navigation.selectedWindow?.instanceId
                    && intent.destination === root.navigation.moveHereDestination);
                intent = null;
                if (same && root.moveHereAvailable) root.navigation.moveHere();
            }
        }
    }
    ToolButton {
        id: addButton
        objectName: 'overview-new-workspace'
        x: root.layout.add.x; y: root.layout.add.y
        width: root.layout.add.width; height: root.layout.add.height
        focusPolicy: Qt.NoFocus
        property bool dropHover: false
        Accessible.name: root.tr('New workspace')
        onClicked: root.openNewWorkspace()
        contentItem: Item {
            PentadIcon {
                anchors.centerIn: parent
                pixelSize: Metrics.statusIcon
                source: Qt.resolvedUrl('../../assets/icons/material/controls/add-symbolic.svg')
                color: Theme.tokens.text
            }
        }
        background: Rectangle {
            radius: height / 2
            color: addButton.dropHover ? Theme.tokens.layerTrack : addButton.down ? Theme.tokens.layerPressed
                : addButton.hovered ? Theme.tokens.layerSelected : Theme.tokens.layerHover
            Behavior on color { ColorAnimation { duration: Motion.short } }
        }
        // A window dropped on the button moves to a new workspace.
        DropArea {
            anchors.fill: parent
            keys: ['pentad-window']
            onEntered: drag => {
                drag.accepted = !!drag.source && root.navigation.canDrop(drag.source.windowToken, root.board.newId);
                addButton.dropHover = drag.accepted;
                if (drag.accepted) drag.accept(Qt.MoveAction);
            }
            onExited: addButton.dropHover = false
            onDropped: drag => {
                addButton.dropHover = false;
                if (drag.source && root.navigation.drop(drag.source.windowToken, root.board.newId, null))
                    drag.accept(Qt.MoveAction);
                else drag.accepted = false;
            }
        }
    }
    Item {
        id: playHeading
        objectName: 'overview-play-heading'
        visible: !!root.layout.play
        x: root.layout.play?.x ?? 0; y: root.layout.play?.y ?? 0
        width: root.layout.play?.width ?? 0; height: root.layout.play?.height ?? 0
        PentadIcon {
            id: playIcon
            x: Metrics.space1; anchors.verticalCenter: parent.verticalCenter
            pixelSize: Metrics.statusIcon
            source: Qt.resolvedUrl('../../assets/icons/spotlight/game.svg')
            color: Theme.tokens.text
        }
        PentadText {
            x: playIcon.x + playIcon.width + Metrics.space2
            width: Math.max(0, parent.width - x)
            anchors.verticalCenter: parent.verticalCenter
            role: 'title'; font.weight: Font.DemiBold
            text: root.tr('Play')
            textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
        }
    }
    ListView {
        id: pinned
        visible: root.pinnedClients.length > 0
        x: root.layout.pinned.x; y: root.layout.pinned.y
        width: root.layout.pinned.width; height: root.layout.pinned.height
        orientation: ListView.Horizontal; spacing: Metrics.space2; clip: true
        model: root.pinnedClients
        delegate: ToolButton {
            id: pinnedButton
            required property var modelData
            width: Math.min(220, pinned.width); height: Math.max(0, pinned.height - 8); focusPolicy: Qt.NoFocus
            Accessible.name: root.tr('Pinned: ') + String(modelData.title || modelData.appClass || '')
            onClicked: {
                root.navigation.selectWindow({address:modelData.address,instanceId:modelData.instanceId});
                root.navigation.activateSelected();
            }
            contentItem: PentadText {
                text: String(pinnedButton.modelData.title || pinnedButton.modelData.appClass || '')
                textFormat: Text.PlainText; role: 'caption'; elide: Text.ElideRight; wrapMode: Text.NoWrap
            }
            background: ContinuousSurface { extent: 8; clipContent: false; fill: pinnedButton.hovered ? Theme.tokens.layerPressed : Theme.tokens.layerHover }
        }
    }
    Flickable {
        id: grid
        objectName: 'overview-grid'
        x: root.layout.x; y: root.layout.y
        width: root.layout.width; height: root.layout.viewportHeight
        contentWidth: width; contentHeight: root.layout.height
        clip: root.layout.scrolling
        // Only the thumb, wheel/trackpad and keyboard move the board. A press-drag on a
        // window belongs to its existing DragHandler, never a competing Flickable gesture.
        interactive: false
        boundsBehavior: Flickable.StopAtBounds
        function scrollBy(pixels) {
            contentY = Math.max(0, Math.min(Math.max(0, contentHeight - height), contentY + pixels));
        }
        WheelHandler {
            enabled: root.layout.scrolling
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const delta = event.pixelDelta.y || event.angleDelta.y / 120 * Metrics.controlLarge;
                if (delta) { grid.scrollBy(-delta); event.accepted = true; }
            }
        }
        ScrollBar.vertical: ScrollBar {
            parent: root
            x: grid.x + grid.width + Metrics.space1; y: grid.y; height: grid.height
            width: Metrics.space2; padding: 0
            visible: root.layout.scrolling
            policy: ScrollBar.AlwaysOn
            focusPolicy: Qt.NoFocus
            background: null
            contentItem: Rectangle {
                implicitWidth: Metrics.space1; implicitHeight: Metrics.controlSmall
                radius: width / 2
                color: Theme.tokens.layerHandle
            }
        }
        Timer {
            // Moving a window beyond the currently visible row needs no second hand on a wheel.
            readonly property real edge: Math.min(Metrics.controlSmall, grid.height / 4)
            readonly property real ry: root.dragPointerY - grid.y
            readonly property int direction: ry < 0 || ry > grid.height ? 0
                : ry < edge ? -1 : ry > grid.height - edge ? 1 : 0
            interval: 35; repeat: true
            running: root.dragging && root.layout.scrolling && direction !== 0
                && (direction < 0 ? grid.contentY > 0 : grid.contentY < grid.contentHeight - grid.height)
            onTriggered: grid.scrollBy(direction * Metrics.space4)
        }
        Repeater {
            model: ScriptModel { values: root.board.spaces }
            delegate: WorkspaceCard {
                required property var modelData
                required property int index
                cell: true
                cellPadding: root.layout.padding; headerHeight: root.layout.headerHeight
                query: root.navigation.query
                readonly property var slot: root.layout.cells[index] || ({ x: root.layout.x, y: root.layout.y, width: 0, height: 0 })
                x: slot.x - root.layout.x; y: slot.y - root.layout.y
                width: slot.width; height: slot.height
                highlighted: workspaceId === root.sceneWorkspaceId
                workspace: root.workspaceFor(modelData); clients: root.clientsFor(modelData)
                workarea: root.contentAreaFor(workspace)
                otherOutput: String(workspace.monitor || '') !== String(root.anchorOutput?.name || '')
                services: root.services; navigation: root.navigation
                dragLayer: dragOverlay; captureIds: root.captureIds; capturePool: captures
                onDragPositionChanged: position => { root.dragPointerY = position.y; }
            }
        }
        Repeater {
            model: ScriptModel { values: root.board.games }
            delegate: WorkspaceCard {
                required property var modelData
                required property int index
                cell: true; play: true
                cellPadding: 0; headerHeight: 0
                // Only games go to Play: while another window is dragged the column steps back.
                opacity: root.dragging && !root.offerPlay ? 0.5 : 1
                Behavior on opacity { NumberAnimation { duration: Theme.tokens.reducedMotion ? 0 : Motion.short } }
                query: root.navigation.query
                readonly property var slot: root.layout.gameCells[index] || ({ x: root.layout.x, y: root.layout.y, width: 0, height: 0 })
                x: slot.x - root.layout.x; y: slot.y - root.layout.y
                width: slot.width; height: slot.height
                highlighted: workspaceId === root.sceneWorkspaceId
                workspace: root.workspaceFor(modelData); clients: root.clientsFor(modelData)
                workarea: root.contentAreaFor(workspace)
                services: root.services; navigation: root.navigation
                dragLayer: dragOverlay; captureIds: root.captureIds; capturePool: captures
                onDragPositionChanged: position => { root.dragPointerY = position.y; }
            }
        }
    }
    NewSpaceField {
        visible: !!root.layout.newCell
        x: root.layout.newCell?.x ?? 0; y: root.layout.newCell?.y ?? 0
        width: root.layout.newCell?.width ?? 0; height: root.layout.newCell?.height ?? 0
        services: root.services; navigation: root.navigation
        workspaceId: root.board.newId
    }
    NewSpaceField {
        visible: !!root.layout.newGameCell
        x: root.layout.newGameCell?.x ?? 0; y: root.layout.newGameCell?.y ?? 0
        width: root.layout.newGameCell?.width ?? 0; height: root.layout.newGameCell?.height ?? 0
        services: root.services; navigation: root.navigation
        workspaceId: root.board.newPlayId
        play: true
    }
    PentadText {
        // During a drag the drop strips have the footer's place.
        visible: root.footerStatus.length > 0 && !root.dragging
        x: root.layout.footer.x; y: root.layout.footer.y
        width: Math.max(0, root.layout.footer.width - (workSetActions.visible ? workSetActions.width + Metrics.space2 : 0))
        height: root.layout.footer.height
        verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
        text: root.footerStatus
        textFormat: Text.PlainText; elide: Text.ElideRight; wrapMode: Text.NoWrap
        color: root.navigation.error ? Theme.tokens.error : Theme.tokens.textMuted
    }
    // The keys of the board, shown while there is nothing else to say and room to say it.
    Row {
        id: hintRow
        objectName: 'overview-hints'
        readonly property real availableWidth: root.layout.footer.width - (workSetActions.visible ? workSetActions.width + Metrics.space2 : 0)
        visible: root.footerStatus.length === 0 && !root.dragging && width <= availableWidth
        x: root.layout.footer.x + (availableWidth - width) / 2
        y: root.layout.footer.y + (root.layout.footer.height - height) / 2
        spacing: Metrics.space5
        Repeater {
            model: root.hints
            delegate: Row {
                id: hint
                required property var modelData
                spacing: Metrics.space1
                Repeater {
                    model: hint.modelData.keys
                    delegate: PentadKeycap {
                        required property string modelData
                        text: modelData
                        base: Theme.tokens.surface
                        width: Math.max(size, legend.implicitWidth + Metrics.space3); height: size
                    }
                }
                PentadText {
                    leftPadding: Metrics.space1
                    anchors.verticalCenter: parent.verticalCenter
                    text: hint.modelData.label
                    textFormat: Text.PlainText; wrapMode: Text.NoWrap
                    color: Theme.tokens.textMuted
                }
            }
        }
    }
    Row {
        id: workSetActions
        visible: !!root.workSet?.workSetAvailable && !root.dragging && root.layout.footer.height >= Metrics.controlSmall
            && width <= root.layout.footer.width
        x: root.layout.footer.x + root.layout.footer.width - width
        y: root.layout.footer.y + (root.layout.footer.height - height) / 2
        spacing: Metrics.space2
        PentadButton {
            objectName: "overview-save-work-set"
            variant: "quiet"
            controlHeight: Metrics.controlSmall
            text: root.tr("Save work set")
            requestedEnabled: !root.workSet?.workSetBusy
            onClicked: root.workSet.saveWorkSet()
        }
        PentadButton {
            objectName: "overview-open-work-set"
            controlHeight: Metrics.controlSmall
            text: root.tr("Open work set")
            requestedEnabled: !root.workSet?.workSetBusy
            onClicked: root.workSet.openWorkSet(root.navigation.cancel)
        }
    }
    Item { id: dragOverlay; anchors.fill: parent; z: 100 }
}
