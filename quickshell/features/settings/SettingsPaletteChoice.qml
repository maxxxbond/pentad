pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/theme.mjs" as ThemeLogic

// Where the shell's colors come from, as two pictures: the current wallpaper with the built-in
// palette, and the same wallpaper with the palette grown from it. Each picture is drawn in the
// colors that choice would give, so the difference shows before it is made. Radio semantics; the
// chosen one carries the filled accent disc.
FocusScope {
    id: root
    // [{ value, label, note }]: "pentad" and "wallpaper".
    property var options: []
    property string value: ""
    property string accessibleName: ""
    property url wallpaper
    // The theme document and the wallpaper's first accent candidate ("" when it has none).
    property var theme: ({})
    property string wallpaperAccent: ""
    property bool accentFollowsWallpaper: false
    signal activated(string value)
    readonly property real gap: Metrics.space4
    readonly property real tileWidth: Math.max(0, (width - gap * Math.max(0, options.length - 1)) / Math.max(1, options.length))

    implicitWidth: 2 * Metrics.settingsHalfMin
    implicitHeight: row.implicitHeight

    // The tokens a choice would give: what the theme would resolve to with that palette source.
    function tokensFor(source) {
        const base = Object.assign({}, Theme.config, { palette: source });
        const own = ThemeLogic.isHexColor(theme.ownAccent) ? theme.ownAccent : "";
        if (source === "pentad")
            base.accent = theme.palette === "wallpaper" && own && !accentFollowsWallpaper ? own : String(theme.accent || base.accent);
        else
            base.accent = theme.palette === "wallpaper" || !ThemeLogic.isHexColor(wallpaperAccent) ? String(theme.accent || base.accent) : wallpaperAccent;
        try {
            return ThemeLogic.resolveTheme(base);
        } catch (error) {
            return Theme.tokens;
        }
    }
    function step(from, delta) {
        if (!options.length) return;
        const next = (from + delta + options.length) % options.length;
        activated(options[next].value);
        Qt.callLater(function() {
            const tile = tiles.itemAt(next);
            if (tile) tile.forceActiveFocus(Qt.TabFocusReason);
        });
    }

    Row {
        id: row
        spacing: root.gap
        Repeater {
            id: tiles
            model: root.options
            delegate: Control {
                id: tile
                required property int index
                required property var modelData
                readonly property bool selected: root.value === modelData.value
                objectName: "paletteChoice_" + modelData.value
                width: root.tileWidth
                implicitHeight: preview.height + Metrics.space3 + caption.implicitHeight
                activeFocusOnTab: selected || (root.options.every(function(option) { return option.value !== root.value; }) && index === 0)
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData.label
                Accessible.description: modelData.note || ""
                Accessible.checkable: true
                Accessible.checked: selected
                Accessible.onPressAction: root.activated(modelData.value)
                Keys.onPressed: function(event) {
                    const forward = event.key === Qt.Key_Right || event.key === Qt.Key_Down;
                    const backward = event.key === Qt.Key_Left || event.key === Qt.Key_Up;
                    if (forward || backward) {
                        root.step(index, forward ? 1 : -1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.activated(modelData.value);
                        event.accepted = true;
                    }
                }

                Item {
                    id: preview
                    width: parent.width
                    height: Math.round(width * 9 / 16)
                    SettingsDesktopPreview {
                        anchors.fill: parent
                        wallpaper: root.wallpaper
                        tokens: root.tokensFor(tile.modelData.value)
                        radius: Metrics.radiusCard
                    }
                    // Hover and press lighten the picture a little; focus is the keyboard's ring.
                    ContinuousSurface {
                        anchors.fill: parent
                        fill: tileHover.hovered ? Theme.tokens.layerHover : "transparent"
                        edge: tile.visualFocus ? Theme.tokens.accent : "transparent"
                        edgeWidth: Metrics.focusRing
                        extent: Metrics.radiusCard
                    }
                }
                Row {
                    id: caption
                    y: preview.height + Metrics.space3
                    width: parent.width
                    spacing: Metrics.space3
                    // The selector disc: filled accent with a dot when chosen, a ring otherwise.
                    Rectangle {
                        id: disc
                        y: Math.round((name.implicitHeight - height) / 2)
                        width: Metrics.panelIcon + 2
                        height: width
                        radius: width / 2
                        color: tile.selected ? Theme.tokens.accent : "transparent"
                        border.width: tile.selected ? 0 : 2
                        border.color: Theme.tokens.textMuted
                        Rectangle {
                            visible: tile.selected
                            anchors.centerIn: parent
                            width: Math.round(parent.width * 0.38)
                            height: width
                            radius: width / 2
                            color: Theme.tokens.onAccent
                        }
                    }
                    Column {
                        width: parent.width - disc.width - parent.spacing
                        PentadText {
                            id: name
                            width: parent.width
                            text: tile.modelData.label
                            textFormat: Text.PlainText
                            font.weight: tile.selected ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                        }
                        PentadText {
                            width: parent.width
                            visible: text !== ""
                            text: tile.modelData.note || ""
                            textFormat: Text.PlainText
                            role: "caption"
                            color: Theme.tokens.textMuted
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                        }
                    }
                }
                HoverHandler { id: tileHover; enabled: root.enabled; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    enabled: root.enabled
                    onTapped: {
                        tile.forceActiveFocus(Qt.MouseFocusReason);
                        root.activated(tile.modelData.value);
                    }
                }
            }
        }
    }
}
