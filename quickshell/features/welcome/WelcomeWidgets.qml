pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/welcome.mjs" as Welcome

// The welcome tour's widgets card. A map of the desktop picks one of the five sections; below it
// the section's widgets are tiles that switch on and off, and the smaller pieces of one widget
// (the bar tools, the control center's quick controls) are chips under the tiles. Every change is
// saved to the layout document at once, like the other cards, so Skip keeps what was chosen.
Column {
    id: root
    required property var services
    property string zone: "left-menu"
    readonly property var catalog: services.plugins ? services.plugins.catalog : ({})
    readonly property var stored: services.config ? services.config.documents.layout : ({})
    // What the card shows: the stored layout, or the change that is being saved.
    property var layout: stored
    onStoredChanged: if (!pendingId) layout = stored
    property string pendingId: ""
    property var queued: null
    readonly property var choices: Welcome.sectionChoices(zone, catalog, layout)
    readonly property var chipSet: Welcome.sectionChips(zone, layout)
    readonly property string parentLabel: (choices.find(choice => choice.id === chipSet.parent) || { label: "" }).label
    readonly property bool chipsLive: chipSet.parent === "" || choices.some(choice => choice.id === chipSet.parent && choice.on)

    function t(source, args) {
        return root.services.text(source, args);
    }
    function icon(path) {
        return Qt.resolvedUrl("../../assets/icons/" + path);
    }
    function change(choice, on) {
        const next = Welcome.applyChoice(root.layout, root.catalog, root.zone, choice, on);
        if (next === root.layout)
            return;
        root.layout = next;
        if (root.pendingId)
            root.queued = next;
        else
            root.save(next);
    }
    function save(document) {
        const id = root.services.config.save("layout", document);
        root.pendingId = typeof id === "string" ? id : "";
    }
    Connections {
        target: root.services.config
        ignoreUnknownSignals: true
        function onCommandFinished(requestId, result) {
            if (requestId !== root.pendingId)
                return;
            root.pendingId = "";
            if (root.queued) {
                const next = root.queued;
                root.queued = null;
                root.save(next);
            } else if (!result.ok) {
                root.layout = root.stored;
            }
        }
    }

    spacing: Metrics.space4

    // ---- the map: the bar's three sections on top, the two menus hanging under its ends ----
    Rectangle {
        id: map
        objectName: "welcome-widgets-map"
        readonly property real inset: Metrics.space2
        readonly property real gap: Metrics.space2
        readonly property real barHeight: Metrics.controlMedium + Metrics.space2
        readonly property real menuWidth: Math.round((width - 2 * inset) * 0.28)
        readonly property real sideWidth: Math.round((width - 2 * inset - 2 * gap) * 0.36)
        width: root.width
        height: 104
        radius: Metrics.radiusCard
        color: Theme.tokens.layerWell
        Accessible.role: Accessible.PageTabList
        Accessible.name: root.t("Sections")

        // The open desktop between the menus, where the windows go.
        PentadText {
            x: map.inset + map.menuWidth + map.gap
            y: map.inset + map.barHeight + map.gap
            width: map.width - 2 * x
            height: map.height - y - map.inset
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            role: "caption"
            color: Theme.tokens.textFaint
            text: root.t("Your windows")
        }
        MapZone {
            zoneId: "left"
            x: map.inset
            y: map.inset
            width: map.sideWidth
            height: map.barHeight
        }
        MapZone {
            zoneId: "center"
            x: map.inset + map.sideWidth + map.gap
            y: map.inset
            width: map.width - 2 * map.inset - 2 * map.sideWidth - 2 * map.gap
            height: map.barHeight
        }
        MapZone {
            zoneId: "right"
            x: map.width - map.inset - map.sideWidth
            y: map.inset
            width: map.sideWidth
            height: map.barHeight
        }
        MapZone {
            zoneId: "left-menu"
            x: map.inset
            y: map.inset + map.barHeight + map.gap
            width: map.menuWidth
            height: map.height - y - map.inset
        }
        MapZone {
            zoneId: "right-menu"
            x: map.width - map.inset - map.menuWidth
            y: map.inset + map.barHeight + map.gap
            width: map.menuWidth
            height: map.height - y - map.inset
        }
    }

    // ---- what the chosen section is for ----
    Row {
        width: root.width
        spacing: Metrics.space2
        PentadText {
            id: sectionName
            objectName: "welcome-widgets-section"
            font.weight: Font.DemiBold
            wrapMode: Text.NoWrap
            text: root.t(Welcome.sectionLabel(root.zone))
        }
        PentadText {
            width: parent.width - sectionName.width - parent.spacing
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            text: root.t(Welcome.sectionPurpose(root.zone))
        }
    }

    // ---- the section's widgets ----
    Grid {
        id: tiles
        objectName: "welcome-widgets-tiles"
        readonly property int count: root.choices.length
        width: root.width
        columns: 3
        spacing: Metrics.space2
        Repeater {
            model: root.choices
            delegate: WidgetTile {
                required property var modelData
                width: Math.floor((tiles.width - 2 * tiles.spacing) / 3)
                choice: modelData
            }
        }
    }

    // ---- pieces of one widget ----
    Column {
        visible: root.chipSet.chips.length > 0
        width: root.width
        spacing: Metrics.space2
        PentadText {
            width: parent.width
            role: "caption"
            color: Theme.tokens.textMuted
            text: root.chipsLive ? root.t(root.chipSet.label) : root.t("Turn on {name} to pick its tools", { name: root.t(root.parentLabel) })
        }
        Flow {
            objectName: "welcome-widgets-chips"
            width: parent.width
            spacing: Metrics.space2
            Repeater {
                model: root.chipSet.chips
                delegate: PentadChip {
                    required property var modelData
                    enabled: root.chipsLive
                    checked: modelData.on
                    text: root.t(modelData.label)
                    onToggled: root.change({ kind: "chip", id: modelData.id }, !modelData.on)
                }
            }
        }
    }

    // One section on the map: filled with the accent when chosen, with the icons of what it shows.
    component MapZone: Item {
        id: zoneItem
        property string zoneId: ""
        readonly property bool chosen: root.zone === zoneId
        readonly property var icons: Welcome.sectionIcons(zoneId, root.catalog, root.layout)
        readonly property real lineY: Math.round(height / 2)
        activeFocusOnTab: true
        Accessible.role: Accessible.PageTab
        Accessible.name: root.t(Welcome.sectionLabel(zoneId))
        Accessible.selected: chosen
        Keys.onSpacePressed: root.zone = zoneId
        Keys.onReturnPressed: root.zone = zoneId

        Rectangle {
            anchors.fill: parent
            radius: Metrics.radiusMedium
            color: zoneItem.chosen ? Theme.tokens.accent : hover.containsMouse ? Theme.tokens.layerHover : Theme.tokens.surfaceRaised
            border.width: zoneItem.activeFocus ? 2 : 0
            border.color: Theme.tokens.textStrong
            Behavior on color {
                enabled: !Theme.tokens.reducedMotion
                ColorAnimation {
                    duration: Motion.short
                }
            }
        }
        // Name at the start, the icons of what the section shows at the end, on one line in every
        // section, so the five read as one kind of thing.
        PentadText {
            id: zoneLabel
            x: Metrics.space3
            y: zoneItem.lineY - Math.round(height / 2)
            width: Math.min(implicitWidth, zoneItem.width - 2 * Metrics.space3)
            role: "caption"
            font.weight: Font.Medium
            color: zoneItem.chosen ? Theme.tokens.onAccent : Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            text: root.t(Welcome.sectionLabel(zoneItem.zoneId))
        }
        Row {
            id: iconRow
            readonly property real room: zoneItem.width - zoneLabel.width - 3 * Metrics.space3
            x: zoneItem.width - Metrics.space3 - width
            y: zoneItem.lineY - Metrics.panelIcon / 2
            width: Math.min(implicitWidth, room)
            height: Metrics.panelIcon
            clip: true
            layoutDirection: Qt.RightToLeft
            spacing: Metrics.space2
            Repeater {
                model: zoneItem.icons.slice().reverse()
                delegate: PentadIcon {
                    required property string modelData
                    source: root.icon(modelData)
                    pixelSize: Metrics.panelIcon
                    color: zoneItem.chosen ? Theme.tokens.onAccent : Theme.tokens.textMuted
                }
            }
        }
        MouseArea {
            id: hover
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.zone = zoneItem.zoneId
        }
    }

    // A widget: icon well, name and purpose, and the selector disc at the end.
    component WidgetTile: Item {
        id: tile
        property var choice: ({})
        readonly property bool on: choice.on === true
        height: 56
        activeFocusOnTab: true
        Accessible.role: Accessible.CheckBox
        Accessible.name: root.t(choice.label || "")
        Accessible.description: root.t(choice.purpose || "")
        Accessible.checkable: true
        Accessible.checked: on
        Keys.onSpacePressed: root.change(choice, !on)

        Rectangle {
            anchors.fill: parent
            // Concentric with the icon well: well radius 16 + inset 12 = half the tile height.
            radius: height / 2
            color: tileArea.containsMouse ? Theme.tokens.layerHover : tile.on ? Theme.tokens.layerWell : Theme.tokens.surfaceRaised
            border.width: tile.activeFocus ? 2 : 0
            border.color: Theme.tokens.accent
        }
        Rectangle {
            id: well
            x: Metrics.space3
            anchors.verticalCenter: parent.verticalCenter
            width: 32
            height: 32
            radius: width / 2
            color: tile.on ? Qt.alpha(Theme.tokens.accent, 0.18) : Theme.tokens.layerTrack
            PentadIcon {
                anchors.centerIn: parent
                source: root.icon(tile.choice.icon || "tabler/puzzle-symbolic.svg")
                pixelSize: Metrics.panelIcon
                color: tile.on ? Theme.tokens.accent : Theme.tokens.textMuted
            }
        }
        Column {
            x: well.x + well.width + Metrics.space3
            anchors.verticalCenter: parent.verticalCenter
            width: disc.x - x - Metrics.space2
            spacing: 0
            PentadText {
                width: parent.width
                font.weight: Font.Medium
                color: tile.on ? Theme.tokens.textStrong : Theme.tokens.text
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                text: root.t(tile.choice.label || "")
            }
            PentadText {
                visible: text !== ""
                width: parent.width
                role: "caption"
                color: Theme.tokens.textMuted
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                text: root.t(tile.choice.purpose || "")
            }
        }
        // The current choice is a filled accent disc with a check; off is an empty ring.
        Rectangle {
            id: disc
            // Same corner centre as the well: the disc sits as far in as the capsule end is round.
            x: tile.width - tile.height / 2 - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: 20
            height: 20
            radius: width / 2
            color: tile.on ? Theme.tokens.accent : "transparent"
            border.width: tile.on ? 0 : 1.5
            border.color: Theme.tokens.textFaint
            PentadIcon {
                anchors.centerIn: parent
                visible: tile.on
                source: root.icon("material/controls/check-symbolic.svg")
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.onAccent
            }
        }
        MouseArea {
            id: tileArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.change(tile.choice, !tile.on)
        }
    }
}
