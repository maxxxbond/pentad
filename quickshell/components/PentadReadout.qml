import QtQuick
import qs.theme

// One value a readout tool found (a time in one format, a hash, a converted amount): its name
// over the value, which can be selected, and a copy button at the end. Readout tools list every
// value at once in these rows instead of hiding them behind a mode switch.
Item {
    id: root
    property string label: ''
    property string value: ''
    property bool emphasized: false
    // Above this height a long value (formatted JSON, a list) scrolls inside the row; 0 = no limit.
    property real valueMaxHeight: 0
    signal copied()

    function copy() {
        valueText.selectAll();
        valueText.copy();
        valueText.deselect();
        copied();
    }

    implicitWidth: 340
    implicitHeight: Math.max(Metrics.controlLarge, column.implicitHeight + 2 * Metrics.space2)
    Accessible.role: Accessible.StaticText
    Accessible.name: label + ': ' + value

    Column {
        id: column
        anchors { left: parent.left; leftMargin: Metrics.space3; right: copyButton.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
        spacing: Metrics.space1 / 2
        PentadText {
            visible: root.label !== ''
            width: parent.width
            text: root.label
            role: 'caption'; color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap; elide: Text.ElideRight
        }
        Flickable {
            id: valueView
            width: parent.width
            height: root.valueMaxHeight > 0 ? Math.min(valueText.implicitHeight, root.valueMaxHeight) : valueText.implicitHeight
            contentWidth: width
            contentHeight: valueText.implicitHeight
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            clip: interactive
            TextEdit {
                id: valueText
                width: valueView.width
                text: root.value
                readOnly: true
                selectByMouse: true
                wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
                color: root.emphasized ? Theme.tokens.textStrong : Theme.tokens.text
                selectionColor: Qt.alpha(Theme.tokens.accent, 0.35)
                selectedTextColor: Theme.tokens.textStrong
                font.family: Theme.tokens.fontFamily
                font.pixelSize: root.emphasized ? Metrics.textTitle : Metrics.textBody
                font.features: ({ tnum: 1 })
            }
        }
    }
    PentadButton {
        id: copyButton
        objectName: 'readout-copy'
        anchors { right: parent.right; rightMargin: Metrics.space1; verticalCenter: parent.verticalCenter }
        controlHeight: Metrics.controlSmall
        width: Metrics.controlSmall
        restFill: 'transparent'
        iconSource: Qt.resolvedUrl('../assets/icons/material/screenshot/content-copy-symbolic.svg')
        iconSize: Metrics.panelIcon
        accessibleName: 'Copy ' + root.label
        requestedEnabled: root.value !== ''
        onClicked: root.copy()
    }
}
