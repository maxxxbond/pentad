pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.components
import qs.theme
import "../../logic/layout-edit.mjs" as Edit
import "../../logic/pentads.mjs" as Pentads

// Edit layout: the five sections as drop targets over a dimmed desktop, and a tray of every
// widget. The bar itself stays clear above the scrim and shows each change as it lands; the three
// bar sections sit right under it, the two menus stand at the sides, the tray lies at the bottom.
// Drag a widget from the tray or between sections; press one to choose its size or take it off.
// Every change is saved to the layout document at once, and Undo walks back through them.
FocusScope {
    id: root
    required property var services
    // The height the live bar keeps clear at the top.
    property real barHeight: stored && stored.barHeight ? stored.barHeight : 40
    signal done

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

    readonly property int inset: Metrics.space4
    readonly property int menuWidth: 320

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
    function accepts(zone) {
        return !!held && Edit.dropVerdict(layout.widgets, catalog, held.moduleId, zone).ok;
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

    // Dragging.
    function grab(item) {
        held = item;
        selected = null;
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

    // One widget inside a section: a capsule on the bar, a row in a menu. Pressing selects it,
    // dragging carries it.
    component Entry: Item {
        id: entry
        required property var modelData
        required property int index
        required property string zone
        required property bool menu
        readonly property bool current: !!root.selected && root.selected.instanceId === modelData.instanceId && root.selected.zone === zone
        readonly property bool lifted: !!root.held && root.held.instanceId === modelData.instanceId && root.held.zone === zone
        implicitWidth: menu ? 0 : Metrics.space2 + Metrics.panelIcon + Metrics.space2 + Math.ceil(name.implicitWidth) + Metrics.space3
        implicitHeight: menu ? 48 : Metrics.controlMedium
        width: implicitWidth
        height: implicitHeight
        opacity: lifted ? Metrics.stateDisabled : 1
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: root.tr("{name} in {section}", {
            name: name.text,
            section: root.zoneLabel(zone)
        })
        Accessible.onPressAction: root.selected = {
            instanceId: modelData.instanceId,
            zone: zone
        }
        Keys.onPressed: function (event) {
            if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space)
                return;
            root.selected = {
                instanceId: entry.modelData.instanceId,
                zone: entry.zone
            };
            event.accepted = true;
        }
        Rectangle {
            anchors.fill: parent
            radius: entry.menu ? Metrics.radiusCard - Metrics.space1 : height / 2
            color: entry.current ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.accent, Metrics.stateSelected)) : Theme.tokens.surfaceRaised
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: press.pressed ? Theme.tokens.layerPressed : hover.hovered ? Theme.tokens.layerHover : "transparent"
            }
            Rectangle {
                anchors.fill: parent
                anchors.margins: -Metrics.focusRing
                radius: entry.menu ? parent.radius + Metrics.focusRing : height / 2
                color: "transparent"
                border.width: Metrics.focusRing
                border.color: Theme.tokens.accent
                visible: entry.activeFocus
            }
        }
        Rectangle {
            id: well
            visible: entry.menu
            x: Metrics.space2
            anchors.verticalCenter: parent.verticalCenter
            width: 32
            height: 32
            radius: Metrics.radiusMedium
            color: Theme.tokens.layerWell
        }
        PentadIcon {
            x: entry.menu ? well.x + (well.width - width) / 2 : Metrics.space2
            anchors.verticalCenter: parent.verticalCenter
            source: root.iconUrl(entry.modelData.icon)
            pixelSize: entry.menu ? Metrics.statusIcon : Metrics.panelIcon
        }
        PentadText {
            id: name
            x: entry.menu ? well.x + well.width + Metrics.space3 : Metrics.space2 + Metrics.panelIcon + Metrics.space2
            width: entry.menu ? Math.max(0, parent.width - x - sizeNote.width - 2 * Metrics.space3) : implicitWidth
            anchors.verticalCenter: parent.verticalCenter
            text: root.tr(entry.modelData.name)
            font.weight: entry.current ? Font.Medium : Font.Normal
            wrapMode: Text.NoWrap
            elide: entry.menu ? Text.ElideRight : Text.ElideNone
        }
        PentadText {
            id: sizeNote
            visible: entry.menu && entry.modelData.sizes.length > 0
            anchors.right: parent.right
            anchors.rightMargin: Metrics.space3
            anchors.verticalCenter: parent.verticalCenter
            text: visible ? root.sizeLabel(entry.modelData.size) : ""
            role: "caption"
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
        }
        HoverHandler {
            id: hover
            cursorShape: Qt.OpenHandCursor
        }
        TapHandler {
            id: press
            onTapped: {
                root.selected = {
                    instanceId: entry.modelData.instanceId,
                    zone: entry.zone
                };
                root.forceActiveFocus();
            }
        }
        DragHandler {
            target: null
            enabled: !root.readOnly
            onActiveChanged: {
                if (active)
                    root.grab({
                        moduleId: entry.modelData.moduleId,
                        instanceId: entry.modelData.instanceId,
                        zone: entry.zone,
                        name: entry.modelData.name,
                        icon: entry.modelData.icon
                    });
                else
                    root.release();
            }
            onCentroidChanged: if (active)
                root.track(centroid.scenePosition)
        }
    }

    // A bar section: its name, then its widgets in a row, on one capsule.
    component BarZone: Item {
        id: bar
        required property string zone
        readonly property var entries: root.model[zone] || []
        readonly property bool target: root.hoverZone === zone && root.verdict.ok
        readonly property bool refuses: !!root.held && !root.accepts(zone)
        implicitWidth: Metrics.space4 + label.implicitWidth + Metrics.space3 + Math.max(row.implicitWidth, hint.visible ? hint.implicitWidth : 0) + Metrics.space2
        implicitHeight: Metrics.controlLarge + Metrics.space1
        width: implicitWidth
        height: implicitHeight
        opacity: refuses ? Metrics.stateDisabled : 1
        Behavior on opacity {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation {
                duration: Motion.short
            }
        }
        function indexAt(point) {
            let count = 0;
            for (let i = 0; i < repeater.count; i++) {
                const item = repeater.itemAt(i);
                if (item && row.x + item.x + item.width / 2 < point.x)
                    count++;
            }
            return count;
        }
        function markX(index) {
            const item = index < repeater.count ? repeater.itemAt(index) : null;
            if (item)
                return row.x + item.x - row.spacing / 2 - 1;
            const last = repeater.count ? repeater.itemAt(repeater.count - 1) : null;
            return row.x + (last ? last.x + last.width + row.spacing / 2 - 1 : 0);
        }
        ContinuousSurface {
            anchors.fill: parent
            capsule: true
            extent: height / 2
            fill: Theme.tokens.surface
        }
        DropOutline {
            anchors.fill: parent
            anchors.margins: Metrics.space1
            capsule: true
            visible: !!root.held && !bar.refuses
            active: bar.target
            strokeWidth: 1.5
            dashLength: 6
            gapLength: 5
        }
        PentadText {
            id: label
            x: Metrics.space4
            anchors.verticalCenter: parent.verticalCenter
            text: root.zoneLabel(bar.zone)
            role: "caption"
            color: Theme.tokens.textMuted
            font.weight: Font.Medium
            wrapMode: Text.NoWrap
        }
        Row {
            id: row
            x: label.x + label.width + Metrics.space3
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space2
            Repeater {
                id: repeater
                model: bar.entries
                delegate: Entry {
                    zone: bar.zone
                    menu: false
                }
            }
        }
        PentadText {
            id: hint
            visible: bar.entries.length === 0
            x: row.x
            anchors.verticalCenter: parent.verticalCenter
            text: root.tr("Drop a widget here")
            color: Theme.tokens.textFaint
            wrapMode: Text.NoWrap
        }
        Rectangle {
            visible: bar.target
            x: bar.markX(root.hoverIndex)
            anchors.verticalCenter: parent.verticalCenter
            width: Metrics.focusRing
            height: Metrics.controlSmall
            radius: width / 2
            color: Theme.tokens.accent
        }
    }

    // A menu: its name, then its widgets as rows, on one card.
    component MenuZone: Item {
        id: card
        required property string zone
        readonly property var entries: root.model[zone] || []
        readonly property bool target: root.hoverZone === zone && root.verdict.ok
        readonly property bool refuses: !!root.held && !root.accepts(zone)
        width: root.menuWidth
        implicitHeight: column.y + column.implicitHeight + Metrics.space3
        height: implicitHeight
        opacity: refuses ? Metrics.stateDisabled : 1
        Behavior on opacity {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation {
                duration: Motion.short
            }
        }
        function indexAt(point) {
            let count = 0;
            for (let i = 0; i < repeater.count; i++) {
                const item = repeater.itemAt(i);
                if (item && column.y + item.y + item.height / 2 < point.y)
                    count++;
            }
            return count;
        }
        function markY(index) {
            const item = index < repeater.count ? repeater.itemAt(index) : null;
            if (item)
                return column.y + item.y - column.spacing / 2 - 1;
            const last = repeater.count ? repeater.itemAt(repeater.count - 1) : null;
            return column.y + (last ? last.y + last.height + column.spacing / 2 - 1 : 0);
        }
        ContinuousSurface {
            anchors.fill: parent
            extent: Metrics.radiusLarge + Metrics.space1
            fill: Theme.tokens.surface
        }
        DropOutline {
            anchors.fill: parent
            anchors.margins: Metrics.space1
            extent: Metrics.radiusLarge
            visible: !!root.held && !card.refuses
            active: card.target
            strokeWidth: 1.5
            dashLength: 6
            gapLength: 5
        }
        PentadText {
            id: label
            x: Metrics.space4
            y: Metrics.space3
            height: Metrics.space5
            verticalAlignment: Text.AlignVCenter
            text: root.zoneLabel(card.zone)
            role: "caption"
            color: Theme.tokens.textMuted
            font.weight: Font.Medium
            wrapMode: Text.NoWrap
        }
        Column {
            id: column
            x: Metrics.space3
            y: label.y + label.height + Metrics.space2
            width: parent.width - 2 * x
            spacing: Metrics.space2
            Repeater {
                id: repeater
                model: card.entries
                delegate: Entry {
                    zone: card.zone
                    menu: true
                    width: column.width
                }
            }
            PentadText {
                visible: card.entries.length === 0
                width: parent.width
                height: 48
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: root.tr("Drop a widget here")
                color: Theme.tokens.textFaint
                wrapMode: Text.NoWrap
            }
        }
        Rectangle {
            visible: card.target
            x: column.x
            y: card.markY(root.hoverIndex)
            width: column.width
            height: Metrics.focusRing
            radius: height / 2
            color: Theme.tokens.accent
        }
    }

    // The three bar sections, right under the part of the bar each one fills.
    BarZone {
        id: leftZone
        zone: "left"
        x: root.inset
        y: root.barHeight + Metrics.space3
    }
    BarZone {
        id: centerZone
        zone: "center"
        x: Math.round((root.width - width) / 2)
        y: root.barHeight + Metrics.space3
    }
    BarZone {
        id: rightZone
        zone: "right"
        x: root.width - root.inset - width
        y: root.barHeight + Metrics.space3
    }
    // The two menus, on the sides they open from.
    MenuZone {
        id: leftMenu
        zone: "left-menu"
        x: root.inset
        y: leftZone.y + leftZone.height + Metrics.space3
    }
    MenuZone {
        id: rightMenu
        zone: "right-menu"
        x: root.width - root.inset - width
        y: rightZone.y + rightZone.height + Metrics.space3
    }

    // The tray: every widget, and the pressed widget's choices.
    ContinuousSurface {
        id: trayCard
        readonly property int padding: Metrics.space4
        width: Math.max(360, Math.min(760, root.width - 2 * (root.inset + root.menuWidth + Metrics.space5)))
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
            strokeWidth: 1.5
            dashLength: 6
            gapLength: 5
        }
        Column {
            id: trayColumn
            x: trayCard.padding
            y: trayCard.padding
            width: parent.width - 2 * trayCard.padding
            spacing: Metrics.space4
            Item {
                width: parent.width
                height: Metrics.controlMedium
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
                        }) : root.tr("Widgets")
                        role: "section"
                        solid: true
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                    PentadText {
                        width: parent.width
                        text: root.readOnly ? root.tr("Read only right now") : root.held && root.held.instanceId ? root.tr("Or release it over another section") : root.selectedEntry ? root.tr("Arrows reorder, Ctrl+arrow changes section") : root.tr("Drag one to any section")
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
                        text: root.tr("Undo")
                        requestedEnabled: root.history.length > 0 && !root.readOnly
                        onClicked: root.undo()
                    }
                    PentadButton {
                        objectName: "layout-edit-done"
                        text: root.tr("Done")
                        restFill: Theme.tokens.accent
                        ink: Theme.tokens.onAccent
                        onClicked: root.done()
                    }
                }
            }
            Flow {
                id: tiles
                width: parent.width
                spacing: Metrics.space2
                Repeater {
                    model: root.tray
                    delegate: Item {
                        id: tile
                        required property var modelData
                        readonly property bool placed: modelData.placed.length > 0
                        readonly property bool lifted: !!root.held && !root.held.instanceId && root.held.moduleId === modelData.moduleId
                        width: Math.floor((tiles.width - 5 * tiles.spacing) / 6)
                        height: 84
                        opacity: lifted ? Metrics.stateDisabled : 1
                        Accessible.role: Accessible.StaticText
                        Accessible.name: tileName.text
                        Accessible.description: tile.placed ? tile.modelData.placed.map(root.zoneLabel).join(", ") : root.tr("Not placed")
                        Rectangle {
                            anchors.fill: parent
                            radius: Metrics.radiusCard
                            color: tileHover.hovered ? Theme.tokens.layerHover : "transparent"
                        }
                        Rectangle {
                            id: disc
                            y: Metrics.space2
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 44
                            height: 44
                            radius: width / 2
                            color: Theme.tokens.layerWell
                            PentadIcon {
                                anchors.centerIn: parent
                                source: root.iconUrl(tile.modelData.icon)
                                pixelSize: Metrics.statusIcon
                            }
                            // Already somewhere in the layout.
                            Rectangle {
                                visible: tile.placed
                                anchors.right: parent.right
                                anchors.top: parent.top
                                width: Metrics.space2 + 2
                                height: width
                                radius: width / 2
                                color: Theme.tokens.accent
                                border.width: 2
                                border.color: Theme.tokens.surface
                            }
                        }
                        PentadText {
                            id: tileName
                            anchors.top: disc.bottom
                            anchors.topMargin: Metrics.space1 + 2
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: root.tr(tile.modelData.name)
                            role: "caption"
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }
                        HoverHandler {
                            id: tileHover
                            cursorShape: Qt.OpenHandCursor
                        }
                        DragHandler {
                            target: null
                            enabled: !root.readOnly
                            onActiveChanged: {
                                if (active)
                                    root.grab({
                                        moduleId: tile.modelData.moduleId,
                                        instanceId: "",
                                        zone: "",
                                        name: tile.modelData.name,
                                        icon: tile.modelData.icon
                                    });
                                else
                                    root.release();
                            }
                            onCentroidChanged: if (active)
                                root.track(centroid.scenePosition)
                        }
                    }
                }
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
            return root.overTray && root.held.instanceId ? root.tr("Release to take it off") : root.tr("Drag to a section");
        }
        width: card.width + 2 * room
        height: card.height + 2 * room
        // Under the pointer, but never off the screen's edge.
        x: Math.max(-room, Math.min(root.width - width + room, root.heldPoint.x - room - Metrics.space5))
        y: Math.max(-room, Math.min(root.height - height + room, root.heldPoint.y - room - card.height / 2))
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
