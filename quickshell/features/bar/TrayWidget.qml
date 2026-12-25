pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import "../../theme"
import "../../components"
import "../../logic/tray.mjs" as TrayLogic

// The tray on the bar. Icons the user moved to the drawer (layout.trayHidden) wait behind an arrow, and
// a press on it drops a card with them below the bar, so the bar keeps its width however many apps sit
// in the tray. A hidden icon that asks for attention, or just changed its picture, stands next to the
// arrow until it calms down. Nothing is hidden on a clean install, and then there is no arrow.
Item {
    id: root

    required property var services
    property string outputId: ""
    property string mode: "soft"
    // On a side bar the icons stand under each other.
    property bool vertical: false

    readonly property string iconMode: TrayLogic.trayIconMode(mode)
    readonly property bool blocked: actionsBlocked()
    readonly property var trayService: services.tray || null
    readonly property var trayState: trayService
        ? trayService.state : ({ kind: "unavailable", reason: "binding-missing" })
    readonly property var trayItems: trayState.kind === "ready" ? trayState.value.items : []
    readonly property var config: services.config || null
    readonly property var hidden: TrayLogic.parseTrayHidden(config && config.documents.layout
        ? config.documents.layout.trayHidden : [])
    // Ids whose picture changed a moment ago: { id: { until, last } }.
    property var changeRecords: ({})
    property var popped: []
    readonly property var parts: TrayLogic.trayPartition(trayItems.map(function(item) {
        return { id: item.id, attention: root.needsAttention(item.id) };
    }), hidden, popped)
    readonly property alias drawerOpen: drawer.opened
    readonly property Item barItem: {
        let item = parent;
        while (item) {
            if (item.objectName === "pentad-bar-face") return item;
            item = item.parent;
        }
        return null;
    }
    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight
    visible: trayItems.length > 0

    function text(source, args) { return typeof services.text === "function" ? services.text(source, args) : source; }

    function actionsBlocked() {
        return !trayService || services.preview === true || services.safeMode === true
    }

    function needsAttention(id) {
        return !!trayService && typeof trayService.needsAttention === "function" && trayService.needsAttention(id)
    }

    // The row under each app's menu: the drawer is only for icons the user picked, so it needs a config.
    function drawerEntries(id) {
        if (!config || typeof config.save !== "function") return []
        const inDrawer = hidden.indexOf(id) >= 0
        return [{
            text: text(inDrawer ? "Keep in bar" : "Move to drawer"),
            iconSource: Qt.resolvedUrl(inDrawer ? "../../assets/icons/material/window/push-pin-symbolic.svg"
                : "../../assets/icons/material/visibility-off-symbolic.svg"),
            enabled: true,
            triggered: function() { root.toggleHidden(id) }
        }]
    }

    function toggleHidden(id) {
        const current = config.documents.layout || ({})
        config.save("layout", Object.assign({}, current, { trayHidden: TrayLogic.toggleTrayHidden(current.trayHidden, id) }))
    }

    function iconChanged(id) {
        if (hidden.indexOf(id) < 0) return
        const record = TrayLogic.popOnChange(changeRecords[id] || null, Date.now())
        if (record === changeRecords[id]) return
        // Records past their cooldown are forgotten, so the map holds only recent changes.
        const now = Date.now()
        const next = {}
        for (const key of Object.keys(changeRecords))
            if (now - changeRecords[key].last < TrayLogic.CHANGE_COOLDOWN_MS) next[key] = changeRecords[key]
        next[id] = record
        changeRecords = next
        refreshPopped()
    }

    function refreshPopped() {
        const now = Date.now()
        const ids = Object.keys(changeRecords).filter(function(id) { return changeRecords[id].until > now })
        popped = ids
        let soonest = Infinity
        for (const id of ids) soonest = Math.min(soonest, changeRecords[id].until - now)
        if (soonest < Infinity) {
            popTimer.interval = Math.max(50, soonest)
            popTimer.restart()
        } else popTimer.stop()
    }

    function closeDrawer() { drawer.close("tray-drawer-close") }

    // Keyboard: Enter or Down on the arrow opens the card on its first icon; arrows walk the grid.
    function openDrawer(viaKeyboard) {
        if (blocked || parts.drawer.length === 0) return
        drawer.open()
        if (viaKeyboard) Qt.callLater(function() { root.focusDrawerCell(0) })
    }
    function toggleDrawer(viaKeyboard) {
        if (drawer.opened) closeDrawer()
        else openDrawer(viaKeyboard)
    }
    function focusDrawerCell(index) {
        const well = drawerCells.itemAt(index)
        if (!well) return
        for (const child of well.children)
            if (child.objectName === "tray-icon-cell") child.forceActiveFocus(Qt.TabFocusReason)
    }

    Timer { id: popTimer; repeat: false; onTriggered: root.refreshPopped() }

    // Picture changes of hidden icons; the others are on the bar already.
    Instantiator {
        model: root.trayItems
        delegate: Connections {
            required property var modelData
            target: root.trayService && root.hidden.indexOf(modelData.id) >= 0
                ? root.trayService.nativeItemFor(modelData.id) : null
            ignoreUnknownSignals: true
            function onIconChanged() { root.iconChanged(modelData.id) }
        }
    }

    onPartsChanged: if (parts.drawer.length === 0 && drawer.opened) closeDrawer()
    onBlockedChanged: if (blocked) closeDrawer()

    Grid {
        id: row
        rows: root.vertical ? -1 : 1
        columns: root.vertical ? 1 : -1
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter
        spacing: Metrics.statusGap
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter

        // Icons are kept by id: an app asking for attention does not rebuild every icon (components/KeyedRows.qml).
        KeyedRows { id: outRows; items: root.parts.out }
        Repeater {
            model: outRows.model
            delegate: TrayIconCell {
                required property string key
                readonly property string modelData: key
                services: root.services
                itemId: modelData
                iconMode: root.iconMode
                blocked: root.blocked
                extraEntries: root.drawerEntries(modelData)
            }
        }

        Item {
            id: arrow
            objectName: "tray-drawer-arrow"
            visible: root.parts.drawer.length > 0
            width: 24
            height: Metrics.panelControl
            activeFocusOnTab: visible
            Accessible.role: Accessible.Button
            Accessible.name: root.drawerOpen ? root.text("Hide tray icons") : root.text("Show hidden tray icons")

            Rectangle {
                anchors.centerIn: parent
                width: Metrics.panelControl
                height: Metrics.panelControl
                radius: height / 2
                color: arrowPointer.pressed ? Theme.tokens.layerPressed : Theme.tokens.layerHover
                visible: arrowPointer.containsMouse || root.drawerOpen
            }
            PentadChevron {
                anchors.centerIn: parent
                direction: root.drawerOpen === BarPlace.top ? "up" : "down"
                engaged: arrowPointer.containsMouse || root.drawerOpen || arrow.activeFocus
                color: Theme.tokens.textStrong
                opticallyCentred: true
            }
            Rectangle {
                anchors.centerIn: parent
                width: Metrics.panelControl + 2 * Metrics.focusRing
                height: width
                radius: width / 2
                color: "transparent"
                border.width: Metrics.focusRing
                border.color: Theme.tokens.accent
                visible: arrow.activeFocus
            }
            Keys.onPressed: function(event) {
                if (event.isAutoRepeat) return
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space
                    || event.key === Qt.Key_Down) {
                    root.toggleDrawer(true)
                    event.accepted = true
                }
            }
            MouseArea {
                id: arrowPointer
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                hoverEnabled: true
                onClicked: root.toggleDrawer(false)
            }
            PentadToolTip {
                visible: arrowPointer.containsMouse && !root.drawerOpen
                sizeMode: "status"
                text: root.text("Show hidden tray icons")
            }
        }

        KeyedRows { id: shownRows; items: root.parts.shown }
        Repeater {
            model: shownRows.model
            delegate: TrayIconCell {
                required property string key
                readonly property string modelData: key
                services: root.services
                itemId: modelData
                iconMode: root.iconMode
                blocked: root.blocked
                extraEntries: root.drawerEntries(modelData)
            }
        }
    }

    AttachedPopover {
        id: drawer
        objectName: "tray-drawer"
        anchorItem: arrow
        barItem: root.barItem
        manager: root.services ? root.services.popups || null : null
        contentItem: Item {
            readonly property int columns: Math.min(5, Math.max(1, root.parts.drawer.length))
            implicitWidth: grid.implicitWidth
            implicitHeight: grid.implicitHeight
            width: implicitWidth
            Grid {
                id: grid
                columns: parent.columns
                spacing: Metrics.space1
                Repeater {
                    id: drawerCells
                    model: root.parts.drawer
                    delegate: Item {
                        id: well
                        required property string modelData
                        required property int index
                        width: 36
                        height: 36
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: Theme.tokens.layerHover
                            visible: drawerCell.hovered && !drawerCell.contextMenu.opened
                        }
                        // While its menu is open the well becomes the top of the menu: round on top, square at
                        // the bottom where the menu's neck continues it in the same colour.
                        Rectangle {
                            objectName: "tray-drawer-menu-tab"
                            anchors.fill: parent
                            radius: width / 2
                            color: drawerCell.menuFill
                            visible: drawerCell.contextMenu.opened
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: parent.height / 2
                                color: parent.color
                            }
                        }
                        TrayIconCell {
                            id: drawerCell
                            anchors.centerIn: parent
                            width: 36
                            height: 36
                            services: root.services
                            itemId: well.modelData
                            iconMode: root.iconMode
                            blocked: root.blocked
                            extraEntries: root.drawerEntries(well.modelData)
                            menuPlacement: "below-start"
                            menuFill: Theme.tokens.surfaceRaised
                            onActivated: root.closeDrawer()
                            Keys.onLeftPressed: root.focusDrawerCell(well.index - 1)
                            Keys.onRightPressed: root.focusDrawerCell(well.index + 1)
                            Keys.onUpPressed: root.focusDrawerCell(well.index - grid.columns)
                            Keys.onDownPressed: root.focusDrawerCell(well.index + grid.columns)
                        }
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -Metrics.focusRing
                            radius: width / 2
                            color: "transparent"
                            border.width: Metrics.focusRing
                            border.color: Theme.tokens.accent
                            visible: drawerCell.activeFocus
                        }
                    }
                }
            }
        }
    }
}
