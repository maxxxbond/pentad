pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.theme
import "../logic/compositor.mjs" as CompositorLogic

// Closes a menu when the pointer is pressed outside its windows. Hyprland has a protocol for that
// (a focus grab), used as it is. Niri, Sway and MangoWC have none, so there a clear sheet lies over
// the windows of every screen, under the shell's own menus and beside the bar, and takes the press.
Scope {
    id: root
    property bool active: false
    property var windows: []
    signal cleared

    // The parts of a screen the sheet leaves alone: a window of the grab that is not on the overlay
    // layer can lie under the sheet, so the sheet is cut open over it. Such a window names the items
    // that take the pointer in `outsideExempt` (the bar: its open centre menu); without that list its
    // whole frame is left alone. Rectangles are in the sheet's coordinates, which start under the bar.
    function exemptRects(screen) {
        const rects = [];
        for (const window of root.windows || []) {
            if (!window || window.screen !== screen || !window.visible) continue;
            const shell = window.WlrLayershell;
            if (!shell || shell.layer === WlrLayer.Overlay) continue;
            const zone = Math.max(0, Number(window.exclusiveZone) || 0);
            // The sheet starts beside the bar's reserved strip, whichever edge that is on.
            const top = BarPlace.top ? zone : 0, left = BarPlace.edge === "left" ? zone : 0;
            if (window.outsideExempt === undefined) {
                rects.push({ x: -left, y: -top, width: window.width, height: window.height });
                continue;
            }
            for (const item of window.outsideExempt || []) {
                if (!item || !item.visible) continue;
                // Read the item's own frame so the cut follows it while it opens.
                const frame = [item.x, item.y, item.width, item.height];
                const origin = item.mapToItem(null, 0, 0);
                rects.push({ x: origin.x - left, y: origin.y - top, width: frame[2], height: frame[3] });
            }
        }
        return rects.slice(0, 4);
    }

    readonly property string kind: CompositorLogic.detectKindWith(name => Quickshell.env(name))
    readonly property bool sheet: kind === 'niri' || kind === 'sway' || kind === 'mango'

    HyprlandFocusGrab {
        active: root.active && !root.sheet
        windows: root.sheet ? [] : root.windows
        onCleared: root.cleared()
    }
    Variants {
        model: root.sheet && root.active ? Quickshell.screens : []
        PanelWindow {
            id: catcher
            required property var modelData
            screen: modelData
            color: "transparent"
            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true
            // Normal keeps the sheet off the bar's reserved strip, so the bar stays in reach.
            exclusionMode: ExclusionMode.Normal
            WlrLayershell.namespace: "pentad-outside"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            readonly property var exempt: root.exemptRects(catcher.modelData)
            mask: Region {
                width: catcher.width
                height: catcher.height
                regions: [cut0, cut1, cut2, cut3]
            }
            component Cut: Region {
                required property int index
                readonly property var rect: catcher.exempt[index] || null
                intersection: Intersection.Subtract
                x: rect ? rect.x : 0
                y: rect ? rect.y : 0
                width: rect ? rect.width : 0
                height: rect ? rect.height : 0
            }
            Cut { id: cut0; index: 0 }
            Cut { id: cut1; index: 1 }
            Cut { id: cut2; index: 2 }
            Cut { id: cut3; index: 3 }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: root.cleared()
            }
        }
    }
}
