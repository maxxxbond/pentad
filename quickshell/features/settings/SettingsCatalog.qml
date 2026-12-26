pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import qs.services
import "../../logic/catalog.mjs" as Rules
import "../../logic/game-adapters.mjs" as Adapters

Item {
    id: root
    required property var services
    // Fixtures supply the same page contract without processes or network access.
    readonly property alias detailSheet: details
    property var backend: null
    readonly property var catalog: backend || controller
    property string query: ""
    property string filter: "all"
    property var chosen: null
    property var candidate: null
    property bool installedNow: false
    property string notice: ""
    readonly property var shown: Rules.matching(catalog.entries, query, filter)
    readonly property var current: chosen ? catalog.installed.find(item => item.id === chosen.id && item.kind === chosen.kind) || null : null
    readonly property bool locked: services.preview || services.safeMode
    readonly property bool presented: visible && (!services.settings || services.settings.open === undefined || services.settings.open)
    implicitHeight: body.implicitHeight
    objectName: "settings-panel-catalog"
    function t(source, args) {
        return services.text(source, args);
    }
    function show(entry) {
        chosen = Rules.entryMetadata(entry);
        candidate = null;
        installedNow = false;
        notice = "";
        catalog.problem = "";
        details.open();
    }
    function inspect() {
        const entry = chosen;
        catalog.inspect(entry, function (reply) {
            if (details.opened && root.chosen === entry && reply.ok)
                root.candidate = reply;
        });
    }
    function install() {
        catalog.install(candidate, function (reply) {
            if (reply.ok) {
                root.installedNow = true;
                root.candidate = null;
                root.notice = root.t("Installed");
            } else if (["consent-changed", "expired"].indexOf(reply.reason) >= 0)
                root.candidate = null;
        });
    }
    function permissionText(line) {
        if (line.source)
            return t(line.source, {
                name: line.name || ""
            });
        return t(line.text, line.args);
    }
    function errorText(reason) {
        return t(Rules.reasonText(reason));
    }
    onPresentedChanged: if (!presented)
        details.close()

    Catalog {
        id: controller
        services: root.services
        active: root.presented && !root.backend
    }

    Column {
        id: body
        width: parent.width
        spacing: Metrics.space3
        PentadTextField {
            objectName: "catalog-search"
            width: parent.width
            accessibleName: root.t("Search catalog")
            placeholderText: accessibleName
            onTextChanged: root.query = text
        }
        Flow {
            width: parent.width
            spacing: Metrics.space2
            Repeater {
                model: Rules.filters
                delegate: PentadChip {
                    required property var modelData
                    objectName: "catalog-filter-" + modelData.id
                    text: root.t(modelData.label)
                    checked: root.filter === modelData.id
                    onToggled: root.filter = modelData.id
                }
            }
        }
        PentadText {
            objectName: "catalog-status"
            width: parent.width
            visible: root.locked || root.catalog.loading || root.catalog.offline
            text: root.locked ? root.t("Unavailable in safe mode") : root.catalog.loading ? root.t("Loading…") : root.t("Offline · saved catalog")
            role: "caption"
            color: Theme.tokens.textMuted
        }
        Grid {
            id: grid
            objectName: "catalog-grid"
            width: parent.width
            columns: width >= 840 ? 3 : width >= 520 ? 2 : 1
            spacing: Metrics.settingsCardGap
            Repeater {
                model: root.shown
                delegate: Item {
                    id: card
                    required property var modelData
                    width: Math.max(1, (grid.width - grid.spacing * (grid.columns - 1)) / grid.columns)
                    height: Metrics.controlLarge * 3
                    ContinuousSurface {
                        anchors.fill: parent
                        fill: Theme.tokens.surfaceRaised
                        extent: Metrics.radiusCard
                    }
                    Column {
                        anchors.fill: parent
                        anchors.margins: Metrics.space3
                        spacing: Metrics.space1
                        Row {
                            width: parent.width
                            spacing: Metrics.space2
                            PentadIcon {
                                source: Rules.iconUrl(card.modelData, Qt.resolvedUrl("../../assets/icons/material/"))
                                pixelSize: Metrics.controlSmall
                            }
                            Column {
                                width: parent.width - Metrics.controlSmall - Metrics.space2
                                PentadText {
                                    width: parent.width
                                    text: root.t(card.modelData.name)
                                    solid: true
                                    font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                }
                                PentadText {
                                    width: parent.width
                                    text: card.modelData.author
                                    solid: true
                                    role: "caption"
                                    color: Theme.tokens.textMuted
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                }
                            }
                        }
                        PentadText {
                            width: parent.width
                            text: root.t(card.modelData.summary)
                            role: "caption"
                            color: Theme.tokens.textMuted
                            elide: Text.ElideRight
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                        }
                    }
                    PentadButton {
                        objectName: "catalog-card-" + card.modelData.id
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Metrics.space3
                        controlHeight: Metrics.controlSmall
                        text: root.t(Rules.entryState(card.modelData, root.catalog.installed))
                        accessibleName: root.t("Details for {name}", {
                            name: card.modelData.name
                        })
                        restFill: Theme.tokens.surfaceOverlay
                        onClicked: root.show(card.modelData)
                    }
                }
            }
        }
        PentadText {
            objectName: "catalog-empty"
            visible: !root.catalog.loading && !root.shown.length
            width: parent.width
            text: root.catalog.entries.length ? root.t("Nothing found") : root.t("No catalog entries")
            color: Theme.tokens.textMuted
        }
        PentadButton {
            visible: root.catalog.offline && !root.locked
            controlHeight: Metrics.controlSmall
            text: root.t("Try again")
            onClicked: root.catalog.refresh()
        }
        PentadButton {
            objectName: "catalog-undo"
            visible: !!root.catalog.undoLook
            variant: "quiet"
            text: root.t("Undo")
            requestedEnabled: !root.locked && !root.catalog.pendingSave
            onClicked: root.catalog.undo()
        }
        // Keep installed data packages reachable when an entry leaves the hosted index.
        Repeater {
            model: root.catalog.installed.filter(item => (item.kind === "theme" || item.kind === "translation") && !root.catalog.entries.some(entry => entry.id === item.id && entry.kind === item.kind))
            delegate: PentadButton {
                required property var modelData
                width: Math.min(implicitWidth, body.width)
                controlHeight: Metrics.controlSmall
                text: root.t(modelData.name)
                onClicked: root.show(modelData)
            }
        }
        PentadText {
            visible: root.catalog.problem !== "" && !details.opened
            width: parent.width
            text: root.errorText(root.catalog.problem)
            color: Theme.tokens.error
        }
    }

    PentadPopup {
        id: details
        objectName: "catalog-details"
        parent: Overlay.overlay
        modal: true
        anchors.centerIn: parent
        width: Math.min(parent ? parent.width - Metrics.space4 : root.width, 560)
        height: Math.min(parent ? parent.height - Metrics.space4 : 640, sheet.implicitHeight + 2 * padding)
        padding: Metrics.space4
        onClosed: {
            root.candidate = null;
            if (typeof root.catalog.cancelInspection === "function")
                root.catalog.cancelInspection();
        }
        contentItem: Flickable {
            clip: true
            contentHeight: sheet.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: sheet
                width: parent.width
                spacing: Metrics.space3
                PentadText {
                    width: parent.width
                    role: "title"
                    text: root.chosen ? root.t(root.chosen.name) : ""
                }
                PentadText {
                    width: parent.width
                    text: root.chosen ? root.t(root.chosen.summary) : ""
                }
                PentadText {
                    width: parent.width
                    role: "caption"
                    text: root.chosen ? root.chosen.author + " · " + root.chosen.license : ""
                    color: Theme.tokens.textMuted
                }
                PentadText {
                    width: parent.width
                    role: "caption"
                    text: root.chosen ? root.t("Reviewed commit: {commit}", {
                        commit: root.chosen.commit.slice(0, 7)
                    }) : ""
                    color: Theme.tokens.textMuted
                }
                PentadText {
                    width: parent.width
                    role: "caption"
                    text: root.t("Listed means this commit was reviewed. Install only from people you trust.")
                    color: Theme.tokens.textMuted
                }
                PentadButton {
                    text: root.t("Repository")
                    controlHeight: Metrics.controlSmall
                    variant: "quiet"
                    onClicked: if (root.chosen && Rules.validRepository(root.chosen.url))
                        Qt.openUrlExternally(root.chosen.url)
                }
                Repeater {
                    model: !root.candidate ? [] : root.chosen.kind === "widget" ? root.candidate.lines : root.chosen.kind === "adapter" ? Adapters.permissionLines(root.candidate.permissions) : [
                        {
                            source: "Data only. No code or programs."
                        }
                    ]
                    delegate: PentadText {
                        required property var modelData
                        width: sheet.width
                        text: root.permissionText(modelData)
                    }
                }
                PentadText {
                    visible: !!root.current && !!root.current.local
                    width: parent.width
                    role: "caption"
                    text: root.t("A file you added or edited uses this name. It has been kept.")
                    color: Theme.tokens.textMuted
                }
                PentadText {
                    visible: root.catalog.problem !== "" || root.notice !== ""
                    width: parent.width
                    text: root.catalog.problem !== "" ? root.errorText(root.catalog.problem) : root.notice
                    color: root.catalog.problem !== "" ? Theme.tokens.error : Theme.tokens.textMuted
                }
                Flow {
                    width: parent.width
                    spacing: Metrics.space2
                    PentadButton {
                        objectName: "catalog-install"
                        visible: !root.installedNow && (!root.current || Rules.entryState(root.chosen, root.catalog.installed) === "Update")
                        text: root.candidate ? root.current ? root.t("Update") : root.t("Install") : root.t("Review permissions")
                        variant: "primary"
                        pending: root.catalog.busy
                        requestedEnabled: !root.locked && !(root.current && root.current.local)
                        onClicked: root.candidate ? root.install() : root.inspect()
                    }
                    PentadButton {
                        objectName: "catalog-apply"
                        visible: root.chosen && root.chosen.kind === "theme" && !!root.current && !!root.current.document
                        text: root.t("Apply")
                        requestedEnabled: !root.locked && !root.catalog.pendingSave
                        onClicked: root.catalog.applyTheme(root.current.document)
                    }
                    PentadButton {
                        objectName: "catalog-theme-undo"
                        visible: root.chosen && root.chosen.kind === "theme" && !!root.catalog.undoLook
                        text: root.t("Undo")
                        variant: "quiet"
                        requestedEnabled: !root.locked && !root.catalog.pendingSave
                        onClicked: root.catalog.undo()
                    }
                    PentadButton {
                        objectName: "catalog-language"
                        visible: root.chosen && root.chosen.kind === "translation" && (root.installedNow || !!root.current)
                        text: root.t("Use this language")
                        requestedEnabled: !root.locked && !root.catalog.pendingSave
                        onClicked: root.catalog.switchLanguage(root.chosen.id)
                    }
                    PentadButton {
                        objectName: "catalog-add-to-bar"
                        visible: root.chosen && root.chosen.kind === "widget" && (root.installedNow || !!root.current)
                        text: root.t("Add to the bar")
                        requestedEnabled: !root.locked
                        onClicked: {
                            const settings = root.services.settings;
                            details.close();
                            settings.openPage("widgets");
                            settings.runAction("widgets.add");
                        }
                    }
                    PentadButton {
                        objectName: "catalog-remove"
                        visible: !!root.current && !root.current.local
                        text: root.t("Remove")
                        variant: "danger"
                        requestedEnabled: !root.locked && !root.catalog.busy
                        onClicked: root.catalog.remove(root.chosen, function (reply) {
                            if (reply.ok)
                                details.close();
                        })
                    }
                    PentadButton {
                        text: root.t("Close")
                        variant: "quiet"
                        onClicked: details.close()
                    }
                }
            }
        }
    }
}
