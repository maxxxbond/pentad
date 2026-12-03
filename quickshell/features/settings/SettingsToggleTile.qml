import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/settings-bindings.mjs" as Bindings

// A boolean setting drawn as a tile (sections with `tiles: true`): its icon in a round well,
// its name under it and a check in the corner. On is an accent wash with a filled well; off is the
// plain page tone. It commits through the settings controller exactly like the toggle row it replaces.
AbstractButton {
    id: tile
    required property var item
    required property var controller
    property var documents: ({})
    property var services: null
    objectName: "settings-tile-" + String(item.key)
    readonly property bool confirmed: !!Bindings.readValue(documents, item)
    property bool hasDesired: false
    property bool desired: false
    property string requestId: ""
    readonly property bool on: hasDesired ? desired : confirmed
    readonly property bool blocked: controller.pendingId !== ""
    readonly property string labelText: services && services.text ? services.text(item.label) : item.label
    implicitHeight: Metrics.settingsTileHeight
    padding: Metrics.space4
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

    background: ContinuousSurface {
        fill: tile.on ? Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.accent,
                2 * Metrics.stateSelected + (tile.down ? Metrics.statePressed : tile.hovered ? Metrics.stateHover : 0)))
            : Qt.tint(Theme.tokens.surface, Qt.alpha(Theme.tokens.text, tile.down ? Metrics.statePressed : tile.hovered ? Metrics.stateHover : 0))
        edge: tile.visualFocus ? Theme.tokens.text : "transparent"
        edgeWidth: Metrics.focusRing
        extent: Metrics.radiusCard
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
        PentadIcon {
            visible: tile.on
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
