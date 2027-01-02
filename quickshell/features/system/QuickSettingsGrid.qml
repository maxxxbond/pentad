pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/control-model.mjs" as Controls

Item {
    id: root
    required property var services
    property var brightness: null
    // The level sliders that are on the grid right now, by definition id.
    property var levelControls: ({})
    readonly property var quickSettings: services.quickSettings
    readonly property var quickState: quickSettings ? quickSettings.state : ({ kind: "unavailable" })
    readonly property var tiles: tileModel.tiles
    signal detailsRequested(string section)
    QuickTiles {
        id: tileModel
        services: root.services
        onDetailsRequested: function(section) { root.detailsRequested(section); }
    }

    // The quick settings service refreshes periodically only while a grid is on screen.
    property var heldQuickSettings: null
    function holdQuickSettings(on) {
        const service = on ? quickSettings : heldQuickSettings;
        if (!service || typeof service.acquire !== "function") return;
        if (on) service.acquire(root);
        else service.release(root);
        heldQuickSettings = on ? service : null;
    }
    onVisibleChanged: holdQuickSettings(visible)
    Component.onCompleted: holdQuickSettings(visible)
    Component.onDestruction: holdQuickSettings(false)

    property var menuLayout: services.config.documents.layout.controlCenter || Controls.defaultQuickMenu
    property string pendingSave: ""
    property string menuError: ""
    property var contextControl: null
    property var contextPlacement: null
    readonly property var contextInfo: contextPlacement
        ? tiles.find(function(tile) { return tile.key === contextPlacement.definitionId; }) || ({}) : ({})
    readonly property var contextDefinition: contextPlacement ? definitionFor(contextPlacement.definitionId) : null
    readonly property var normalizedMenu: Controls.validateMenuLayout(menuLayout)
    readonly property alias menuGrid: grid

    // Editing works on a draft: every move, resize and column change is live, and the
    // draft is saved once when editing ends, so a half-finished drag never reaches the config.
    property bool editing: false
    property var draft: null
    readonly property var savedMenu: normalizedMenu.ok ? Controls.withLevelControls(normalizedMenu.value) : Controls.defaultQuickMenu
    readonly property var activeMenu: editing && draft ? draft : savedMenu
    readonly property int chosenColumns: Controls.menuColumns(activeMenu)
    readonly property int displayColumns: width >= 280 ? chosenColumns : Math.min(2, chosenColumns)
    readonly property var quickKeys: Controls.defaultQuickMenu.items.map(function(item) { return item.definitionId; })
    readonly property var hiddenTiles: quickKeys.filter(function(key) {
        return !activeMenu.items.some(function(item) { return item.definitionId === key && item.visible !== false; });
    }).map(function(key) { return tiles.find(function(tile) { return tile.key === key; }); }).filter(Boolean)
    readonly property real editBarHeight: editing ? Metrics.controlMedium + 8 : 0
    // While a shelf control is carried: its id, and whether it is over the grid right now. A placed
    // control held over the shelf arms its removal instead.
    property string carryingId: ""
    property bool carriedIn: false
    property bool removeArmed: false
    // The shelf keeps its list still while something is carried, so the control under the pointer
    // is not rebuilt mid-drag.
    property var shelfItems: []
    readonly property real shelfHeight: editing
        ? Metrics.space3 + Metrics.space2 * 2 + Math.max(shelfGrid.implicitHeight, grid.cellHeight) : 0
    implicitHeight: editBarHeight + grid.implicitHeight + shelfHeight
    onHiddenTilesChanged: refreshShelf()
    onChosenColumnsChanged: refreshShelf()
    onEditingChanged: refreshShelf()

    function refreshShelf() {
        if (carryingId !== "") return;
        const columns = chosenColumns;
        const items = activeMenu.items;
        shelfItems = editing ? hiddenTiles.map(function(tile) {
            return Controls.offeredPlacement(items, tile.key, columns);
        }).filter(Boolean) : [];
    }

    // What each tile shows and does lives in QuickTiles, which the bar's pinned tiles share.
    function activate(tile) { tileModel.activate(tile); }
    function openTailscale() { tileModel.openTailscale(); }

    function definitionFor(key) {
        const info = tiles.find(function(tile) { return tile.key === key; });
        return info ? Controls.controlDefinition(key, {
            label: info.title,
            icon: Qt.resolvedUrl("../../assets/icons/material/" + info.icon).toString()
        }) : null;
    }

    function stateFor(key) {
        const info = tiles.find(function(tile) { return tile.key === key; }) || ({});
        return { available: info.available === true, active: info.active === true,
            pending: info.pending === true, error: info.error || "", subtitle: info.subtitle || "",
            unavailableReason: info.available ? "" : info.reason || info.subtitle || "",
            choices: [], selectedId: "" };
    }

    function showContext(control, placement) {
        if (editing) return;
        const sameTrigger = contextControl === control;
        contextControl = control;
        contextPlacement = placement;
        menuError = "";
        if (contextMenu.opened && !sameTrigger) contextMenu.open();
        else contextMenu.toggle();
    }

    function saveMenu(menu) {
        const checked = Controls.validateMenuLayout(menu);
        if (!checked.ok) { menuError = checked.errors.join("; "); return false; }
        pendingSave = services.config.save("layout", Object.assign({}, services.config.documents.layout,
            { controlCenter: checked.value }));
        return true;
    }

    function savePlacement(patch) {
        if (!contextPlacement || pendingSave) return;
        saveMenu(Object.assign({}, savedMenu, { items: savedMenu.items.map(function(item) {
            return item.instanceId === contextPlacement.instanceId ? Object.assign({}, item, patch) : item;
        }) }));
    }

    function changeTemplate(template) {
        if (!Controls.supportsTemplate(contextDefinition, template)) return;
        const span = Controls.defaultSpan(template);
        if (template !== "icon") span.columnSpan = template === "row" ? chosenColumns
            : Controls.minimumTemplateColumns(template, chosenColumns);
        savePlacement(Object.assign({ template: template }, span));
    }

    function changeSize(columns, rows) {
        savePlacement({ columnSpan: columns, rowSpan: rows });
    }

    // A level slider's own menu switches between a full flat line and an upright capsule.
    function setLevelTemplate(instanceId, template) {
        const span = template === "range-vertical" ? { columnSpan: 1, rowSpan: 3 } : { columnSpan: chosenColumns, rowSpan: 1 };
        const update = function(items) {
            return items.map(function(item) {
                return item.instanceId === instanceId ? Object.assign({}, item, { template: template }, span) : item;
            });
        };
        if (editing && draft) setDraftItems(update(draft.items));
        else if (!pendingSave) saveMenu(Object.assign({}, savedMenu, { items: update(savedMenu.items) }));
    }

    function registerLevel(key, control) {
        const next = Object.assign({}, levelControls);
        next[key] = control;
        levelControls = next;
    }

    function unregisterLevel(key, control) {
        if (levelControls[key] !== control) return;
        const next = Object.assign({}, levelControls);
        delete next[key];
        levelControls = next;
    }

    function resetLayout() {
        if (pendingSave) return;
        if (editing) {
            draft = JSON.parse(JSON.stringify(Controls.defaultQuickMenu));
            return;
        }
        pendingSave = services.config.save("layout", Object.assign({}, services.config.documents.layout,
            { controlCenter: Controls.defaultQuickMenu }));
    }

    function beginEdit() {
        if (editing) return;
        contextMenu.close();
        menuError = "";
        draft = JSON.parse(JSON.stringify(Object.assign({ columns: chosenColumns }, savedMenu)));
        editing = true;
    }

    function finishEdit() {
        if (!editing) return;
        const value = draft;
        grid.draggingId = "";
        shelfGrid.draggingId = "";
        carryingId = "";
        carriedIn = false;
        removeArmed = false;
        editing = false;
        draft = null;
        if (value && (value.columns !== Controls.menuColumns(savedMenu)
            || JSON.stringify(value.items) !== JSON.stringify(savedMenu.items)))
            saveMenu(value);
    }

    function setDraftItems(items) {
        if (!draft) return;
        draft = { version: 1, columns: draft.columns, items: items };
    }

    function setColumns(columns) {
        if (!editing || !draft || draft.columns === columns) return;
        draft = Controls.rescaleMenu(draft, columns);
    }

    function resizeItem(instanceId, columns, rows) {
        if (!draft) return;
        const definitions = Controls.builtinDefinitions;
        setDraftItems(draft.items.map(function(item) {
            return item.instanceId === instanceId
                ? Controls.resizePlacement(item, definitions[item.definitionId], columns, rows, draft.columns) : item;
        }));
    }

    function moveItem(instanceId, row, column) {
        if (!draft) return;
        const index = Controls.dropIndex(draft.items, grid.resolvedLayout.items, row, column, draft.columns, instanceId);
        const next = Controls.moveItem(draft.items, instanceId, index);
        if (next.map(function(item) { return item.instanceId; }).join() !== draft.items.map(function(item) { return item.instanceId; }).join())
            setDraftItems(next);
    }

    function stepItem(instanceId, delta) {
        if (!draft) return;
        const index = draft.items.findIndex(function(item) { return item.instanceId === instanceId; });
        if (index >= 0) setDraftItems(Controls.moveItem(draft.items, instanceId, index + delta));
    }

    function hideItem(instanceId) {
        if (draft) setDraftItems(Controls.setItemVisible(draft.items, instanceId, false));
    }

    function addItem(definitionId) {
        if (draft) setDraftItems(Controls.addControl(draft.items, definitionId, draft.columns));
    }

    // A shelf control carried over the grid joins the draft at once, so the grid parts for it;
    // carried back out, it is hidden again. Nothing is saved until editing ends.
    function carryIn(definitionId) {
        if (!draft) return;
        addItem(definitionId);
        carriedIn = true;
    }

    function carryOut(definitionId) {
        if (draft) setDraftItems(Controls.setItemVisible(draft.items, definitionId, false));
        grid.draggingId = "";
        carriedIn = false;
    }

    function endCarry() {
        grid.draggingId = "";
        shelfGrid.draggingId = "";
        carryingId = "";
        carriedIn = false;
        refreshShelf();
    }

    Connections {
        target: root.services.config
        function onCommandFinished(requestId, result) {
            if (requestId !== root.pendingSave) return;
            root.pendingSave = "";
            root.menuError = result.ok ? "" : result.message || result.reason;
            if (result.ok) contextMenu.close();
        }
    }

    QuickSettingsEditBar {
        id: editBar
        width: root.width
        height: Math.max(0, root.editBarHeight - 8)
        services: root.services
        editing: root.editing
        chosenColumns: root.chosenColumns
        onColumnsRequested: function(columns) { root.setColumns(columns); }
        onResetRequested: root.resetLayout()
        onDoneRequested: root.finishEdit()
    }

    MenuGrid {
        id: grid
        // Keep the carried control and its corner mark above the receiving shelf.
        z: root.removeArmed ? 1 : 0
        y: root.editBarHeight
        width: root.width
        columns: root.displayColumns
        cellHeight: 48
        spacing: Metrics.space2
        editing: root.editing
        // Free cells only matter while something is carried; at rest the editor shows the controls alone.
        showFree: root.editing && grid.draggingId !== ""
        placements: root.activeMenu.items
        Behavior on y { NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
        delegate: cellComponent
    }

    // One cell for both places: a control on the grid, and the same control waiting on the shelf
    // below it while editing, drawn exactly as it will look once it is placed.
    Component {
        id: cellComponent
        FocusScope {
            id: cell
            property var placement: ({ definitionId: "", template: "icon" })
            readonly property var host: parent && parent.parent ? parent.parent : null
            readonly property bool shelved: host === shelfGrid
            readonly property string key: placement.instanceId || ""
            readonly property bool level: Controls.levelControlIds.indexOf(placement.definitionId) >= 0
            readonly property bool lifted: (cell.host && cell.host.draggingId === key) || resizeArea.pressed
            readonly property bool pointed: hover.hovered || cell.activeFocus
            // The remove disc and the resize handle belong to the control under the pointer or the
            // keyboard, so a grid of fifteen controls is not covered in badges.
            readonly property bool handles: root.editing && !cell.shelved && grid.draggingId === "" && root.carryingId === ""
                && (cell.pointed || resizeArea.pressed)
            // The discs sit on the control's own rounded corner, at 45°, whatever its shape.
            readonly property real shapeRadius: placement.template === "tile" || placement.template === "vertical"
                ? Metrics.radiusLarge : Math.min(width, height) / 2
            readonly property real cornerInset: shapeRadius * (1 - Math.SQRT1_2)
            objectName: (shelved ? "control-center-shelf-" : "control-center-edit-cell-") + key
            activeFocusOnTab: root.editing
            opacity: cell.shelved && root.carryingId === key && root.carriedIn ? 0 : 1
            scale: cell.lifted && !cell.shelved && root.removeArmed ? 0.88 : cell.lifted ? 1.03 : 1
            Behavior on scale { NumberAnimation { duration: Motion.medium; easing.type: Easing.OutBack } }
            Accessible.role: root.editing ? Accessible.Grouping : Accessible.NoRole
            Accessible.name: root.editing ? tile.label : ""
            Accessible.description: !root.editing ? ""
                : cell.shelved ? root.services.text("Drag into the panel, or press Enter to add")
                : root.services.text("Drag or use arrows to move; Shift with arrows resizes; Delete hides")
            Keys.enabled: root.editing
            Keys.onPressed: function(event) {
                const id = cell.key;
                const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                if (cell.shelved) {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) root.addItem(id);
                    else if (event.key === Qt.Key_Escape) root.finishEdit();
                    else return;
                } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) root.hideItem(id);
                else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.finishEdit();
                else if (shift && event.key === Qt.Key_Right) root.resizeItem(id, cell.placement.columnSpan + 1, cell.placement.rowSpan);
                else if (shift && event.key === Qt.Key_Left) root.resizeItem(id, cell.placement.columnSpan - 1, cell.placement.rowSpan);
                else if (shift && event.key === Qt.Key_Down) root.resizeItem(id, cell.placement.columnSpan, cell.placement.rowSpan + 1);
                else if (shift && event.key === Qt.Key_Up) root.resizeItem(id, cell.placement.columnSpan, cell.placement.rowSpan - 1);
                else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) root.stepItem(id, 1);
                else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) root.stepItem(id, -1);
                else return;
                event.accepted = true;
            }
            HoverHandler {
                id: hover
                // Reaches the discs that sit over the control's corners.
                margin: Metrics.space2
                enabled: root.editing
            }

            // Only a pointed or keyboard-focused icon needs its name on screen.
            Loader {
                active: cell.shelved && root.editing && cell.placement.template === "icon"
                sourceComponent: PentadHint {
                    parent: cell
                    axis: "horizontal"
                    objectName: "control-center-shelf-hint-" + cell.key
                    text: tile.label
                    readonly property bool carrying: root.carryingId !== "" || grid.draggingId !== ""
                    shown: cell.pointed && !carrying
                    // A hint must not cover the drop preview.
                    onCarryingChanged: if (carrying && visible) dismiss()
                }
            }

            PentadControl {
                id: tile
                readonly property var info: root.tiles.find(function(item) { return item.key === cell.placement.definitionId; }) || ({})
                anchors.fill: parent
                visible: !cell.level
                popupManager: root.services.popups || null
                contextOpened: contextMenu.opened && root.contextControl === tile
                definition: root.definitionFor(cell.placement.definitionId)
                controlState: root.stateFor(cell.placement.definitionId)
                presentation: cell.placement.template
                holdForDetails: !root.editing && cell.placement.definitionId === "lighting"
                function setNames() {
                    const prefix = cell.shelved ? "control-center-shelf-" : "control-center-";
                    primaryButton.objectName = !cell.shelved && cell.placement.definitionId === "energy" ? "control-center-tile-energy"
                        : prefix + "toggle-" + cell.placement.definitionId;
                    detailsButton.objectName = prefix + "details-" + cell.placement.definitionId;
                }
                Component.onCompleted: setNames()
                Connections {
                    target: cell
                    function onPlacementChanged() { tile.setNames(); }
                    function onShelvedChanged() { tile.setNames(); }
                }
                onCommandRequested: function(action, value) {
                    if (action === "toggle" || action === "tailscale.open" || action === "screenshot.capture") root.activate(info);
                }
                onDetailsRequested: if (info.section) root.detailsRequested(info.section)
                onContextRequested: root.showContext(tile, cell.placement)
            }

            // Volume, microphone and brightness keep their own request logic; the cell only
            // gives them a size, and their presentation follows it. A level waiting on the shelf
            // is only a picture of itself, so it does not stand in for the panel's slider.
            Loader {
                anchors.fill: parent
                active: cell.level
                enabled: !root.editing
                sourceComponent: cell.placement.definitionId === "brightness" ? brightnessLevel : audioLevel
            }
            Component {
                id: brightnessLevel
                BrightnessControls {
                    id: brightnessItem
                    readonly property string levelKey: cell.placement.definitionId
                    brightness: root.brightness
                    services: root.services
                    compact: true
                    layoutManaged: true
                    // The reviewed bounded rail is primary only for the horizontal grid level.
                    boundedRegulatorPreview: cell.placement.template === "range-horizontal"
                    presentation: cell.placement.template
                    levelHeight: cell.height
                    Component.onCompleted: if (!cell.shelved) root.registerLevel(levelKey, brightnessItem)
                    Component.onDestruction: root.unregisterLevel(levelKey, brightnessItem)
                }
            }
            Component {
                id: audioLevel
                AudioControls {
                    id: audioItem
                    readonly property string levelKey: cell.placement.definitionId
                    objectName: cell.shelved ? "control-center-shelf-level-" + levelKey
                        : levelKey === "audio-input" ? "control-center-microphone-range" : "control-center-audio-range"
                    services: root.services
                    kinds: [levelKey === "audio-input" ? "input" : "output"]
                    compact: true
                    layoutManaged: true
                    boundedRegulatorPreview: cell.placement.template === "range-horizontal"
                    presentation: cell.placement.template
                    levelHeight: cell.height
                    onDetailsRequested: function(section) { root.detailsRequested(section); }
                    onPresentationRequested: function(value) { root.setLevelTemplate(cell.placement.instanceId, value); }
                    Component.onCompleted: if (!cell.shelved) root.registerLevel(levelKey, audioItem)
                    Component.onDestruction: root.unregisterLevel(levelKey, audioItem)
                }
            }

            // Editing: the whole control is a handle. On the grid it moves the control, and dropping
            // it on the shelf takes it out; on the shelf it carries the control into the grid, where the
            // neighbours part for it, and a plain click adds it at the end.
            MouseArea {
                id: dragArea
                objectName: (cell.shelved ? "control-center-shelf-drag-" : "control-center-edit-drag-") + cell.key
                anchors.fill: parent
                z: 20
                enabled: root.editing
                visible: root.editing
                // Takes the pointer's hover too, so the control underneath shows no hover or hint while editing.
                hoverEnabled: true
                preventStealing: true
                cursorShape: cell.lifted || root.carryingId === cell.key ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point grab: Qt.point(0, 0)
                property string lastCell: ""
                property bool moved: false
                onPressed: function(mouse) {
                    grab = Qt.point(mouse.x, mouse.y);
                    lastCell = "";
                    moved = false;
                    cell.forceActiveFocus();
                }
                onPositionChanged: function(mouse) {
                    if (!pressed) return;
                    if (!moved && Math.abs(mouse.x - grab.x) + Math.abs(mouse.y - grab.y) < 6) return;
                    moved = true;
                    const point = mapToItem(grid, mouse.x, mouse.y);
                    if (cell.shelved) {
                        root.carryingId = cell.key;
                        // Over the grid the control is placed for real and the grid makes room;
                        // anywhere else it stays a shelf control under the pointer.
                        if (point.y < grid.height + Metrics.space2) {
                            if (!root.carriedIn) {
                                root.carryIn(cell.key);
                                lastCell = "";
                            }
                            shelfGrid.draggingId = "";
                            grid.dragPosition = Qt.point(point.x - grab.x, point.y - grab.y);
                            grid.draggingId = cell.key;
                        } else {
                            if (root.carriedIn) root.carryOut(cell.key);
                            const onShelf = mapToItem(shelfGrid, mouse.x, mouse.y);
                            shelfGrid.dragPosition = Qt.point(onShelf.x - grab.x, onShelf.y - grab.y);
                            shelfGrid.draggingId = cell.key;
                            return;
                        }
                    } else {
                        grid.dragPosition = Qt.point(point.x - grab.x * cell.scale, point.y - grab.y * cell.scale);
                        grid.draggingId = cell.key;
                        // Below the grid is the shelf: letting go there takes the control out.
                        root.removeArmed = point.y > grid.height + Metrics.space2;
                        if (root.removeArmed) {
                            lastCell = "";
                            return;
                        }
                    }
                    const target = grid.cellAt(point.x, point.y);
                    const spot = target.row + ":" + target.column;
                    if (spot === lastCell) return;
                    lastCell = spot;
                    root.moveItem(cell.key, target.row, target.column);
                }
                onReleased: {
                    if (cell.shelved) {
                        if (!moved) root.addItem(cell.key);
                        root.endCarry();
                    } else {
                        const remove = root.removeArmed && grid.draggingId === cell.key;
                        grid.draggingId = "";
                        root.removeArmed = false;
                        if (remove) root.hideItem(cell.key);
                    }
                }
                onCanceled: {
                    if (cell.shelved) {
                        if (root.carriedIn) root.carryOut(cell.key);
                        root.endCarry();
                    } else {
                        grid.draggingId = "";
                        root.removeArmed = false;
                    }
                }
            }
            // The same corner mark describes the drop on the moving control, not on a separate label.
            Button {
                id: editAction
                objectName: (cell.shelved ? "control-center-edit-add-" : "control-center-edit-remove-") + cell.key
                readonly property bool placing: !cell.shelved && root.carriedIn && root.carryingId === cell.key
                readonly property bool dropCue: !cell.shelved && grid.draggingId === cell.key && (root.removeArmed || placing)
                readonly property bool addMark: cell.shelved || placing
                readonly property bool shown: dropCue || (cell.shelved
                    ? root.editing && root.carryingId === "" && grid.draggingId === "" && cell.pointed
                    : cell.handles && !cell.lifted)
                x: cell.cornerInset - width / 2
                y: cell.cornerInset - height / 2
                z: 30
                width: 22
                height: 22
                padding: 0
                visible: opacity > 0
                opacity: shown ? 1 : 0
                scale: shown ? (down ? 0.9 : 1) : 0.4
                enabled: shown && !dropCue
                focusPolicy: Qt.NoFocus
                Accessible.ignored: dropCue
                Accessible.name: cell.shelved ? root.services.text("Add {name}", { name: tile.label })
                    : root.services.text("Hide {name}", { name: tile.label })
                Behavior on opacity { NumberAnimation { duration: Motion.reveal; easing.type: Motion.easeStandard } }
                Behavior on scale { NumberAnimation { duration: Motion.reveal; easing.type: Easing.OutBack } }
                onClicked: if (cell.shelved) root.addItem(cell.key); else root.hideItem(cell.key)
                background: Rectangle {
                    radius: height / 2
                    color: editAction.addMark ? Theme.tokens.accent : editAction.dropCue ? Theme.tokens.text
                        : editAction.hovered ? Theme.tokens.error : Theme.tokens.surfaceOverlay
                    border.width: 2
                    border.color: Theme.tokens.surface
                    Behavior on color { ColorAnimation { duration: Motion.state } }
                }
                contentItem: Item {
                    PentadIcon {
                        anchors.centerIn: parent
                        source: editAction.addMark ? Qt.resolvedUrl("../../assets/icons/material/controls/add-symbolic.svg")
                            : Qt.resolvedUrl("../../assets/icons/material/controls/remove-symbolic.svg")
                        pixelSize: Metrics.panelIcon
                        color: editAction.addMark ? Theme.tokens.onAccent : editAction.dropCue ? Theme.tokens.surface : Theme.tokens.text
                    }
                }
            }
            Rectangle {
                objectName: "control-center-edit-resize-" + cell.key
                x: parent.width - cell.cornerInset - width / 2
                y: parent.height - cell.cornerInset - height / 2
                z: 30
                width: 22
                height: 22
                radius: height / 2
                color: resizeArea.pressed || resizeArea.containsMouse ? Qt.lighter(Theme.tokens.accent, 1.1) : Theme.tokens.accent
                border.width: 2
                border.color: Theme.tokens.surface
                visible: !cell.shelved && opacity > 0
                opacity: cell.handles ? 1 : 0
                scale: cell.handles ? (resizeArea.pressed ? 1.15 : 1) : 0.4
                Accessible.role: Accessible.Button
                Accessible.name: root.services.text("Resize {name}", { name: tile.label })
                Behavior on opacity { NumberAnimation { duration: Motion.reveal; easing.type: Motion.easeStandard } }
                Behavior on scale { NumberAnimation { duration: Motion.reveal; easing.type: Easing.OutBack } }
                Behavior on color { ColorAnimation { duration: Motion.state } }
                PentadIcon {
                    anchors.centerIn: parent
                    source: Qt.resolvedUrl("../../assets/icons/material/controls/open-in-full-symbolic.svg")
                    pixelSize: 12
                    color: Theme.tokens.onAccent
                    rotation: 90
                }
                MouseArea {
                    id: resizeArea
                    anchors.fill: parent
                    anchors.margins: -6
                    enabled: root.editing && !cell.shelved
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: Qt.SizeFDiagCursor
                    property point start: Qt.point(0, 0)
                    property real startWidth: 0
                    property real startHeight: 0
                    onPressed: function(mouse) {
                        start = mapToItem(grid, mouse.x, mouse.y);
                        startWidth = cell.placement.columnSpan * (grid.cellWidth + grid.spacing);
                        startHeight = cell.placement.rowSpan * (grid.cellHeight + grid.spacing);
                        cell.forceActiveFocus();
                    }
                    onPositionChanged: function(mouse) {
                        if (!pressed) return;
                        const point = mapToItem(grid, mouse.x, mouse.y);
                        const columns = Math.round((startWidth + point.x - start.x) / (grid.cellWidth + grid.spacing));
                        const rows = Math.round((startHeight + point.y - start.y) / (grid.cellHeight + grid.spacing));
                        if (columns !== cell.placement.columnSpan || rows !== cell.placement.rowSpan)
                            root.resizeItem(cell.placement.instanceId, columns, rows);
                    }
                }
            }
        }
    }

    // The shelf: controls that are not in the panel, each in the shape it takes once placed.
    // Carry one up into the grid to place it; carry a placed control down here to take it out.
    Item {
        id: shelf
        objectName: "control-center-edit-shelf"
        y: grid.y + grid.height + Metrics.space3
        width: root.width
        height: Math.max(0, root.shelfHeight - Metrics.space3)
        visible: opacity > 0
        opacity: root.editing ? 1 : 0
        enabled: root.editing
        readonly property string stateDescription: root.removeArmed ? root.services.text("Release to remove")
            : root.carriedIn ? root.services.text("Release to add")
            : root.shelfItems.length === 0 ? root.services.text("All added") : ""
        Accessible.role: Accessible.Grouping
        Accessible.name: root.services.text("Available controls")
        Accessible.description: stateDescription
        Behavior on opacity { NumberAnimation { duration: Motion.reveal; easing.type: Motion.easeStandard } }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.tokens.text
            opacity: 0.07
        }
        // While a placed control is held over the shelf, the shelf answers as the place it will go.
        Rectangle {
            objectName: "control-center-edit-shelf-drop"
            y: Metrics.space3 - Metrics.space2
            width: parent.width
            height: parent.height - y
            radius: Metrics.radiusLarge
            color: Theme.tokens.layerWash
            opacity: root.removeArmed ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.state } }
        }
        // A quiet check marks an empty shelf. Keep the drop target usable even with no controls in it.
        PentadIcon {
            objectName: "control-center-shelf-all-added"
            anchors.centerIn: parent
            visible: root.shelfItems.length === 0 && !root.removeArmed
            source: Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
            pixelSize: Metrics.statusIcon
            color: Theme.tokens.textMuted
        }
        MenuGrid {
            id: shelfGrid
            objectName: "control-center-shelf-grid"
            y: Metrics.space2
            width: parent.width
            columns: root.displayColumns
            cellHeight: grid.cellHeight
            spacing: grid.spacing
            editing: true
            showFree: false
            placements: root.shelfItems
            opacity: root.removeArmed ? 0.4 : 1
            Behavior on opacity { NumberAnimation { duration: Motion.state } }
            delegate: cellComponent
        }
    }

    QuickSettingsContextMenu {
        id: contextMenu
        anchorItem: root.contextControl
        services: root.services
        contextInfo: root.contextInfo
        contextDefinition: root.contextDefinition
        contextPlacement: root.contextPlacement
        pendingSave: root.pendingSave
        menuError: root.menuError
        chosenColumns: root.chosenColumns
        onDetailsRequested: function(section) { root.detailsRequested(section); }
        onEditRequested: root.beginEdit()
        onTemplateRequested: function(template) { root.changeTemplate(template); }
        onSizeRequested: function(columns, rows) { root.changeSize(columns, rows); }
        onResetRequested: root.resetLayout()
    }
}
