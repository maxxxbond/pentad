pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/layout-share.mjs" as LayoutShare
import "../../logic/widget-sources.mjs" as Sources
import "../../logic/widget-requires.mjs" as Requires

// Settings → Widgets → From a link: install an external widget from a git repository, and update or
// remove the ones installed this way. Looking a link up only downloads and lists what it holds; the
// widget is copied after Install, and is then added from the catalog like any other. A shared layout
// in the repository (pentad-layout.json) is offered too: Apply arranges the sections once every widget
// it names is installed, through the layout editor's session, so Edit layout can undo it. A widget whose
// manifest names programs it needs (`requires`) and that are missing gets a row here with Install,
// which asks for the password through polkit and runs pacman.
Item {
    id: root
    required property var services
    readonly property var plugins: services.plugins || null
    readonly property var catalog: {
        if (plugins)
            plugins.revision;
        return plugins ? plugins.catalog : ({});
    }
    readonly property var installed: plugins ? plugins.sources : []
    readonly property bool locked: !plugins || services.safeMode || services.preview
    property string token: ""
    property var candidates: []
    // Shared layouts the lookup found (logic/widget-sources.mjs layoutsFrom). They stay listed while
    // the widgets they need are installed one by one.
    property var layouts: []
    property bool busy: false
    property string problem: ""
    property string notice: ""
    // id → "updating" | "updated" | "current" | a failure reason
    property var rowState: ({})
    // Widgets with missing programs (logic/widget-requires.mjs).
    readonly property var missing: Requires.missingRequirements(root.catalog, plugins ? plugins.commandsPresent : ({}))
    // id → "installing" | a failure reason
    property var installState: ({})
    objectName: "settings-panel-widget-sources"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function nameOf(id) {
        const entry = root.catalog[id];
        return entry && entry.manifest && entry.manifest.name ? entry.manifest.name : id;
    }
    function setInstall(id, state) {
        const next = Object.assign({}, root.installState);
        next[id] = state;
        root.installState = next;
    }
    function installPrograms(item) {
        if (root.locked || !item.packages.length || root.installState[item.id] === "installing")
            return;
        root.setInstall(item.id, "installing");
        root.plugins.installPackages(item.packages, reply => root.setInstall(item.id, reply.ok ? "" : reply.reason || "failed"));
    }
    function needsText(item) {
        const names = item.missing.map(entry => entry.command).join(", ");
        return item.required ? root.t("Needs {programs}", {
            programs: names
        }) : root.t("Works better with {programs}", {
            programs: names
        });
    }
    function needsHelp(item) {
        const state = root.installState[item.id] || "";
        if (state !== "" && state !== "installing")
            return root.t(Requires.installReasonText(state));
        const purposes = item.missing.filter(entry => entry.purpose !== "").map(entry => entry.command + ": " + entry.purpose);
        const manual = item.manual.length ? root.t("Install {programs} yourself; no package is named for them.", {
            programs: item.manual.join(", ")
        }) : "";
        return purposes.concat(manual ? [manual] : []).join(" · ");
    }
    function setRow(id, state) {
        const next = Object.assign({}, root.rowState);
        next[id] = state;
        root.rowState = next;
    }
    function clearLookup() {
        root.token = "";
        root.candidates = [];
        root.layouts = [];
        root.problem = "";
        root.notice = "";
    }
    function lookUp() {
        if (root.busy || root.locked)
            return;
        root.clearLookup();
        const submitted = linkField.text;
        const link = Sources.parseLink(submitted);
        if (!Sources.validLink(link.url)) {
            root.problem = "invalid-url";
            return;
        }
        root.busy = true;
        root.plugins.inspectSource(link.url, link.ref, function (reply) {
            root.busy = false;
            if (linkField.text !== submitted || root.locked)
                return;
            if (!reply.ok || typeof reply.token !== "string" || !reply.token) {
                root.problem = reply.reason || "failed";
                return;
            }
            root.candidates = Sources.candidatesFrom(reply, root.catalog, link.path);
            root.layouts = Sources.layoutsFrom(reply);
            if (root.candidates.length === 0 && root.layouts.length === 0)
                root.problem = "no-widget";
            else
                root.token = reply.token;
        });
    }
    function install(candidate) {
        if (root.busy || root.locked || !root.token || !candidate || candidate.problem)
            return;
        root.busy = true;
        root.problem = "";
        root.plugins.installSource(root.token, candidate.path, candidate.installed, function (reply) {
            root.busy = false;
            if (!reply.ok) {
                if (reply.reason === "expired")
                    root.clearLookup();
                root.problem = reply.reason || "failed";
                return;
            }
            root.candidates = [];
            root.token = "";
            linkField.text = "";
            root.notice = candidate.installed ? root.t("{name} was replaced. Restart the shell to load the new version.", {
                name: candidate.name
            }) : root.t("{name} is installed. Add it from the catalog above.", {
                name: candidate.name
            });
        });
    }

    // What a shared layout still needs before it can be applied, in words.
    function layoutHelp(shared) {
        if (!shared.ok)
            return root.t("This file is not a layout Pentad can read.") + (shared.errors.length ? " " + shared.errors.join("; ") : "");
        const missing = LayoutShare.missingWidgets(shared.layout, root.catalog);
        if (!missing.length)
            return root.t("Puts its widgets on the bar and in the menus. Edit layout can undo it.");
        return root.t("Install first: {widgets}", {
            widgets: missing.map(item => item.source ? item.moduleId + " (" + item.source.url + ")" : item.moduleId).join(", ")
        });
    }
    function applyLayout(shared) {
        const session = root.services.settings.layoutSession();
        if (root.locked || !shared.ok || !session || !session.writable || LayoutShare.missingWidgets(shared.layout, root.catalog).length)
            return;
        const result = LayoutShare.applyLayout(session.layout.widgets, root.catalog, shared.layout);
        if (result.widgets === session.layout.widgets || session.apply(result.widgets))
            root.notice = root.t("{name} is in place. Edit layout can undo it.", {
                name: shared.name
            });
        else
            root.problem = "failed";
    }

    // A widget that appears or changes may ask for other programs; look them up once a burst settles.
    onCatalogChanged: if (root.visible)
        commandsLookup.restart()
    Timer {
        id: commandsLookup
        interval: 300
        onTriggered: if (root.visible && root.plugins)
            root.plugins.refreshCommands()
    }

    onVisibleChanged: if (root.visible && root.plugins) {
        root.plugins.refreshSources();
        root.plugins.refreshCommands();
    }
    Component.onCompleted: if (root.plugins) {
        root.plugins.refreshSources();
        root.plugins.refreshCommands();
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width

        // ---- programs widgets need ----
        Repeater {
            model: root.locked ? [] : root.missing
            delegate: SettingsRow {
                id: needsRow
                required property var modelData
                readonly property string installStatus: root.installState[modelData.id] || ""
                width: rows.width
                label: root.t("{name}: {needs}", {
                    name: modelData.name,
                    needs: root.needsText(modelData)
                })
                helpText: root.needsHelp(modelData)
                error: installStatus !== "" && installStatus !== "installing"
                PentadButton {
                    objectName: "settings-widget-requires-install-" + needsRow.modelData.id
                    visible: needsRow.modelData.packages.length > 0
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.surfaceOverlay
                    pending: needsRow.installStatus === "installing"
                    text: root.t("Install")
                    accessibleName: root.t("Install {packages}", {
                        packages: needsRow.modelData.packages.join(", ")
                    })
                    requestedEnabled: !root.locked && needsRow.installStatus !== "installing"
                    onClicked: root.installPrograms(needsRow.modelData)
                }
            }
        }

        // ---- installed from a link ----
        Repeater {
            model: root.installed
            delegate: SettingsRow {
                id: sourceRow
                required property var modelData
                readonly property string updateState: root.rowState[modelData.id] || ""
                width: rows.width
                label: root.nameOf(modelData.id)
                helpText: modelData.url + (modelData.path ? " · " + modelData.path : "")
                error: updateState !== "" && ["updating", "updated", "current"].indexOf(updateState) < 0
                Row {
                    spacing: Metrics.space2
                    PentadText {
                        anchors.verticalCenter: parent.verticalCenter
                        wrapMode: Text.NoWrap
                        color: sourceRow.error ? Theme.tokens.error : Theme.tokens.textMuted
                        text: sourceRow.updateState === "updated" ? root.t("Updated, restart to load") : sourceRow.updateState === "current" ? root.t("Up to date") : sourceRow.error ? root.t("Could not update") : Sources.shortCommit(sourceRow.modelData.commit)
                    }
                    PentadButton {
                        objectName: "settings-widget-source-remove-" + sourceRow.modelData.id
                        anchors.verticalCenter: parent.verticalCenter
                        controlHeight: Metrics.controlSmall
                        variant: "quiet"
                        text: root.t("Remove")
                        requestedEnabled: !root.locked && sourceRow.updateState !== "updating"
                        onClicked: root.plugins.removeSource(sourceRow.modelData.id)
                    }
                    PentadButton {
                        objectName: "settings-widget-source-update-" + sourceRow.modelData.id
                        anchors.verticalCenter: parent.verticalCenter
                        controlHeight: Metrics.controlSmall
                        restFill: Theme.tokens.surfaceOverlay
                        pending: sourceRow.updateState === "updating"
                        text: root.t("Update")
                        requestedEnabled: !root.locked
                        onClicked: {
                            const id = sourceRow.modelData.id;
                            root.setRow(id, "updating");
                            root.plugins.updateSource(id, reply => root.setRow(id, !reply.ok ? reply.reason || "failed" : reply.changed ? "updated" : "current"));
                        }
                    }
                }
            }
        }

        // ---- install ----
        SettingsRow {
            width: rows.width
            label: root.t("Link")
            helpText: root.t("A public git repository, or a folder of one on GitHub, GitLab or Codeberg. Widgets run with your user's rights and no sandbox, so install only from people you trust.")
            Row {
                spacing: Metrics.space2
                PentadTextField {
                    capsule: Metrics.settingsFieldCapsule
                    id: linkField
                    objectName: "settings-widget-source-link"
                    // As wide as a settings field and a half: a repository link is long.
                    width: Math.round(Metrics.settingsFieldWidth * 1.5)
                    implicitHeight: Metrics.controlSmall
                    fill: Theme.tokens.surfaceOverlay
                    placeholderText: "https://github.com/…"
                    accessibleName: root.t("Link")
                    error: root.problem === "invalid-url" || root.problem === "not-found"
                    enabled: !root.busy && !root.locked
                    onAccepted: root.lookUp()
                    onTextEdited: root.clearLookup()
                }
                PentadButton {
                    id: lookButton
                    objectName: "settings-widget-source-look-up"
                    controlHeight: Metrics.controlSmall
                    variant: "primary"
                    pending: root.busy && root.candidates.length === 0
                    text: root.t("Look up")
                    requestedEnabled: !root.locked && !root.busy && linkField.text.trim() !== ""
                    onClicked: root.lookUp()
                }
            }
        }
        Repeater {
            model: root.candidates
            delegate: SettingsRow {
                id: candidateRow
                required property var modelData
                width: rows.width
                label: modelData.version ? root.t("{name} {version}", {
                    name: modelData.name,
                    version: modelData.version
                }) : modelData.name
                helpText: modelData.problem !== "" ? root.t(Sources.reasonText(modelData.problem)) + (modelData.errors.length ? " " + modelData.errors.join("; ") : "") : modelData.id + (modelData.path ? " · " + modelData.path : "")
                error: modelData.problem !== ""
                PentadButton {
                    objectName: "settings-widget-source-install-" + candidateRow.modelData.id
                    controlHeight: Metrics.controlSmall
                    variant: "primary"
                    pending: root.busy
                    text: candidateRow.modelData.installed ? root.t("Replace") : root.t("Install")
                    requestedEnabled: !root.locked && !root.busy && candidateRow.modelData.problem === ""
                    onClicked: root.install(candidateRow.modelData)
                }
            }
        }
        Repeater {
            model: root.layouts
            delegate: SettingsRow {
                id: layoutRow
                required property var modelData
                readonly property bool ready: modelData.ok && LayoutShare.missingWidgets(modelData.layout, root.catalog).length === 0
                width: rows.width
                label: root.t("Layout: {name}", {
                    name: modelData.name
                })
                helpText: root.layoutHelp(modelData)
                error: !modelData.ok
                PentadButton {
                    objectName: "settings-widget-source-layout-" + layoutRow.modelData.path
                    controlHeight: Metrics.controlSmall
                    variant: "primary"
                    text: root.t("Apply")
                    accessibleName: root.t("Apply {name}", {
                        name: layoutRow.modelData.name
                    })
                    requestedEnabled: !root.locked && !root.busy && layoutRow.ready
                    onClicked: root.applyLayout(layoutRow.modelData)
                }
            }
        }
        SettingsRow {
            visible: root.problem !== "" || root.notice !== ""
            width: rows.width
            label: root.problem !== "" ? root.t(Sources.reasonText(root.problem)) : root.notice
            error: root.problem !== ""
        }
        SettingsRow {
            visible: root.services.safeMode
            width: rows.width
            label: root.t("Safe mode does not load or install external widgets.")
        }
    }
}
