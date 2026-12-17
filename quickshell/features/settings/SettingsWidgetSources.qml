pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/widget-sources.mjs" as Sources

// Settings → Widgets → From a link: install an external widget from a git repository, and update or
// remove the ones installed this way. Looking a link up only downloads and lists what it holds; the
// widget is copied after Install, and is then added from the catalog like any other.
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
    property bool busy: false
    property string problem: ""
    property string notice: ""
    // id → "updating" | "updated" | "current" | a failure reason
    property var rowState: ({})
    objectName: "settings-panel-widget-sources"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function nameOf(id) {
        const entry = root.catalog[id];
        return entry && entry.manifest && entry.manifest.name ? entry.manifest.name : id;
    }
    function setRow(id, state) {
        const next = Object.assign({}, root.rowState);
        next[id] = state;
        root.rowState = next;
    }
    function clearLookup() {
        root.token = "";
        root.candidates = [];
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
            if (root.candidates.length === 0)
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

    onVisibleChanged: if (visible && plugins)
        plugins.refreshSources()
    Component.onCompleted: if (plugins)
        plugins.refreshSources()

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width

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
