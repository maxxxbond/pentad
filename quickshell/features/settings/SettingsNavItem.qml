import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

Button {
    id: control
    property string label: ""
    property string iconSource: ""
    property bool active: false
    property bool collapsed: false
    // Optional count badge (for example the number of widgets). Empty hides it.
    property string badge: ""
    // The page's settings live in another place (the game hub, the screenshot window): a ↗ after the label.
    property bool elsewhere: false
    // The current page is the one accent capsule in the sidebar, with onAccent ink (bento layout,
    // user decision 2026-12-03); every other item rests without a box. Hover and press lay the usual
    // state layers over either, in the ink that sits on that fill.
    readonly property real stateLayer: down ? Metrics.statePressed : hovered ? Metrics.stateHover : 0
    readonly property color foreground: active ? Theme.tokens.onAccent
        : hovered ? Theme.tokens.text : Theme.tokens.textMuted
    text: label
    implicitHeight: collapsed ? Metrics.settingsRailItem : Metrics.settingsNavItem
    implicitWidth: collapsed ? Metrics.settingsRailItem : 200
    leftPadding: collapsed ? 0 : Metrics.space3
    rightPadding: collapsed ? 0 : Metrics.space3
    focusPolicy: Qt.StrongFocus
    Accessible.name: badge !== "" ? label + ", " + badge : label
    Accessible.role: Accessible.PageTab
    Accessible.selected: active

    background: ContinuousSurface {
        fill: control.active ? Qt.tint(Theme.tokens.accent, Qt.alpha(Theme.tokens.onAccent, control.stateLayer))
            : Qt.alpha(Theme.tokens.text, control.stateLayer)
        // On the accent capsule the ring takes the page ink, which stands apart from the accent.
        edge: control.visualFocus ? (control.active ? Theme.tokens.text : Theme.tokens.accent) : "transparent"
        edgeWidth: Metrics.focusRing
        // Capsule (user decision, 2026-10-20); the collapsed rail item is a circle.
        capsule: true
        Behavior on fill {
            enabled: !Theme.tokens.reducedMotion
            ColorAnimation {
                duration: Motion.short
                easing.type: Motion.easeStandard
            }
        }
    }
    contentItem: Item {
        implicitWidth: control.collapsed ? Metrics.settingsRailItem : 200
        PentadIcon {
            id: icon
            visible: control.iconSource !== ""
            source: control.iconSource
            pixelSize: Metrics.exposedIcon
            color: control.foreground
            anchors.verticalCenter: parent.verticalCenter
            anchors.horizontalCenter: control.collapsed ? parent.horizontalCenter : undefined
            x: control.collapsed ? 0 : (control.mirrored ? parent.width - width : 0)
        }
        PentadText {
            id: labelText
            visible: !control.collapsed
            readonly property real iconSpace: icon.visible ? icon.width + Metrics.space3 : 0
            readonly property real badgeSpace: badgeTag.visible ? badgeTag.width + Metrics.space2
                : outward.visible ? outward.width + Metrics.space2 : 0
            x: control.mirrored ? badgeSpace : iconSpace
            width: Math.max(0, parent.width - iconSpace - badgeSpace)
            height: parent.height
            text: control.label
            textFormat: Text.PlainText
            color: control.foreground
            font.weight: control.active ? Font.Medium : Font.Normal
            horizontalAlignment: control.mirrored ? Text.AlignRight : Text.AlignLeft
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            Behavior on color {
                enabled: !Theme.tokens.reducedMotion
                ColorAnimation {
                    duration: Motion.short
                    easing.type: Motion.easeStandard
                }
            }
        }
        PentadIcon {
            id: outward
            objectName: "settings-nav-elsewhere"
            visible: control.elsewhere && control.badge === "" && !control.collapsed
            source: Qt.resolvedUrl("../../assets/icons/material/stash/open-in-new-symbolic.svg")
            pixelSize: Metrics.panelIcon
            color: control.active ? control.foreground : Theme.tokens.textMuted
            anchors.verticalCenter: parent.verticalCenter
            x: control.mirrored ? 0 : parent.width - width
        }
        Rectangle {
            id: badgeTag
            objectName: "settings-nav-badge"
            visible: control.badge !== "" && !control.collapsed
            // A small tonal pill, as in PentadSectionHeader. A layer rather than a surface colour,
            // so it stays visible on the accent capsule of the active item.
            width: Math.max(height, badgeLabel.implicitWidth + Metrics.space3)
            height: 20
            radius: height / 2
            color: control.active ? Qt.alpha(Theme.tokens.onAccent, Metrics.stateSelected) : Theme.tokens.layerSelected
            anchors.verticalCenter: parent.verticalCenter
            x: control.mirrored ? 0 : parent.width - width
            PentadText {
                id: badgeLabel
                anchors.centerIn: parent
                text: control.badge
                textFormat: Text.PlainText
                role: "caption"
                color: control.active ? Theme.tokens.onAccent : Theme.tokens.textMuted
            }
        }
    }
    // Collapsed rail: the badge sits as a small marker on the icon corner.
    Rectangle {
        visible: control.badge !== "" && control.collapsed
        width: 8
        height: 8
        radius: width / 2
        color: Theme.tokens.accent
        x: parent ? control.width - width - 6 : 0
        y: 6
    }
    PentadHint {
        axis: "horizontal"
        text: control.label
        shown: control.collapsed && (control.hovered || control.visualFocus)
        delay: control.hovered ? Metrics.tooltipDelay : 0
    }
}
