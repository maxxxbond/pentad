pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.components
import qs.theme
import "../../logic/layout-edit.mjs" as Edit
import "../../logic/layout-presets.mjs" as Presets
import "../../logic/pentads.mjs" as Pentads

// Edit layout, live: the bar under the editor is the drop target. Carry a widget from the tray and
// every section that takes it opens its free places; over a place the bar parts and shows the
// widget there. The bar's own widgets can be pressed and carried too. The two menus stand at the sides as lists, the tray lies at the bottom as one row.
// Every change is saved to the layout document at once, and Undo walks back through them.
FocusScope {
    id: root
    required property var services
    // The height of the live bar at the top.
    property real barHeight: stored && stored.barHeight ? stored.barHeight : 40
    // Returns the live bar's sections in this view's coordinates (see BarFace.layoutProbe), or null
    // when there is no bar to read; the sections then split the strip evenly.
    property var barProbe: null
    // Asks the live bar to open room for the carried widget: called with { slot: { instanceId: width } }
    // ('' for the end of a slot), and with null once nothing is carried.
    property var barGaps: null
    // Whether the editor is on screen. Off screen it builds no widget previews.
    property bool active: true
    signal done

    // { left, center, right }, each { x, width, entries: [{ instanceId, x, width }], gaps: [{ slot, before, x, width }] }.
    property var bar: root.evenBar()
    property string barKey: ""
    function evenBar() {
        const third = root.width / 3;
        return {
            left: {
                x: 0,
                width: third,
                entries: []
            },
            center: {
                x: third,
                width: third,
                entries: []
            },
            right: {
                x: 2 * third,
                width: third,
                entries: []
            }
        };
    }
    function readBar() {
        const found = (typeof barProbe === "function" ? barProbe() : null) || evenBar();
        const key = JSON.stringify(found);
        if (key === barKey)
            return;
        barKey = key;
        bar = found;
    }
    // The bar settles a moment after each change, and its widgets change width with their data;
    // while a widget is carried the bar parts under it, so it is read every frame or two.
    Timer {
        interval: root.held ? 32 : Motion.stateDuration
        repeat: true
        running: root.visible
        triggeredOnStart: true
        onTriggered: root.readBar()
    }
    // The tray widget the pointer rests on: { entry, x } with x at its middle, in this view.
    property var described: null

    readonly property var stored: services.config.documents.layout
    // What the editor shows: the stored layout, or the change that is being saved.
    property var layout: stored
    onStoredChanged: if (!pendingId)
        layout = stored
    property string pendingId: ""
    property var queued: null
    property var history: []
    readonly property bool readOnly: services.preview === true || services.safeMode === true
    readonly property var catalog: services.plugins && services.plugins.catalog ? services.plugins.catalog : ({})
    readonly property var model: Edit.sections(layout.widgets, catalog)
    readonly property var tray: Edit.trayEntries(layout.widgets, catalog)

    // The name of a new preset is being typed.
    property bool naming: false
    // The pressed widget: { instanceId, zone }.
    property var selected: null
    readonly property var selectedEntry: {
        if (!selected)
            return null;
        const list = model[selected.zone] || [];
        for (let i = 0; i < list.length; i++)
            if (list[i].instanceId === selected.instanceId)
                return list[i];
        return null;
    }
    // The dragged widget: { moduleId, instanceId, zone, name, icon }; instanceId and zone are '' from the tray.
    property var held: null
    property point heldPoint: Qt.point(0, 0)
    property string hoverZone: ""
    property int hoverIndex: -1
    readonly property bool overTray: !!held && trayCard.contains(trayCard.mapFromItem(root, heldPoint))
    readonly property var verdict: held && hoverZone ? Edit.dropVerdict(layout.widgets, catalog, held.moduleId, hoverZone) : ({
            ok: false,
            reason: ""
        })

    // Where the carried widget may land in each section (see Edit.dropPlaces); null at rest.
    readonly property var places: {
        if (!held)
            return null;
        const result = {};
        for (let i = 0; i < Pentads.zoneIds.length; i++)
            result[Pentads.zoneIds[i]] = Edit.dropPlaces(layout.widgets, catalog, held.moduleId, Pentads.zoneIds[i]);
        return result;
    }
    // A free place on the bar is a small disc; the pointed one grows to the widget's own capsule.
    readonly property int placeSize: Metrics.space5
    // The room the pointed place on the bar opens: the carried widget's own width there, measured
    // on a preview nobody sees.
    readonly property string measureZone: held && ["left", "center", "right"].indexOf(hoverZone) >= 0 && verdict.ok ? hoverZone : ""
    readonly property real ghostWidth: Math.max(placeSize, Math.ceil(ghostMeter.item ? (ghostMeter.item as WidgetPreview).implicitWidth : 0) + Metrics.space3)
    Loader {
        id: ghostMeter
        visible: false
        active: root.active && root.measureZone !== ""
        sourceComponent: WidgetPreview {
            services: root.services
            moduleId: root.held ? root.held.moduleId : ""
            instanceId: root.held ? root.lendFor(root.held) : ""
            settings: root.held ? root.settingsOf(root.lendFor(root.held), root.held.moduleId) : ({})
            zone: root.measureZone
            slot: root.places && root.places[root.measureZone] ? root.places[root.measureZone].slot : ""
            size: Edit.dropSize(root.measureZone)
            name: root.held ? root.tr(root.held.name) : ""
            iconSource: root.held ? root.iconUrl(root.held.icon) : ""
        }
    }
    readonly property var gapRequest: {
        if (!places)
            return null;
        const slots = {};
        const zones = ["left", "center", "right"];
        for (let i = 0; i < zones.length; i++) {
            const found = places[zones[i]];
            if (!found.ok)
                continue;
            for (let j = 0; j < found.places.length; j++) {
                const place = found.places[j];
                if (place.own)
                    continue;
                if (!slots[found.slot])
                    slots[found.slot] = {};
                slots[found.slot][place.before] = hoverZone === zones[i] && hoverIndex === place.index ? ghostWidth : placeSize;
            }
        }
        return slots;
    }
    onGapRequestChanged: if (typeof barGaps === "function")
        barGaps(gapRequest)

    readonly property int inset: Metrics.space4
    // The menus open as wide as the real ones (shell/SurfaceHost.qml panelWidth), each card with
    // the left menu's corner, and a free place is one row tall until a widget is pointed at it.
    readonly property int panelWidth: Math.min(390, Math.floor((width - 4 * inset) / 3))
    readonly property real panelCardRadius: Metrics.radiusCard + Metrics.space2
    readonly property int placeRow: 48
    // A tray preview: room for a bar widget at its size, or the top of a menu widget scaled down.
    readonly property int tileWidth: 168
    readonly property int tileHeight: 112

    // The placed instance a preview of this widget borrows: the carried one, else the first one in
    // the layout, else none (the preview makes its own).
    function lendFor(item) {
        if (item.instanceId)
            return item.instanceId;
        const widgets = layout && Array.isArray(layout.widgets) ? layout.widgets : [];
        for (let i = 0; i < widgets.length; i++)
            if (widgets[i] && widgets[i].moduleId === item.moduleId && widgets[i].enabled === true)
                return widgets[i].instanceId;
        return "";
    }
    // A widget's settings for its preview: the placed instance's, else its manifest's defaults.
    function settingsOf(instanceId, moduleId) {
        const widgets = layout && Array.isArray(layout.widgets) ? layout.widgets : [];
        for (let i = 0; i < widgets.length; i++)
            if (widgets[i] && widgets[i].instanceId === instanceId && instanceId !== "")
                return widgets[i].settings || {};
        const entry = catalog[moduleId];
        return entry && entry.manifest && entry.manifest.defaults ? entry.manifest.defaults : {};
    }

    function tr(source, args) {
        return typeof services.text === "function" ? services.text(source, args) : source;
    }
    function iconUrl(path) {
        return Qt.resolvedUrl("../../assets/icons/" + path);
    }
    function zoneLabel(zone) {
        const found = Pentads.zoneOf(zone);
        return found ? tr(found.label) : "";
    }
    function sizeLabel(size) {
        return tr(size.charAt(0).toUpperCase() + size.slice(1));
    }
    // A section's name while a widget is carried: where it may land keeps its name, where it may
    // not says why.
    function zoneNote(zone) {
        if (!held)
            return zoneLabel(zone);
        const found = places[zone];
        if (found.ok)
            return zoneLabel(zone);
        return found.reason === "full" ? tr("{section} is full", {
            section: zoneLabel(zone)
        }) : tr("Does not fit in {section}", {
            section: zoneLabel(zone)
        });
    }
    function accepts(zone) {
        return !!places && places[zone].ok;
    }

    function commit(document) {
        layout = document;
        if (pendingId)
            queued = document;
        else
            save(document);
    }
    function save(document) {
        const id = services.config.save("layout", document);
        pendingId = typeof id === "string" ? id : "";
    }
    function apply(widgets) {
        if (readOnly || widgets === layout.widgets)
            return false;
        history = history.concat([layout.widgets]);
        commit(Object.assign({}, layout, {
            widgets: widgets
        }));
        return true;
    }
    // Saves a change to the document that moves no widget (a preset kept or deleted).
    function store(document) {
        if (!readOnly && document !== layout)
            commit(document);
    }
    function undo() {
        if (!history.length || readOnly)
            return;
        const previous = history[history.length - 1];
        history = history.slice(0, -1);
        selected = null;
        commit(Object.assign({}, layout, {
            widgets: previous
        }));
    }
    Connections {
        target: root.services.config
        function onCommandFinished(requestId, result) {
            if (requestId !== root.pendingId)
                return;
            root.pendingId = "";
            if (root.queued) {
                const next = root.queued;
                root.queued = null;
                root.save(next);
            } else if (!result.ok) {
                root.layout = root.stored;
                root.history = [];
            }
        }
    }

    function choose(instanceId, zone) {
        selected = {
            instanceId: instanceId,
            zone: zone
        };
        forceActiveFocus();
    }
    // Dragging.
    function grab(item) {
        held = item;
        selected = null;
        described = null;
    }
    function track(scenePoint) {
        heldPoint = root.mapFromItem(null, scenePoint.x, scenePoint.y);
        let zone = "";
        let index = -1;
        const zones = [leftZone, centerZone, rightZone, leftMenu, rightMenu];
        for (let i = 0; i < zones.length; i++) {
            const local = zones[i].mapFromItem(root, heldPoint);
            if (zones[i].contains(local)) {
                zone = zones[i].zone;
                index = zones[i].indexAt(local);
                break;
            }
        }
        hoverZone = zone;
        hoverIndex = index;
    }
    function release() {
        const item = held;
        const zone = hoverZone;
        const index = hoverIndex;
        const remove = overTray;
        held = null;
        hoverZone = "";
        hoverIndex = -1;
        if (!item)
            return;
        if (zone) {
            if (!Edit.dropVerdict(layout.widgets, catalog, item.moduleId, zone).ok)
                return;
            const moved = item.instanceId ? Edit.move(layout.widgets, catalog, item.instanceId, item.zone, zone, index) : Edit.place(layout.widgets, catalog, item.moduleId, zone, index);
            apply(Edit.settle(moved, catalog, item.moduleId, zone));
            const entry = Edit.sectionEntries(layout.widgets, catalog, zone).find(function (found) {
                return found.moduleId === item.moduleId;
            });
            if (entry)
                selected = {
                    instanceId: entry.instanceId,
                    zone: zone
                };
        } else if (remove && item.instanceId) {
            apply(Edit.remove(layout.widgets, catalog, item.instanceId, item.zone));
        }
    }
    // Keyboard: arrows reorder the pressed widget, Ctrl with an arrow carries it to the next section that takes it.
    function nudge(step, across) {
        const entry = selectedEntry;
        if (!entry)
            return;
        const zone = selected.zone;
        if (!across) {
            const list = model[zone];
            apply(Edit.move(layout.widgets, catalog, entry.instanceId, zone, zone, list.indexOf(entry) + step));
            return;
        }
        const order = Pentads.zoneIds;
        for (let i = order.indexOf(zone) + step; i >= 0 && i < order.length; i += step) {
            if (!Edit.dropVerdict(layout.widgets, catalog, entry.moduleId, order[i]).ok)
                continue;
            const moved = Edit.move(layout.widgets, catalog, entry.instanceId, zone, order[i], step > 0 ? 0 : 99);
            if (apply(Edit.settle(moved, catalog, entry.moduleId, order[i]))) {
                const landed = Edit.sectionEntries(layout.widgets, catalog, order[i]).find(function (found) {
                    return found.moduleId === entry.moduleId;
                });
                selected = landed ? {
                    instanceId: landed.instanceId,
                    zone: order[i]
                } : null;
            }
            return;
        }
    }
    Keys.onPressed: function (event) {
        const across = (event.modifiers & Qt.ControlModifier) !== 0;
        if (event.key === Qt.Key_Escape) {
            if (selected)
                selected = null;
            else
                root.done();
        } else if (event.key === Qt.Key_Z && across) {
            root.undo();
        } else if (selectedEntry && (event.key === Qt.Key_Left || event.key === Qt.Key_Up)) {
            root.nudge(-1, across);
        } else if (selectedEntry && (event.key === Qt.Key_Right || event.key === Qt.Key_Down)) {
            root.nudge(1, across);
        } else if (selectedEntry && (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace)) {
            root.apply(Edit.remove(layout.widgets, catalog, selectedEntry.instanceId, selected.zone));
            selected = null;
        } else {
            return;
        }
        event.accepted = true;
    }

    // The scrim starts under the bar, so the bar stays the live preview of every change.
    Rectangle {
        y: root.barHeight
        width: parent.width
        height: Math.max(0, parent.height - y)
        color: Theme.tokens.scrim
        TapHandler {
            onTapped: {
                root.selected = null;
                root.forceActiveFocus();
            }
        }
    }

    // Carries a widget: a press that moves past the drag distance picks it up, follows the pointer
    // and drops it on release; a press that stays put is a tap. It sits above the widget's own view
    // and takes the press, so nothing under it reacts while the layout is being edited.
    component Carry: MouseArea {
        id: carry
        // What root.grab() receives once the press turns into a drag.
        property var carried: null
        property point origin: Qt.point(0, 0)
        property bool dragging: false
        signal tapped
        hoverEnabled: true
        preventStealing: true
        cursorShape: dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        function finish() {
            if (!dragging)
                return false;
            dragging = false;
            root.release();
            return true;
        }
        onPressed: function (mouse) {
            origin = Qt.point(mouse.x, mouse.y);
            dragging = false;
        }
        onPositionChanged: function (mouse) {
            if (!pressed)
                return;
            if (!dragging && !root.readOnly && carried && Math.hypot(mouse.x - origin.x, mouse.y - origin.y) >= Application.styleHints.startDragDistance) {
                dragging = true;
                root.grab(carried);
            }
            if (dragging)
                root.track(carry.mapToItem(null, mouse.x, mouse.y));
        }
        onReleased: if (!finish())
            tapped()
        onCanceled: finish()
        Component.onDestruction: finish()
    }

    // One widget in a menu, drawn as it is: its own view on the menu's card. Pressing selects it,
    // dragging carries it. While it is carried it folds away, and the menu shows the free place.
    component PanelEntry: Item {
        id: entry
        objectName: "layout-edit-entry-" + modelData.instanceId
        required property var modelData
        required property int index
        required property string zone
        // Room held above it for the carried widget (the free place, or the widget itself).
        property real lead: 0
        readonly property bool current: !!root.selected && root.selected.instanceId === modelData.instanceId && root.selected.zone === zone
        readonly property bool lifted: !!root.held && root.held.instanceId === modelData.instanceId && root.held.zone === zone
        readonly property real cardHeight: preview.implicitHeight + 2 * Metrics.space3
        height: lifted ? 0 : lead + cardHeight
        opacity: lifted ? 0 : 1
        activeFocusOnTab: !lifted
        Accessible.role: Accessible.Button
        Accessible.name: root.tr("{name} in {section}", {
            name: root.tr(modelData.name),
            section: root.zoneLabel(zone)
        })
        Accessible.onPressAction: root.choose(modelData.instanceId, zone)
        Keys.onPressed: function (event) {
            if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space)
                return;
            root.choose(entry.modelData.instanceId, entry.zone);
            event.accepted = true;
        }
        Behavior on lead {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation {
                duration: Motion.short
                easing.type: Motion.easeStandard
            }
        }
        PentadCard {
            id: plate
            y: entry.lead
            width: parent.width
            height: entry.cardHeight
            extent: root.panelCardRadius
            fill: Theme.tokens.surfaceRaised
            WidgetPreview {
                id: preview
                objectName: "layout-edit-preview-" + entry.modelData.instanceId
                x: Metrics.space3
                y: Metrics.space3
                width: parent.width - 2 * Metrics.space3
                services: root.services
                moduleId: entry.modelData.moduleId
                instanceId: entry.modelData.instanceId
                settings: root.settingsOf(entry.modelData.instanceId, entry.modelData.moduleId)
                zone: entry.zone
                slot: entry.modelData.slot
                size: entry.modelData.size
                name: root.tr(entry.modelData.name)
                iconSource: root.iconUrl(entry.modelData.icon)
            }
            Rectangle {
                anchors.fill: parent
                radius: root.panelCardRadius
                color: carry.pressed && !carry.dragging ? Theme.tokens.layerPressed : carry.containsMouse && !root.held ? Theme.tokens.layerHover : "transparent"
            }
        }
        Rectangle {
            anchors.fill: plate
            anchors.margins: -Metrics.focusRing
            radius: root.panelCardRadius + Metrics.focusRing
            color: "transparent"
            border.width: Metrics.focusRing
            border.color: Theme.tokens.accent
            visible: entry.current || entry.activeFocus
        }
        Carry {
            id: carry
            anchors.fill: plate
            carried: ({
                    moduleId: entry.modelData.moduleId,
                    instanceId: entry.modelData.instanceId,
                    zone: entry.zone,
                    name: entry.modelData.name,
                    icon: entry.modelData.icon
                })
            onTapped: root.choose(entry.modelData.instanceId, entry.zone)
        }
    }

    // The name of a group inside the tray.
    component SectionLabel: PentadText {
        role: "caption"
        color: Theme.tokens.textFaint
        font.weight: Font.Medium
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 0.6
        wrapMode: Text.NoWrap
    }
    // A preset: a small picture of the bar and the two menus with as many marks as the preset
    // puts there, and its name. Without a shape it is the card that saves the current layout.
    component PresetCard: Item {
        id: preset
        property string label: ""
        property bool chosen: false
        property var shape: null
        signal picked
        function marks(zone) {
            return shape ? Math.min(zone === "left" || zone === "right" ? 3 : 4, shape[zone] || 0) : 0;
        }
        height: picture.height + Metrics.space2 + presetName.implicitHeight
        activeFocusOnTab: true
        Accessible.role: shape ? Accessible.RadioButton : Accessible.Button
        Accessible.name: label
        Accessible.checked: chosen
        Accessible.onPressAction: preset.picked()
        Keys.onPressed: function (event) {
            if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space)
                return;
            preset.picked();
            event.accepted = true;
        }
        Rectangle {
            id: picture
            width: parent.width
            height: 72
            radius: Metrics.radiusCard
            color: preset.shape ? Theme.tokens.surfaceRaised : Theme.tokens.layerWell
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: presetPress.pressed ? Theme.tokens.layerPressed : presetHover.hovered ? Theme.tokens.layerHover : "transparent"
            }
            PentadIcon {
                visible: !preset.shape
                anchors.centerIn: parent
                source: root.iconUrl("material/controls/add-symbolic.svg")
                pixelSize: Metrics.statusIcon
                color: Theme.tokens.textMuted
            }
            // The bar: marks at the left, the island, marks at the right.
            Rectangle {
                id: miniBar
                visible: !!preset.shape
                x: Metrics.space2
                y: Metrics.space2
                width: parent.width - 2 * x
                height: Metrics.space3
                radius: height / 2
                color: Theme.tokens.surface
                Row {
                    x: Metrics.space1
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space1 - 1
                    Repeater {
                        model: preset.marks("left")
                        delegate: Rectangle {
                            width: Metrics.space2
                            height: Metrics.space1
                            radius: height / 2
                            color: preset.chosen ? Theme.tokens.accent : Theme.tokens.textFaint
                        }
                    }
                }
                Rectangle {
                    visible: preset.marks("center") > 0
                    anchors.centerIn: parent
                    width: Metrics.space4
                    height: Metrics.space1 + 2
                    radius: height / 2
                    color: Theme.tokens.textFaint
                }
                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: Metrics.space1
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space1 - 1
                    Repeater {
                        model: preset.marks("right")
                        delegate: Rectangle {
                            width: Metrics.space2
                            height: Metrics.space1
                            radius: height / 2
                            color: preset.chosen ? Theme.tokens.accent : Theme.tokens.textFaint
                        }
                    }
                }
            }
            // The two menus: a row for each widget.
            Column {
                visible: !!preset.shape
                x: Metrics.space2
                anchors.top: miniBar.bottom
                anchors.topMargin: Metrics.space1 + 2
                width: Math.round(parent.width * 0.3)
                spacing: Metrics.space1 - 1
                Repeater {
                    model: preset.marks("left-menu")
                    delegate: Rectangle {
                        width: parent.width
                        height: Metrics.space2
                        radius: Metrics.space1 - 1
                        color: Theme.tokens.layerWell
                    }
                }
            }
            Column {
                visible: !!preset.shape
                anchors.right: parent.right
                anchors.rightMargin: Metrics.space2
                anchors.top: miniBar.bottom
                anchors.topMargin: Metrics.space1 + 2
                width: Math.round(parent.width * 0.3)
                spacing: Metrics.space1 - 1
                Repeater {
                    model: preset.marks("right-menu")
                    delegate: Rectangle {
                        width: parent.width
                        height: Metrics.space2
                        radius: Metrics.space1 - 1
                        color: Theme.tokens.layerWell
                    }
                }
            }
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: "transparent"
                border.width: Metrics.focusRing
                border.color: Theme.tokens.accent
                visible: preset.chosen || preset.activeFocus
            }
        }
        PentadText {
            id: presetName
            anchors.top: picture.bottom
            anchors.topMargin: Metrics.space2
            width: parent.width
            text: preset.label
            role: "caption"
            color: preset.chosen ? Theme.tokens.text : Theme.tokens.textMuted
            font.weight: preset.chosen ? Font.Medium : Font.Normal
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
        HoverHandler {
            id: presetHover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler {
            id: presetPress
            onTapped: preset.picked()
        }
    }
    // A free place: a plus on a soft disc.
    component PlaceMark: Rectangle {
        property bool pointed: false
        width: root.placeSize
        height: root.placeSize
        radius: height / 2
        color: pointed ? Theme.tokens.accent : Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.accent, Metrics.stateSelected))
        Behavior on opacity {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation {
                duration: Motion.short
            }
        }
        PentadIcon {
            anchors.centerIn: parent
            source: root.iconUrl("material/controls/add-symbolic.svg")
            pixelSize: Metrics.panelIcon
            color: parent.pointed ? Theme.tokens.onAccent : Theme.tokens.accent
        }
    }
    // The carried widget where it would land on the bar: the widget itself, as the bar will draw
    // it, on a faint accent capsule.
    component Ghost: Rectangle {
        id: ghost
        required property string zone
        radius: height / 2
        color: Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.accent, Metrics.stateSelected))
        clip: true
        Behavior on opacity {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation {
                duration: Motion.short
            }
        }
        Loader {
            anchors.centerIn: parent
            active: !!root.held && ghost.opacity > 0
            sourceComponent: WidgetPreview {
                height: root.barHeight
                services: root.services
                moduleId: root.held ? root.held.moduleId : ""
                instanceId: root.held ? root.lendFor(root.held) : ""
                settings: root.held ? root.settingsOf(root.lendFor(root.held), root.held.moduleId) : ({})
                zone: ghost.zone
                slot: root.places && root.places[ghost.zone] ? root.places[ghost.zone].slot : ""
                size: Edit.dropSize(ghost.zone)
                name: root.held ? root.tr(root.held.name) : ""
                iconSource: root.held ? root.iconUrl(root.held.icon) : ""
            }
        }
    }

    // A bar section, drawn over the live bar: the free places while a widget is carried and a
    // pressable cover on each of its own widgets. It reaches a
    // little below the bar, so the thin strip is an easy target.
    component LiveZone: Item {
        id: live
        required property string zone
        readonly property var frame: root.bar[zone]
        readonly property var entries: root.model[zone] || []
        readonly property var found: root.places ? root.places[zone] : null
        readonly property bool accepting: !!found && found.ok
        readonly property bool target: root.hoverZone === zone && accepting
        readonly property bool refuses: !!root.held && !accepting
        // No place of this section shows on the bar (its wing is folded away): one stands in at its inner end.
        readonly property bool blind: {
            if (!accepting)
                return false;
            for (let i = 0; i < found.places.length; i++)
                if (placeRect(found.places[i]))
                    return false;
            return true;
        }
        x: frame.x
        width: frame.width
        height: root.barHeight + Metrics.space6
        function rectOf(instanceId) {
            const rect = frame.entries.find(function (item) {
                return item.instanceId === instanceId;
            });
            return rect ? {
                x: rect.x - frame.x,
                width: rect.width
            } : null;
        }
        // Where a place stands on the bar: the room the bar opened for it, or the widget's own spot.
        function placeRect(place) {
            if (place.own)
                return rectOf(found.own);
            const gap = (frame.gaps || []).find(function (item) {
                return item.slot === live.found.slot && item.before === place.before;
            });
            return gap ? {
                x: gap.x - frame.x,
                width: gap.width
            } : null;
        }
        // The place nearest to the pointer. The pointed place keeps the pointer while it stays over
        // it, so the widgets that part around it do not pass it on.
        function indexAt(point) {
            if (!accepting)
                return entries.length;
            let best = found.places[found.places.length - 1].index;
            let distance = Infinity;
            for (let i = 0; i < found.places.length; i++) {
                const place = found.places[i];
                const rect = placeRect(place);
                if (!rect)
                    continue;
                if (target && place.index === root.hoverIndex && point.x >= rect.x - Metrics.space2 && point.x <= rect.x + rect.width + Metrics.space2)
                    return place.index;
                const away = Math.abs(point.x - rect.x - rect.width / 2);
                if (away < distance) {
                    distance = away;
                    best = place.index;
                }
            }
            return best;
        }
        Repeater {
            model: live.entries
            delegate: Item {
                id: cover
                required property var modelData
                readonly property var entry: modelData
                readonly property var rect: live.rectOf(entry.instanceId)
                readonly property bool current: !!root.selected && root.selected.instanceId === entry.instanceId && root.selected.zone === live.zone
                readonly property bool lifted: !!root.held && root.held.instanceId === entry.instanceId && root.held.zone === live.zone
                // A carried widget keeps its cover even if the bar folds its wing away: the cover holds the drag.
                visible: !!rect || lifted
                x: rect ? rect.x : 0
                width: rect ? rect.width : 0
                height: root.barHeight
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: root.tr("{name} in {section}", {
                    name: root.tr(entry.name),
                    section: root.zoneLabel(live.zone)
                })
                Accessible.onPressAction: root.choose(entry.instanceId, live.zone)
                Keys.onPressed: function (event) {
                    if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space)
                        return;
                    root.choose(cover.entry.instanceId, live.zone);
                    event.accepted = true;
                }
                Rectangle {
                    id: plate
                    anchors.centerIn: parent
                    width: parent.width
                    height: Metrics.controlMedium
                    radius: height / 2
                    // A carried widget fades where it stood, and so do the widgets of a section
                    // that will not take it: only the widgets, the bar itself stays as it is.
                    color: cover.lifted || live.refuses ? Qt.alpha(Theme.tokens.surface, 1 - Metrics.stateDisabled) : coverCarry.pressed && !coverCarry.dragging ? Theme.tokens.layerPressed : coverCarry.containsMouse && !root.held ? Theme.tokens.layerHover : "transparent"
                }
                Rectangle {
                    anchors.fill: plate
                    radius: plate.radius
                    color: "transparent"
                    border.width: Metrics.focusRing
                    border.color: Theme.tokens.accent
                    visible: cover.current || cover.activeFocus
                }
                Carry {
                    id: coverCarry
                    anchors.fill: parent
                    carried: ({
                            moduleId: cover.entry.moduleId,
                            instanceId: cover.entry.instanceId,
                            zone: live.zone,
                            name: cover.entry.name,
                            icon: cover.entry.icon
                        })
                    onTapped: root.choose(cover.entry.instanceId, live.zone)
                }
            }
        }
        // The free places: a plus where the widget may land, and the widget itself, faint, in the
        // pointed one.
        Repeater {
            model: live.accepting ? live.found.places : []
            delegate: Item {
                id: spot
                required property var modelData
                readonly property var rect: live.placeRect(modelData)
                readonly property bool pointed: live.target && root.hoverIndex === modelData.index
                visible: !!rect
                x: rect ? rect.x : 0
                width: rect ? rect.width : 0
                height: root.barHeight
                PlaceMark {
                    anchors.centerIn: parent
                    // The place the widget already holds is the faded widget itself.
                    opacity: spot.pointed || spot.modelData.own ? 0 : 1
                    scale: Math.min(1, spot.width / root.placeSize)
                }
                Ghost {
                    zone: live.zone
                    anchors.centerIn: parent
                    width: spot.modelData.own ? spot.width : Math.min(root.ghostWidth, Math.max(spot.width, root.placeSize))
                    height: Metrics.controlMedium
                    opacity: spot.pointed ? 1 : 0
                }
            }
        }
        PlaceMark {
            visible: live.blind
            pointed: live.target
            x: live.zone === "left" ? parent.width - width - Metrics.space2 : live.zone === "right" ? Metrics.space2 : Math.round((parent.width - width) / 2)
            y: Math.round((root.barHeight - height) / 2)
        }
        // The section's name under the bar while a widget is carried; the side sections name
        // themselves next to the centre, clear of the menus in the corners.
        ContinuousSurface {
            id: tag
            visible: !!root.held
            x: live.zone === "left" ? parent.width - width - Metrics.space2 : live.zone === "right" ? Metrics.space2 : Math.round((parent.width - width) / 2)
            y: root.barHeight + Metrics.space1
            width: tagText.implicitWidth + 2 * Metrics.space3
            height: Metrics.space5
            capsule: true
            extent: height / 2
            fill: live.target ? Theme.tokens.accent : Theme.tokens.surface
            PentadText {
                id: tagText
                anchors.centerIn: parent
                text: root.zoneNote(live.zone)
                role: "caption"
                color: live.target ? Theme.tokens.onAccent : live.refuses ? Theme.tokens.textFaint : Theme.tokens.text
                font.weight: Font.Medium
                wrapMode: Text.NoWrap
            }
        }
    }

    // A menu, open where it opens: its widgets as they really look, on cards. While a widget is
    // carried the menu holds one free place for it, at the end or where the pointer is, and the
    // pointed place shows the widget itself as it will look in this menu.
    component MenuZone: Item {
        id: card
        objectName: "layout-edit-menu-" + zone
        required property string zone
        readonly property var entries: root.model[zone] || []
        readonly property var found: root.places ? root.places[zone] : null
        readonly property bool accepting: !!found && found.ok
        readonly property bool target: root.hoverZone === zone && accepting
        readonly property bool refuses: !!root.held && !accepting
        // The free place's rank among the menu's other widgets: the pointed one, else the one the
        // carried widget holds, else the end.
        readonly property int at: {
            if (!accepting)
                return -1;
            let rest = found.places.length - 1;
            for (let i = 0; i < found.places.length; i++) {
                if (target && found.places[i].index === root.hoverIndex)
                    return found.places[i].at;
                if (found.places[i].own)
                    rest = found.places[i].at;
            }
            return rest;
        }
        // Each widget's rank among the ones that stay (the carried widget counts none).
        function rankOf(i) {
            let rank = 0;
            for (let j = 0; j < i; j++)
                if (!(accepting && entries[j].instanceId === found.own))
                    rank++;
            return rank;
        }
        readonly property int stays: accepting && found.own !== "" ? entries.length - 1 : entries.length
        // The free place: a row with a plus, or the carried widget itself once it is pointed at.
        readonly property real freeHeight: target && ghost.item ? (ghost.item as WidgetPreview).implicitHeight + 2 * Metrics.space3 : root.placeRow
        width: root.panelWidth
        function indexAt(point) {
            if (!accepting)
                return entries.length;
            const y = column.mapFromItem(card, point).y;
            // The pointed place keeps the pointer while it stays over it.
            if (target && y >= free.y - column.y - Metrics.space2 && y <= free.y - column.y + free.height + Metrics.space2)
                for (let i = 0; i < found.places.length; i++)
                    if (found.places[i].index === root.hoverIndex)
                        return root.hoverIndex;
            let rank = 0;
            for (let i = 0; i < repeater.count; i++) {
                const item = repeater.itemAt(i) as PanelEntry;
                if (!item || item.lifted)
                    continue;
                if (y > item.y + item.lead + item.cardHeight / 2)
                    rank++;
            }
            return found.places[Math.max(0, Math.min(found.places.length - 1, rank))].index;
        }
        ContinuousSurface {
            anchors.fill: parent
            extent: Metrics.radiusLarge + Metrics.space1
            fill: Theme.tokens.surface
        }
        PentadText {
            id: label
            x: Metrics.space4
            y: Metrics.space3
            height: Metrics.space5
            verticalAlignment: Text.AlignVCenter
            text: root.zoneNote(card.zone)
            role: "caption"
            color: card.target ? Theme.tokens.accent : card.refuses ? Theme.tokens.textFaint : Theme.tokens.textMuted
            font.weight: Font.Medium
            wrapMode: Text.NoWrap
        }
        Flickable {
            id: scroller
            x: Metrics.space3
            y: label.y + label.height + Metrics.space2
            width: parent.width - 2 * x
            height: parent.height - y - Metrics.space3
            contentWidth: width
            contentHeight: column.implicitHeight
            clip: true
            interactive: !root.held
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: column
                width: scroller.width
                spacing: Metrics.space2
                // A menu that will not take the carried widget fades its widgets; the reason stays readable.
                opacity: card.refuses ? Metrics.stateDisabled : 1
                Behavior on opacity {
                    enabled: !Theme.tokens.reducedMotion
                    NumberAnimation {
                        duration: Motion.short
                    }
                }
                Repeater {
                    id: repeater
                    model: root.active ? card.entries : []
                    delegate: PanelEntry {
                        zone: card.zone
                        width: column.width
                        lead: card.accepting && !lifted && card.rankOf(index) === card.at ? card.freeHeight + column.spacing : 0
                    }
                }
                // Room for the free place at the end.
                Item {
                    width: 1
                    height: card.accepting && card.at >= card.stays ? card.freeHeight : 0
                }
                PentadText {
                    visible: card.entries.length === 0 && !card.accepting
                    width: parent.width
                    height: root.placeRow
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: root.tr("Drop a widget here")
                    color: Theme.tokens.textFaint
                    wrapMode: Text.NoWrap
                }
            }
            // The free place, over the room the widgets left for it.
            Item {
                id: free
                visible: card.accepting
                y: {
                    for (let i = 0; i < repeater.count; i++) {
                        const item = repeater.itemAt(i) as PanelEntry;
                        if (item && item.lead > 0)
                            return item.y;
                    }
                    return column.implicitHeight - card.freeHeight;
                }
                width: column.width
                height: card.freeHeight
                Rectangle {
                    anchors.fill: parent
                    radius: root.panelCardRadius
                    color: card.target ? Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.accent, Metrics.stateSelected)) : Theme.tokens.layerWell
                }
                PlaceMark {
                    anchors.centerIn: parent
                    visible: !card.target
                }
                Loader {
                    id: ghost
                    objectName: "layout-edit-ghost-" + card.zone
                    x: Metrics.space3
                    y: Metrics.space3
                    width: parent.width - 2 * Metrics.space3
                    active: card.accepting && !!root.held
                    visible: card.target
                    opacity: 0.72
                    sourceComponent: WidgetPreview {
                        services: root.services
                        moduleId: root.held ? root.held.moduleId : ""
                        instanceId: root.held ? root.lendFor(root.held) : ""
                        settings: root.held ? root.settingsOf(root.lendFor(root.held), root.held.moduleId) : ({})
                        zone: card.zone
                        slot: card.found && card.found.slot ? card.found.slot : ""
                        size: Edit.dropSize(card.zone)
                        name: root.held ? root.tr(root.held.name) : ""
                        iconSource: root.held ? root.iconUrl(root.held.icon) : ""
                    }
                }
            }
        }
    }

    // The three bar sections, over the live bar.
    LiveZone {
        id: leftZone
        zone: "left"
    }
    LiveZone {
        id: centerZone
        zone: "center"
    }
    LiveZone {
        id: rightZone
        zone: "right"
    }
    // The two menus, on the sides they open from.
    MenuZone {
        id: leftMenu
        zone: "left-menu"
        x: root.inset
        y: root.barHeight + Metrics.space6
        height: Math.max(0, trayCard.y - y - Metrics.space3)
    }
    MenuZone {
        id: rightMenu
        zone: "right-menu"
        x: root.width - root.inset - width
        y: root.barHeight + Metrics.space6
        height: Math.max(0, trayCard.y - y - Metrics.space3)
    }

    // The tray: every widget, and the pressed widget's choices.
    ContinuousSurface {
        id: trayCard
        readonly property int padding: Metrics.space4
        width: Math.min(root.width - 2 * root.inset, Math.max(760, tiles.contentWidth + 2 * trayCard.padding))
        height: trayColumn.implicitHeight + 2 * padding
        x: Math.round((root.width - width) / 2)
        y: root.height - height - Metrics.space5
        extent: Metrics.radiusLarge + Metrics.space2
        fill: Theme.tokens.surface
        clipContent: false
        DropOutline {
            anchors.fill: parent
            anchors.margins: Metrics.space1
            extent: Metrics.radiusLarge + Metrics.space1
            visible: !!root.held && !!root.held.instanceId
            active: root.overTray
            restColor: Qt.alpha(Theme.tokens.accent, Metrics.stateDisabled)
            strokeWidth: 1.5
            dashLength: 6
            gapLength: 5
        }
        Column {
            id: trayColumn
            x: trayCard.padding
            y: trayCard.padding
            width: parent.width - 2 * trayCard.padding
            spacing: Metrics.space3
            Item {
                width: parent.width
                height: Metrics.controlMedium + Metrics.space2
                Column {
                    anchors.left: parent.left
                    anchors.right: actions.left
                    anchors.rightMargin: Metrics.space3
                    anchors.verticalCenter: parent.verticalCenter
                    PentadText {
                        width: parent.width
                        text: root.held && root.held.instanceId ? root.tr("Drop here to take it off") : root.selectedEntry ? root.tr("{name} in {section}", {
                            name: root.tr(root.selectedEntry.name),
                            section: root.zoneLabel(root.selected.zone)
                        }) : root.tr("Edit layout")
                        role: "title"
                        solid: true
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                    PentadText {
                        width: parent.width
                        text: root.readOnly ? root.tr("Read only right now") : root.held && root.held.instanceId ? root.tr("Or release it over another section") : root.selectedEntry ? root.tr("Arrows reorder, Ctrl+arrow changes section") : root.tr("Drag a widget up to the bar or into a menu")
                        role: "caption"
                        color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                }
                Row {
                    id: actions
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space2
                    PentadSegmented {
                        objectName: "layout-edit-size"
                        visible: !!root.selectedEntry && root.selectedEntry.sizes.length > 0
                        accessibleName: root.tr("Size")
                        fill: Theme.tokens.surfaceRaised
                        options: root.selectedEntry ? root.selectedEntry.sizes.map(function (size) {
                            return {
                                value: size,
                                label: root.sizeLabel(size)
                            };
                        }) : []
                        value: root.selectedEntry ? root.selectedEntry.size : undefined
                        onActivated: function (value) {
                            root.apply(Edit.resize(root.layout.widgets, root.catalog, root.selectedEntry.instanceId, root.selected.zone, value));
                        }
                    }
                    PentadButton {
                        objectName: "layout-edit-remove"
                        visible: !!root.selectedEntry
                        text: root.tr("Take off")
                        requestedEnabled: !root.readOnly
                        onClicked: {
                            root.apply(Edit.remove(root.layout.widgets, root.catalog, root.selectedEntry.instanceId, root.selected.zone));
                            root.selected = null;
                        }
                    }
                    PentadButton {
                        objectName: "layout-edit-undo"
                        visible: !root.selectedEntry
                        accessibleName: root.tr("Undo")
                        width: height
                        iconSource: root.iconUrl("material/screenshot/undo-symbolic.svg")
                        requestedEnabled: root.history.length > 0 && !root.readOnly
                        onClicked: root.undo()
                    }
                    PentadButton {
                        objectName: "layout-edit-done"
                        text: root.tr("Done")
                        variant: "primary"
                        onClicked: root.done()
                    }
                }
            }
            // Presets: ready arrangements and the ones you saved, each a card with a small picture
            // of what it puts on the bar and in the menus. None is marked once the layout is your
            // own, and then a last card saves it under a name.
            Item {
                id: presetRow
                readonly property var saved: root.layout.presets || []
                readonly property string current: Presets.currentPreset(root.layout.widgets, root.catalog, saved)
                readonly property bool canAdd: current === "" && saved.length < Presets.savedLimit
                readonly property var cards: Presets.allPresets(saved)
                readonly property real cardWidth: Math.floor(Math.min(152, (width - (cards.length) * Metrics.space3) / (cards.length + 1)))
                width: parent.width
                height: presetLabel.height + Metrics.space2 + (root.naming ? Metrics.controlMedium : cardRow.height)
                function keep() {
                    if (!Presets.canSave(root.layout, presetName.text))
                        return;
                    root.store(Presets.savePreset(root.layout, root.catalog, presetName.text));
                    root.naming = false;
                    root.forceActiveFocus();
                }
                SectionLabel {
                    id: presetLabel
                    text: root.tr("Presets")
                }
                PentadButton {
                    objectName: "layout-edit-preset-delete"
                    visible: !root.naming && !root.readOnly && presetRow.current.indexOf("saved-") === 0
                    anchors.right: parent.right
                    anchors.verticalCenter: presetLabel.verticalCenter
                    variant: "quiet"
                    controlHeight: Metrics.controlSmall
                    text: root.tr("Delete preset")
                    onClicked: root.store(Presets.removePreset(root.layout, presetRow.current))
                }
                Row {
                    id: cardRow
                    visible: !root.naming
                    y: presetLabel.height + Metrics.space2
                    spacing: Metrics.space3
                    Repeater {
                        model: presetRow.cards
                        delegate: PresetCard {
                            required property var modelData
                            width: presetRow.cardWidth
                            label: modelData.saved ? modelData.label : root.tr(modelData.label)
                            chosen: presetRow.current === modelData.id
                            shape: Presets.presetShape(root.layout.widgets, root.catalog, modelData.id, presetRow.saved)
                            onPicked: root.apply(Presets.applyPreset(root.layout.widgets, root.catalog, modelData.id, presetRow.saved))
                        }
                    }
                    PresetCard {
                        objectName: "layout-edit-preset-save"
                        visible: presetRow.canAdd && !root.readOnly
                        width: presetRow.cardWidth
                        label: root.tr("Save current")
                        onPicked: {
                            presetName.text = "";
                            root.naming = true;
                            presetName.forceActiveFocus();
                        }
                    }
                }
                PentadTextField {
                    id: presetName
                    objectName: "layout-edit-preset-name"
                    visible: root.naming
                    y: presetLabel.height + Metrics.space2
                    anchors.left: parent.left
                    anchors.right: presetActions.left
                    anchors.rightMargin: Metrics.space2
                    height: Metrics.controlMedium
                    capsule: true
                    placeholderText: root.tr("Preset name")
                    maximumLength: 24
                    onAccepted: presetRow.keep()
                    Keys.onEscapePressed: {
                        root.naming = false;
                        root.forceActiveFocus();
                    }
                }
                Row {
                    id: presetActions
                    visible: root.naming
                    anchors.right: parent.right
                    anchors.verticalCenter: presetName.verticalCenter
                    spacing: Metrics.space2
                    PentadButton {
                        text: root.tr("Cancel")
                        onClicked: {
                            root.naming = false;
                            root.forceActiveFocus();
                        }
                    }
                    PentadButton {
                        text: root.tr("Save")
                        requestedEnabled: Presets.canSave(root.layout, presetName.text)
                        onClicked: presetRow.keep()
                    }
                }
            }
            SectionLabel {
                text: root.tr("Widgets")
            }
            // One row of previews, each widget as it looks where it goes; the wheel moves the row
            // when there are more widgets than fit.
            ListView {
                id: tiles
                width: parent.width
                height: root.tileHeight
                orientation: ListView.Horizontal
                spacing: Metrics.space2
                clip: true
                interactive: false
                // Every preview stays built, so a carried tile keeps its press while the row scrolls.
                cacheBuffer: 100000
                model: root.active ? root.tray : []
                WheelHandler {
                    onWheel: function (event) {
                        const step = event.angleDelta.y || event.angleDelta.x;
                        tiles.contentX = Math.max(0, Math.min(Math.max(0, tiles.contentWidth - tiles.width), tiles.contentX - step));
                    }
                }
                delegate: Item {
                    id: tile
                    objectName: "layout-edit-tile-" + modelData.moduleId
                    required property var modelData
                    readonly property bool placed: modelData.placed.length > 0
                    readonly property bool lifted: !!root.held && !root.held.instanceId && root.held.moduleId === modelData.moduleId
                    // Where the preview shows it: where it stands now, else the first bar section
                    // it fits, else its first section.
                    readonly property string home: {
                        if (placed)
                            return modelData.placed[0];
                        for (let i = 0; i < modelData.zones.length; i++)
                            if (["left", "center", "right"].indexOf(modelData.zones[i]) >= 0)
                                return modelData.zones[i];
                        return modelData.zones[0] || "left-menu";
                    }
                    readonly property bool menu: home === "left-menu" || home === "right-menu"
                    width: root.tileWidth
                    height: tiles.height
                    opacity: lifted ? Metrics.stateDisabled : 1
                    Accessible.role: Accessible.Button
                    Accessible.name: tileName.text
                    Accessible.description: root.tr(tile.modelData.purpose)
                    // Pressing a widget that is already placed chooses it where it stands.
                    function choosePlaced() {
                        if (!tile.placed)
                            return;
                        const zone = tile.modelData.placed[0];
                        const entry = (root.model[zone] || []).find(function (found) {
                            return found.moduleId === tile.modelData.moduleId;
                        });
                        if (entry)
                            root.choose(entry.instanceId, zone);
                    }
                    // The preview: the widget at its real size, scaled down to fit when it is wider.
                    Rectangle {
                        id: stage
                        width: parent.width
                        height: parent.height - tileName.height - Metrics.space1
                        radius: Metrics.radiusCard
                        color: Theme.tokens.layerWell
                        clip: true
                        Item {
                            readonly property real natural: tile.menu ? root.panelWidth - 2 * Metrics.space6 : Math.max(1, view.implicitWidth)
                            readonly property real fit: Math.min(1, (stage.width - 2 * Metrics.space2) / natural, (stage.height - 2 * Metrics.space2) / Math.max(1, view.implicitHeight))
                            width: natural
                            height: view.implicitHeight
                            scale: tile.menu ? Math.min(1, (stage.width - 2 * Metrics.space2) / natural) : fit
                            transformOrigin: tile.menu ? Item.Top : Item.Center
                            x: Math.round((stage.width - width) / 2)
                            y: tile.menu ? Metrics.space2 : Math.round((stage.height - height) / 2)
                            WidgetPreview {
                                id: view
                                width: parent.width
                                height: tile.menu ? implicitHeight : root.barHeight
                                services: root.services
                                moduleId: tile.modelData.moduleId
                                instanceId: root.lendFor({
                                    moduleId: tile.modelData.moduleId,
                                    instanceId: ""
                                })
                                settings: root.settingsOf(instanceId, tile.modelData.moduleId)
                                zone: tile.home
                                slot: Pentads.slotIn(root.catalog[tile.modelData.moduleId] ? root.catalog[tile.modelData.moduleId].manifest : null, tile.home) || ""
                                size: Edit.dropSize(tile.home)
                                name: root.tr(tile.modelData.name)
                                iconSource: root.iconUrl(tile.modelData.icon)
                            }
                        }
                        // Already somewhere in the layout.
                        Rectangle {
                            visible: tile.placed
                            x: parent.width - width - Metrics.space2
                            y: Metrics.space2
                            width: Metrics.space2
                            height: width
                            radius: width / 2
                            color: Theme.tokens.accent
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: tileCarry.pressed && !tileCarry.dragging ? Theme.tokens.layerPressed : tileCarry.containsMouse && !root.held ? Theme.tokens.layerHover : "transparent"
                        }
                    }
                    PentadText {
                        id: tileName
                        anchors.bottom: parent.bottom
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: root.tr(tile.modelData.name)
                        role: "caption"
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                    Carry {
                        id: tileCarry
                        anchors.fill: parent
                        carried: ({
                                moduleId: tile.modelData.moduleId,
                                instanceId: "",
                                zone: "",
                                name: tile.modelData.name,
                                icon: tile.modelData.icon
                            })
                        onTapped: tile.choosePlaced()
                        onContainsMouseChanged: {
                            if (containsMouse) {
                                describe.entry = tile.modelData;
                                describe.at = tile.mapToItem(root, tile.width / 2, 0).x;
                                describe.restart();
                            } else if (describe.entry === tile.modelData) {
                                describe.stop();
                                root.described = null;
                            }
                        }
                    }
                }
            }
        }
    }

    // What a widget is, once the pointer rests on it in the tray.
    Timer {
        id: describe
        property var entry: null
        property real at: 0
        interval: Metrics.tooltipDelay
        onTriggered: root.described = {
            entry: entry,
            x: at
        }
    }
    ContinuousSurface {
        id: note
        readonly property var entry: root.described ? root.described.entry : null
        visible: !!entry && !root.held
        width: 288
        height: noteColumn.implicitHeight + 2 * Metrics.space4
        x: entry ? Math.max(root.inset, Math.min(root.width - width - root.inset, Math.round(root.described.x - width / 2))) : 0
        y: trayCard.y - height - Metrics.space2
        extent: Metrics.radiusLarge
        fill: Theme.tokens.surfaceOverlay
        Column {
            id: noteColumn
            x: Metrics.space4
            y: Metrics.space4
            width: parent.width - 2 * x
            spacing: Metrics.space1
            PentadText {
                width: parent.width
                text: note.entry ? root.tr(note.entry.name) : ""
                font.weight: Font.Medium
                solid: true
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
            PentadText {
                width: parent.width
                visible: text.length > 0
                text: note.entry ? root.tr(note.entry.purpose) : ""
                color: Theme.tokens.textMuted
            }
            Item {
                width: 1
                height: Metrics.space1
            }
            PentadText {
                width: parent.width
                text: note.entry ? root.tr("Fits {sections}", {
                    sections: note.entry.zones.map(root.zoneLabel).join(", ")
                }) : ""
                role: "caption"
                color: Theme.tokens.textMuted
            }
            PentadText {
                width: parent.width
                text: !note.entry ? "" : note.entry.placed.length ? root.tr("Now in {sections}", {
                    sections: note.entry.placed.map(root.zoneLabel).join(", ")
                }) : root.tr("Not placed yet")
                role: "caption"
                color: note.entry && note.entry.placed.length ? Theme.tokens.accent : Theme.tokens.textFaint
            }
        }
    }

    // The held widget: a lifted card that says what the section under it will make of it.
    Item {
        id: follower
        visible: !!root.held
        z: 10
        readonly property real room: Metrics.heldShadowRoom
        readonly property string note: {
            if (!root.held)
                return "";
            if (root.hoverZone) {
                if (!root.verdict.ok)
                    return root.verdict.reason === "full" ? root.tr("This section is full") : root.tr("Does not fit in {section}", {
                        section: root.zoneLabel(root.hoverZone)
                    });
                return root.tr("Drops in {section}", {
                    section: root.zoneLabel(root.hoverZone)
                });
            }
            return root.overTray && root.held.instanceId ? root.tr("Release to take it off") : root.tr("Drop it on a section");
        }
        width: card.width + 2 * room
        height: card.height + 2 * room
        // Under the pointer, but never off the screen's edge.
        x: Math.max(-room, Math.min(root.width - width + room, root.heldPoint.x - room - Metrics.space5))
        // Over the bar it hangs below the strip, so the landing mark stays in view.
        readonly property bool overBar: root.heldPoint.y < root.barHeight + Metrics.space6
        y: overBar ? root.barHeight + Metrics.space6 - room : Math.max(-room, Math.min(root.height - height + room, root.heldPoint.y - room - card.height / 2))
        Item {
            anchors.fill: parent
            layer.enabled: true
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                shadowEnabled: true
                shadowColor: Theme.tokens.shadow
                shadowOpacity: Metrics.heldShadowOpacity
                shadowBlur: 1
                blurMax: Metrics.heldShadowBlur * 2
                shadowVerticalOffset: Metrics.heldShadowOffset
            }
            ContinuousSurface {
                id: card
                x: follower.room
                y: follower.room
                width: Metrics.space2 + 40 + Metrics.space3 + Math.ceil(Math.max(heldName.implicitWidth, heldNote.implicitWidth)) + Metrics.space4
                height: 40 + 2 * Metrics.space2
                rotation: Theme.tokens.reducedMotion ? 0 : -4
                antialiasing: true
                extent: Metrics.radiusLarge
                fill: Theme.tokens.surfaceOverlay
                clipContent: false
                Rectangle {
                    x: Metrics.space2
                    y: Metrics.space2
                    width: 40
                    height: 40
                    radius: Metrics.radiusMedium
                    color: Theme.tokens.layerWell
                    PentadIcon {
                        anchors.centerIn: parent
                        source: root.held ? root.iconUrl(root.held.icon) : ""
                        pixelSize: Metrics.statusIcon
                    }
                }
                Column {
                    x: Metrics.space2 + 40 + Metrics.space3
                    anchors.verticalCenter: parent.verticalCenter
                    PentadText {
                        id: heldName
                        text: root.held ? root.tr(root.held.name) : ""
                        font.weight: Font.Medium
                        solid: true
                        wrapMode: Text.NoWrap
                    }
                    PentadText {
                        id: heldNote
                        text: follower.note
                        role: "caption"
                        color: root.hoverZone && !root.verdict.ok ? Theme.tokens.warning : Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                    }
                }
            }
        }
    }
}
