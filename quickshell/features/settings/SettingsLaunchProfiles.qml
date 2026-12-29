pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/launch-profile-view.mjs" as LaunchProfiles
import "../../logic/wallpaper.mjs" as Paths

// One opt-in and reusable profiles; ordinary application routes remain in Network → Applications.
// A profile is a launch choice, not a way to move an already-running window into a tunnel.
Column {
    id: root
    objectName: "settings-panel-launch-profiles"
    required property var services
    readonly property var links: services.networkSettings?.links || null
    readonly property var routes: links?.routes || ({})
    readonly property bool writable: !!links && links.writable && !links.saving && routes.ok === true
    readonly property bool active: routes.experimental === true
    readonly property var rows: LaunchProfiles.profileRows(routes, t)
    property string editing: ""
    property var editingRevision: null
    property string submitted: ""
    property string failure: ""
    property bool consoleBusy: false
    property var life: ({alive: true})
    readonly property string type: LaunchProfiles.kinds[kind.currentIndex] || "proxy"
    readonly property bool needsTarget: type !== "sandbox"
    spacing: Metrics.space2
    readonly property real inset: Metrics.settingsRowInset
    readonly property real innerWidth: Math.max(0, width - 2 * inset)
    function t(source, args) { return services.text(source, args); }
    function edit(id) {
        if (!writable) return;
        const row = routes.profiles?.[id];
        editing = id || "+";
        editingRevision = routes.revision;
        name.text = row?.name || "";
        kind.currentIndex = Math.max(0, LaunchProfiles.kinds.indexOf(row?.kind));
        target.text = row?.target || "";
        failure = "";
    }
    function save() {
        if (!writable || !active || !editing || !name.text.trim() || (needsTarget && !target.text.trim())) return;
        if (routes.revision !== editingRevision) {
            failure = t("Profile changed. Open the editor again."); return;
        }
        let id = editing;
        if (id === "+") {
            id = "profile-" + Date.now();
            while (routes.profiles?.[id]) id += "-1";
        }
        submitted = id;
        failure = "";
        links.save({profileId: id, profile: {name: name.text.trim(), kind: type, target: needsTarget ? target.text.trim() : ""}});
    }
    function chooseFile() {
        if (!services.filePicker || type !== "wireguard") return;
        const owner = life, token = editing;
        services.filePicker.pick({ title: t("VPN profile"), multiple: false, filters: [t("WireGuard profiles (*.conf)")],
            done: function(result) {
                if (!owner.alive || root.editing !== token || root.type !== "wireguard" || !result?.ok || !result.uris?.length) return;
                try { target.text = Paths.fileUrlToPath(result.uris[0]); } catch (error) { target.text = ""; }
            } });
    }
    Component.onCompleted: links?.load()
    Component.onDestruction: life.alive = false
    Connections {
        target: root.links
        function onSavingChanged() {
            if (root.links.saving || !root.submitted) return;
            Qt.callLater(() => {
                if (!root.links || root.links.saving || !root.submitted) return;
                if (root.links.saveFailed) root.failure = root.t("Could not save. Check the profile and try again.");
                else if (root.links.routes?.profiles?.[root.submitted]) root.editing = "";
                root.submitted = "";
            });
        }
    }

    component EditActions: Flow {
        id: actions
        required property var profile
        spacing: Metrics.space1
        readonly property real naturalWidth: editAction.implicitWidth + removeAction.implicitWidth + spacing + (actions.profile.kind === "vm" ? consoleAction.implicitWidth + spacing : 0)
        PentadButton {
            id: editAction
            controlHeight: Metrics.controlSmall
            text: root.t("Edit"); objectName: "launch-profile-edit-" + actions.profile.id
            variant: "quiet"
            requestedEnabled: root.writable && !root.editing && !root.consoleBusy
            onClicked: root.edit(actions.profile.id)
        }
        PentadButton {
            id: removeAction
            controlHeight: Metrics.controlSmall
            text: root.t("Remove"); variant: "quiet"
            requestedEnabled: root.writable && !root.editing && !root.consoleBusy
            onClicked: root.links.save({profileId: actions.profile.id, profile: null})
        }
        PentadButton {
            id: consoleAction
            controlHeight: Metrics.controlSmall
            restFill: Theme.tokens.surfaceOverlay
            visible: actions.profile.kind === "vm"
            text: root.t("Open VM console")
            requestedEnabled: root.writable && actions.profile.ready && !root.consoleBusy
                && typeof root.links?.launchVm === "function"
            onClicked: {
                root.consoleBusy = true; root.failure = "";
                const owner = root.life;
                root.links.launchVm(actions.profile.id, reply => {
                    if (!owner.alive) return;
                    root.consoleBusy = false;
                    if (!reply.ok) root.failure = LaunchProfiles.reasonText(reply.reason, root.t);
                }, root.routes.revision);
            }
        }
    }

    Column {
        objectName: "settings-section-fields"
        width: root.width
        SettingsRow {
            width: root.width
            label: root.t("Launch profiles in Spotlight")
            iconSource: Qt.resolvedUrl("../../assets/icons/material/shield-symbolic.svg")
            PentadToggle {
                objectName: "launch-profiles-toggle"
                accessibleName: root.t("Launch profiles in Spotlight")
                requestedEnabled: root.writable
                checked: root.active
                onClicked: {
                    root.links.save({experimental: checked});
                    checked = Qt.binding(() => root.active);
                }
            }
        }
    }
    PentadText {
        x: root.inset; width: root.innerWidth; role: "caption"; color: Theme.tokens.textMuted
        text: root.t("Choose a proxy, VPN or offline sandbox when opening an app. This applies to a new process, never an existing window.")
        wrapMode: Text.WordWrap
    }
    PentadText {
        x: root.inset; width: root.innerWidth; role: "caption"; color: Theme.tokens.error
        visible: root.routes.ok === false || !!root.links?.saveFailed
        text: root.links?.saveFailed ? root.t("Could not save. Check the profile and try again.")
            : root.t("Could not read application routes.")
        wrapMode: Text.WordWrap
    }
    Column {
        visible: root.active
        x: root.inset; width: root.innerWidth
        spacing: Metrics.space2
        Item {
            id: header
            width: parent.width
            readonly property bool stacked: heading.implicitWidth + headerActions.naturalWidth + Metrics.space3 > width
            height: stacked ? heading.implicitHeight + Metrics.space2 + headerActions.implicitHeight
                : Math.max(heading.implicitHeight, headerActions.implicitHeight)
            PentadText {
                id: heading
                y: header.stacked ? 0 : (header.height - height) / 2
                width: header.stacked ? parent.width : Math.max(0, parent.width - headerActions.width - Metrics.space3)
                text: root.t("Saved launch profiles"); role: "section"; font.weight: Font.Medium
                wrapMode: Text.WordWrap
            }
            Flow {
                id: headerActions
                x: header.stacked ? 0 : parent.width - width
                y: header.stacked ? heading.height + Metrics.space2 : (header.height - height) / 2
                width: Math.min(naturalWidth, parent.width)
                readonly property real naturalWidth: refresh.implicitWidth + add.implicitWidth + spacing
                spacing: Metrics.space1
                PentadButton {
                    id: refresh
                    objectName: "launch-profiles-refresh"
                    text: root.t("Refresh")
                    controlHeight: Metrics.controlSmall
                    variant: "quiet"
                    requestedEnabled: root.writable && !root.consoleBusy
                    onClicked: root.links.load()
                }
                PentadButton {
                    id: add
                    objectName: "launch-profile-add"
                    text: root.t("Add")
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.surfaceOverlay
                    requestedEnabled: root.writable && !root.editing && !root.consoleBusy
                    onClicked: root.edit("")
                }
            }
        }
        PentadText {
            width: parent.width; visible: root.rows.length === 0 && !root.editing
            role: "caption"; color: Theme.tokens.textMuted
            text: root.t("Add a profile once, then choose it from any app in Spotlight.")
            wrapMode: Text.WordWrap
        }
        ContinuousSurface {
            width: parent.width; height: editor.implicitHeight + 2 * Metrics.space3
            extent: Metrics.radiusCard; fill: Theme.tokens.surface; clipContent: false
            visible: !!root.editing
            Column {
                id: editor
                x: Metrics.space3; y: Metrics.space3; width: parent.width - 2*x
                spacing: Metrics.space2
                PentadText {
                    text: root.editing === "+" ? root.t("New launch profile") : root.t("Edit launch profile")
                    role: "section"; font.weight: Font.Medium
                }
                PentadTextField {
                    id: name; objectName: "launch-profile-name"
                    width: parent.width; fill: Theme.tokens.surfaceOverlay
                    placeholderText: root.t("Profile name"); accessibleName: placeholderText
                    maximumLength: 80; enabled: root.writable
                }
                PentadComboBox {
                    id: kind; objectName: "launch-profile-kind"
                    width: parent.width; fill: Theme.tokens.surfaceOverlay
                    model: LaunchProfiles.kinds.map(value => LaunchProfiles.kindLabel(value, root.t))
                    accessibleName: root.t("Profile type"); enabled: root.writable
                    onActivated: target.text = ""
                }
                Row {
                    width: parent.width; spacing: Metrics.space2; visible: root.needsTarget
                    PentadTextField {
                        id: target; objectName: "launch-profile-target"
                        width: Math.max(0, parent.width - (fileChoice.visible ? fileChoice.width + parent.spacing : 0))
                        fill: Theme.tokens.surfaceOverlay; enabled: root.writable
                        placeholderText: root.type === "wireguard" ? root.t("Absolute path to a WireGuard profile")
                            : root.type === "tailscale" ? root.t("Tailscale exit node IP address")
                            : root.type === "vm" ? root.t("Libvirt domain name") : root.t("Proxy URL without credentials")
                        accessibleName: placeholderText
                    }
                    PentadButton {
                        id: fileChoice
                        visible: root.type === "wireguard" && !!root.services.filePicker
                        text: root.t("Choose…"); requestedEnabled: root.writable && !root.services.filePicker?.busy
                        onClicked: root.chooseFile()
                    }
                }
                PentadText {
                    width: parent.width; role: "caption"; color: Theme.tokens.textMuted
                    text: root.type === "proxy" ? root.t("Only apps that support proxy environment variables use this proxy.")
                        : root.type === "sandbox" ? root.t("Starts a supported Wayland app offline, with a temporary home and no session bus.")
                        : root.type === "vm" ? root.t("Opens a running VM console. It does not install or launch the selected app inside the VM.")
                        : root.t("A failed VPN launch never falls back to the ordinary network. Supported browsers open a fresh profile without existing cookies.")
                    wrapMode: Text.WordWrap
                }
                Flow {
                    width: parent.width; spacing: Metrics.space2
                    PentadButton {
                        objectName: "launch-profile-save"
                        text: root.t("Save"); variant: "primary"
                        pending: !!root.submitted
                        requestedEnabled: root.writable && !!name.text.trim() && (!root.needsTarget || !!target.text.trim())
                        onClicked: root.save()
                    }
                    PentadButton {
                        text: root.t("Cancel"); variant: "quiet"
                        requestedEnabled: root.writable; onClicked: { root.editing = ""; root.failure = ""; }
                    }
                }
            }
        }
        Repeater {
            model: root.rows
            delegate: Item {
                id: profileRow
                required property var modelData
                objectName: "launch-profile-row-" + modelData.id
                width: root.innerWidth
                readonly property bool compact: width < Math.max(360, controls.naturalWidth + 240)
                height: content.implicitHeight + 2 * Metrics.space2
                Rectangle {
                    anchors.top: parent.top
                    width: parent.width; height: 1
                    color: Theme.tokens.outline
                }
                Column {
                    id: content
                    y: Metrics.space2; width: parent.width
                    spacing: Metrics.space1
                    Row {
                        width: parent.width; spacing: Metrics.space2
                        PentadIcon {
                            anchors.verticalCenter: titleBlock.verticalCenter
                            pixelSize: Metrics.panelIcon
                            source: Qt.resolvedUrl("../../assets/icons/" + LaunchProfiles.iconPath(profileRow.modelData.kind))
                            color: profileRow.modelData.ready ? Theme.tokens.accent : Theme.tokens.textMuted
                        }
                        Column {
                            id: titleBlock
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - Metrics.panelIcon - parent.spacing - (compactControls.visible ? 0 : controls.width + parent.spacing))
                            spacing: Metrics.space1
                            PentadText {
                                width: parent.width; text: profileRow.modelData.name
                                font.weight: Font.Medium; textFormat: Text.PlainText
                                elide: Text.ElideRight; wrapMode: Text.NoWrap
                            }
                            PentadText {
                                width: parent.width; role: "caption"; color: Theme.tokens.textMuted
                                text: profileRow.modelData.label
                            }
                            PentadText {
                                width: parent.width; visible: !!text; text: profileRow.modelData.detail
                                color: Theme.tokens.textMuted; role: "caption"; wrapMode: Text.WordWrap
                            }
                        }
                        EditActions {
                            id: controls
                            visible: !profileRow.compact
                            width: naturalWidth
                            anchors.verticalCenter: parent.verticalCenter
                            profile: profileRow.modelData
                        }
                    }
                    EditActions {
                        id: compactControls
                        visible: profileRow.compact
                        width: parent.width
                        profile: profileRow.modelData
                    }
                }
            }
        }
        PentadText {
            width: parent.width; visible: !!root.failure
            text: root.failure; role: "caption"; color: Theme.tokens.error; wrapMode: Text.WordWrap
        }
        PentadButton {
            text: LaunchProfiles.needsTailscaleSetup(root.rows) ? root.t("Set up isolated Tailscale") : root.t("Manage default application routes")
            controlHeight: Metrics.controlSmall
            width: Math.min(implicitWidth, parent.width)
            variant: "quiet"; requestedEnabled: !!root.services.settings
            onClicked: root.services.settings.openField("network", "appRoutes")
        }
    }
}
