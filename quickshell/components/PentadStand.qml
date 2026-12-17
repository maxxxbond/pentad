pragma ComponentBehavior: Bound
import QtQuick
import qs.theme

// A live stand: one component shown at real size on the surface it lives on, in a chosen state.
// The stage is a well. Inside it the host surface is drawn as the shell draws it (a strip of the
// bar, or a side menu's sheet), and `content`, the real component, stands on it where its section
// puts it. Under the stage, segmented controls pick the section and the state; a list of fewer than
// two choices shows no control. The stand only shows: it takes no input inside the stage, so a
// press on the component never acts. Settings puts it beside a widget's settings; anything that
// edits a component (a widget constructor) can stand its draft on it the same way.
Item {
    id: root
    // "bar" draws a strip of the bar, "menu" a side menu's sheet.
    property string surface: "bar"
    // Where the content stands on the bar strip: "left", "center" or "right".
    property string align: "left"
    property int barHeight: 40
    // A transparent bar has no strip: each part of it keeps its own capsule.
    property bool barTransparent: false
    // Choices under the stage, [{ value, label }], and the current ones.
    property var sectionChoices: []
    property string section: ""
    property var stateChoices: []
    property string previewState: "ready"
    property string sectionsName: ""
    property string statesName: ""
    default property alias content: holder.data
    // The width the content gets in a menu; on the bar it takes its own width.
    readonly property real menuContentWidth: sheet.width - 2 * menuPadding
    readonly property real menuPadding: Metrics.space3
    readonly property bool onBar: surface !== "menu"
    readonly property real inset: Metrics.space4
    readonly property real surfaceRadius: onBar ? Metrics.radiusCard : Metrics.radiusPopover
    readonly property alias stage: stage

    implicitWidth: Metrics.standWidth
    implicitHeight: column.implicitHeight
    // A side menu's width in the shell (SurfaceHost.panelWidth).
    readonly property real menuWidth: Metrics.standWidth - 2 * inset

    Column {
        id: column
        width: root.width
        spacing: Metrics.space3

        ContinuousSurface {
            id: stage
            objectName: "pentad-stand-stage"
            width: parent.width
            height: (root.onBar ? root.barHeight : sheet.height) + 2 * root.inset
            fill: Theme.tokens.layerWell
            // Concentric with what stands inside: the stage's corner = the surface's corner + the inset.
            extent: root.surfaceRadius + root.inset
            Accessible.role: Accessible.Graphic

            // The bar strip.
            ContinuousSurface {
                id: strip
                visible: root.onBar
                x: root.inset
                y: root.inset
                width: parent.width - 2 * root.inset
                height: root.barHeight
                fill: root.barTransparent ? "transparent" : Theme.tokens.surface
                extent: Metrics.radiusCard
            }
            // The menu sheet: as wide as a side menu while the stage has room for it.
            ContinuousSurface {
                id: sheet
                visible: !root.onBar
                x: (parent.width - width) / 2
                y: root.inset
                width: Math.min(root.menuWidth, parent.width - 2 * root.inset)
                height: holder.childrenRect.height + 2 * root.menuPadding
                fill: Theme.tokens.surface
                extent: Metrics.radiusPopover
            }
            Item {
                id: holder
                x: !root.onBar ? sheet.x + root.menuPadding : root.align === "right" ? strip.x + strip.width - Metrics.space2 - childrenRect.width : root.align === "center" ? strip.x + (strip.width - childrenRect.width) / 2 : strip.x + Metrics.space2
                y: root.onBar ? strip.y : sheet.y + root.menuPadding
                width: root.onBar ? childrenRect.width : root.menuContentWidth
                height: root.onBar ? root.barHeight : childrenRect.height
            }
            // A stand shows, it does not act: the component under it never gets a press or a wheel.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                hoverEnabled: true
                preventStealing: true
                onWheel: function (wheel) {
                    wheel.accepted = true;
                }
            }
        }

        PentadSegmented {
            visible: root.sectionChoices.length > 1
            width: parent.width
            options: root.sectionChoices
            value: root.section
            fill: Theme.tokens.surfaceRaised
            accessibleName: root.sectionsName
            onActivated: function (value) {
                root.section = value;
            }
        }
        PentadSegmented {
            visible: root.stateChoices.length > 1
            width: parent.width
            options: root.stateChoices
            value: root.previewState
            fill: Theme.tokens.surfaceRaised
            accessibleName: root.statesName
            onActivated: function (value) {
                root.previewState = value;
            }
        }
    }
}
