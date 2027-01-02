import QtQuick
import QtQuick.Controls.Basic
import qs.theme
import "../logic/filter-chip.mjs" as Filter

// A content filter, not an ordinary choice/removable chip. Selection/activation belongs to its host.
// All selection modes use the same fill-only visual, with no checkmark or reserved mark space.
AbstractButton {
    id: root
    property string selectionMode: "single" // single | singleOptional | multi
    property bool selected: false
    property var count: -1
    property bool showZeroCount: true
    // Game Hub navigates its own geometry; a keyboard focus cue is separate from selection.
    property bool externalFocus: false
    signal activated()

    readonly property var countInfo: Filter.filterCount(count, showZeroCount)
    readonly property real labelMeasureWidth: Math.ceil(Math.max(normalMeasure.advanceWidth, selectedMeasure.advanceWidth))
    readonly property real badgeWidth: Math.max(Metrics.space4 + 2, Math.ceil(countMeasure.advanceWidth) + 2 * Metrics.space1)
    readonly property var chipLayout: Filter.filterChipLayout(availableWidth, labelMeasureWidth, badgeWidth,
        countInfo.visible, Metrics.space1, Math.min(labelMeasureWidth, Metrics.space5))
    readonly property var chipPaintPalette: Filter.filterChipPalette(Theme.tokens)
    readonly property var statePaint: !enabled ? chipPaintPalette.disabled : down ? chipPaintPalette.pressed
        : hovered ? chipPaintPalette.hover : chipPaintPalette.rest
    readonly property var paint: selected ? statePaint.selected : statePaint.idle
    readonly property bool focusShown: enabled && (visualFocus || externalFocus)
    property color foreground: paint.ink
    property color backgroundFill: paint.fill
    Behavior on foreground {
        enabled: root.visible && !Theme.tokens.reducedMotion && root.chipPaintPalette.textContrast === 4.5
        PentadColorAnimation { speed: "fast" }
    }
    Behavior on backgroundFill {
        enabled: root.visible && !Theme.tokens.reducedMotion && root.chipPaintPalette.textContrast === 4.5
        PentadColorAnimation { speed: "fast" }
    }

    checkable: false
    implicitHeight: Metrics.controlSmall
    // The width is measured in both weights before selection. No geometry changes on state transitions.
    implicitWidth: Filter.filterChipWidth(normalMeasure.advanceWidth, selectedMeasure.advanceWidth,
        badgeWidth, countInfo.visible, leftPadding, Metrics.space1)
    leftPadding: Metrics.space2 + 1
    rightPadding: leftPadding
    topPadding: 0
    bottomPadding: 0
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    LayoutMirroring.childrenInherit: true
    PentadButtonCursor {}
    Accessible.role: selectionMode === "single" ? Accessible.RadioButton : Accessible.CheckBox
    Accessible.name: text
    Accessible.description: countInfo.known ? countInfo.exact : ""
    Accessible.checkable: true
    Accessible.checked: selected
    Accessible.onPressAction: root.requestActivation()

    function requestActivation() { if (enabled && visible) activated(); }
    onClicked: requestActivation()
    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!event.isAutoRepeat) root.requestActivation(); event.accepted = true;
        }
    }

    TextMetrics {
        id: normalMeasure
        text: root.text
        font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption; font.weight: Font.Normal
    }
    TextMetrics {
        id: selectedMeasure
        text: root.text
        font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption; font.weight: Font.Medium
    }
    TextMetrics {
        id: countMeasure
        text: root.countInfo.label
        font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption - 1; font.weight: Font.Medium
        font.features: ({ tnum: 1 })
    }
    contentItem: Item {
        Row {
            id: content
            anchors.centerIn: parent
            spacing: Metrics.space1
            // Explicit logical order, no reliance on a parent's physical alignment.
            LayoutMirroring.enabled: false
            layoutDirection: root.mirrored ? Qt.RightToLeft : Qt.LeftToRight
            PentadText {
                id: title
                objectName: "filter-chip-label"
                anchors.verticalCenter: parent.verticalCenter
                width: root.chipLayout.labelWidth
                text: root.text
                role: "caption"
                color: root.foreground
                font.weight: root.selected ? Font.Medium : Font.Normal
                font.underline: root.focusShown // no focus border, no extra glyph, no layout change
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.NoWrap
                elide: root.mirrored ? Text.ElideLeft : Text.ElideRight
                maximumLineCount: 1
                Accessible.ignored: true
            }
            Rectangle {
                objectName: "filter-chip-count"
                visible: root.chipLayout.countVisible
                anchors.verticalCenter: parent.verticalCenter
                width: root.badgeWidth
                height: Metrics.space4
                radius: height / 2
                color: root.paint.badge
                PentadText {
                    anchors.centerIn: parent
                    text: root.countInfo.label
                    font.pixelSize: Metrics.textCaption - 1
                    font.weight: Font.Medium
                    font.features: ({ tnum: 1 })
                    color: root.paint.badgeInk
                    Accessible.ignored: true
                }
                Accessible.ignored: true
            }
        }
    }
    background: Rectangle {
        radius: height / 2
        color: root.backgroundFill
        // Unavailable content has no interaction; retain its true selected fill and mute ink safely.
        border.width: 0
    }
}
