pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/game-adapters.mjs" as Adapters

// Settings → Games → Automatic highlights → Game adapters (services/GameAdapters.qml).
//
// The installed adapters, each with a switch, Update, Remove and, after an update, the way back to
// the version before. Below, a link to install a new one: looking it up downloads it and lists
// everything it may do, and Install installs exactly that. An update that wants to do more lists
// only what is new and waits for Allow.
Item {
    id: root
    required property var services
    readonly property var adapters: services.gameAdapters || null
    readonly property var installed: adapters ? adapters.adapters : []
    readonly property bool locked: !adapters || services.safeMode || services.preview
    property var candidate: null
    property bool busy: false
    property string problem: ""
    property string notice: ""
    // id → "updating" | "updated" | "current" | "consent" | a failure reason
    property var rowState: ({})
    // id → the update reply that waits for Allow
    property var pendingConsent: ({})
    objectName: "settings-panel-game-adapters"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function lineText(line) {
        return root.t(line.text, line.args);
    }
    function setRow(id, state) {
        const next = Object.assign({}, root.rowState);
        next[id] = state;
        root.rowState = next;
    }
    function setConsent(id, reply) {
        const next = Object.assign({}, root.pendingConsent);
        if (reply)
            next[id] = reply;
        else
            delete next[id];
        root.pendingConsent = next;
    }
    function statusText(entry, state) {
        if (state === "updated")
            return root.t("Updated");
        if (state === "current")
            return root.t("Up to date");
        if (state === "consent")
            return root.t("The new version asks for more");
        if (state && state !== "updating")
            return root.t(Adapters.reasonText(state));
        const running = root.adapters && root.adapters.runProblems[entry.id];
        if (running)
            return root.t(Adapters.reasonText(running));
        if (entry.problem)
            return root.t(Adapters.reasonText(entry.problem));
        if (entry.setup === "game-missing")
            return root.t(Adapters.reasonText("game-missing"));
        const lines = Adapters.permissionLines(entry.permissions).slice(0, -1).filter(line => line.text !== "Can save clips from instant replay");
        const parts = lines.map(root.lineText);
        if (entry.local)
            parts.unshift(root.t("Added by hand"));
        return parts.join(" · ");
    }
    function lookUp() {
        if (root.busy || root.locked)
            return;
        const link = linkField.text.trim();
        if (!Adapters.validLink(link)) {
            root.problem = "invalid-url";
            return;
        }
        root.busy = true;
        root.problem = "";
        root.notice = "";
        root.candidate = null;
        root.adapters.inspect(link, "", function (reply) {
            root.busy = false;
            if (!reply.ok) {
                root.problem = reply.reason || "failed";
                return;
            }
            root.candidate = reply;
        });
    }
    function install() {
        const chosen = root.candidate;
        if (!chosen)
            return;
        root.busy = true;
        root.problem = "";
        root.adapters.install(chosen.token, chosen.hash, !!chosen.installed && !chosen.installed.local, function (reply) {
            root.busy = false;
            if (!reply.ok) {
                root.problem = reply.reason || "failed";
                return;
            }
            root.candidate = null;
            linkField.text = "";
            root.notice = reply.setup === "game-missing" ? root.t("{name} is installed. It sets the game up once the game is installed.", {
                name: chosen.manifest.name
            }) : root.t("{name} is installed. Start the game again if it is open.", {
                name: chosen.manifest.name
            });
        });
    }
    function update(id) {
        root.setRow(id, "updating");
        root.adapters.update(id, function (reply) {
            if (!reply.ok) {
                root.setRow(id, reply.reason || "failed");
            } else if (reply.needsConsent) {
                root.setConsent(id, reply);
                root.setRow(id, "consent");
            } else {
                root.setRow(id, reply.changed ? "updated" : "current");
            }
        });
    }
    function allow(id) {
        const reply = root.pendingConsent[id];
        if (!reply)
            return;
        root.setRow(id, "updating");
        root.adapters.install(reply.token, reply.hash, true, function (done) {
            root.setConsent(id, null);
            root.setRow(id, done.ok ? "updated" : done.reason || "failed");
        });
    }

    onVisibleChanged: if (visible && adapters)
        adapters.refresh()

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width

        // ---- installed ----
        Repeater {
            model: root.installed
            delegate: Column {
                id: entry
                required property var modelData
                readonly property string status: root.rowState[modelData.id] || ""
                readonly property var consent: root.pendingConsent[modelData.id] || null
                width: rows.width
                SettingsRow {
                    width: rows.width
                    label: entry.modelData.version ? root.t("{name} {version}", {
                        name: entry.modelData.name || entry.modelData.id,
                        version: entry.modelData.version
                    }) : (entry.modelData.name || entry.modelData.id)
                    helpText: root.statusText(entry.modelData, entry.status)
                    error: !!entry.modelData.problem || (entry.status !== "" && ["updating", "updated", "current", "consent"].indexOf(entry.status) < 0) || !!(root.adapters && root.adapters.runProblems[entry.modelData.id])
                    Row {
                        spacing: Metrics.space2
                        PentadButton {
                            objectName: "settings-game-adapter-back-" + entry.modelData.id
                            visible: entry.modelData.previous !== "" && !entry.modelData.local
                            anchors.verticalCenter: parent.verticalCenter
                            controlHeight: Metrics.controlSmall
                            variant: "quiet"
                            text: root.t("Back to {version}", {
                                version: entry.modelData.previous
                            })
                            requestedEnabled: !root.locked && entry.status !== "updating"
                            onClicked: root.adapters.rollback(entry.modelData.id, reply => root.setRow(entry.modelData.id, reply.ok ? "" : reply.reason || "failed"))
                        }
                        PentadButton {
                            objectName: "settings-game-adapter-remove-" + entry.modelData.id
                            visible: !entry.modelData.local
                            anchors.verticalCenter: parent.verticalCenter
                            controlHeight: Metrics.controlSmall
                            variant: "quiet"
                            text: root.t("Remove")
                            requestedEnabled: !root.locked && entry.status !== "updating"
                            onClicked: root.adapters.remove(entry.modelData.id)
                        }
                        PentadButton {
                            objectName: "settings-game-adapter-update-" + entry.modelData.id
                            visible: !entry.modelData.local
                            anchors.verticalCenter: parent.verticalCenter
                            controlHeight: Metrics.controlSmall
                            restFill: Theme.tokens.surfaceOverlay
                            pending: entry.status === "updating"
                            text: root.t("Update")
                            requestedEnabled: !root.locked && entry.consent === null
                            onClicked: root.update(entry.modelData.id)
                        }
                        PentadToggle {
                            objectName: "settings-game-adapter-enabled-" + entry.modelData.id
                            anchors.verticalCenter: parent.verticalCenter
                            implicitHeight: Metrics.controlSmall
                            accessibleName: root.t("Use {name}", {
                                name: entry.modelData.name || entry.modelData.id
                            })
                            checked: entry.modelData.enabled === true
                            requestedEnabled: !root.locked && !entry.modelData.problem
                            onToggled: root.adapters.setEnabled(entry.modelData.id, checked)
                        }
                    }
                }
                // An update that wants to do more: only what is new, and Allow.
                Repeater {
                    model: entry.consent ? Adapters.addedLines(entry.consent.added) : []
                    delegate: SettingsRow {
                        required property var modelData
                        width: rows.width
                        label: root.t("New: {permission}", {
                            permission: root.lineText(modelData)
                        })
                    }
                }
                SettingsRow {
                    visible: entry.consent !== null
                    width: rows.width
                    label: entry.consent ? root.t("Version {version} asks for this. Nothing changes until you allow it.", {
                        version: entry.consent.manifest.version
                    }) : ""
                    Row {
                        spacing: Metrics.space2
                        PentadButton {
                            controlHeight: Metrics.controlSmall
                            variant: "quiet"
                            text: root.t("Not now")
                            onClicked: {
                                root.setConsent(entry.modelData.id, null);
                                root.setRow(entry.modelData.id, "");
                            }
                        }
                        PentadButton {
                            objectName: "settings-game-adapter-allow-" + entry.modelData.id
                            controlHeight: Metrics.controlSmall
                            variant: "primary"
                            text: root.t("Allow and update")
                            requestedEnabled: !root.locked
                            onClicked: root.allow(entry.modelData.id)
                        }
                    }
                }
            }
        }

        // ---- install ----
        SettingsRow {
            width: rows.width
            label: root.t("Install from a link")
            helpText: root.t("A game adapter has no code: Pentad listens and reads for it, and shows everything it may do before installing. Updates that want more ask again.")
            Row {
                spacing: Metrics.space2
                PentadTextField {
                    id: linkField
                    capsule: Metrics.settingsFieldCapsule
                    objectName: "settings-game-adapter-link"
                    width: Math.round(Metrics.settingsFieldWidth * 1.5)
                    implicitHeight: Metrics.controlSmall
                    fill: Theme.tokens.surfaceOverlay
                    placeholderText: "https://github.com/…"
                    accessibleName: root.t("Link")
                    error: root.problem === "invalid-url" || root.problem === "not-found"
                    enabled: !root.busy && !root.locked
                    onAccepted: root.lookUp()
                    onTextChanged: if (root.problem !== "")
                        root.problem = ""
                }
                PentadButton {
                    objectName: "settings-game-adapter-look-up"
                    controlHeight: Metrics.controlSmall
                    variant: "primary"
                    pending: root.busy && root.candidate === null
                    text: root.t("Look up")
                    requestedEnabled: !root.locked && !root.busy && linkField.text.trim() !== ""
                    onClicked: root.lookUp()
                }
            }
        }
        // What the adapter found at the link may do, line by line, then Install.
        SettingsRow {
            visible: root.candidate !== null
            width: rows.width
            label: root.candidate ? root.t("{name} {version}", {
                name: root.candidate.manifest.name,
                version: root.candidate.manifest.version
            }) : ""
            helpText: root.candidate ? (root.candidate.manifest.description ? root.candidate.manifest.description + " · " : "") + root.candidate.url + " · " + Adapters.shortCommit(root.candidate.commit) : ""
            PentadButton {
                objectName: "settings-game-adapter-install"
                controlHeight: Metrics.controlSmall
                variant: "primary"
                pending: root.busy
                text: root.candidate && root.candidate.installed ? root.t("Replace") : root.t("Install")
                requestedEnabled: !root.locked && !root.busy && !(root.candidate && root.candidate.installed && root.candidate.installed.local)
                onClicked: root.install()
            }
        }
        Repeater {
            model: root.candidate ? Adapters.permissionLines(root.candidate.permissions) : []
            delegate: SettingsRow {
                required property var modelData
                width: rows.width
                label: root.lineText(modelData)
            }
        }
        SettingsRow {
            visible: root.problem !== "" || root.notice !== ""
            width: rows.width
            label: root.problem !== "" ? root.t(Adapters.reasonText(root.problem)) : root.notice
            error: root.problem !== ""
        }
        SettingsRow {
            visible: root.services.safeMode
            width: rows.width
            label: root.t("Safe mode does not run or install game adapters.")
        }
    }
}
