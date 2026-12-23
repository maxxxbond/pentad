pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.theme
import qs.components
import "../../logic/overview-layout.mjs" as Layout
import "../../logic/overview-presentation.mjs" as Presentation

Rectangle {
    id: root
    objectName: 'overview-workspace-' + workspaceId
    required property var workspace
    required property var clients
    required property var workarea
    required property var services
    required property var navigation
    property Item dragLayer: root
    property var captureIds: []
    property var capturePool: null
    property bool otherOutput: false
    property bool scene: false
    property bool miniature: false
    property bool cell: false
    // A Play card: the game window fills the card under its name, with no header.
    property bool play: false
    property int cellPadding: Metrics.space2
    property int headerHeight: 0
    property bool highlighted: selected
    signal workspaceSelected(string id)
    signal dragPositionChanged(point position)
    property string query: ""
    property bool dropHover: false
    // The pointer over this card during a drag, in global coordinates, and where the window lands.
    property var dropPoint: null
    readonly property var draggedClient: dropHover && navigation?.dragToken
        ? (navigation.snapshot?.clients || []).find(c => c.instanceId === navigation.dragToken.ref?.instanceId) || null : null
    readonly property var ghost: draggedClient && cell
        ? Layout.projectWindow(Layout.dropGhost(clients, draggedClient.address, workspaceId, dropPoint || {}, workarea)
            || workarea, workarea, { width: canvas.width, height: canvas.height }) : null
    readonly property string workspaceId: String(workspace?.id ?? '')
    readonly property bool occupied: clients.length > 0
    readonly property var game: Presentation.workspaceGame(workspace, clients)
    readonly property bool selected: workspace?.active === true ||
        String(navigation?.snapshot?.desktop?.outputs?.find(o => o.id === navigation.outputId)?.activeWorkspaceId ?? '') === workspaceId
    readonly property var screenFit: cell
        ? Layout.fitPreview(workarea.width, workarea.height,
            Math.max(1, width - 2 * cellPadding), Math.max(1, height - headerHeight - 2 * cellPadding))
        : ({ width: 0, height: 0 })
    radius: cell ? Metrics.radiusRow : 16
    readonly property bool windowSelectedHere: !!navigation?.selectedWindow
        && String(navigation.selectedWindow.workspaceId) === workspaceId
    // The apps on the workspace, one entry per app, named as their launchers name them.
    readonly property var apps: {
        const seen = [], result = [];
        for (const client of clients) {
            const key = String(client.appId || client.appClass || '');
            if (!key || seen.includes(key)) continue;
            seen.push(key);
            const entry = DesktopEntries.heuristicLookup(key);
            const icon = [entry?.icon, client.appId, client.appClass].find(name => name && Quickshell.hasThemeIcon(String(name)));
            result.push({ key, name: String(entry?.name || key), icon: icon ? Quickshell.iconPath(String(icon), true) : '' });
        }
        return result;
    }
    color: scene ? 'transparent'
        : cell ? (dropHover ? Qt.tint(Theme.tokens.surfaceOverlay, Theme.tokens.layerHover)
            : highlighted ? Theme.tokens.surfaceOverlay
            : workspaceHover.hovered ? Qt.tint(Theme.tokens.surfaceRaised, Theme.tokens.layerHover) : Theme.tokens.surfaceRaised)
        : dropHover ? Theme.tokens.layerTrack : highlighted ? Theme.tokens.layerSelected : workspaceHover.hovered ? Theme.tokens.layerHover : Theme.tokens.layerWash
    implicitHeight: 44 + Math.max(0, width - 16) * workarea.height / Math.max(1, workarea.width)
        + (otherOutput ? 22 : 0)
    height: implicitHeight
    clip: true
    // The card a dragged window is over lifts toward it.
    z: dropHover ? 2 : 0
    scale: cell && dropHover ? 1.02 : 1
    Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
    Accessible.name: game ? services.text('Game workspace: ') + game.title
        : occupied ? (workspace.name || workspaceId) + ', ' + clients.length + ' windows' : workspaceId
    Accessible.role: Accessible.Button
    HoverHandler { id: workspaceHover }
    Behavior on color { ColorAnimation { duration: Motion.short } }
    PentadHint {
        text: root.game?.title || ''
        shown: root.miniature && workspaceHover.hovered && !!root.game
    }

    PentadIcon {
        visible: !root.scene && !root.cell && !!root.game
        x: 10; y: root.miniature ? 6 : 10; pixelSize: 16
        source: Qt.resolvedUrl('../../assets/icons/spotlight/game.svg')
        color: Theme.tokens.text
    }

    Rectangle {
        visible: !root.scene && !root.cell && (root.selected || root.dropHover)
        x: parent.width - 18; y: 16; width: 5; height: 5; radius: 2.5
        color: Theme.tokens.text
    }
    Text {
        visible: !root.scene && !root.cell
        z: 3
        x: root.game ? 32 : 12; y: root.miniature ? 5 : 9
        text: root.game ? root.game.title : root.workspace.name && String(root.workspace.name) !== root.workspaceId
            ? root.workspaceId + ' · ' + root.workspace.name : root.workspaceId
        textFormat: Text.PlainText
        color: root.selected ? Theme.tokens.text : Theme.tokens.textMuted
        font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption
        elide: Text.ElideRight
        width: Math.max(0, parent.width - x - 24)
    }
    // The card's header: its number, a mark on the workspace that is on screen, its apps by name,
    // and their icons at the right.
    Item {
        id: header
        objectName: 'overview-workspace-header-' + root.workspaceId
        visible: root.cell && !root.play
        z: 3
        x: root.cellPadding + Metrics.space2; y: root.cellPadding
        width: Math.max(0, root.width - 2 * x); height: Math.max(0, root.headerHeight - Metrics.space1)
        PentadText {
            id: number
            anchors.verticalCenter: parent.verticalCenter
            role: 'title'; font.weight: Font.DemiBold
            text: /^[0-9]+$/.test(root.workspaceId) ? root.workspaceId
                : String(root.workspace.name || root.workspaceId)
            textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
            width: Math.min(implicitWidth, parent.width / 3)
        }
        ContinuousSurface {
            id: here
            visible: root.selected && !root.otherOutput
            x: number.x + number.width + Metrics.space2
            anchors.verticalCenter: parent.verticalCenter
            width: visible ? hereLabel.implicitWidth + 2 * Metrics.space2 : 0
            height: hereLabel.implicitHeight + Metrics.space1
            capsule: true
            fill: Theme.tokens.accent
            PentadText {
                id: hereLabel
                anchors.centerIn: parent
                role: 'caption'; font.weight: Font.Medium
                text: root.services.text('Here')
                textFormat: Text.PlainText; wrapMode: Text.NoWrap
                color: Theme.tokens.onAccent
            }
        }
        PentadText {
            x: (here.visible ? here.x + here.width : number.x + number.width) + Metrics.space2
            width: Math.max(0, appIcons.x - x - Metrics.space2)
            anchors.verticalCenter: parent.verticalCenter
            text: (root.otherOutput && root.workspace.monitor ? [String(root.workspace.monitor)] : [])
                .concat(root.apps.map(app => app.name)).join(' · ')
            textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
            color: Theme.tokens.textMuted
        }
        Row {
            id: appIcons
            x: parent.width - width
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space1
            Repeater {
                model: root.apps.filter(app => app.icon).slice(0, 4)
                delegate: PentadIcon {
                    required property var modelData
                    pixelSize: Metrics.statusIcon
                    source: modelData.icon
                    symbolic: false
                    accessibleName: modelData.name
                }
            }
        }
    }
    // A Play card names its game over the picture and says what a press does.
    ContinuousSurface {
        id: gameTag
        objectName: 'overview-game-tag-' + root.workspaceId
        visible: root.play
        z: 5
        // Inset as wide as the card corner, so the capsule keeps its own round (concentric rule 3).
        x: Metrics.space4; y: Metrics.space4
        width: Math.min(root.width - 2 * x, gameIcon.width + gameTitle.implicitWidth + Metrics.space2 + 2 * Metrics.space3)
        height: Metrics.controlSmall
        capsule: true
        fill: Theme.tokens.glass
        PentadIcon {
            id: gameIcon
            x: Metrics.space3; anchors.verticalCenter: parent.verticalCenter
            pixelSize: Metrics.panelIcon
            source: Qt.resolvedUrl('../../assets/icons/spotlight/game.svg')
            color: Theme.tokens.onGlass
        }
        PentadText {
            id: gameTitle
            x: gameIcon.x + gameIcon.width + Metrics.space2
            width: Math.max(0, parent.width - x - Metrics.space3)
            anchors.verticalCenter: parent.verticalCenter
            font.weight: Font.Medium
            text: root.game?.title || ''
            textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
            color: Theme.tokens.onGlass
        }
    }
    ContinuousSurface {
        visible: root.play && root.width >= 200
        z: 5
        x: root.width - width - Metrics.space4; y: root.height - height - Metrics.space4
        width: resumeLabel.implicitWidth + 2 * Metrics.space4; height: Metrics.controlSmall
        capsule: true
        fill: Theme.tokens.text
        PentadText {
            id: resumeLabel
            anchors.centerIn: parent
            font.weight: Font.Medium
            text: root.services.text('Resume')
            textFormat: Text.PlainText; wrapMode: Text.NoWrap
            color: Theme.tokens.surface
        }
    }
    Text {
        textFormat: Text.PlainText
        visible: !root.scene && !root.cell && !root.miniature && root.otherOutput
        z: 3
        x: 12; y: parent.height - 22
        text: String(root.workspace.monitor || '')
        color: Theme.tokens.textMuted
        font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption
        elide: Text.ElideRight; width: parent.width - 24
    }
    MouseArea {
        cursorShape: Qt.PointingHandCursor
        anchors.fill: parent
        onClicked: {
            if (root.miniature) root.workspaceSelected(root.workspaceId);
            else if (root.cell && root.navigation.pickerOpen && root.navigation.selectedWindow)
                root.navigation.moveSelected(root.workspaceId);
            else root.navigation.activateWorkspace(root.workspaceId);
        }
    }
    DropArea {
        id: destination
        anchors.fill: parent
        keys: ['pentad-window']
        onEntered: drag => {
            drag.accepted = !!drag.source && root.navigation.canDrop(drag.source.windowToken, root.workspaceId);
            root.dropHover = drag.accepted;
            root.dropPoint = drag.accepted ? root.globalPoint(drag) : null;
            if (drag.accepted) drag.accept(Qt.MoveAction);
        }
        onPositionChanged: drag => root.dropPoint = root.globalPoint(drag)
        onExited: { root.dropHover = false; root.dropPoint = null; }
        onDropped: drag => {
            root.dropHover = false;
            root.dropPoint = null;
            const local = destination.mapToItem(canvas, drag.x, drag.y);
            const point = Layout.unprojectPoint(local, root.workarea, { width: canvas.width, height: canvas.height });
            if (drag.source && root.navigation.drop(drag.source.windowToken, root.workspaceId, point))
                drag.accept(Qt.MoveAction);
            else drag.accepted = false;
        }
        Connections {
            target: root.navigation
            function onDragTokenChanged() { if (!root.navigation.dragToken) root.dropHover = false; }
        }
    }
    function globalPoint(drag) {
        const local = destination.mapToItem(canvas, drag.x, drag.y);
        return Layout.unprojectPoint(local, root.workarea, { width: canvas.width, height: canvas.height });
    }
    ContinuousSurface {
        id: canvas
        objectName: 'overview-workspace-screen-' + root.workspaceId
        x: root.cell ? (root.width - width) / 2 : root.scene ? 0 : 8
        y: root.cell ? root.headerHeight + root.cellPadding
            + (root.height - root.headerHeight - 2 * root.cellPadding - height) / 2 : root.scene ? 0 : root.miniature ? 26 : 36
        width: root.cell ? root.screenFit.width : Math.max(0, root.width - (root.scene ? 0 : 16))
        height: root.cell ? root.screenFit.height : Math.max(0, root.height - y - (root.scene ? 0 : 8)
            - (!root.scene && !root.miniature && root.otherOutput ? 22 : 0))
        extent: root.scene ? 20 : root.play ? Metrics.radiusRow : root.cell ? Metrics.radiusRow - root.cellPadding : 10
        fill: Qt.alpha(Theme.tokens.surface, root.scene ? 0.12 : root.cell ? 0.62 : 0.48)
        Rectangle {
            visible: !root.occupied && !root.cell
            anchors.centerIn: parent
            width: 30; height: 22; radius: Metrics.radiusSmall
            color: Theme.tokens.layerWell
        }
        // Where the dragged window will land: a lit field with its app, over the half it splits.
        Item {
            id: ghost
            objectName: 'overview-drop-ghost-' + root.workspaceId
            visible: !!root.ghost
            z: 4
            x: root.ghost?.x ?? 0; y: root.ghost?.y ?? 0
            width: root.ghost?.width ?? 0; height: root.ghost?.height ?? 0
            ContinuousSurface {
                anchors.fill: parent; anchors.margins: Metrics.space1
                extent: Math.max(Metrics.radiusTag, canvas.extent - Metrics.space1)
                fill: Qt.tint(Theme.tokens.surfaceOverlay, Theme.tokens.layerHover)
            }
            DropOutline {
                anchors.fill: parent; anchors.margins: Metrics.space1
                extent: Math.max(Metrics.radiusTag, canvas.extent - Metrics.space1)
                active: true
            }
            // The held window shrinks over the middle of this place, so the words sit at its foot.
            PentadText {
                visible: ghost.width >= 96 && ghost.height >= 2 * Metrics.space6
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom; anchors.bottomMargin: Metrics.space4
                font.weight: Font.Medium
                text: root.services.text('Move here')
                textFormat: Text.PlainText; wrapMode: Text.NoWrap
            }
        }
        PentadText {
            visible: root.scene && !root.occupied && canvas.width >= 180 && canvas.height >= 100
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height / 2 + 28
            text: root.services.text('Empty workspace')
            color: Theme.tokens.textMuted
        }
        Repeater {
            model: ScriptModel { values: Presentation.overviewWindowIds(root.clients) }
            delegate: Item {
                id: windowItem
                objectName: (root.miniature ? 'overview-mini-client-' : 'overview-client-') + client.address
                required property string modelData
                required property int index
                readonly property var client: root.clients.find(client => client.instanceId === modelData)
                    || ({ instanceId: modelData, address: '', width: 0, height: 0 })
                readonly property var windowRef: ({ address: client.address, instanceId: client.instanceId })
                readonly property var projection: Layout.projectWindow(client, root.workarea,
                    { width: canvas.width, height: canvas.height })
                readonly property bool selected: root.navigation.selectedWindow
                    && root.navigation.selectedWindow.instanceId === client.instanceId
                x: projection ? projection.x : 0
                y: projection ? projection.y : 0
                width: projection ? projection.width : 0
                height: projection ? projection.height : 0
                visible: projection !== null
                // A lifted window leaves an empty place behind, so it reads as picked up.
                readonly property bool lifted: !!proxy.windowToken
                opacity: lifted ? 1
                    : !root.miniature && root.windowSelectedHere && !selected && !hoverHandler.hovered ? 0.55 : 1
                z: selected ? 2 : 1
                Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
                DropOutline {
                    visible: windowItem.lifted
                    anchors.fill: parent; anchors.margins: 1
                    extent: Metrics.radiusTag
                    fill: Theme.tokens.layerWell
                }
                WindowPreview {
                    visible: !windowItem.lifted
                    anchors.fill: parent; anchors.margins: 1
                    client: windowItem.client
                    showFallbackTitle: false
                    showIconWithContent: false
                    sharedCapture: !!root.capturePool
                    frame: root.capturePool ? root.capturePool.frameFor(windowItem.client.instanceId) : null
                    source: !root.capturePool && !root.miniature && root.captureIds.indexOf(windowItem.client.instanceId) >= 0
                        && !(root.services?.preview || root.services?.safeMode)
                        && root.services && root.services.hyprland
                        ? root.services.hyprland.captureSourceFor(windowItem.windowRef) : null
                    captureEnabled: !root.miniature && root.captureIds.indexOf(windowItem.client.instanceId) >= 0
                        && !(root.services?.preview || root.services?.safeMode)
                    opacity: !root.query || (String(windowItem.client.title || '') + ' '
                        + String(windowItem.client.appId || windowItem.client.appClass || '')).toLocaleLowerCase().includes(root.query.toLocaleLowerCase())
                        ? 1 : 0.35
                }
                Item {
                    id: hitTarget
                    objectName: (root.miniature ? 'overview-mini-hit-' : 'overview-hit-') + windowItem.client.instanceId
                    readonly property var windowRef: windowItem.windowRef
                    property bool dragged: false
                    property bool completingDrop: false
                    width: Math.max(28, windowItem.width)
                    height: Math.max(28, windowItem.height)
                    x: (windowItem.width - width) / 2
                    y: (windowItem.height - height) / 2
                    function cancelDrag() {
                        const token = proxy.windowToken;
                        proxy.Drag.cancel();
                        proxy.windowToken = null;
                        root.navigation.cancelDrag(token);
                    }
                    Rectangle {
                        id: proxy
                        objectName: (root.miniature ? 'overview-mini-drag-' : 'overview-drag-') + windowItem.client.instanceId
                        parent: root.dragLayer
                        property var windowToken: null
                        readonly property var previewSize: Layout.fitPreview(
                            Math.max(1, windowItem.client.width), Math.max(1, windowItem.client.height), 320, 220)
                        width: previewSize.width; height: previewSize.height
                        visible: !!windowToken
                        radius: Metrics.radiusCard
                        color: Qt.alpha(Theme.tokens.surface, 0.95)
                        opacity: 0.96
                        // Held in the hand: a slight lean, like the drag card elsewhere in the shell.
                        rotation: Theme.tokens.reducedMotion ? 0 : -2
                        // Over a target it shrinks around the pointer, so the place it lands stays in view.
                        property bool overTarget: !!Drag.target
                        scale: overTarget ? 0.4 : 1
                        Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
                        Drag.active: !!windowToken
                        Drag.source: proxy
                        Drag.keys: ['pentad-window']
                        Drag.supportedActions: Qt.MoveAction
                        Drag.proposedAction: Qt.MoveAction
                        Drag.hotSpot.x: width / 2
                        Drag.hotSpot.y: height / 2
                        WindowPreview {
                            anchors.fill: parent; anchors.margins: 2
                            client: windowItem.client
                            source: null; captureEnabled: false
                            sharedCapture: true
                            frame: root.capturePool ? root.capturePool.frameFor(windowItem.client.instanceId) : null
                            showFallbackTitle: true; showIconWithContent: false
                        }
                    }
                    Connections {
                        target: root.navigation
                        function onDragTokenChanged() {
                            if (!hitTarget.completingDrop && proxy.windowToken && root.navigation.dragToken !== proxy.windowToken) {
                                proxy.Drag.cancel();
                                proxy.windowToken = null;
                            }
                        }
                    }
                    Component.onDestruction: cancelDrag()
                    HoverHandler { id: hoverHandler }
                    MouseArea {
                        cursorShape: Qt.PointingHandCursor
                        anchors.fill: parent
                        onPressed: hitTarget.dragged = false
                        onClicked: {
                            if (hitTarget.dragged) return;
                            if (root.miniature) root.workspaceSelected(root.workspaceId);
                            else {
                                root.navigation.selectWindow(windowItem.windowRef);
                                root.navigation.activateSelected();
                            }
                        }
                    }
                    // Select without opening, so pointer users can act on the window in the Board.
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        enabled: root.cell && !root.navigation.dragToken && !root.navigation.pickerOpen
                        onTapped: root.navigation.selectWindow(windowItem.windowRef)
                    }
                    DragHandler {
                        id: dragHandler
                        enabled: !windowItem.client.pinned
                            && (!windowItem.client.grouped || windowItem.client.grouped.length === 0)
                        target: null
                        function positionProxy() {
                            const point = root.dragLayer.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y);
                            proxy.x = point.x - proxy.width / 2;
                            proxy.y = point.y - proxy.height / 2;
                            root.dragPositionChanged(point);
                        }
                        onCentroidChanged: if (active) positionProxy()
                        onCanceled: hitTarget.cancelDrag()
                        onActiveChanged: {
                            if (active) {
                                hitTarget.dragged = true;
                                positionProxy();
                                proxy.windowToken = root.navigation.beginDrag(windowItem.windowRef);
                            } else {
                                if (proxy.windowToken) {
                                    const token = proxy.windowToken;
                                    hitTarget.completingDrop = true;
                                    proxy.Drag.drop();
                                    hitTarget.completingDrop = false;
                                    proxy.windowToken = null;
                                    root.navigation.cancelDrag(token);
                                }
                            }
                        }
                    }
                }
                Rectangle {
                    visible: !root.miniature && (windowItem.selected || hoverHandler.hovered) && windowItem.width >= 88 && windowItem.height >= 44
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    anchors.margins: Metrics.space1
                    height: 24; radius: Metrics.radiusSmall
                    color: Qt.alpha(Theme.tokens.surface, 0.9)
                    Text {
                        anchors.fill: parent; anchors.leftMargin: Metrics.space2; anchors.rightMargin: Metrics.space2
                        verticalAlignment: Text.AlignVCenter
                        text: String(windowItem.client.title || windowItem.client.appClass || '')
                        textFormat: Text.PlainText
                        color: Theme.tokens.text
                        font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
