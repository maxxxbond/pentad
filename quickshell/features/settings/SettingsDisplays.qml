pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/display-layout.mjs" as Layout

// Settings → Displays → Arrangement: the connected displays drawn to scale, which the user drags into
// place, and the options of the selected display. Edits go to the Displays service's draft; Apply
// runs them and asks to keep them before a countdown puts the old layout back.
Item {
    id: root
    required property var services
    readonly property var displays: services.displays || null
    readonly property var draft: displays ? displays.draft : []
    readonly property var current: displays ? displays.selectedOutput : null
    readonly property bool ready: !!displays && displays.state.kind === "ready"
    readonly property bool locked: !ready || services.safeMode || displays.applying || displays.confirming
    readonly property var active: draft.filter(output => output.enabled)
    objectName: "settings-panel-displays"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function percent(scale) {
        return t("{value} %", {
            value: Math.round(scale * 100)
        });
    }
    function rate(value) {
        return t("{value} Hz", {
            value: Number(value).toFixed(Math.abs(value - Math.round(value)) < 0.05 ? 0 : 2)
        });
    }
    function resolutionLabel(item) {
        return t("{width} × {height}", {
            width: item.width,
            height: item.height
        });
    }

    onVisibleChanged: if (visible && displays)
        displays.refresh()

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width

        // ---- the arrangement ----
        Item {
            id: stage
            objectName: "settings-displays-stage"
            readonly property real inset: Metrics.space4
            readonly property var bounds: {
                const list = root.active.map(output => {
                    const size = Layout.layoutSize(output);
                    return {
                        x: output.x,
                        y: output.y,
                        r: output.x + size.width,
                        b: output.y + size.height
                    };
                });
                if (list.length === 0)
                    return {
                        x: 0,
                        y: 0,
                        width: 1,
                        height: 1
                    };
                const x = Math.min(...list.map(item => item.x)), y = Math.min(...list.map(item => item.y));
                return {
                    x: x,
                    y: y,
                    width: Math.max(...list.map(item => item.r)) - x,
                    height: Math.max(...list.map(item => item.b)) - y
                };
            }
            // Room is left around the layout so a display can be dragged to any side of another.
            readonly property real factor: Math.max(0, Math.min((width - 2 * inset) / (bounds.width * 1.6), (height - 2 * inset) / (bounds.height * 1.6)))
            readonly property real originX: (width - bounds.width * factor) / 2 - bounds.x * factor
            readonly property real originY: (height - bounds.height * factor) / 2 - bounds.y * factor
            width: rows.width
            height: 240
            visible: root.ready

            Repeater {
                model: root.active
                delegate: Item {
                    id: tile
                    required property var modelData
                    readonly property var size: Layout.layoutSize(modelData)
                    readonly property bool chosen: !!root.current && root.current.name === modelData.name
                    readonly property real homeX: stage.originX + modelData.x * stage.factor
                    readonly property real homeY: stage.originY + modelData.y * stage.factor
                    objectName: "settings-display-tile-" + modelData.name
                    x: grab.moving ? (grab.snap ? stage.originX + grab.snap.x * stage.factor : grab.rawX) : homeX
                    y: grab.moving ? (grab.snap ? stage.originY + grab.snap.y * stage.factor : grab.rawY) : homeY
                    width: Math.max(Metrics.space6, size.width * stage.factor - 2)
                    height: Math.max(Metrics.space6, size.height * stage.factor - 2)
                    z: grab.moving ? 2 : chosen ? 1 : 0
                    // From the keyboard: Tab reaches a display and chooses it, and an arrow puts it on
                    // that side of the others, where a drag would drop it.
                    function nudge(side) {
                        if (!root.locked)
                            root.displays.moveToSide(modelData.name, side);
                    }
                    // A press does not focus the tile, so focus here always came from the keyboard.
                    activeFocusOnTab: true
                    onActiveFocusChanged: if (activeFocus) root.displays.select(modelData.name)
                    Keys.onLeftPressed: nudge("left")
                    Keys.onRightPressed: nudge("right")
                    Keys.onUpPressed: nudge("up")
                    Keys.onDownPressed: nudge("down")
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.label
                    Accessible.description: root.locked || root.active.length < 2 ? "" : root.t("Arrow keys move this display to that side of the others.")
                    Accessible.focusable: true
                    Accessible.onPressAction: root.displays.select(modelData.name)

                    ContinuousSurface {
                        anchors.fill: parent
                        fill: tile.chosen ? Qt.alpha(Theme.tokens.accent, 0.22) : Theme.tokens.surfaceOverlay
                        edge: tile.chosen || tile.activeFocus ? Theme.tokens.accent : "transparent"
                        edgeWidth: tile.activeFocus ? Metrics.focusRing : 1
                        extent: Metrics.radiusMedium
                    }
                    Column {
                        anchors.centerIn: parent
                        width: parent.width - 2 * Metrics.space2
                        spacing: 0
                        PentadText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: tile.modelData.name
                            textFormat: Text.PlainText
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        PentadText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            visible: tile.height > 3 * Metrics.space5
                            text: root.resolutionLabel(tile.modelData)
                            textFormat: Text.PlainText
                            role: "caption"
                            color: Theme.tokens.textMuted
                            elide: Text.ElideRight
                        }
                    }
                    Rectangle {
                        readonly property var contact: grab.snap
                        objectName: "settings-display-magnet-guide-" + tile.modelData.name
                        visible: grab.moving && !!contact
                        color: Theme.tokens.accent
                        radius: Math.min(width, height) / 2
                        z: 1
                        x: !contact ? 0 : contact.vertical ? (contact.line - contact.x) * stage.factor - 2 : (contact.start - contact.x) * stage.factor
                        y: !contact ? 0 : contact.vertical ? (contact.start - contact.y) * stage.factor : (contact.line - contact.y) * stage.factor - 2
                        width: !contact || contact.vertical ? 2 : Math.max(2, (contact.end - contact.start) * stage.factor - 2)
                        height: !contact || !contact.vertical ? 2 : Math.max(2, (contact.end - contact.start) * stage.factor - 2)
                    }
                    MouseArea {
                        id: grab
                        objectName: "settings-display-grab-" + tile.modelData.name
                        anchors.fill: parent
                        enabled: !root.locked
                        preventStealing: pressed && root.active.length > 1
                        property bool armed: false
                        property bool moving: false
                        property point start: Qt.point(0, 0)
                        property real rawX: 0
                        property real rawY: 0
                        property var snap: null
                        readonly property bool canMove: enabled && root.active.length > 1 && stage.factor > 0
                        cursorShape: !canMove ? Qt.ArrowCursor : pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        function reset() {
                            armed = false;
                            moving = false;
                            snap = null;
                        }
                        function track(mouse) {
                            if (!armed || !canMove) return;
                            const pointer = mapToItem(stage, mouse.x, mouse.y);
                            const dx = pointer.x - start.x, dy = pointer.y - start.y;
                            if (!moving && Math.max(Math.abs(dx), Math.abs(dy)) < 4) return;
                            rawX = tile.homeX + dx;
                            rawY = tile.homeY + dy;
                            snap = Layout.magnetSpot(root.active, tile.modelData.name,
                                (rawX - stage.originX) / stage.factor, (rawY - stage.originY) / stage.factor,
                                9 / stage.factor, snap);
                            moving = true;
                        }
                        onPressed: function(mouse) {
                            reset();
                            start = mapToItem(stage, mouse.x, mouse.y);
                            armed = canMove;
                            root.displays.select(tile.modelData.name);
                        }
                        onPositionChanged: function(mouse) { track(mouse); }
                        onCanceled: reset()
                        onCanMoveChanged: if (!canMove) reset()
                        onReleased: function(mouse) {
                            if (!moving || !armed || !canMove) { reset(); return; }
                            track(mouse);
                            const x = snap ? snap.x : (rawX - stage.originX) / stage.factor;
                            const y = snap ? snap.y : (rawY - stage.originY) / stage.factor;
                            reset();
                            root.displays.move(tile.modelData.name, x, y);
                        }
                        Connections {
                            target: stage
                            function onFactorChanged() { grab.reset(); }
                            function onOriginXChanged() { grab.reset(); }
                            function onOriginYChanged() { grab.reset(); }
                        }
                    }
                }
            }
        }

        SettingsRow {
            visible: !root.ready
            width: rows.width
            label: !root.displays || root.displays.state.kind === "loading" ? root.t("Loading…") : root.t("Displays unavailable")
            helpText: root.displays && root.displays.state.reason === "missing" ? root.t("hyprctl was not found.") : ""
        }

        // ---- the selected display ----
        SettingsRow {
            visible: root.ready && root.draft.length > 1
            width: rows.width
            label: root.t("Display")
            PentadComboBox {
                id: pick
                objectName: "settings-displays-pick"
                width: pick.parent ? pick.parent.width : 240
                implicitHeight: Metrics.controlSmall
                fitContent: true
                fill: Theme.tokens.surfaceOverlay
                model: root.draft.map(output => output.enabled ? output.label + " (" + output.name + ")" : root.t("{name} (off)", {
                        name: output.label + " · " + output.name
                    }))
                currentIndex: Math.max(0, root.draft.findIndex(output => root.current && output.name === root.current.name))
                accessibleName: root.t("Display")
                onActivated: index => root.displays.select(root.draft[index].name)
            }
        }
        SettingsRow {
            visible: root.ready && root.draft.length > 1 && !!root.current
            width: rows.width
            label: root.t("Use this display")
            helpText: root.current && root.current.enabled && root.active.length < 2 ? root.t("The only display in use stays on.") : ""
            PentadToggle {
                objectName: "settings-displays-enabled"
                implicitHeight: Metrics.controlSmall
                accessibleName: root.t("Use this display")
                checked: !!root.current && root.current.enabled
                requestedEnabled: !root.locked && !(root.current && root.current.enabled && root.active.length < 2)
                onToggled: {
                    root.displays.change(root.current.name, {
                        enabled: checked
                    });
                    checked = Qt.binding(() => !!root.current && root.current.enabled);
                }
            }
        }
        SettingsRow {
            id: resolutionRow
            readonly property var choices: root.current ? Layout.resolutions(root.current) : []
            visible: root.ready && !!root.current && root.current.enabled
            width: rows.width
            label: root.t("Resolution")
            PentadComboBox {
                id: resolutionBox
                objectName: "settings-displays-resolution"
                width: resolutionBox.parent ? resolutionBox.parent.width : 240
                implicitHeight: Metrics.controlSmall
                fitContent: true
                fill: Theme.tokens.surfaceOverlay
                model: resolutionRow.choices.map(item => root.resolutionLabel(item))
                currentIndex: Math.max(0, resolutionRow.choices.findIndex(item => root.current && item.width === root.current.width && item.height === root.current.height))
                accessibleName: root.t("Resolution")
                enabled: !root.locked
                onActivated: function (index) {
                    const size = resolutionRow.choices[index];
                    const rates = Layout.refreshRates(root.current, size.width, size.height);
                    root.displays.change(root.current.name, {
                        width: size.width,
                        height: size.height,
                        refresh: rates[0],
                        scale: Layout.suggestedScale(size.width, size.height)
                    });
                    resolutionBox.currentIndex = Qt.binding(() => Math.max(0, resolutionRow.choices.findIndex(item => root.current && item.width === root.current.width && item.height === root.current.height)));
                }
            }
        }
        SettingsRow {
            id: rateRow
            readonly property var choices: root.current ? Layout.refreshRates(root.current, root.current.width, root.current.height) : []
            visible: root.ready && !!root.current && root.current.enabled
            width: rows.width
            label: root.t("Refresh rate")
            PentadComboBox {
                id: rateBox
                objectName: "settings-displays-refresh"
                width: rateBox.parent ? rateBox.parent.width : 240
                implicitHeight: Metrics.controlSmall
                fitContent: true
                fill: Theme.tokens.surfaceOverlay
                model: rateRow.choices.map(value => root.rate(value))
                currentIndex: Math.max(0, rateRow.choices.findIndex(value => root.current && Math.abs(value - root.current.refresh) < 0.05))
                accessibleName: root.t("Refresh rate")
                enabled: !root.locked && rateRow.choices.length > 1
                onActivated: function (index) {
                    root.displays.change(root.current.name, {
                        refresh: rateRow.choices[index]
                    });
                    rateBox.currentIndex = Qt.binding(() => Math.max(0, rateRow.choices.findIndex(value => root.current && Math.abs(value - root.current.refresh) < 0.05)));
                }
            }
        }
        SettingsRow {
            id: scaleRow
            readonly property var choices: root.current ? Layout.scales(root.current.width, root.current.height) : []
            readonly property var looks: root.current ? Layout.layoutSize(root.current) : null
            visible: root.ready && !!root.current && root.current.enabled
            width: rows.width
            label: root.t("Scale")
            helpText: looks ? root.t("Looks like {width} × {height}", {
                width: looks.width,
                height: looks.height
            }) : ""
            PentadComboBox {
                id: scaleBox
                objectName: "settings-displays-scale"
                width: scaleBox.parent ? scaleBox.parent.width : 240
                implicitHeight: Metrics.controlSmall
                fitContent: true
                fill: Theme.tokens.surfaceOverlay
                model: scaleRow.choices.map(value => root.percent(value))
                currentIndex: Math.max(0, scaleRow.choices.findIndex(value => root.current && Math.abs(value - root.current.scale) < 0.005))
                accessibleName: root.t("Scale")
                enabled: !root.locked
                onActivated: function (index) {
                    root.displays.change(root.current.name, {
                        scale: scaleRow.choices[index]
                    });
                    scaleBox.currentIndex = Qt.binding(() => Math.max(0, scaleRow.choices.findIndex(value => root.current && Math.abs(value - root.current.scale) < 0.005)));
                }
            }
        }
        SettingsRow {
            id: rotationRow
            readonly property var choices: [root.t("Normal"), root.t("90°"), root.t("180°"), root.t("270°")]
            visible: root.ready && !!root.current && root.current.enabled
            width: rows.width
            label: root.t("Rotation")
            PentadComboBox {
                id: rotationBox
                objectName: "settings-displays-rotation"
                width: rotationBox.parent ? rotationBox.parent.width : 240
                implicitHeight: Metrics.controlSmall
                fitContent: true
                fill: Theme.tokens.surfaceOverlay
                model: rotationRow.choices
                currentIndex: root.current ? root.current.transform : 0
                accessibleName: root.t("Rotation")
                enabled: !root.locked
                onActivated: function (index) {
                    root.displays.change(root.current.name, {
                        transform: index
                    });
                    rotationBox.currentIndex = Qt.binding(() => root.current ? root.current.transform : 0);
                }
            }
        }
        SettingsRow {
            id: vrrRow
            readonly property var choices: [root.t("Off"), root.t("On"), root.t("Fullscreen only")]
            visible: root.ready && !!root.current && root.current.enabled
            width: rows.width
            label: root.t("Adaptive sync")
            helpText: root.t("Variable refresh rate (FreeSync, G-Sync) for displays that support it.")
            PentadComboBox {
                id: vrrBox
                objectName: "settings-displays-vrr"
                width: vrrBox.parent ? vrrBox.parent.width : 240
                implicitHeight: Metrics.controlSmall
                fitContent: true
                fill: Theme.tokens.surfaceOverlay
                model: vrrRow.choices
                currentIndex: root.current ? root.current.vrr : 0
                accessibleName: root.t("Adaptive sync")
                enabled: !root.locked
                onActivated: function (index) {
                    root.displays.change(root.current.name, {
                        vrr: index
                    });
                    vrrBox.currentIndex = Qt.binding(() => root.current ? root.current.vrr : 0);
                }
            }
        }

        // ---- apply, keep or go back ----
        SettingsRow {
            id: actionRow
            readonly property bool confirming: !!root.displays && root.displays.confirming && !root.displays.applying
            readonly property string problem: root.displays ? root.displays.problem : ""
            readonly property bool dirty: !!root.displays && root.displays.changed
            visible: root.ready && (dirty || confirming || (!!root.displays && root.displays.lastError !== ""))
            width: rows.width
            label: confirming ? root.t("Keep these display settings?") : problem === "overlap" ? root.t("Two displays overlap") : root.displays && root.displays.lastError !== "" && !dirty ? root.t("The change did not apply.") : root.t("Unsaved changes")
            helpText: confirming ? root.t("If the picture is wrong, wait and the previous layout comes back by itself.") : problem === "overlap" ? root.t("Drag one display to an edge of the other.") : root.displays && root.displays.lastError !== "" && !dirty ? root.t("Hyprland refused it, so the previous layout was put back.") : root.services.safeMode ? root.t("Safe mode does not change displays.") : ""
            error: !confirming && (problem !== "" || (!!root.displays && root.displays.lastError !== "" && !dirty))
            Row {
                spacing: Metrics.space2
                PentadButton {
                    objectName: "settings-displays-secondary"
                    visible: actionRow.confirming || actionRow.dirty
                    controlHeight: Metrics.controlSmall
                    variant: "quiet"
                    text: actionRow.confirming ? root.t("Revert in {seconds} s", {
                        seconds: root.displays.remaining
                    }) : root.t("Reset")
                    onClicked: actionRow.confirming ? root.displays.revert() : root.displays.discard()
                }
                PentadButton {
                    objectName: "settings-displays-primary"
                    visible: actionRow.confirming || actionRow.dirty
                    controlHeight: Metrics.controlSmall
                    variant: "primary"
                    pending: !!root.displays && root.displays.applying
                    requestedEnabled: actionRow.confirming || (actionRow.problem === "" && !root.services.safeMode)
                    text: actionRow.confirming ? root.t("Keep") : root.t("Apply")
                    onClicked: actionRow.confirming ? root.displays.keep() : root.displays.apply()
                }
            }
        }
    }
}
