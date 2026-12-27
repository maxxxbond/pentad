pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import qs.components
import qs.theme

Column {
    id: root
    required property var services
    readonly property var lighting: services.lighting
    readonly property var rows: lighting ? lighting.devices : []
    readonly property bool connected: !!lighting && lighting.connected
    readonly property bool ready: !!lighting && lighting.ready
    readonly property var adjustable: rows.filter(d => d.writable && !d.saved)
    readonly property var dimmable: adjustable.filter(d => d.brightness >= 0)
    readonly property var first: adjustable.find(d => d.on)
    readonly property string current: first ? first.color : ""
    readonly property bool mixed: !!first && adjustable.some(d => d.on && (d.mixed || d.color !== current))
    readonly property string accent: String(Theme.config.accent).toLowerCase()
    readonly property var swatches: [accent, String(Qt.lighter(accent, 1.24)), String(Qt.tint(accent, Qt.alpha(Theme.tokens.textStrong, .56))),
                                     String(Qt.darker(accent, 1.8)), String(Qt.tint(Theme.tokens.warning, Qt.alpha(Theme.tokens.textStrong, .58)))]
    property bool options: false
    property string editing: ""
    property string confirming: ""
    spacing: Metrics.space2
    function t(source, args) { return services.text(source, args); }
    function icon(name) { return Qt.resolvedUrl("../../assets/icons/material/" + name + ".svg"); }
    function shade(amount) { return Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.accent, amount)); }
    function reason(message) {
        const labels = {
            binding: "Install openrgb-python, then connect again.",
            unavailable: "Start the OpenRGB SDK server on this computer (127.0.0.1:6742).",
            storage: "A private session directory is needed to save lighting safely.",
            changed: "Lighting changed outside Pentad. Refresh to see the current state.",
            held: "Restore the saved lighting before changing its color.",
            unconfirmed: "The controller did not confirm the change. Refresh before trying again.",
            timeout: "OpenRGB did not answer in time. Refresh before trying again.",
            busy: "Another lighting request is in progress.",
            effect: "Effect managed by OpenRGB", identity: "No unique device identity",
            unreadable: "No restorable color state", unsupported: "Not supported in this mode"
        };
        return t(labels[message] || "Lighting is unavailable.");
    }
    function toggleEditor(id) { editing = editing === id ? "" : id; }

    component Action: Button {
        id: action
        property url glyph: ""
        property string hint: text
        property color fill: "transparent"
        property color ink: Theme.tokens.text
        property int rounding: Metrics.radiusMedium
        property int glyphSize: 17
        implicitHeight: 34
        implicitWidth: text ? Math.max(50, label.implicitWidth + 18) : 34
        leftPadding: Metrics.space2; rightPadding: Metrics.space2
        focusPolicy: Qt.StrongFocus
        Accessible.name: hint
        background: Rectangle {
            radius: action.rounding
            color: !action.enabled ? action.fill : action.down || action.visualFocus || action.hovered
                ? Qt.tint(action.fill, Qt.alpha(action.ink, 0.13)) : action.fill
            opacity: action.enabled ? 1 : 0.45
        }
        contentItem: Item {
            opacity: action.enabled ? 1 : 0.45
            PentadText {
                id: label
                anchors.centerIn: parent
                text: action.text
                color: action.ink
                role: "caption"
                wrapMode: Text.NoWrap
            }
            PentadIcon {
                visible: action.glyph.toString() !== ""
                anchors.centerIn: parent; source: action.glyph; pixelSize: action.glyphSize; color: action.ink
            }
        }
        PentadButtonCursor {}
        PentadHint { text: action.hint; shown: action.hovered && action.hint !== action.text }
    }
    component LevelRow: RowLayout {
        id: levelRow
        required property var items
        required property string targetId
        height: 28; spacing: Metrics.space2
            PentadText { text: root.t("Brightness"); role: "caption"; color: Theme.tokens.textMuted }
            PentadSlider {
                size: "thin"
                id: level; objectName: levelRow.targetId ? "lighting-level-" + levelRow.targetId : "lighting-level"; Layout.fillWidth: true; from: 0; to: 100; stepSize: 1
                enabled: root.ready
                accessibleName: root.t("Device lighting brightness")
                property bool edited: false
                onMoved: { if (pressed) edited = true; else keyboardLevel.restart(); }
                onPressedChanged: if (!pressed && edited) { edited = false; root.lighting.setLevel(value, levelRow.targetId); }
                Timer { id: keyboardLevel; interval: 180; onTriggered: if (root.ready) root.lighting.setLevel(level.value, levelRow.targetId) }
                Binding on value { value: levelRow.items.length ? levelRow.items[0].brightness : 0; when: !level.pressed && !keyboardLevel.running; restoreMode: Binding.RestoreNone }
            }
            PentadText {
                role: "caption"; color: Theme.tokens.textMuted
                text: !level.pressed && levelRow.items.some(d=>d.brightness!==levelRow.items[0].brightness)
                    ? root.t("Mixed") : Math.round(level.value)+"%"
            }
        }
    component ColorChoices: Row {
        id: colors
        required property string targetId
        required property string selected
        spacing: Metrics.space2 - 2
        Repeater {
            model: root.swatches
            delegate: Action {
                id: chip
                required property string modelData
                required property int index
                objectName: "lighting-chip-" + colors.targetId + "-" + index
                width: Math.min(42, Math.max(23,(colors.width - 6 * 5 - 30)/5))
                height: 28
                enabled: root.ready && (colors.targetId !== "*" || root.adjustable.length > 0)
                fill: modelData; rounding: Metrics.radiusSmall
                ink: Theme.inkOn(modelData)
                hint: root.t("Apply color {hex}", {hex: modelData})
                onClicked: root.lighting.setColor(modelData, colors.targetId === "*" ? "" : colors.targetId)
                Rectangle {
                    anchors.centerIn: parent
                    visible: colors.selected.toLowerCase() === chip.modelData.toLowerCase()
                    width: 7; height: 7; radius: height / 2; color: chip.ink
                }
            }
        }
    }

    OvernightLightingSetup {
        id: overnightSetup
        width: parent.width
        services: root.services
        connectionError: root.lighting?.error ? root.reason(root.lighting.error) : ""
    }
    Row {
        objectName: "lighting-options-row"
        visible: root.options && root.connected
        spacing: Metrics.space2
        Action { text: root.t("Refresh"); enabled: !root.lighting.busy; fill: root.shade(.08); onClicked: root.lighting.connectLighting() }
        Action { text: root.t("Disconnect"); enabled: !root.lighting.busy; fill: root.shade(.08); onClicked: { root.options = false; root.lighting.disconnectLighting(); } }
    }
    Rectangle {
        id: hero
        // Connecting before the missing application is installed cannot fix this state.
        visible: root.connected || !overnightSetup.available
        width: parent.width; height: root.connected ? 137 : setup.implicitHeight + 34
        color: root.shade(.28); radius: Metrics.radiusLarge
        Column {
            id: setup
            visible: !root.connected
            x: 16; y: 16; width: Math.max(0, parent.width - 32); spacing: Metrics.space2
            PentadText { width: parent.width; text: root.t("Device lighting"); role: "title" }
            PentadText {
                width: parent.width; role: "body"; color: Theme.tokens.textMuted
                text: root.lighting && root.lighting.error ? root.reason(root.lighting.error)
                    : root.t("Connect to your local OpenRGB server to control supported lights.")
            }
            Action {
                objectName: "lighting-connect"; text: root.lighting && root.lighting.busy ? root.t("Connecting…")
                    : root.lighting && root.lighting.error ? root.t("Retry") : root.t("Connect to OpenRGB")
                fill: Theme.tokens.accent; ink: Theme.tokens.onAccent
                enabled: !!root.lighting && root.lighting.writableSession && !root.lighting.busy
                onClicked: root.lighting.connectLighting()
            }
        }
        Column {
            visible: root.connected; x: 14; y: 13; width: Math.max(0,parent.width - 84); spacing: Metrics.space1
            PentadText { width: parent.width; text: root.t("Desktop palette"); role: "caption"; color: Theme.tokens.textMuted }
            PentadText {
                width: parent.width; role: "title"; font.pixelSize: Metrics.textTitle + Metrics.space1
                elide: Text.ElideRight; wrapMode: Text.NoWrap
                text: !root.rows.length ? root.t("No devices") : !root.lighting.eligible.length ? root.t("Read-only")
                    : !root.first ? root.t("Lights off") : root.mixed ? root.t("Custom mix")
                    : root.current === root.accent ? root.t("Desktop accent") : root.current.toUpperCase()
            }
            PentadText {
                width: parent.width; text: root.lighting ? root.t("{count} adjustable", {count: root.lighting.eligible.length}) : ""
                role: "caption"; color: Theme.tokens.textMuted
            }
        }
        Action {
            objectName: "lighting-master"; visible: root.connected
            anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Metrics.space3
            width: 48; height: 48; rounding: height / 2; glyphSize: 23
            enabled: !!root.lighting && root.lighting.canMaster
            fill: Theme.tokens.accent; ink: Theme.tokens.onAccent
            glyph: root.icon("controls/power-settings-new-symbolic")
            hint: root.lighting && root.lighting.saved.length ? root.t("Restore saved lighting") : root.t("Turn off adjustable lights")
            onClicked: root.lighting.master()
        }
        ColorChoices {
            visible: root.connected; x: 14; y: 96; width: parent.width - 28
            targetId: "*"; selected: root.mixed ? "" : root.current
        }
    }
    Rectangle {
        id: syncCard
        visible: root.connected
        width: parent.width; height: root.dimmable.length ? 76 : 44
        radius: Metrics.radiusCard; color: root.shade(.10)
        PentadIcon { x: 13; y: 12; pixelSize: Metrics.menuActionIcon; source: root.icon("screenshot/layers-symbolic"); color: Theme.tokens.textMuted }
        PentadText {
            x: 40; y: 0; width: Math.max(0, parent.width - 100); height: 44
            verticalAlignment: Text.AlignVCenter
            text: root.t("Follow desktop")
            TapHandler { enabled: follow.enabled; onTapped: root.lighting.toggleFollow() }
        }
        PentadToggle {
            id: follow
            objectName: "lighting-follow"; x: parent.width - implicitWidth - 11; y: 2; height: 40
            text: ""; accessibleName: root.t("Follow desktop")
            requestedEnabled: root.ready && (root.lighting.following || root.lighting.lit.length > 0)
            checked: !!root.lighting && root.lighting.following
            onClicked: {
                root.lighting.toggleFollow();
                checked = Qt.binding(() => !!root.lighting && root.lighting.following);
            }
        }
        LevelRow {
            visible: root.dimmable.length > 0; x: 40; y: 40; width: parent.width - 54
            items: root.dimmable; targetId: ""
        }
    }

    RowLayout {
        width: parent.width-8; height: 32; visible: root.connected
        PentadText { leftPadding: Metrics.space1; text: root.t("Devices"); role: "section"; Layout.fillWidth: true }
        PentadText { text: root.t("{count} online", {count: root.rows.length}); role: "caption"; color: Theme.tokens.textMuted }
    }
    PentadText {
        visible: root.connected && (!root.rows.length || root.lighting.overnightOwns || root.lighting.missingSaved>0 || root.lighting.followInterrupted)
        width: parent.width; color: Theme.tokens.textMuted; role: "caption"
        text: !root.connected ? "" : root.lighting.overnightOwns ? root.t("Overnight mode controls lighting. Desktop sync is paused.")
            : root.lighting.missingSaved ? root.t("Reconnect the missing device to restore its saved lighting.")
            : root.lighting.followInterrupted ? root.t("Desktop sync paused after an outside change.")
            : root.t("No controllers reported by OpenRGB.")
    }
    Repeater {
        model: root.rows
        delegate: Rectangle {
            id: deviceRow
            required property var modelData
            readonly property var d: modelData
            readonly property bool open: root.editing === d.id && d.writable && !d.saved
            width: root.width; height: open ? 133 + (d.brightness >= 0 ? 32 : 0) : 48
            radius: Metrics.radiusMedium; color: root.shade(.10)
            PentadIcon {
                x: 13; y: 14; pixelSize: Metrics.statusIcon; color: Theme.tokens.textMuted
                source: root.icon(d.kind === "keyboard" ? "devices/keyboard-symbolic" : d.kind === "mouse" ? "devices/mouse-symbolic"
                    : d.kind === "case" || d.kind === "motherboard" ? "devices/computer-symbolic" : "lighting-symbolic")
            }
            Column {
                x: 42; y: 6; width: Math.max(0, parent.width-120); spacing: 0
                PentadText { width: parent.width; text: d.name; role: "body"; wrapMode: Text.NoWrap; elide: Text.ElideRight }
                PentadText {
                    width: parent.width; color: Theme.tokens.textMuted; role: "caption"; wrapMode: Text.NoWrap; elide: Text.ElideRight
                    text: d.reason ? root.reason(d.reason) : d.saved ? root.t("Saved · lights off") : !d.on ? root.t("Off")
                        : root.lighting.followed.indexOf(d.id) >= 0 ? root.t("Follow desktop") : root.t("Custom")
                }
            }
            Action {
                visible: !d.canRelease
                objectName: "lighting-color-" + d.id; enabled: root.ready && d.writable && !d.saved
                x: parent.width-73; y: 7; width: 32; height: 34; hint: root.t("Change color for {name}", {name:d.name})
                onClicked: root.toggleEditor(d.id)
                Rectangle { anchors.centerIn: parent; width: 19; height: 19; radius: Metrics.radiusSmall; color: d.color || Theme.tokens.textMuted }
            }
            Action {
                visible: !d.canRelease
                objectName: "lighting-power-" + d.id; x: parent.width-37; y: 7; width: 32; height: 34
                enabled: root.ready && d.writable && (d.saved || d.on)
                glyph: root.icon("controls/power-settings-new-symbolic"); ink: Theme.tokens.textMuted
                hint: d.saved ? root.t("Restore {name}", {name:d.name}) : root.t("Turn off {name}", {name:d.name})
                onClicked: root.lighting.powerOne(d)
            }
            Action {
                visible: d.canRelease === true; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                text: root.confirming === d.id ? root.t("Confirm") : root.t("Keep current")
                hint: root.t("Keep the current lighting and forget the stale snapshot")
                enabled: root.ready
                onClicked: {
                    if (root.confirming !== d.id) { root.confirming = d.id; return; }
                    root.confirming = "";
                    root.lighting.send("release", [d]);
                }
            }
            Column {
                visible: deviceRow.open; x: 13; y: 49; width: parent.width - 26; spacing: Metrics.space1
                ColorChoices { width: parent.width; targetId: d.id; selected: d.mixed ? "" : d.color }
                RowLayout {
                    width: parent.width; height: 38
                    PentadTextField {
                        id: customHex; objectName: "lighting-hex-" + d.id; Layout.fillWidth: true; Layout.preferredHeight: 30
                        text: deviceRow.open ? d.color : ""; maximumLength: 7; selectByMouse: true
                        color: Theme.tokens.text; font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textCaption
                        validator: RegularExpressionValidator { regularExpression: /#[a-fA-F0-9]{6}/ }
                        Accessible.name: root.t("Hex color")
                        fill: Theme.tokens.surface
                        onAccepted: if (root.ready && acceptableInput) root.lighting.setColor(text,d.id)
                    }
                    Action { text: root.t("Apply"); enabled: root.ready && customHex.acceptableInput; onClicked: root.lighting.setColor(customHex.text,d.id) }
                }
                LevelRow { visible: d.brightness >= 0; width: parent.width; items: [d]; targetId: d.id }
            }
        }
    }
}
