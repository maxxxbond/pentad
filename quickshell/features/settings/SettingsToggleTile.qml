import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/settings-bindings.mjs" as Bindings

// A boolean setting drawn as a tile (sections with `tiles: true`): its icon in a round well,
// its name under it and a check in the corner. On is an accent wash with a filled well; off is the
// plain page tone. It commits through the settings controller exactly like the toggle row it replaces.
// A tile with options of its own (`hasMore`) shows ⋯ in the corner instead of the check; the page
// opens them in a panel that grows out of the tile (SettingsPage.qml). Corners are concentric: the
// well and ⋯ (radius 16) sit 12 in, so the tile's radius is 28.
AbstractButton {
    id: tile
    required property var item
    required property var controller
    property var documents: ({})
    property var services: null
    property bool hasMore: false
    property bool moreOpen: false
    signal moreClicked
    objectName: "settings-tile-" + String(item.key)
    readonly property bool confirmed: !!Bindings.readValue(documents, item)
    property bool hasDesired: false
    property bool desired: false
    property string requestId: ""
    readonly property bool on: hasDesired ? desired : confirmed
    readonly property bool blocked: controller.pendingId !== ""
    readonly property string labelText: services && services.text ? services.text(item.label) : item.label
    implicitHeight: Metrics.settingsTileHeight
    padding: Metrics.space3
    checkable: false
    focusPolicy: Qt.StrongFocus
    enabled: !blocked || requestId !== ""
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: on
    Accessible.name: labelText
    Accessible.description: item.help && services ? services.text(item.help) : ""

    onClicked: {
        if (blocked) return;
        const value = !on;
        const id = controller.commit(item, value);
        if (id) {
            requestId = id;
            desired = value;
            hasDesired = true;
        }
    }
    Connections {
        target: tile.controller
        function onPendingIdChanged() {
            if (tile.requestId !== "" && tile.controller.pendingId !== tile.requestId) {
                tile.hasDesired = false;
                tile.requestId = "";
            }
        }
    }

    // The tile's fill, which the page also gives the panel that grows out of it.
    readonly property color restFill: tile.on ? Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.accent, 2 * Metrics.stateSelected))
        : Theme.tokens.surface
    background: ContinuousSurface {
        // Open, the page draws the tile and its panel as one shape.
        opacity: tile.moreOpen ? 0 : 1
        fill: tile.on ? Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.accent,
                2 * Metrics.stateSelected + (tile.down ? Metrics.statePressed : tile.hovered ? Metrics.stateHover : 0)))
            : Qt.tint(Theme.tokens.surface, Qt.alpha(Theme.tokens.text, tile.down ? Metrics.statePressed : tile.hovered ? Metrics.stateHover : 0))
        edge: tile.visualFocus ? Theme.tokens.text : "transparent"
        edgeWidth: Metrics.focusRing
        extent: well.width / 2 + tile.padding
        Behavior on fill {
            enabled: !Theme.tokens.reducedMotion
            ColorAnimation {
                duration: Motion.short
                easing.type: Motion.easeStandard
            }
        }
    }
    contentItem: Item {
        Rectangle {
            id: well
            x: 0
            y: 0
            width: Metrics.controlSmall + Metrics.space1
            height: width
            radius: width / 2
            color: tile.on ? Theme.tokens.accent : Qt.alpha(Theme.tokens.text, Metrics.stateSelected)
            PentadIcon {
                anchors.centerIn: parent
                source: tile.item.icon ? Qt.resolvedUrl("../../assets/icons/" + tile.item.icon) : ""
                pixelSize: Metrics.panelIcon
                color: tile.on ? Theme.tokens.onAccent : Theme.tokens.textMuted
            }
        }
        PentadButton {
            id: more
            objectName: "settings-tile-more-" + String(tile.item.key)
            visible: tile.hasMore
            x: parent.width - width
            y: 0
            width: well.width
            controlHeight: well.width
            iconSource: Qt.resolvedUrl("../../assets/icons/material/stash/more-horiz-symbolic.svg")
            restFill: tile.moreOpen ? Qt.alpha(Theme.tokens.text, Metrics.stateSelected + Metrics.stateHover) : "transparent"
            ink: tile.moreOpen ? Theme.tokens.textStrong : Theme.tokens.textMuted
            accessibleName: tile.services && tile.services.text ? tile.services.text("{name} options", { name: tile.labelText }) : tile.labelText
            Accessible.checked: tile.moreOpen
            onClicked: tile.moreClicked()
        }
        PentadIcon {
            visible: tile.on && !tile.hasMore
            x: parent.width - width
            y: 0
            source: Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
            pixelSize: Metrics.panelIcon
            color: Theme.tokens.accent
        }
        PentadText {
            x: 0
            y: parent.height - height
            width: parent.width
            text: tile.labelText
            textFormat: Text.PlainText
            font.weight: tile.on ? Font.Medium : Font.Normal
            color: Theme.tokens.text
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
        }
    }
}
