pragma ComponentBehavior: Bound
import QtQuick
import "../../theme"
import "../../components"

// One tray icon: left click activates the app, right click (or the Menu key) opens the app's own menu,
// with the drawer row of TrayWidget under it. The bar's row and the drawer's grid both draw icons with it.
Item {
    id: cell
    objectName: "tray-icon-cell"

    required property var services
    required property string itemId
    property string iconMode: "soft"
    property bool blocked: false
    // Rows added under the app's own menu (TrayWidget passes "Keep in bar" or "Move to drawer").
    property var extraEntries: []
    // The app asks for attention while its icon stands outside the drawer: a dot under the icon.
    property bool attention: false
    // The drawer hangs the menu from the icon's own well (TrayWidget), in the well's colour.
    property string menuPlacement: "below"
    property color menuFill: Theme.tokens.surface
    property var testMenuEntries: null
    readonly property var trayService: services.tray || null
    readonly property var nativeItem: trayService ? trayService.nativeItemFor(itemId) : null
    readonly property bool symbolicSource: !!nativeItem && String(nativeItem.icon).indexOf('-symbolic') >= 0
    readonly property bool showingColor: iconMode === "color"
        || (iconMode === "soft" && (activeFocus || pointer.containsMouse))
    readonly property alias contextMenu: menuPopup
    readonly property alias hovered: pointer.containsMouse

    signal activated()
    signal menuRequested()

    width: 24
    height: Metrics.panelControl
    enabled: !blocked
    activeFocusOnTab: true
    Accessible.name: nativeItem ? nativeItem.title : itemId
    Accessible.role: Accessible.Button

    function canOpenMenu() {
        return !blocked && !!nativeItem && (nativeItem.hasMenu || testMenuEntries !== null || extraEntries.length > 0)
    }

    function openMenu(viaKeyboard) {
        if (!canOpenMenu()) return
        menuRequested()
        menuPopup.open(viaKeyboard === true)
    }

    function activate() {
        if (blocked || !nativeItem) return
        nativeItem.activate()
        activated()
    }

    TrayContextMenu {
        id: menuPopup
        objectName: "tray-context-menu"
        anchorItem: cell
        manager: cell.services.popups || null
        services: cell.services
        menuHandle: cell.nativeItem && cell.nativeItem.hasMenu ? cell.nativeItem.menu : null
        entriesOverride: cell.testMenuEntries
        extraEntries: cell.extraEntries
        placement: cell.menuPlacement
        fill: cell.menuFill
    }
    onBlockedChanged: if (blocked) menuPopup.close()

    PentadToolTip {
        visible: pointer.containsMouse && !!cell.nativeItem && !menuPopup.opened
        text: cell.nativeItem ? (cell.nativeItem.tooltipTitle || cell.nativeItem.title || "") : ""
        detail: cell.nativeItem ? (cell.nativeItem.tooltipDescription || "") : ""
    }

    PentadIcon {
        objectName: "tray-icon"
        anchors.centerIn: parent
        width: Metrics.trayIcon
        height: Metrics.trayIcon
        source: cell.nativeItem ? cell.nativeItem.icon : ""
        pixelSize: Metrics.trayIcon
        color: cell.symbolicSource ? Theme.tokens.textStrong : Theme.tokens.text
        symbolic: cell.symbolicSource || !cell.showingColor
        preserveLuminance: !cell.symbolicSource
        accessibleName: cell.nativeItem ? cell.nativeItem.title : ""
    }

    Rectangle {
        objectName: "tray-attention-dot"
        visible: cell.attention
        width: 4; height: 4; radius: width / 2
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        color: Theme.tokens.accent
    }

    // Enter, Return and Space activate the icon; the Menu key and Shift+F10 open its menu. Returns
    // whether the key was handled.
    function handleKey(key, modifiers) {
        if (cell.blocked || !cell.nativeItem) return false
        if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) {
            cell.activate()
            return true
        }
        if (key === Qt.Key_Menu || (key === Qt.Key_F10 && (modifiers & Qt.ShiftModifier))) {
            cell.openMenu(true)
            return true
        }
        return false
    }

    Keys.onPressed: function(event) {
        if (!event.isAutoRepeat && cell.handleKey(event.key, event.modifiers)) event.accepted = true
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        onPressed: cell.forceActiveFocus()
        onClicked: function(mouse) {
            if (mouse.button === Qt.LeftButton) cell.activate()
            else if (mouse.button === Qt.RightButton) cell.openMenu(false)
        }
    }
}
