pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/spotlight-personalization.mjs" as Targets
import "../../logic/spotlight-saved-actions.mjs" as Model

// A saved action is one typed reference. Saving or editing never runs it.
Item {
    id: root
    required property var services
    readonly property var config: services.config || null
    readonly property var spotlight: services.spotlight || null
    readonly property var document: config?.documents.spotlight || ({})
    readonly property var games: (spotlight?.sources || []).some(source => source.id === "games") ? spotlight?.sourceItems.games || [] : []
    readonly property var apps: spotlight?.catalog || []
    readonly property var commands: spotlight?.commands || []
    readonly property var targets: Targets.aliasEditorTargets(apps, games, commands)
    readonly property var actions: document.savedActions || []
    readonly property var available: actions.length ? Model.compileSavedActions(actions, apps, games, commands).byId : new Map()
    readonly property bool writable: !!config && !services.preview && !services.safeMode
        && config.documentStates.spotlight?.kind === "ready" && !config.writing.spotlight && !pendingId
    property string pendingId: ""
    property bool editing: false
    property var original: null
    property string draftId: ""
    property var chosenTarget: null
    readonly property var filePicker: services.filePicker || null
    readonly property bool ownPickerBusy: filePicker?.busy === true && filePicker.request?.owner === root
    property string targetType: "local"
    readonly property bool web: targetType === "url"
    readonly property bool location: Model.isLocationKind(targetType)
    property string chosenLocation: ""
    property int pickerGeneration: 0
    property bool alive: true
    property bool showHome: true
    property string problem: ""
    implicitHeight: rows.implicitHeight
    objectName: "settings-panel-spotlight-saved-actions"

    function t(source, args) { return services.text(source, args); }
    function targetText(target) {
        const match = target?.label ? target : targets.find(item => Targets.targetKey(item) === Targets.targetKey(target));
        return match ? match.label + " · " + (match.kind === "game" ? t("Steam game")
            : match.kind === "command" ? t("Command") : t("Application")) : target?.id || "";
    }
    function cancelLocationPicker() {
        pickerGeneration++;
        if (filePicker?.request?.owner === root) filePicker.cancel();
    }
    function chooseLocation() {
        if (!alive || !visible || !writable || !editing || !location || !filePicker || filePicker.busy) return false;
        const generation = ++pickerGeneration, id = draftId, type = targetType;
        problem = "";
        return filePicker.pick({ owner:root, title:t(type === "reveal-folder" ? "Choose a folder" : "Choose a file"),
            multiple:false, directory:type === "reveal-folder", done:reply => {
                if (!root.alive || !root.visible || !root.editing || !root.writable
                    || generation !== root.pickerGeneration || id !== root.draftId || type !== root.targetType) return;
                const target = reply.ok && reply.uris?.length === 1 ? Model.localReference(reply.uris[0]) : null;
                if (target) { root.chosenLocation = target.uri; root.problem = ""; }
                else if (!reply.cancelled) root.problem = "location-picker";
            } });
    }
    function changeType(type) {
        if (targetType === type) return;
        cancelLocationPicker();
        chosenLocation = "";
        targetType = type;
        problem = "";
    }
    Component.onDestruction: { alive = false; cancelLocationPicker(); }
    onVisibleChanged: if (!visible) cancelLocationPicker()
    function start(item) {
        if (!writable || ownPickerBusy) return;
        cancelLocationPicker();
        original = item ? JSON.stringify(item) : null;
        // An identity is generated once per draft, not on each edit/save attempt.
        draftId = item?.id || "shortcut-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 12);
        targetType = item?.target?.kind === "url" ? "url" : Model.isLocationKind(item?.target?.kind) ? item.target.kind : "local";
        chosenTarget = web || location ? null : item?.target || null;
        chosenLocation = location ? item.target.uri : "";
        showHome = item ? item.home : true;
        nameField.text = item?.label || "";
        urlField.text = web ? item.target.url : "";
        filterField.text = "";
        problem = "";
        editing = true;
        nameField.forceActiveFocus();
    }
    function saveEdit(remove, item) {
        if (!writable || ownPickerBusy || (!remove && (nameField.inputMethodComposing || urlField.inputMethodComposing))) return;
        const edit = remove ? {original:JSON.stringify(item),remove:true} : {
            original:original, action:{id:draftId,label:nameField.text,home:showHome,
                target:web ? {kind:"url",url:urlField.text} : location ? {kind:targetType,uri:chosenLocation} : chosenTarget}
        };
        const proposed = Model.editSavedActionDocument(document, edit, apps, games, commands);
        if (!proposed.ok) { problem = proposed.reason; return; }
        pendingId = config.save("spotlight", proposed.document, config.revisions.spotlight || null,
            {source:"settings",label:t("Saved actions")});
    }
    function problemText(reason) {
        if (reason === "stale") return t("The saved action changed. Choose it again.");
        if (reason === "limit") return t("The saved action limit has been reached.");
        if (reason === "unavailable") return t("Choose an available target.");
        if (reason === "invalid") return t("Enter a name and choose a valid target.");
        if (reason === "location-picker") return t("Could not choose a local location. Try again.");
        if (reason === "write-conflict") return t("Settings changed. Review before saving again.");
        return t("Could not save the action.");
    }
    Connections {
        target: root.config
        function onCommandFinished(id, result) {
            if (id !== root.pendingId) return;
            root.pendingId = "";
            if (result.ok) {
                root.editing = false;
                root.original = null;
                root.chosenTarget = null;
                root.chosenLocation = "";
                root.problem = "";
            } else {
                root.problem = result.reason === "conflict" ? "write-conflict" : "write-error";
                if (result.reason === "conflict") root.config.reload("spotlight");
            }
        }
    }
    ContinuousSurface { anchors.fill: parent; fill: Theme.tokens.surfaceRaised; extent: Metrics.radiusCard }
    Column {
        id: rows
        width: parent.width
        objectName: "settings-section-fields"
        SettingsRow {
            width: parent.width
            label: root.t("Saved actions")
            helpText: root.t("Open an app, game, tool, web link or reveal a local location. No scripts or automatic runs.")
            PentadButton {
                text: root.t("Add action")
                requestedEnabled: root.writable && !root.ownPickerBusy
                onClicked: root.start(null)
            }
        }
        SettingsRow {
            width: parent.width
            visible: !root.actions.length && !root.editing
            label: root.t("No saved actions yet")
        }
        Repeater {
            model: root.actions
            delegate: SettingsRow {
                id: actionRow
                required property var modelData
                width: rows.width
                label: actionRow.modelData.label
                helpText: root.available.get(actionRow.modelData.id)?.route.label || root.t("Unavailable")
                Row {
                    spacing: Metrics.space2
                    PentadButton {
                        text: root.t("Edit"); variant: "quiet"; requestedEnabled: root.writable && !root.ownPickerBusy
                        onClicked: root.start(actionRow.modelData)
                    }
                    PentadButton {
                        text: root.t("Remove"); variant: "quiet"; requestedEnabled: root.writable && !root.ownPickerBusy
                        onClicked: root.saveEdit(true, actionRow.modelData)
                    }
                }
            }
        }
        SettingsRow {
            width: parent.width
            visible: root.editing
            wideControl: true
            label: root.t("Edit saved action")
            Column {
                width: parent.width
                spacing: Metrics.space2
                PentadTextField {
                    id: nameField
                    width: parent.width
                    maximumLength: 80
                    placeholderText: root.t("Action name")
                    enabled: root.writable
                }
                PentadComboBox {
                    width: parent.width
                    readonly property var kinds: ["local", "url", "reveal-file", "reveal-folder"]
                    model: [root.t("Local target"), root.t("Web link"), root.t("Reveal file"), root.t("Reveal folder")]
                    currentIndex: kinds.indexOf(root.targetType)
                    accessibleName: root.t("Action target type")
                    enabled: root.writable
                    onActivated: function(index) {
                        root.changeType(kinds[index]);
                        currentIndex = Qt.binding(() => kinds.indexOf(root.targetType));
                    }
                }
                PentadTextField {
                    id: urlField
                    width: parent.width
                    visible: root.web
                    maximumLength: 2048
                    placeholderText: "https://"
                    accessibleName: root.t("Web link")
                    enabled: root.writable
                }
                PentadTextField {
                    id: filterField
                    width: parent.width
                    visible: !root.web && !root.location
                    placeholderText: root.t("Find a target")
                    enabled: root.writable
                }
                PentadComboBox {
                    id: picker
                    width: parent.width
                    visible: !root.web && !root.location
                    readonly property var choices: root.editing && !root.web && !root.location ? root.targets.filter(item =>
                        item.label.toLowerCase().includes(filterField.text.toLowerCase())) : []
                    model: choices.map(item => root.targetText(item))
                    currentIndex: choices.findIndex(item => Targets.targetKey(item) === Targets.targetKey(root.chosenTarget))
                    accessibleName: root.t("Choose a target")
                    enabled: root.writable
                    onActivated: function(index) {
                        root.chosenTarget = choices[index] || null;
                        currentIndex = Qt.binding(() => choices.findIndex(item => Targets.targetKey(item) === Targets.targetKey(root.chosenTarget)));
                    }
                }
                PentadButton {
                    width: parent.width
                    visible: root.location
                    text: root.t(root.targetType === "reveal-folder" ? "Choose a folder" : "Choose a file")
                    requestedEnabled: root.writable && !!root.filePicker && !root.filePicker.busy
                    onClicked: root.chooseLocation()
                }
                PentadText {
                    visible: root.location
                    width: parent.width
                    text: Model.localReference(root.chosenLocation)?.path || root.t("No location chosen")
                    textFormat: Text.PlainText
                    role: "caption"
                    color: Theme.tokens.textMuted
                    wrapMode: Text.WrapAnywhere
                }
                PentadText {
                    visible: root.location
                    width: parent.width
                    text: root.t("Reveals the location in its file manager. Never executes it.")
                    role: "caption"
                    color: Theme.tokens.textMuted
                    wrapMode: Text.WordWrap
                }
                PentadText {
                    visible: root.web
                    width: parent.width
                    text: root.t("Use a regular website link, not a password or access token.")
                    role: "caption"
                    color: Theme.tokens.textMuted
                    wrapMode: Text.WordWrap
                }
                Row {
                    spacing: Metrics.space2
                    PentadText { text: root.t("Show on Home"); anchors.verticalCenter: parent.verticalCenter }
                    PentadToggle {
                        accessibleName: root.t("Show on Home")
                        checked: root.showHome
                        requestedEnabled: root.writable
                        onToggled: {
                            root.showHome = checked;
                            checked = Qt.binding(() => root.showHome);
                        }
                    }
                }
                Row {
                    spacing: Metrics.space2
                    PentadButton {
                        text: root.pendingId ? root.t("Saving") : root.t("Save")
                        requestedEnabled: root.writable && !root.ownPickerBusy && !nameField.inputMethodComposing && !urlField.inputMethodComposing
                        onClicked: root.saveEdit(false,null)
                    }
                    PentadButton {
                        text: root.t("Cancel"); variant: "quiet"; requestedEnabled: !root.pendingId
                        onClicked: { root.cancelLocationPicker(); root.editing = false; root.problem = ""; }
                    }
                }
            }
        }
        SettingsRow {
            width: parent.width
            visible: !!root.problem
            label: root.problemText(root.problem)
        }
    }
}
