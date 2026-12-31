import QtQuick
import QtQuick.Controls.Basic
import qs.theme

// The one chip: a capsule Metrics.controlSmall tall with a label and an optional count. Selected is
// tonal elevation, a brighter label and a check mark, never an accent fill. The host owns `checked`:
// click, Space and Enter only emit toggled(), and the host decides whether `checked` changes.
// A removable chip stands for an active filter: it looks selected, ends in a close mark instead
// of leading with the check, and toggled() means "remove".
AbstractButton {
    id: root
    // A count shown after the label; -1 hides it.
    property int count: -1
    property bool removable: false

    readonly property bool hasCount: count >= 0
    readonly property bool selectedLook: checked || removable
    readonly property real stateLayer: chipSurface.stateLayer
    readonly property color foreground: selectedLook || hovered ? Theme.tokens.text : Theme.tokens.textMuted
    Behavior on foreground { enabled: root.visible && !Theme.tokens.reducedMotion; PentadColorAnimation { speed: "fast" } }
    readonly property real markSpace: selectedLook ? Metrics.panelIcon + Metrics.space1 : 0
    readonly property real countSpace: hasCount ? Metrics.space1 + Math.ceil(countLabel.implicitWidth) : 0

    // Never checkable: AbstractButton would flip `checked` itself and break the host's binding.
    checkable: false
    implicitHeight: Metrics.controlSmall
    implicitWidth: leftPadding + rightPadding + markSpace + Math.ceil(label.implicitWidth) + countSpace
    leftPadding: Metrics.space3
    rightPadding: Metrics.space3
    // Let a host emphasize an unselected label without changing the default chip.
    font.weight: Font.Normal
    topPadding: 0
    bottomPadding: 0
    hoverEnabled: true
    PentadButtonCursor {}
    focusPolicy: Qt.StrongFocus
    LayoutMirroring.childrenInherit: true
    Accessible.role: Accessible.CheckBox
    Accessible.name: text
    Accessible.description: hasCount ? String(count) : ""
    Accessible.checkable: true
    Accessible.checked: selectedLook

    onClicked: toggled()
    Keys.onPressed: function (event) {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.toggled();
            event.accepted = true;
        }
    }

    contentItem: Item {
        opacity: root.enabled ? 1 : Metrics.stateDisabled
        Row {
            anchors.centerIn: parent
            spacing: Metrics.space1
            PentadIcon {
                visible: root.checked && !root.removable
                anchors.verticalCenter: parent.verticalCenter
                source: Qt.resolvedUrl("../assets/icons/material/controls/check-symbolic.svg")
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.accent
                Accessible.ignored: true
            }
            PentadText {
                id: label
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, Math.min(implicitWidth, root.availableWidth - root.markSpace - root.countSpace))
                text: root.text
                textFormat: Text.PlainText
                role: "caption"
                color: root.foreground
                font.weight: root.selectedLook ? Font.Medium : root.font.weight
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                maximumLineCount: 1
                Accessible.ignored: true
            }
            PentadText {
                id: countLabel
                visible: root.hasCount
                anchors.verticalCenter: parent.verticalCenter
                text: String(root.count)
                textFormat: Text.PlainText
                role: "caption"
                color: Theme.tokens.textMuted
                font.features: ({ tnum: 1 })
                wrapMode: Text.NoWrap
                Accessible.ignored: true
            }
            PentadIcon {
                visible: root.removable
                anchors.verticalCenter: parent.verticalCenter
                source: Qt.resolvedUrl("../assets/icons/material/media/close-symbolic.svg")
                pixelSize: Metrics.panelIcon
                color: root.foreground
                Accessible.ignored: true
            }
        }
    }

    background: PentadButtonSurface {
        id: chipSurface
        owner: root
        pressed: root.down
        color: root.selectedLook ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.text, stateLayer))
            : Qt.alpha(Theme.tokens.text, Metrics.stateHover + stateLayer)
    }
}
