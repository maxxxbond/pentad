pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// Accent candidates as round swatches; the one matching the accent carries a check. The accent the
// user had before a wallpaper colour took its place leads the row with a "back" mark, set apart by
// a hairline, so the way back is always one tap (logic/theme.mjs keepOwnAccent).
// candidates: [{ hex, share }]
Item {
    id: root
    property var candidates: []
    property string value: ""
    // The user's own accent to come back to, or "" when there is none.
    property string ownAccent: ""
    property string emptyText: ""
    property string accessibleName: ""
    property string ownAccessibleName: "Your accent"
    signal activated(string hex)
    readonly property alias repeater: swatches
    readonly property bool showOwn: /^#[0-9a-f]{6}$/i.test(ownAccent) && ownAccent.toUpperCase() !== String(value).toUpperCase()
    implicitWidth: row.implicitWidth
    implicitHeight: Metrics.controlSmall

    component Swatch: Control {
        id: swatch
        property string hex: ""
        property bool restores: false
        property string name: ""
        readonly property bool selected: !restores && String(root.value).toUpperCase() === hex.toUpperCase()
        width: Metrics.controlSmall
        height: Metrics.controlSmall
        activeFocusOnTab: true
        Accessible.role: restores ? Accessible.Button : Accessible.RadioButton
        Accessible.name: name
        Accessible.checkable: !restores
        Accessible.checked: selected
        Accessible.onPressAction: root.activated(hex)
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.activated(swatch.hex);
                event.accepted = true;
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: swatchHover.hovered ? parent.width : parent.width - 4
            height: width
            radius: width / 2
            color: swatch.hex
            border.width: swatch.visualFocus ? Metrics.focusRing : 0
            border.color: Theme.tokens.text
            Behavior on width { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
        }
        PentadIcon {
            anchors.centerIn: parent
            visible: swatch.selected || swatch.restores
            source: swatch.restores ? Qt.resolvedUrl("../../assets/icons/material/screenshot/undo-symbolic.svg")
                : Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
            pixelSize: 16
            color: Theme.inkOn(swatch.hex)
            Accessible.ignored: true
        }
        HoverHandler { id: swatchHover; enabled: root.enabled; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: root.enabled; onTapped: root.activated(swatch.hex) }
    }

    Row {
        id: row
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.space2
        Swatch {
            objectName: "accentSwatchOwn"
            visible: root.showOwn
            hex: root.showOwn ? root.ownAccent : Theme.tokens.accent
            restores: true
            name: root.ownAccessibleName + " " + root.ownAccent
        }
        Rectangle {
            visible: root.showOwn
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: Metrics.controlSmall - Metrics.space2 * 2
            color: Theme.tokens.outline
        }
        Repeater {
            id: swatches
            model: root.candidates
            delegate: Swatch {
                required property var modelData
                objectName: "accentSwatch_" + modelData.hex
                hex: modelData.hex
                name: root.accessibleName + " " + modelData.hex
            }
        }
        PentadText {
            id: hint
            anchors.verticalCenter: parent.verticalCenter
            visible: root.candidates.length === 0
            text: root.emptyText
            textFormat: Text.PlainText
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
        }
    }
}
