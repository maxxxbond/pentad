pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import qs.features.notifications
import qs.plugins
import '../../logic/placement.mjs' as Placement

Item {
    id: root
    required property var services
    required property string outputId
    property bool presented: false
    property string detailsSection: ""
    property string renderedSection: ""
    property real detailProgress: 0
    property var brightness: null
    implicitHeight: parent ? parent.height : 600
    property alias quickSettingsGrid: quickGrid
    property alias quickSettingsDetails: quickDetails
    // The level sliders live in the quick grid and can be hidden there, so these may be null.
    readonly property var brightnessControl: quickGrid.levelControls["brightness"] || null
    readonly property var audioControls: quickGrid.levelControls["audio-output"] || null
    readonly property var microphoneControls: quickGrid.levelControls["audio-input"] || null
    property alias sessionHeader: heading
    readonly property bool organizerCollapsed: services.organizer.document.collapsed
    readonly property real minimumOrganizerHeight: organizerCollapsed ? 40 : 280
    readonly property real preferredOrganizerHeight: organizerCollapsed ? 40 : Math.min(328, Math.max(280, height * 0.40))
    readonly property var rightPlacements: services.plugins
        ? Placement.placementsForSlot(services.config.documents.layout.widgets, services.plugins.catalog, "sidebar-right") : []
    readonly property int headerGap: 12
    // The details view needs room for its list and the password field even when the grid is short.
    readonly property real detailsMinHeight: 384
    readonly property real topPreferredHeight: controls.implicitHeight
        + Math.max(0, detailsMinHeight - controls.implicitHeight) * detailProgress
    readonly property real sectionGap: Metrics.space2
    // Keep the default six rows together. Longer custom grids and widgets still scroll within
    // their viewport; a short display scrolls the sections instead of cutting through a slider.
    readonly property real sixRows: 6 * quickGrid.menuGrid.cellHeight + 5 * quickGrid.menuGrid.spacing
    readonly property real minimumControlsHeight: Math.min(topPreferredHeight, detailsSection !== ""
        ? detailsMinHeight : Math.min(quickGrid.implicitHeight, sixRows))
    readonly property real notificationReserve: quickGrid.editing ? 0 : notificationCenter.minimumViewportHeight
    readonly property real minimumBodyHeight: minimumControlsHeight + notificationReserve + minimumOrganizerHeight + 2 * sectionGap
    readonly property real organizerHeight: Math.min(preferredOrganizerHeight,
        sections.contentHeight - minimumControlsHeight - notificationReserve - 2 * sectionGap)
    readonly property real sectionSpace: Math.max(0, sections.contentHeight - organizerHeight - 2 * sectionGap)
    readonly property real topHeight: {
        const limit = Math.min(topPreferredHeight, Math.max(0, sectionSpace - notificationReserve));
        if (quickGrid.editing || detailProgress > 0 || limit >= quickGrid.implicitHeight) return limit;
        // A taller custom grid gets its own scroll, but at rest don't advertise it with a sliver of a row.
        const grid = quickGrid.menuGrid;
        const row = grid.cellHeight + grid.spacing;
        return Math.max(0, Math.floor((limit + grid.spacing) / row) * row - grid.spacing);
    }
    readonly property real centerHeight: Math.max(0, sectionSpace - topHeight)
    readonly property bool inboxRequested: !!outputId && !!services.notifications && services.notifications.inboxRequest === outputId
    readonly property bool lightingRequested: !!outputId && services.lighting?.setupOutput === outputId
    function revealLightingSetup() {
        if (!presented || !lightingRequested || !services.lighting.takeSetup(outputId)) return;
        openDetails("lighting");
    }
    onLightingRequestedChanged: if (lightingRequested) Qt.callLater(root.revealLightingSetup)
    objectName: "right-control-center"

    function syncBrightness() { brightness = outputId ? services.brightnessFor(outputId) : null; }
    // Pages opened from inside a details page, so Back returns to the page they came from.
    property var detailsTrail: []
    function openDetails(section) {
        detailsTrail = [];
        showDetails(section);
    }
    function openSubDetails(section) {
        if (detailsSection === "" || section === detailsSection) return;
        detailsTrail = detailsTrail.concat([detailsSection]);
        showDetails(section);
    }
    function backFromDetails() {
        if (!detailsTrail.length) { closeDetails(); return; }
        const previous = detailsTrail[detailsTrail.length - 1];
        detailsTrail = detailsTrail.slice(0, -1);
        showDetails(previous);
    }
    function showDetails(section) {
        quickGrid.finishEdit();
        renderedSection = section;
        detailsSection = section;
        sections.contentY = 0;
        topScroll.contentY = 0;
        detailProgress = 1;
    }
    function closeDetails() {
        detailsTrail = [];
        if (detailsSection === "session" && services.session) services.session.cancel();
        detailsSection = "";
        detailProgress = 0;
        if (Theme.tokens.reducedMotion) renderedSection = "";
    }
    function revealRequestedInbox() {
        if (!presented || !inboxRequested || sections.height <= 0 || notificationCenter.height <= 0) return;
        const top = notificationCenter.y;
        const visibleHeight = Math.min(notificationCenter.height, notificationCenter.minimumViewportHeight, sections.height);
        if (top < sections.contentY || top + visibleHeight > sections.contentY + sections.height) {
            sections.cancelFlick();
            sections.contentY = Math.max(0, Math.min(top, sections.contentHeight - sections.height));
        }
        notificationCenter.showInboxStart();
        services.notifications.takeInboxRequest(outputId);
    }
    onInboxRequestedChanged: if (inboxRequested) Qt.callLater(root.revealRequestedInbox)
    onOutputIdChanged: Qt.callLater(syncBrightness)
    Component.onCompleted: syncBrightness()
    onPresentedChanged: if (presented) {
        sections.contentY = 0;
        if (inboxRequested) Qt.callLater(root.revealRequestedInbox);
        if (lightingRequested) Qt.callLater(root.revealLightingSetup);
    } else {
        quickGrid.finishEdit();
        if (services.session) services.session.cancel();
    }
    Component.onDestruction: if (services.session) services.session.cancel()
    Behavior on detailProgress {
        enabled: !Theme.tokens.reducedMotion
        NumberAnimation {
            duration: Motion.short
            easing.type: Motion.easeStandard
            onStopped: if (root.detailsSection === "" && root.detailProgress === 0) root.renderedSection = ""
        }
    }

    Connections {
        target: root.services.quickSettings
        ignoreUnknownSignals: true
        function onTailscaleFallbackRequested() { quickGrid.openTailscale(); }
    }

    SessionHeader {
        id: heading
        x: 12; y: 8
        width: Math.max(0, root.width - 24)
        height: implicitHeight
        services: root.services
        editing: quickGrid.editing
        onDetailsRequested: function(section) { root.openDetails(section); }
        onEditRequested: {
            if (quickGrid.editing) { quickGrid.finishEdit(); return; }
            if (root.detailsSection !== "") root.closeDetails();
            sections.contentY = 0;
            topScroll.contentY = 0;
            quickGrid.beginEdit();
        }
    }

    Flickable {
        id: sections
        objectName: "control-center-sections-scroll"
        y: heading.y + heading.height + root.headerGap
        width: root.width
        height: Math.max(0, root.height - y - root.sectionGap)
        clip: true
        contentWidth: width
        contentHeight: Math.max(height, root.minimumBodyHeight)
        onHeightChanged: if (root.inboxRequested) Qt.callLater(root.revealRequestedInbox)
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {
            implicitWidth: 4
            policy: sections.interactive ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
        }
    }

    Flickable {
        id: topScroll
        parent: sections.contentItem
        objectName: "control-center-controls-scroll"
        x: 12
        y: 0
        width: Math.max(0, root.width - 24)
        height: root.topHeight
        clip: true
        contentWidth: width
        contentHeight: stage.height
        boundsBehavior: Flickable.StopAtBounds
        interactive: root.detailsSection === "" && contentHeight > height
        // In the panel's right margin, beside the controls rather than over them: over them it took
        // the press meant for the resize handle on a control's right corner while editing.
        ScrollBar.vertical: ScrollBar {
            parent: topScroll.parent
            x: topScroll.x + topScroll.width + 2
            y: topScroll.y
            height: topScroll.height
            implicitWidth: 8
            policy: ScrollBar.AsNeeded
        }
        Item {
            id: stage
            width: topScroll.width
            height: root.topPreferredHeight
            Column {
                id: controls
                width: stage.width
                spacing: Metrics.space2
                enabled: root.detailsSection === ""
                visible: root.detailProgress < 1
                opacity: 1 - root.detailProgress
                scale: 1 - 0.07 * root.detailProgress
                transformOrigin: Item.Top
                layer.enabled: !Theme.tokens.reducedMotion && root.detailProgress > 0
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blurMax: 8
                    blur: root.detailProgress * 0.5
                }
                QuickSettingsGrid {
                    id: quickGrid
                    objectName: "control-center-quick-grid"
                    width: controls.width
                    services: root.services
                    brightness: root.brightness
                    onDetailsRequested: function(section) { root.openDetails(section); }
                }
                DeviceBatteryList {
                    width: controls.width
                    services: root.services
                }
                PhoneDevice {
                    width: controls.width
                    services: root.services
                    outputId: root.outputId
                    presented: root.presented
                }
                Column {
                    id: rightWidgets
                    width: controls.width
                    spacing: Metrics.space2
                    visible: root.rightPlacements.length > 0
                    Repeater {
                        model: root.rightPlacements
                        delegate: Item {
                            id: framed
                            required property var modelData
                            readonly property real frameInset: modelData.frame.margin + modelData.frame.padding
                            width: rightWidgets.width
                            height: rightHost.implicitHeight + 2 * frameInset
                            WidgetSurface {
                                kind: framed.modelData.frame.background
                                x: framed.modelData.frame.margin
                                y: framed.modelData.frame.margin
                                width: parent.width - 2 * framed.modelData.frame.margin
                                height: parent.height - 2 * framed.modelData.frame.margin
                                radius: Metrics.radiusCard
                            }
                            PluginHost {
                                id: rightHost
                                x: framed.frameInset
                                y: framed.frameInset
                                width: parent.width - 2 * framed.frameInset
                                height: implicitHeight
                                instanceId: framed.modelData.instanceId
                                moduleId: framed.modelData.moduleId
                                settings: framed.modelData.settings
                                registry: root.services.plugins
                                services: root.services
                                context: ({slot: "sidebar-right", outputId: root.outputId,
                                    compact: false, preview: root.services.preview,
                                    presented: root.presented && root.detailsSection === "",
                                    placementZone: framed.modelData.zone, placementSize: framed.modelData.size})
                            }
                        }
                    }
                }
            }
            ContinuousSurface {
                id: detailSurface
                width: stage.width
                height: Math.max(0, 72 + (topScroll.height - 72) * root.detailProgress)
                extent: 20
                fill: Theme.tokens.surfaceRaised
                clipContent: true
                visible: root.renderedSection !== "" && root.detailProgress > 0
                enabled: root.detailsSection !== ""
                opacity: root.detailProgress
                scale: 0.94 + 0.06 * root.detailProgress
                transformOrigin: Item.Top
                QuickSettingsDetails {
                    id: quickDetails
                    anchors.fill: parent
                    anchors.margins: Metrics.space3
                    services: root.services
                    presented: root.presented && root.detailsSection !== ""
                    section: root.renderedSection
                    onBackRequested: root.backFromDetails()
                    onPageRequested: function(section) { root.openSubDetails(section); }
                    onTrayscaleRequested: quickGrid.openTailscale()
                }
            }
        }
    }

    NotificationCenter {
        id: notificationCenter
        parent: sections.contentItem
        objectName: "control-center-notifications"
        x: 12
        y: topScroll.y + topScroll.height + root.sectionGap
        width: Math.max(0, root.width - 24)
        height: root.centerHeight
        onYChanged: if (root.inboxRequested) Qt.callLater(root.revealRequestedInbox)
        onHeightChanged: if (root.inboxRequested) Qt.callLater(root.revealRequestedInbox)
        services: root.services
        outputId: root.outputId
        presented: root.presented
    }

    PanelOrganizer {
        id: organizer
        parent: sections.contentItem
        x: 12
        y: sections.contentHeight - height
        width: Math.max(0, root.width - 24)
        height: root.organizerHeight
        services: root.services
        organizer: root.services.organizer
        onCalendarOpened: root.services.popups.closeSurface("right", root.outputId)
    }
}
