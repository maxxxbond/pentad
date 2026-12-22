pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/settings-widget-flow.mjs" as WidgetFlow
import "../../logic/pentads.mjs" as Pentads

// One card per installed widget. New cards add directly; a widget already placed offers
// its existing settings and a separate Add another action. No change until the user adds.
FocusScope {
    id: root
    required property var services
    readonly property var layoutDocument: services.config.documents.layout || ({})
    readonly property var placements: Array.isArray(layoutDocument.widgets) ? layoutDocument.widgets : []
    readonly property var registry: {
        services.plugins.revision;
        return WidgetFlow.registryFromCatalog(services.plugins.catalog).slice().sort(function(a, b) {
            return String(a.name || a.id).localeCompare(String(b.name || b.id));
        });
    }
    readonly property var syntheticItem: ({ key: "widgets", kind: "select", control: "options", document: "layout", path: "widgets" })
    property string pendingRequest: ""
    property string pendingInstance: ""
    readonly property bool busy: pendingRequest !== ""
    readonly property real padding: Metrics.space5
    readonly property real gap: 8
    readonly property int columns: sheet.width >= 640 ? 3 : sheet.width >= 420 ? 2 : 1
    readonly property real cardHeight: 5 * Metrics.space6
    readonly property alias repeater: cards
    signal cancelled()

    function t(source, args) { return services.text(source, args); }
    function dismiss() { cancelled(); services.settings.flow = ""; }
    function manifestOf(id) {
        const entry = services.plugins.catalog ? services.plugins.catalog[id] : null;
        return entry && entry.manifest ? entry.manifest : null;
    }
    function zonesFor(entry) {
        const manifest = manifestOf(entry.id);
        if (manifest && Array.isArray(manifest.pentads) && manifest.pentads.length) return manifest.pentads;
        return Pentads.zonesForSlots(entry.allowedSlots);
    }
    function zoneLabel(zones) {
        return zones.map(function(id) {
            const zone = Pentads.zoneOf(id);
            return zone ? root.t(zone.label) : id;
        }).join(" · ");
    }
    function compactZones(zones) {
        if (zones.length < 2) return zoneLabel(zones);
        const menu = zones.some(function(zone) { return zone === "left-menu" || zone === "right-menu"; });
        const bar = zones.some(function(zone) { return zone === "left" || zone === "center" || zone === "right"; });
        return menu ? (bar ? t("Bar and side menus") : t("Both side menus")) : t("Bar sections");
    }
    function instancesFor(entry) {
        return placements.filter(function(placement) { return placement.moduleId === entry.id; });
    }
    function manageExisting(entry) {
        if (busy) return;
        const existing = instancesFor(entry);
        if (existing.length === 1) {
            if (services.settings.openWidget(existing[0].instanceId))
                services.settings.flow = "";
        } else if (existing.length > 1) {
            services.settings.openPage("widgets");
        }
    }
    // The slot of the first supported section, so the widget shows up where its manifest says first.
    function firstSlot(entry) {
        const zones = zonesFor(entry);
        const owned = Pentads.slotsFor(zones.slice(0, 1));
        return owned.find(function(slot) { return entry.allowedSlots.indexOf(slot) >= 0; }) || entry.allowedSlots[0];
    }
    function add(entry) {
        if (busy) return false;
        const placement = WidgetFlow.buildPlacement({ moduleId: entry.id, slot: firstSlot(entry),
            settings: Object.assign({}, entry.defaults),
            existing: placements.map(function(placement) { return placement.instanceId; }) });
        const requestId = services.settings.commit(syntheticItem, placements.concat([placement]));
        if (requestId === "") return false;
        pendingRequest = requestId;
        pendingInstance = placement.instanceId;
        return true;
    }

    Connections {
        target: root.services.config
        function onCommandFinished(requestId, result) {
            if (requestId !== root.pendingRequest) return;
            root.pendingRequest = "";
            const instance = root.pendingInstance;
            root.pendingInstance = "";
            if (result && result.ok) {
                // Open the page first: clearing the flow unloads this sheet at once.
                root.services.settings.openWidget(instance);
                root.services.settings.flow = "";
            }
        }
    }

    focus: true
    activeFocusOnTab: false
    // Focus stays on the sheet so Esc works; a focus ring appears only once Tab reaches a card.
    Component.onCompleted: forceActiveFocus()
    Keys.onEscapePressed: function(event) { root.dismiss(); event.accepted = true; }

    Rectangle {
        id: scrim
        anchors.fill: parent
        color: Qt.alpha(Theme.tokens.surface, 0.72)
        // Tap handlers see every tap passively, so a tap on a card also lands here:
        // only a tap outside the sheet dismisses it.
        TapHandler {
            onTapped: function(eventPoint) {
                const local = sheet.mapFromItem(scrim, eventPoint.position.x, eventPoint.position.y);
                if (!sheet.contains(Qt.point(local.x, local.y))) root.dismiss();
            }
        }
    }

    ContinuousSurface {
        id: sheet
        anchors.centerIn: parent
        width: Math.max(1, Math.min(760, root.width - 32))
        height: Math.max(1, Math.min(560, root.height - 32))
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusPopover
        Accessible.role: Accessible.Dialog
        Accessible.name: root.t("Add a widget")

        Item {
            id: header
            x: root.padding
            y: 0
            width: parent.width - 2 * root.padding
            height: 64
            PentadText {
                anchors.left: parent.left
                anchors.right: closeButton.left
                anchors.rightMargin: Metrics.space3
                anchors.verticalCenter: parent.verticalCenter
                text: root.t("Add a widget")
                textFormat: Text.PlainText
                role: "title"
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                Accessible.role: Accessible.Heading
            }
            PentadButton {
                id: closeButton
                objectName: "add-widget-close"
                anchors.right: parent.right
                anchors.rightMargin: -4
                anchors.verticalCenter: parent.verticalCenter
                iconSource: Qt.resolvedUrl("../../assets/icons/material/close-symbolic.svg")
                iconSize: Metrics.panelIcon
                controlHeight: Metrics.controlSmall
                implicitWidth: Metrics.controlSmall
                accessibleName: root.t("Close")
                background: Rectangle {
                    radius: width / 2
                    color: closeButton.down ? Theme.tokens.surfaceOverlay : closeButton.hovered ? Theme.tokens.layerHover : "transparent"
                    border.width: closeButton.visualFocus ? Metrics.focusRing : 0
                    border.color: Theme.tokens.accent
                }
                onClicked: root.dismiss()
            }
        }

        PentadScrollView {
            id: scroll
            objectName: "widget-pick-scroll"
            x: 0
            y: header.height
            width: parent.width
            height: Math.max(0, parent.height - header.height)
            contentWidth: availableWidth
            clip: true
            Item {
                id: grid
                x: root.padding
                width: Math.max(0, scroll.availableWidth - 2 * root.padding)
                readonly property real cardWidth: Math.max(1, Math.floor((width - root.gap * (root.columns - 1)) / root.columns))
                readonly property int rowCount: Math.ceil(Math.max(1, root.registry.length) / root.columns)
                implicitHeight: rowCount * root.cardHeight + (rowCount - 1) * root.gap + root.padding
                Repeater {
                    id: cards
                    model: root.registry
                    delegate: Item {
                        id: card
                        required property int index
                        required property var modelData
                        readonly property var zones: root.zonesFor(modelData)
                        readonly property int added: root.instancesFor(modelData).length
                        readonly property var record: root.services.plugins.catalog[modelData.id]
                        readonly property string rawLabel: String(modelData.name || modelData.id)
                        readonly property string label: record && record.builtin ? root.t(rawLabel) : rawLabel
                        readonly property string purpose: WidgetFlow.widgetDescription(record)
                        objectName: "widgetPick_" + modelData.id
                        x: (index % root.columns) * (grid.cardWidth + root.gap)
                        y: Math.floor(index / root.columns) * (root.cardHeight + root.gap)
                        width: grid.cardWidth
                        height: root.cardHeight
                        Accessible.role: Accessible.Grouping
                        Accessible.name: label
                        Accessible.description: root.zoneLabel(card.zones)

                        // Cards sit one tonal step below the sheet; focus is the only edge.
                        ContinuousSurface {
                            anchors.fill: parent
                            fill: newHover.hovered || newTap.pressed ? Theme.tokens.surfaceOverlay : Theme.tokens.surface
                            edge: newTarget.visualFocus ? Theme.tokens.accent : "transparent"
                            edgeWidth: Metrics.focusRing
                            extent: Metrics.radiusCard
                            opacity: root.busy ? Metrics.stateDisabled : 1
                            Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                        }
                        SettingsPlacementArt {
                            id: art
                            x: Metrics.space3
                            y: Metrics.space3
                            zones: card.zones
                            Accessible.ignored: true
                        }

                        Column {
                            x: Metrics.space3
                            anchors.top: art.bottom
                            anchors.topMargin: Metrics.space2
                            width: parent.width - 2 * Metrics.space3
                            PentadText {
                                objectName: "widgetPickName"
                                width: parent.width
                                text: card.label
                                textFormat: Text.PlainText
                                solid: true
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            PentadText {
                                objectName: "widgetPickPurpose"
                                width: parent.width
                                visible: text !== ""
                                text: root.t(card.purpose)
                                textFormat: Text.PlainText
                                solid: true
                                role: "caption"
                                color: Theme.tokens.textMuted
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            PentadText {
                                width: parent.width
                                text: root.compactZones(card.zones)
                                textFormat: Text.PlainText
                                solid: true
                                role: "caption"
                                font.weight: Font.Medium
                                color: Theme.tokens.textMuted
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                        }

                        // A new widget can still be added directly. Existing cards instead have
                        // separate, named actions and their face no longer inserts a placement.
                        Control {
                            id: newTarget
                            objectName: "widgetPickDirectAdd"
                            anchors.fill: parent
                            visible: card.added === 0
                            enabled: !root.busy
                            activeFocusOnTab: visible
                            Accessible.role: Accessible.Button
                            Accessible.name: root.t("Add {name}", { name: card.label })
                            Accessible.onPressAction: if (visible && enabled) root.add(card.modelData)
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    if (!event.isAutoRepeat)
                                        root.add(card.modelData);
                                    event.accepted = true;
                                }
                            }
                            HoverHandler {
                                id: newHover
                                enabled: newTarget.visible && newTarget.enabled
                                cursorShape: Qt.PointingHandCursor
                            }
                            TapHandler {
                                id: newTap
                                enabled: newTarget.visible && newTarget.enabled
                                onTapped: eventPoint => {
                                    // The technical ID is a sibling action, never a request to add.
                                    if (moduleInfo.contains(moduleInfo.mapFromItem(newTarget, eventPoint.position)))
                                        return;
                                    newTarget.forceActiveFocus(Qt.MouseFocusReason);
                                    root.add(card.modelData);
                                }
                            }
                            PentadIcon {
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.margins: Metrics.space3
                                source: Qt.resolvedUrl("../../assets/icons/material/controls/add-symbolic.svg")
                                pixelSize: Metrics.panelIcon
                                color: Theme.tokens.textMuted
                                Accessible.ignored: true
                            }
                        }

                        PentadInfoButton {
                            id: moduleInfo
                            objectName: "widgetPickModule"
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: Metrics.space3
                            helpText: card.modelData.id + (card.zones.length > 0 ? "\n" + root.zoneLabel(card.zones) : "")
                            accessibleName: root.t("Module ID")
                        }
                        Rectangle {
                            id: addedBadge
                            objectName: "widgetPickCount"
                            visible: card.added > 0
                            anchors.right: moduleInfo.left
                            anchors.rightMargin: Metrics.space1
                            anchors.verticalCenter: moduleInfo.verticalCenter
                            width: Math.max(height, badgeText.implicitWidth + Metrics.space2)
                            height: Metrics.space5
                            radius: Metrics.radiusPill
                            color: Theme.tokens.surfaceOverlay
                            Accessible.role: Accessible.StaticText
                            Accessible.name: card.added === 1 ? root.t("Added") : root.t("Added ×{count}", { count: card.added })
                            PentadText {
                                id: badgeText
                                anchors.centerIn: parent
                                text: String(card.added)
                                role: "caption"
                                color: Theme.tokens.textMuted
                                Accessible.ignored: true
                            }
                        }

                        Row {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: Metrics.space3
                            visible: card.added > 0
                            spacing: Metrics.space1
                            PentadButton {
                                id: manage
                                objectName: "widgetPickManage"
                                controlHeight: Metrics.controlSmall
                                text: parent.width >= 6 * Metrics.controlSmall ? root.t("Manage") : ""
                                width: text === "" ? controlHeight : Math.floor((parent.width - Metrics.space1) * 0.46)
                                iconSource: text === "" ? Qt.resolvedUrl("../../assets/icons/material/controls/settings-symbolic.svg") : ""
                                accessibleName: root.t("Manage existing {name}", { name: card.label })
                                requestedEnabled: !root.busy
                                onClicked: root.manageExisting(card.modelData)

                                PentadHint {
                                    text: manage.enabled ? root.t("Manage existing") : ""
                                    shown: manage.enabled && (manage.hovered || manage.visualFocus)
                                }
                            }
                            PentadButton {
                                objectName: "widgetPickAddAnother"
                                controlHeight: Metrics.controlSmall
                                width: parent.width - manage.width - Metrics.space1
                                text: root.t("Add another")
                                accessibleName: root.t("Add another {name}", { name: card.label })
                                requestedEnabled: !root.busy
                                onClicked: root.add(card.modelData)
                            }
                        }
                    }
                }
                PentadText {
                    visible: root.registry.length === 0
                    anchors.centerIn: parent
                    text: root.t("No widgets are installed.")
                    textFormat: Text.PlainText
                    color: Theme.tokens.textMuted
                }
            }
        }
    }
}
