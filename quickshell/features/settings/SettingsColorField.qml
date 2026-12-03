import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/settings-color.mjs" as ColorLogic

// Preset swatches (the chosen one carries a check) and a compact hex field for any other color, on
// one line; a row too narrow for the line wraps the field under the swatches.
// Commits a valid #RRGGBB on Enter/blur, Esc reverts.
Item {
    id: root
    property string value: ""
    property var presets: ColorLogic.defaultSwatches
    property string accessibleName: ""
    property string invalidText: "Use a 6-digit hex color, like #869677."
    property string customLabel: "Custom"
    readonly property alias input: input
    readonly property string normalized: ColorLogic.normalizeColor(input.text)
    readonly property bool valid: normalized !== ""
    readonly property bool invalid: input.text !== "" && !valid
    readonly property bool preset: presets.some(function(swatch) { return ColorLogic.sameColor(swatch, root.value); })
    signal committed(string color)
    readonly property real hexWidth: 4 * Metrics.controlSmall
    implicitWidth: presets.length * (Metrics.controlSmall + line.spacing) + hexWidth
    implicitHeight: content.implicitHeight

    function revert() { input.text = root.value.toUpperCase(); }
    function commit() {
        if (!valid) return false;
        if (!ColorLogic.sameColor(normalized, root.value)) root.committed(normalized);
        return true;
    }
    onValueChanged: if (!input.activeFocus) revert()
    Component.onCompleted: revert()

    Column {
        id: content
        width: parent.width
        spacing: Metrics.space2
        Flow {
            id: line
            width: parent.width
            spacing: Metrics.space2
            Accessible.role: Accessible.RadioButton
            Accessible.name: root.accessibleName
            Repeater {
                model: root.presets
                delegate: Control {
                    id: sw
                    required property string modelData
                    readonly property bool on: ColorLogic.sameColor(modelData, root.value)
                    width: Metrics.controlSmall
                    height: Metrics.controlSmall
                    activeFocusOnTab: true
                    objectName: "colorSwatch_" + modelData
                    Accessible.name: modelData
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: on
                    Accessible.onPressAction: root.committed(modelData.toUpperCase())
                    Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            root.committed(modelData.toUpperCase());
                            event.accepted = true;
                        }
                    }
                    // Keyboard focus is the only ring; the chosen swatch is marked by its check.
                    Rectangle {
                        id: ring
                        anchors.fill: parent
                        radius: width / 2
                        color: "transparent"
                        border.width: sw.visualFocus ? Metrics.focusRing : 0
                        border.color: Theme.tokens.accent
                    }
                    Rectangle {
                        id: dot
                        anchors.centerIn: parent
                        width: sw.visualFocus ? parent.width - 8 : parent.width - 4
                        height: width
                        radius: width / 2
                        color: sw.modelData
                        scale: swHover.hovered && !sw.on ? 1.1 : 1
                        Behavior on width { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
                        Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
                        PentadIcon {
                            anchors.centerIn: parent
                            visible: sw.on
                            source: Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
                            pixelSize: 12
                            color: Theme.inkOn(sw.modelData)
                            Accessible.ignored: true
                        }
                    }
                    HoverHandler { id: swHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { sw.forceActiveFocus(); root.committed(sw.modelData.toUpperCase()); } }
                }
            }
            PentadTextField {
                id: input
                width: root.hexWidth
                implicitHeight: Metrics.controlSmall
                capsule: Metrics.settingsFieldCapsule
                fill: Theme.tokens.surfaceOverlay
                leftPadding: Metrics.space6
                rightPadding: Metrics.space2
                maximumLength: 7
                placeholderText: "#RRGGBB"
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 0.6
                accessibleName: root.accessibleName
                // A color outside the presets is told apart by the missing check; the word stays for readers.
                Accessible.description: !root.preset && root.valid ? root.customLabel : ""
                error: root.invalid
                onEditingFinished: {
                    if (!root.commit()) root.revert();
                }
                Keys.onEscapePressed: function(event) { root.revert(); event.accepted = true; }
                Rectangle {
                    id: chip
                    objectName: "colorChip"
                    x: Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.space4
                    height: Metrics.space4
                    radius: width / 2
                    color: root.valid ? root.normalized : Theme.tokens.layerWell
                }
            }
        }
        PentadText {
            objectName: "colorError"
            visible: root.invalid
            width: parent.width
            text: root.invalidText
            textFormat: Text.PlainText
            role: "caption"
            color: Theme.tokens.error
        }
    }
}
