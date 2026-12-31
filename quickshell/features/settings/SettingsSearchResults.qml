pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/hub-settings.mjs" as HubSettings
import "../../logic/settings-catalog.mjs" as Catalog
import "../../logic/settings-search.mjs" as Search
import "../../logic/settings-groups.mjs" as Groups

Item {
    id: root
    required property var services
    signal searchCleared()
    readonly property string query: services.settings.query
    readonly property var pageFrame: Groups.settingsFrame(width, Metrics)
    // Build the translated index only while searching, not once per keystroke or at shell startup.
    readonly property bool searchActive: query.trim() !== ""
    readonly property var searchIndex: searchActive ? Search.compileSearch(Catalog.pages, services.i18n) : []
    readonly property var results: searchActive ? Search.searchCompiled(searchIndex, query) : []
    readonly property var groupsModel: {
        const byPage = {};
        const order = [];
        for (const hit of results) {
            if (!byPage[hit.pageId]) {
                byPage[hit.pageId] = { pageId: hit.pageId, hits: [] };
                order.push(hit.pageId);
            }
            byPage[hit.pageId].hits.push(hit);
        }
        return order.map(function(id) {
            const page = Catalog.pages.find(function(entry) { return entry.id === id; });
            return {
                pageId: id,
                label: page ? root.services.text(page.label) : id,
                hits: byPage[id].hits,
            };
        });
    }

    function open(pageId, tabId) {
        services.settings.openPage(pageId, tabId);
        services.settings.setQuery("");
    }
    function destinationLabel(tab) {
        const labels = {
            now: "Now",
            games: "Games",
            replays: "Replays",
            stats: "Stats",
        };
        return tab ? services.text("Game hub") + " › " + services.text(labels[tab]) : "";
    }
    // Open the surface that owns the setting.
    function openHit(hit, target) {
        if (target.kind === "hub" && services.instantReplay) {
            services.settings.setQuery("");
            services.instantReplay.openHubSettings(target.tab);
            return;
        }
        if (hit.key === "openScreenshotSettings" && services.screenshot
                && services.settings.runAction("screenshots.open")) {
            services.settings.setQuery("");
            return;
        }
        open(hit.pageId, hit.tabId);
        if (target.kind === "tool") services.settings.toolRequest = target.tool;
        if (target.kind !== "hub") services.settings.fieldRequest = hit.key;
    }

    // One hint for the whole list; result labels and hit areas never change size.
    PentadHint {
        id: destinationHint
        objectName: "settings-result-destination-hint"
        property var trigger: null
        parent: trigger || root
        text: trigger ? trigger.destinationLabel : ""
        shown: !!trigger && trigger.visible && trigger.hubTab !== "" && (trigger.hovered || trigger.visualFocus)
    }

    Column {
        id: empty
        objectName: "settings-search-empty"
        visible: root.query !== "" && root.results.length === 0
        anchors.centerIn: parent
        width: Math.min(root.pageFrame.width, Metrics.settingsHalfMin)
        spacing: Metrics.space2

        PentadText {
            width: parent.width
            role: "section"
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            text: root.services.text("No matching settings")
        }
        // The field can be hidden on the rail. Keep the failed query in view and never
        // interpret it as rich text; a very long query must not widen the page.
        PentadText {
            objectName: "settings-search-empty-query"
            width: parent.width
            color: Theme.tokens.textMuted
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideMiddle
            text: root.query
        }
        PentadButton {
            objectName: "settings-search-clear"
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.services.text("Clear search")
            onClicked: {
                root.services.settings.setQuery("");
                root.searchCleared();
            }
        }
    }

    PentadScrollView {
        anchors.fill: parent
        visible: root.results.length > 0
        contentWidth: availableWidth
        clip: true
        Column {
            id: list
            x: root.pageFrame.x
            width: root.pageFrame.width
            topPadding: Metrics.space5
            bottomPadding: Metrics.space5
            spacing: Metrics.space5
            Repeater {
                model: root.groupsModel
                delegate: Column {
                    id: group
                    required property var modelData
                    width: list.width
                    spacing: Metrics.space2
                    // The page name, as the caption above a section card: like a section's caption
                    // it starts on the rows' leading line, and so do the hits.
                    PentadText {
                        width: parent.width
                        leftPadding: Metrics.settingsRowInset
                        rightPadding: Metrics.settingsRowInset
                        text: group.modelData.label
                        font.weight: Font.Medium
                        textFormat: Text.PlainText
                        role: "caption"
                        color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                    ContinuousSurface {
                        id: resultCard
                        width: parent.width
                        height: hitColumn.implicitHeight + 2 * Metrics.space1
                        fill: Theme.tokens.surfaceRaised
                        extent: Metrics.radiusCard
                    Column {
                        id: hitColumn
                        x: Metrics.space1
                        y: Metrics.space1
                        width: resultCard.width - 2 * Metrics.space1
                        spacing: 0
                    Repeater {
                        model: group.modelData.hits
                        delegate: Button {
                            id: hit
                            required property var modelData
                            readonly property var target: HubSettings.hitTarget(Catalog.pages, modelData)
                            readonly property bool hubDestination: target.kind === "hub" && !!root.services.instantReplay
                            readonly property string hubTab: hubDestination ? target.tab : ""
                            readonly property string destinationLabel: root.destinationLabel(hubTab)
                            onHoveredChanged: if (hovered && hubTab !== "") destinationHint.trigger = hit
                            onVisualFocusChanged: if (visualFocus && hubTab !== "") destinationHint.trigger = hit
                            objectName: "settings-result-" + modelData.pageId + "-" + modelData.key
                            width: hitColumn.width
                            implicitHeight: Metrics.settingsRowMinHeight
                            leftPadding: Metrics.settingsRowInset - hitColumn.x
                            rightPadding: Metrics.settingsRowInset - hitColumn.x
                            focusPolicy: Qt.StrongFocus
                            hoverEnabled: true
                            text: Search.resultLabel(modelData, root.services.text)
                            Accessible.name: group.modelData.label + ": " + hit.text
                            Accessible.description: destinationLabel
                            Accessible.role: Accessible.Button
                            onClicked: root.openHit(modelData, target)
                            // The usual state layers, concentric with the card: its radius less the inset.
                            background: ContinuousSurface {
                                fill: Qt.alpha(Theme.tokens.text, hit.down ? Metrics.statePressed
                                    : hit.hovered ? Metrics.stateHover : 0)
                                edge: hit.visualFocus ? Theme.tokens.accent : "transparent"
                                edgeWidth: Metrics.focusRing
                                extent: Metrics.radiusCard - Metrics.space1
                                Behavior on fill {
                                    enabled: !Theme.tokens.reducedMotion
                                    ColorAnimation {
                                        duration: Motion.short
                                        easing.type: Motion.easeStandard
                                    }
                                }
                            }
                            contentItem: PentadText {
                                text: hit.text
                                rightPadding: hit.hubTab !== "" ? Metrics.panelIcon + Metrics.space2 : 0
                                Accessible.ignored: true
                                PentadIcon {
                                    objectName: hit.target.tab === "replays"
                                        ? "settings-replay-destination"
                                        : "settings-" + (hit.target.tab || "local") + "-destination"
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: hit.hubTab !== ""
                                    source: visible ? Qt.resolvedUrl("../../assets/icons/material/stash/open-in-new-symbolic.svg") : ""
                                    pixelSize: Metrics.panelIcon
                                    color: Theme.tokens.textMuted
                                }
                                textFormat: Text.PlainText
                                verticalAlignment: Text.AlignVCenter
                                wrapMode: Text.NoWrap
                                elide: Text.ElideRight
                            }
                        }
                    }
                    }
                    }
                }
            }
        }
    }
}
