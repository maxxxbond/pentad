pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// A choice where each option costs something: one card per option, its name and, below it, what
// it gives and what it takes. Selected is a raised tone with a check; cards are never outlined
// (the focus edge is for the keyboard only). Left and Right move the choice, like a radio group.
FocusScope {
    id: root
    property var options: []
    property var value
    property string accessibleName: ""
    signal activated(var value)

    readonly property int count: options.length
    readonly property int currentIndex: indexOf(value)
    readonly property real gap: Metrics.space2
    readonly property real cardWidth: count ? (width - gap * (count - 1)) / count : width
    implicitWidth: 320
    implicitHeight: row.implicitHeight
    Accessible.role: Accessible.Grouping
    Accessible.name: accessibleName

    function indexOf(candidate) {
        for (let i = 0; i < options.length; i++)
            if (String(options[i].value) === String(candidate)) return i;
        return -1;
    }
    function pick(index) {
        if (!enabled || index < 0 || index >= count) return;
        if (index !== currentIndex) activated(options[index].value);
        const card = cards.itemAt(index);
        if (card && root.activeFocus) card.forceActiveFocus(Qt.TabFocusReason);
    }
    function increase() { pick(Math.min(count - 1, currentIndex + 1)); }
    function decrease() { pick(Math.max(0, currentIndex - 1)); }

    Row {
        id: row
        width: parent.width
        spacing: root.gap
        layoutDirection: LayoutMirroring.enabled ? Qt.RightToLeft : Qt.LeftToRight
        Repeater {
            id: cards
            model: root.options
            delegate: Control {
                id: card
                required property int index
                required property var modelData
                readonly property bool selected: index === root.currentIndex
                // Concentric with the check disc: its radius plus the padding round it.
                readonly property real cornerRadius: (Metrics.space4 + Metrics.space1) / 2 + Metrics.space3
                objectName: "settings-cost-" + String(modelData.value)
                width: root.cardWidth
                height: Math.max(content.implicitHeight + 2 * Metrics.space3, root.tallest)
                // Roving tab stop: one per group, on the chosen card.
                activeFocusOnTab: root.currentIndex < 0 ? index === 0 : selected
                Accessible.role: Accessible.RadioButton
                Accessible.name: String(modelData.label)
                Accessible.description: String(modelData.cost || "")
                Accessible.checked: selected
                Accessible.onPressAction: root.pick(index)
                function click() { root.pick(index); }
                Keys.onPressed: function(event) {
                    const forward = LayoutMirroring.enabled ? Qt.Key_Left : Qt.Key_Right;
                    const back = LayoutMirroring.enabled ? Qt.Key_Right : Qt.Key_Left;
                    if (event.key === forward) { root.increase(); event.accepted = true; }
                    else if (event.key === back) { root.decrease(); event.accepted = true; }
                    else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.pick(index); event.accepted = true; }
                }
                ContinuousSurface {
                    anchors.fill: parent
                    extent: card.cornerRadius
                    fill: card.selected ? Theme.tokens.surfaceOverlay : cardHover.hovered ? Theme.tokens.layerHover : Theme.tokens.layerWash
                    edge: card.visualFocus ? Theme.tokens.accent : "transparent"
                    edgeWidth: Metrics.focusRing
                    Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                }
                Column {
                    id: content
                    x: Metrics.space3
                    y: Metrics.space3
                    width: parent.width - 2 * Metrics.space3
                    spacing: Metrics.space1
                    Item {
                        width: parent.width
                        height: name.implicitHeight
                        PentadText {
                            id: name
                            width: parent.width - check.width - Metrics.space2
                            text: String(card.modelData.label)
                            textFormat: Text.PlainText
                            font.weight: Font.Medium
                            color: Theme.tokens.text
                            elide: Text.ElideRight
                        }
                        // The chosen card carries the accent disc with a check, like an on tile.
                        Rectangle {
                            id: check
                            anchors.right: parent.right
                            anchors.verticalCenter: name.verticalCenter
                            width: Metrics.space4 + Metrics.space1
                            height: width
                            radius: width / 2
                            color: card.selected ? Theme.tokens.accent : Theme.tokens.layerTrack
                            Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                            PentadIcon {
                                anchors.centerIn: parent
                                visible: card.selected
                                source: Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
                                pixelSize: Metrics.panelIcon
                                color: Theme.tokens.onAccent
                                Accessible.ignored: true
                            }
                        }
                    }
                    PentadText {
                        width: parent.width
                        text: String(card.modelData.cost || "")
                        textFormat: Text.PlainText
                        role: "caption"
                        color: Theme.tokens.textMuted
                        wrapMode: Text.WordWrap
                    }
                }
                HoverHandler { id: cardHover; enabled: card.enabled; cursorShape: Qt.PointingHandCursor }
                TapHandler { enabled: card.enabled; onTapped: { card.forceActiveFocus(); root.pick(card.index); } }
            }
        }
    }
    // Cards in one row share the height of the tallest, so their edges line up.
    readonly property real tallest: {
        let best = 0;
        for (let i = 0; i < cards.count; i++) {
            const card = cards.itemAt(i);
            if (card) best = Math.max(best, card.children[1].implicitHeight + 2 * Metrics.space3);
        }
        return best;
    }
}
