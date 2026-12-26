pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import qs.features.layout
import "../../logic/layout-edit.mjs" as Edit
import "../../logic/pentads.mjs" as Pentads

// Settings → Widgets → Layout: the sections a person arranges, as lists in the order the shell draws
// them. Choosing a widget opens, under it, its moves (up, down, to another section), its size and
// the same card Edit layout shows (features/layout/WidgetCard.qml). Every change goes through the
// layout editor's session, so the studio, Edit layout and `pentad layout` share one Undo.
Item {
    id: root
    required property var services
    // The session is made on first use and kept by Settings (services/SettingsController.qml).
    property var session: null
    readonly property var catalog: {
        if (services.plugins)
            services.plugins.revision;
        return services.plugins ? services.plugins.catalog : ({});
    }
    readonly property var layout: session ? session.layout : null
    readonly property bool readOnly: !session || !session.writable
    readonly property var model: layout ? Edit.sections(layout.widgets, catalog) : ({})
    // The chosen widget: { instanceId, zone }.
    property var selected: null
    readonly property var selectedEntry: {
        if (!selected || !model[selected.zone])
            return null;
        const list = model[selected.zone];
        for (let i = 0; i < list.length; i++)
            if (list[i].instanceId === selected.instanceId)
                return list[i];
        return null;
    }
    objectName: "settings-panel-layout-studio"
    implicitHeight: sections.implicitHeight

    Component.onCompleted: root.session = root.services.settings.layoutSession()

    function tr(source, args) {
        return services.text(source, args);
    }
    function zoneLabel(zone) {
        const found = Pentads.zoneOf(zone);
        return found ? tr(found.label) : "";
    }
    function sizeLabel(size) {
        return tr(size.charAt(0).toUpperCase() + size.slice(1));
    }
    function apply(widgets) {
        return !readOnly && session.apply(widgets);
    }
    function choose(instanceId, zone) {
        root.selected = root.selected && root.selected.instanceId === instanceId && root.selected.zone === zone ? null : {
            instanceId: instanceId,
            zone: zone
        };
    }
    // Moves the chosen widget one place within its section, the way the arrows do in Edit layout.
    function step(delta) {
        const entry = root.selectedEntry;
        if (!entry)
            return;
        const list = root.model[root.selected.zone];
        root.apply(Edit.move(root.layout.widgets, root.catalog, entry.instanceId, root.selected.zone, root.selected.zone, list.findIndex(item => item.instanceId === entry.instanceId) + delta));
    }
    // A section draws its slots one after another, so a widget moves only among the widgets of its own slot.
    function peers(entry, list) {
        return list.filter(item => item.slot === entry.slot);
    }
    // A Repeater hands its delegate a copy of the entry, so the entry is found by its id.
    function peerIndex(entry, list) {
        const peers = root.peers(entry, list);
        for (let i = 0; i < peers.length; i++)
            if (peers[i].instanceId === entry.instanceId)
                return i;
        return -1;
    }
    // The sections the chosen widget may move to: every one its manifest names but its own.
    function targets() {
        const entry = root.selectedEntry;
        if (!entry)
            return [];
        return entry.zones.filter(zone => zone !== root.selected.zone).map(zone => ({
                    value: zone,
                    label: root.zoneLabel(zone)
                }));
    }
    function moveTo(zone) {
        const entry = root.selectedEntry;
        if (!entry || !Edit.dropVerdict(root.layout.widgets, root.catalog, entry.moduleId, zone).ok)
            return;
        const moved = Edit.move(root.layout.widgets, root.catalog, entry.instanceId, root.selected.zone, zone, root.model[zone].length);
        if (root.apply(Edit.settle(moved, root.catalog, entry.moduleId, zone)))
            root.selected = {
                instanceId: entry.instanceId,
                zone: zone
            };
    }
    function takeOff() {
        const entry = root.selectedEntry;
        if (entry && root.apply(Edit.remove(root.layout.widgets, root.catalog, entry.instanceId, root.selected.zone)))
            root.selected = null;
    }
    function add(zone, moduleId) {
        if (!Edit.dropVerdict(root.layout.widgets, root.catalog, moduleId, zone).ok)
            return;
        const placed = Edit.place(root.layout.widgets, root.catalog, moduleId, zone, root.model[zone].length);
        root.apply(Edit.settle(placed, root.catalog, moduleId, zone));
    }
    function openSettings(instanceId) {
        root.services.settings.openWidget(instanceId);
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: sections
        width: parent.width
        Repeater {
            model: Pentads.openZoneIds
            delegate: Column {
                id: section
                required property string modelData
                required property int index
                readonly property var entries: root.model[modelData] || []
                readonly property var choices: root.layout ? Edit.addable(root.layout.widgets, root.catalog, modelData) : []
                width: sections.width
                PentadSeparator {
                    visible: section.index > 0
                    width: parent.width
                }
                Item {
                    width: parent.width
                    height: Metrics.settingsRowMinHeight
                    PentadText {
                        anchors.left: parent.left
                        anchors.leftMargin: Metrics.settingsRowInset
                        anchors.right: addBox.left
                        anchors.rightMargin: Metrics.space2
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.zoneLabel(section.modelData)
                        role: "body"
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }
                    PentadComboBox {
                        id: addBox
                        objectName: "layout-studio-add-" + section.modelData
                        visible: section.choices.length > 0 && !root.readOnly
                        anchors.right: parent.right
                        anchors.rightMargin: Metrics.settingsRowInset
                        anchors.verticalCenter: parent.verticalCenter
                        implicitHeight: Metrics.controlSmall
                        fitContent: true
                        fill: Theme.tokens.surfaceOverlay
                        model: [{
                                moduleId: "",
                                name: root.tr("Add a widget")
                            }].concat(section.choices.map(item => ({
                                    moduleId: item.moduleId,
                                    name: root.tr(item.name)
                                })))
                        textRole: "name"
                        valueRole: "moduleId"
                        currentIndex: 0
                        accessibleName: root.tr("Add a widget to {section}", {
                            section: root.zoneLabel(section.modelData)
                        })
                        onActivated: function (index) {
                            const picked = addBox.model[index];
                            if (picked && picked.moduleId)
                                root.add(section.modelData, picked.moduleId);
                            addBox.currentIndex = 0;
                        }
                    }
                }
                PentadText {
                    visible: section.entries.length === 0
                    x: Metrics.settingsRowInset
                    width: parent.width - 2 * Metrics.settingsRowInset
                    bottomPadding: Metrics.space3
                    text: root.tr("Nothing here yet")
                    role: "caption"
                    color: Theme.tokens.textMuted
                }
                Repeater {
                    model: section.entries
                    delegate: Column {
                        id: entryBlock
                        required property var modelData
                        readonly property bool chosen: !!root.selected && root.selected.instanceId === modelData.instanceId && root.selected.zone === section.modelData
                        width: section.width
                        Item {
                            width: parent.width
                            height: entryRow.height
                            // The chosen widget keeps the selected layer under its row.
                            ContinuousSurface {
                                anchors.fill: parent
                                visible: entryBlock.chosen
                                fill: Theme.tokens.layerSelected
                                extent: Metrics.radiusMedium
                            }
                            PentadListRow {
                                id: entryRow
                                objectName: "layout-studio-entry-" + entryBlock.modelData.instanceId
                                width: parent.width
                                iconSource: entryBlock.modelData.icon ? Qt.resolvedUrl("../../assets/icons/" + entryBlock.modelData.icon) : ""
                                title: root.tr(entryBlock.modelData.name)
                                subtitle: entryBlock.modelData.sizes.length > 0 ? root.sizeLabel(entryBlock.modelData.size) : ""
                                Accessible.checked: entryBlock.chosen
                                onActivated: root.choose(entryBlock.modelData.instanceId, section.modelData)
                            }
                        }
                        // The chosen widget: its moves and size, then its card.
                        Column {
                            visible: entryBlock.chosen
                            x: Metrics.settingsRowInset
                            width: parent.width - 2 * Metrics.settingsRowInset
                            topPadding: Metrics.space2
                            bottomPadding: Metrics.space4
                            spacing: Metrics.space3
                            Flow {
                                width: parent.width
                                spacing: Metrics.space2
                                PentadButton {
                                    objectName: "layout-studio-up"
                                    controlHeight: Metrics.controlSmall
                                    text: root.tr("Move up")
                                    requestedEnabled: !root.readOnly && root.peerIndex(entryBlock.modelData, section.entries) > 0
                                    onClicked: root.step(-1)
                                }
                                PentadButton {
                                    objectName: "layout-studio-down"
                                    controlHeight: Metrics.controlSmall
                                    text: root.tr("Move down")
                                    requestedEnabled: !root.readOnly && root.peerIndex(entryBlock.modelData, section.entries) >= 0 && root.peerIndex(entryBlock.modelData, section.entries) < root.peers(entryBlock.modelData, section.entries).length - 1
                                    onClicked: root.step(1)
                                }
                                PentadComboBox {
                                    id: moveBox
                                    objectName: "layout-studio-move"
                                    visible: root.targets().length > 0 && !root.readOnly
                                    implicitHeight: Metrics.controlSmall
                                    fitContent: true
                                    fill: Theme.tokens.surfaceOverlay
                                    model: [{
                                            value: "",
                                            label: root.tr("Move to…")
                                        }].concat(root.targets())
                                    textRole: "label"
                                    valueRole: "value"
                                    currentIndex: 0
                                    accessibleName: root.tr("Move to another section")
                                    onActivated: function (index) {
                                        const picked = moveBox.model[index];
                                        moveBox.currentIndex = 0;
                                        if (picked && picked.value)
                                            root.moveTo(picked.value);
                                    }
                                }
                                PentadSegmented {
                                    objectName: "layout-studio-size"
                                    visible: entryBlock.modelData.sizes.length > 0
                                    width: entryBlock.modelData.sizes.length * 72
                                    height: Metrics.controlSmall
                                    accessibleName: root.tr("Size")
                                    fill: Theme.tokens.surfaceOverlay
                                    enabled: !root.readOnly
                                    options: entryBlock.modelData.sizes.map(size => ({
                                                value: size,
                                                label: root.sizeLabel(size)
                                            }))
                                    value: entryBlock.modelData.size
                                    onActivated: function (value) {
                                        root.apply(Edit.resize(root.layout.widgets, root.catalog, entryBlock.modelData.instanceId, section.modelData, value));
                                    }
                                }
                                PentadButton {
                                    objectName: "layout-studio-remove"
                                    controlHeight: Metrics.controlSmall
                                    variant: "quiet"
                                    text: root.tr("Take off")
                                    requestedEnabled: !root.readOnly
                                    onClicked: root.takeOff()
                                }
                            }
                            // The card's fields are drawn for the desktop's surface, so they sit on it here too.
                            Item {
                                visible: entryBlock.chosen
                                width: parent.width
                                height: cardLoader.height + 2 * Metrics.space4
                                ContinuousSurface {
                                    anchors.fill: parent
                                    fill: Theme.tokens.surface
                                    extent: Metrics.radiusMedium
                                }
                                Loader {
                                    id: cardLoader
                                    x: Metrics.space4
                                    y: Metrics.space4
                                    width: parent.width - 2 * Metrics.space4
                                    height: item ? item.implicitHeight : 0
                                    active: entryBlock.chosen
                                    sourceComponent: WidgetCard {
                                        objectName: "layout-studio-card"
                                        width: parent ? parent.width : 0
                                        services: root.services
                                        session: root.session
                                        catalog: root.catalog
                                        instanceId: entryBlock.modelData.instanceId
                                        readOnly: root.readOnly
                                        onOpenAll: root.openSettings(entryBlock.modelData.instanceId)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        PentadSeparator {
            width: parent.width
        }
        Item {
            width: parent.width
            height: Metrics.settingsRowMinHeight
            PentadText {
                anchors.left: parent.left
                anchors.leftMargin: Metrics.settingsRowInset
                anchors.right: undoButton.left
                anchors.rightMargin: Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                text: root.readOnly ? root.tr("Read only right now") : root.tr("Edit layout does the same on the desktop, and its Undo walks these changes back.")
                role: "caption"
                color: Theme.tokens.textMuted
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            PentadButton {
                id: undoButton
                objectName: "layout-studio-undo"
                anchors.right: parent.right
                anchors.rightMargin: Metrics.settingsRowInset
                anchors.verticalCenter: parent.verticalCenter
                controlHeight: Metrics.controlSmall
                text: root.tr("Undo")
                requestedEnabled: !root.readOnly && !!root.session && root.session.history.length > 0
                onClicked: {
                    if (root.session.undo())
                        root.selected = null;
                }
            }
        }
    }
}
