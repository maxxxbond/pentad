pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.features.system
import qs.theme
import "../../logic/bar-tiles.mjs" as BarTilesLogic
import "../../logic/control-model.mjs" as Controls

// Control center tiles pinned to the bar (layout.barTiles, pinned from a tile's right-click menu). Each
// is a round button drawn like the bar's tool toggles: a faint glyph when off, a tonal accent disc with
// an accent glyph when on. A press does what the tile does in the control center.
Grid {
    id: root
    // On a side bar the tiles stand under each other.
    property bool vertical: false
    rows: vertical ? -1 : 1
    columns: vertical ? 1 : -1
    horizontalItemAlignment: Grid.AlignHCenter
    verticalItemAlignment: Grid.AlignVCenter
    required property var services
    // A tile that only opens its details (Energy) asks for the control center instead.
    signal detailsRequested()
    spacing: Metrics.space1
    readonly property var layout: services.config.documents.layout || ({})
    readonly property var pinned: BarTilesLogic.parseBarTiles(layout.barTiles)
    readonly property var entries: pinned.map(function(key) { return tileModel.tile(key); }).filter(Boolean)
    visible: entries.length > 0
    height: vertical ? implicitHeight : Metrics.panelControl

    function text(source, args) { return typeof services.text === "function" ? services.text(source, args) : source; }

    function unpin(key) {
        const current = services.config.documents.layout || ({});
        services.config.save("layout", Object.assign({}, current, { barTiles: BarTilesLogic.toggleBarTile(current.barTiles, key) }));
    }

    QuickTiles {
        id: tileModel
        services: root.services
        onDetailsRequested: function(section) { root.detailsRequested(); }
    }

    // The quick settings service reads Bluetooth, VPN, airplane and night light only while held.
    property var heldService: null
    readonly property bool wantsPolling: BarTilesLogic.needsPolling(pinned)
    function hold(on) {
        const service = on ? services.quickSettings : heldService;
        if (!service || typeof service.acquire !== "function") return;
        if (on) service.acquire(root);
        else service.release(root);
        heldService = on ? service : null;
    }
    onWantsPollingChanged: hold(wantsPolling)
    Component.onCompleted: hold(wantsPolling)
    Component.onDestruction: hold(false)

    // Kept by tile: a state change updates the tile in place (components/KeyedRows.qml).
    KeyedRows { id: tileRows; items: root.entries; keyField: "key" }
    Repeater {
        model: tileRows.model
        delegate: Item {
            id: cell
            required property string key
            readonly property var modelData: tileRows.item(key) || ({ key: key })
            readonly property bool on: modelData.active === true
            readonly property bool usable: modelData.available === true && modelData.pending !== true
            objectName: "bar-tile-" + modelData.key
            width: 24
            height: 24
            opacity: modelData.available === true ? 1 : Metrics.stateDisabled
            readonly property bool toggle: !!Controls.controlDefinition(key)?.capabilities?.toggle
            Accessible.role: toggle ? Accessible.CheckBox : Accessible.Button
            Accessible.checkable: toggle
            Accessible.checked: toggle && on
            Accessible.name: modelData.title
            Accessible.description: modelData.pending ? root.text("In progress") : (modelData.error || "")
            // Reached with the bar's keyboard (Focus the bar): Enter or Space switches the tile, the menu
            // key or Shift+F10 opens its menu.
            activeFocusOnTab: true
            Accessible.onPressAction: if (cell.usable) tileModel.activate(cell.modelData)
            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    if (cell.usable) tileModel.activate(cell.modelData);
                } else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                    menu.open(true);
                } else {
                    return;
                }
                event.accepted = true;
            }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                readonly property color baseFill: cell.on ? Qt.alpha(Theme.tokens.accent, pointer.containsMouse ? 0.28 : 0.2)
                    : pointer.containsMouse || menu.opened ? Theme.tokens.surfaceOverlay : "transparent"
                color: receipt.visible ? Qt.tint(baseFill, receipt.wash) : baseFill
                Behavior on color { PentadColorAnimation {} }
            }
            PentadIcon {
                visible: !receipt.visible
                anchors.centerIn: parent
                source: Qt.resolvedUrl("../../assets/icons/material/" + cell.modelData.icon)
                pixelSize: Metrics.panelIcon
                color: cell.on ? Theme.tokens.accent : pointer.containsMouse ? Theme.tokens.textStrong : Theme.tokens.textMuted
            }
            PentadActionFeedback {
                id: receipt
                anchors.centerIn: parent
                width: Metrics.panelIcon
                height: width
                phase: cell.modelData.pending === true ? "pending" : cell.modelData.error ? "error" : "idle"
            }
            MouseArea {
                id: pointer
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onPressed: function(event) {
                    if (event.button === Qt.RightButton) menu.open(false);
                    else if (cell.usable) tileModel.activate(cell.modelData);
                }
            }
            PentadToolTip {
                visible: pointer.containsMouse && !menu.opened
                text: cell.modelData.title
                detail: cell.modelData.subtitle || ""
            }
            TrayContextMenu {
                id: menu
                anchorItem: cell
                manager: root.services.popups || null
                services: root.services
                entriesOverride: [
                    { text: root.text("Control center"), enabled: true, triggered: function() { root.detailsRequested(); } },
                    { text: root.text("Remove from bar"), enabled: true, triggered: function() { root.unpin(cell.modelData.key); } }
                ]
            }
        }
    }
}
