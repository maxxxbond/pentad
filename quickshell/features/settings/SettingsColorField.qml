import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import qs.components
import qs.theme
import "../../logic/settings-color.mjs" as ColorLogic

// The color picker of every color setting (the accent, the light bar, a widget's color field).
// One line: preset swatches (the chosen one carries a check), a rainbow disc that opens the picker,
// and a hex field. The picker opens under the line: a field of shades for the hue (saturation across,
// brightness down) and a hue strip. Dragging previews the color in the disc, the knob and the hex
// field and commits on release; the arrow keys move a focused knob. A valid #RRGGBB in the field
// commits on Enter or blur, Esc reverts.
Item {
    id: root
    property string value: ""
    property var presets: ColorLogic.defaultSwatches
    property string accessibleName: ""
    property string invalidText: "Use a 6-digit hex color, like #869677."
    property string customLabel: "Custom"
    property string pickerLabel: "Pick any color"
    property string shadeLabel: "Shade"
    property string hueLabel: "Hue"
    property bool open: false
    readonly property alias input: input
    readonly property string normalized: ColorLogic.normalizeColor(input.text)
    readonly property bool valid: normalized !== ""
    readonly property bool invalid: input.text !== "" && !valid
    readonly property bool preset: presets.some(function(swatch) { return ColorLogic.sameColor(swatch, root.value); })
    signal committed(string color)

    // The picker's own hue, saturation and brightness: it keeps the hue of a grey, and shows a drag
    // before it is committed.
    property real hue: 0
    property real saturation: 0
    property real brightness: 1
    property bool dragging: false
    // Pointer cancellation returns to the exact pre-gesture draft, including a half-entered hex.
    property var pointerOrigin: null
    readonly property string draft: ColorLogic.hsvToHex(hue, saturation, brightness)
    readonly property color hueColor: Qt.hsva(hue, 1, 1, 1)
    readonly property color paper: Qt.hsva(hue, 0, 1, 1)
    readonly property color ink: Qt.hsva(hue, 0, 0, 1)
    readonly property color shown: dragging ? draft : valid ? normalized : value !== "" ? value : draft

    readonly property real hexWidth: 4 * Metrics.controlSmall
    readonly property real lineWidth: (presets.length + 1) * (Metrics.controlSmall + Metrics.space2) + hexWidth
    implicitWidth: lineWidth
    implicitHeight: content.implicitHeight

    function revert() { input.text = root.value.toUpperCase(); }
    function commit() {
        if (!valid) return false;
        if (!ColorLogic.sameColor(normalized, root.value)) root.committed(normalized);
        return true;
    }
    // Takes the picker to a color, keeping the hue when the color has none (a grey).
    function follow(hex) {
        const hsv = ColorLogic.hexToHsv(hex);
        if (!hsv) return;
        if (hsv.s > 0 && hsv.v > 0) hue = hsv.h;
        saturation = hsv.s;
        brightness = hsv.v;
    }
    function preview() {
        input.text = draft;
    }
    function beginPointerEdit() {
        pointerOrigin = { hue: hue, saturation: saturation, brightness: brightness,
            text: input.text, value: value, resumeKeyboardEdit: settle.running };
        settle.stop();
        dragging = true;
    }
    function cancelPointerEdit() {
        const original = pointerOrigin;
        if (!original) return;
        pointerOrigin = null;
        dragging = false;
        if (value !== original.value) {
            // Another source changed the saved colour. Do not overwrite that newer choice.
            follow(value);
            revert();
            return;
        }
        hue = original.hue;
        saturation = original.saturation;
        brightness = original.brightness;
        input.text = original.text;
        if (original.resumeKeyboardEdit) {
            dragging = true;
            settle.restart();
        }
    }
    function commitDraft() {
        if (pointerOrigin && value !== pointerOrigin.value) {
            cancelPointerEdit();
            return;
        }
        pointerOrigin = null;
        dragging = false;
        if (!ColorLogic.sameColor(draft, root.value)) root.committed(draft);
    }
    onValueChanged: {
        if (!input.activeFocus) revert();
        if (!dragging && !settle.running) follow(value);
    }
    Component.onCompleted: {
        revert();
        follow(value);
    }
    // The arrow keys commit once they rest, not on every step.
    Timer {
        id: settle
        interval: 400
        onTriggered: root.commitDraft()
    }
    function nudge(saturationStep, brightnessStep, hueStep) {
        dragging = true;
        saturation = Math.min(1, Math.max(0, saturation + saturationStep));
        brightness = Math.min(1, Math.max(0, brightness + brightnessStep));
        hue = ((hue + hueStep) % 1 + 1) % 1;
        preview();
        settle.restart();
    }

    Column {
        id: content
        width: parent.width
        spacing: Metrics.space3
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
                        anchors.fill: parent
                        radius: width / 2
                        color: "transparent"
                        border.width: sw.visualFocus ? Metrics.focusRing : 0
                        border.color: Theme.tokens.accent
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: sw.visualFocus ? parent.width - 2 * Metrics.space1 : parent.width - Metrics.space1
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
                            pixelSize: Metrics.space4
                            color: Theme.inkOn(sw.modelData)
                            Accessible.ignored: true
                        }
                    }
                    HoverHandler { id: swHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { sw.forceActiveFocus(); root.committed(sw.modelData.toUpperCase()); } }
                }
            }
            // The rainbow disc: opens the picker. A color outside the presets fills its middle.
            Control {
                id: wheel
                objectName: "colorPickerToggle"
                width: Metrics.controlSmall
                height: Metrics.controlSmall
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: root.pickerLabel
                Accessible.checkable: true
                Accessible.checked: root.open
                Accessible.onPressAction: root.open = !root.open
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.open = !root.open;
                        event.accepted = true;
                    }
                }
                Shape {
                    id: rainbow
                    anchors.centerIn: parent
                    width: wheel.visualFocus ? parent.width - 2 * Metrics.space1 : parent.width - Metrics.space1
                    height: width
                    scale: wheelHover.hovered ? 1.1 : 1
                    preferredRendererType: Shape.CurveRenderer
                    Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
                    ShapePath {
                        strokeWidth: -1
                        fillGradient: ConicalGradient {
                            centerX: rainbow.width / 2
                            centerY: rainbow.height / 2
                            angle: 90
                            GradientStop { position: 0; color: Qt.hsva(root.stops[0], 1, 1, 1) }
                            GradientStop { position: 0.17; color: Qt.hsva(root.stops[1], 1, 1, 1) }
                            GradientStop { position: 0.33; color: Qt.hsva(root.stops[2], 1, 1, 1) }
                            GradientStop { position: 0.5; color: Qt.hsva(root.stops[3], 1, 1, 1) }
                            GradientStop { position: 0.67; color: Qt.hsva(root.stops[4], 1, 1, 1) }
                            GradientStop { position: 0.83; color: Qt.hsva(root.stops[5], 1, 1, 1) }
                            GradientStop { position: 1; color: Qt.hsva(root.stops[6], 1, 1, 1) }
                        }
                        PathAngleArc {
                            centerX: rainbow.width / 2
                            centerY: rainbow.height / 2
                            radiusX: rainbow.width / 2
                            radiusY: rainbow.height / 2
                            startAngle: 0
                            sweepAngle: 360
                        }
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: rainbow.width - 2 * Metrics.space1
                    height: width
                    radius: width / 2
                    scale: rainbow.scale
                    color: !root.preset || root.dragging || root.open ? root.shown : Theme.tokens.surfaceRaised
                    border.width: Metrics.focusRing / 2
                    border.color: Theme.tokens.surfaceRaised
                    PentadIcon {
                        anchors.centerIn: parent
                        visible: !root.preset && !root.dragging && !root.open
                        source: Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
                        pixelSize: Metrics.space3
                        color: Theme.inkOn(root.shown)
                        Accessible.ignored: true
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    border.width: wheel.visualFocus ? Metrics.focusRing : 0
                    border.color: Theme.tokens.accent
                }
                HoverHandler { id: wheelHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: { wheel.forceActiveFocus(); root.open = !root.open; } }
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
                Accessible.description: root.invalid ? root.invalidText : (!root.preset && root.valid ? root.customLabel : "")
                error: root.invalid
                onTextEdited: if (root.valid) root.follow(root.normalized)
                // Invalid input is recoverable: show the existing hint and keep what was typed.
                // Escape explicitly discards the draft, while a valid edit still applies on blur.
                onEditingFinished: root.commit()
                Keys.onEscapePressed: function(event) { root.revert(); root.follow(root.value); event.accepted = true; }
                Rectangle {
                    objectName: "colorChip"
                    x: Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.space4
                    height: Metrics.space4
                    radius: width / 2
                    color: root.dragging || root.valid ? root.shown : Theme.tokens.layerWell
                }
            }
        }

        // ---- the picker ----
        Item {
            id: picker
            objectName: "colorPicker"
            width: Math.min(parent.width, root.lineWidth)
            height: root.open ? pickerColumn.implicitHeight : 0
            visible: height > 0
            // Clipped only while it unfolds: an open picker lets the knobs reach past its edges.
            clip: height < pickerColumn.implicitHeight
            Behavior on height { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
            Column {
                id: pickerColumn
                width: parent.width
                spacing: Metrics.space3
                // Saturation across, brightness down, for the current hue.
                Item {
                    id: field
                    objectName: "colorShadeField"
                    width: parent.width
                    height: Math.max(Metrics.controlSmall * 4, Math.round(width * 0.42))
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Slider
                    Accessible.name: root.shadeLabel
                    Accessible.description: root.draft
                    Keys.onPressed: function(event) {
                        const step = event.modifiers & Qt.ShiftModifier ? 0.1 : 0.02;
                        if (event.key === Qt.Key_Left) root.nudge(-step, 0, 0);
                        else if (event.key === Qt.Key_Right) root.nudge(step, 0, 0);
                        else if (event.key === Qt.Key_Up) root.nudge(0, step, 0);
                        else if (event.key === Qt.Key_Down) root.nudge(0, -step, 0);
                        else return;
                        event.accepted = true;
                    }
                    Rectangle {
                        id: shades
                        anchors.fill: parent
                        radius: Metrics.radiusMedium
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: root.paper }
                            GradientStop { position: 1; color: root.hueColor }
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            gradient: Gradient {
                                GradientStop { position: 0; color: "transparent" }
                                GradientStop { position: 1; color: root.ink }
                            }
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: "transparent"
                            border.width: field.activeFocus ? Metrics.focusRing : 0
                            border.color: Theme.tokens.accent
                        }
                    }
                    Rectangle {
                        objectName: "colorShadeKnob"
                        width: Metrics.space5
                        height: width
                        radius: width / 2
                        x: root.saturation * field.width - width / 2
                        y: (1 - root.brightness) * field.height - height / 2
                        color: root.draft
                        border.width: Metrics.focusRing + 1
                        border.color: root.paper
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -Metrics.space2
                        cursorShape: Qt.CrossCursor
                        preventStealing: true
                        function place(mouse) {
                            root.saturation = Math.min(1, Math.max(0, (mouse.x - Metrics.space2) / field.width));
                            root.brightness = 1 - Math.min(1, Math.max(0, (mouse.y - Metrics.space2) / field.height));
                            root.preview();
                        }
                        onPressed: function(mouse) { field.forceActiveFocus(); root.beginPointerEdit(); place(mouse); }
                        onPositionChanged: function(mouse) { if (pressed) place(mouse); }
                        onReleased: root.commitDraft()
                        onCanceled: root.cancelPointerEdit()
                    }
                }
                // The hue, all the way round.
                Item {
                    id: strip
                    objectName: "colorHueStrip"
                    width: parent.width
                    height: Metrics.space5
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Slider
                    Accessible.name: root.hueLabel
                    Keys.onPressed: function(event) {
                        const step = event.modifiers & Qt.ShiftModifier ? 1 / 12 : 1 / 72;
                        if (event.key === Qt.Key_Left || event.key === Qt.Key_Down) root.nudge(0, 0, -step);
                        else if (event.key === Qt.Key_Right || event.key === Qt.Key_Up) root.nudge(0, 0, step);
                        else return;
                        event.accepted = true;
                    }
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: Metrics.space3
                        radius: height / 2
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.hsva(root.stops[0], 1, 1, 1) }
                            GradientStop { position: 0.17; color: Qt.hsva(root.stops[1], 1, 1, 1) }
                            GradientStop { position: 0.33; color: Qt.hsva(root.stops[2], 1, 1, 1) }
                            GradientStop { position: 0.5; color: Qt.hsva(root.stops[3], 1, 1, 1) }
                            GradientStop { position: 0.67; color: Qt.hsva(root.stops[4], 1, 1, 1) }
                            GradientStop { position: 0.83; color: Qt.hsva(root.stops[5], 1, 1, 1) }
                            GradientStop { position: 1; color: Qt.hsva(root.stops[6], 1, 1, 1) }
                        }
                        border.width: strip.activeFocus ? Metrics.focusRing : 0
                        border.color: Theme.tokens.accent
                    }
                    Rectangle {
                        objectName: "colorHueKnob"
                        width: Metrics.space5
                        height: width
                        radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        x: root.hue * strip.width - width / 2
                        color: root.hueColor
                        border.width: Metrics.focusRing + 1
                        border.color: root.paper
                    }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -Metrics.space2
                        cursorShape: Qt.PointingHandCursor
                        preventStealing: true
                        function place(mouse) {
                            root.hue = Math.min(0.9999, Math.max(0, (mouse.x - Metrics.space2) / strip.width));
                            root.preview();
                        }
                        onPressed: function(mouse) { strip.forceActiveFocus(); root.beginPointerEdit(); place(mouse); }
                        onPositionChanged: function(mouse) { if (pressed) place(mouse); }
                        onReleased: root.commitDraft()
                        onCanceled: root.cancelPointerEdit()
                    }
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

    // Red, yellow, green, cyan, blue, magenta and red again, for the rainbow disc and the hue strip.
    readonly property var stops: [0, 1 / 6, 2 / 6, 3 / 6, 4 / 6, 5 / 6, 0.9999]
}
