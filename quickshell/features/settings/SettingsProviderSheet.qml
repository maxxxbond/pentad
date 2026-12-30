pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import qs.components
import qs.theme
import "../../logic/models-settings.mjs" as Rules

// The "Add provider" / "Edit provider" sheet of the Models page, shown over the settings window
// while services.settings.flow is 'model-provider' (services.modelSettings.sheet says which
// provider or preset). Kind chips (Ollama, OpenAI-compatible, Anthropic, Gemini and the OpenRouter
// preset), name, base URL with the endpoint rule checked as you type, and where the key comes from:
// none, the system keyring or an environment variable. A typed key lives only in the password
// field; on save it goes to `secret.store` through services.modelSettings and the field is cleared
// at once, whatever the outcome. Escape, the close button or a tap outside closes the sheet.
FocusScope {
    id: root
    required property var services
    readonly property var ms: services ? services.modelSettings : null
    readonly property var request: ms && ms.sheet ? ms.sheet : ({ providerId: "", presetId: "ollama", keyFirst: false })
    readonly property string providerId: request.providerId || ""
    readonly property var provider: {
        const list = ms && ms.document && Array.isArray(ms.document.providers) ? ms.document.providers : [];
        return list.find(function(item) { return item.id === root.providerId; }) || null;
    }
    readonly property bool editing: providerId !== "" && provider !== null
    property string presetId: editing ? "" : request.presetId || "ollama"
    property var draft: editing ? Rules.draftFor(provider) : Rules.draftFor(null, presetId)
    // Shown under the fields after a failed save.
    property string failure: ""
    onFailureChanged: if (failure !== "") Qt.callLater(scroll.showFailure)
    property string addedProviderId: ""
    readonly property var addedList: addedProviderId && ms ? ms.lists[addedProviderId] : null
    readonly property var addedChoices: addedProviderId && ms ? Rules.roleChoices(ms.document, "chat", ms.lists, addedProviderId) : []
    readonly property bool choosingModel: addedProviderId !== ""
    readonly property bool savingModel: choosingModel && ms.busy === "role:chat"
    property bool touched: false
    readonly property var checked: Rules.draftErrors(draft)
    readonly property bool busy: ms ? ms.busy === "add-provider" || ms.busy === "edit-provider" : false
    readonly property bool keyringBlocked: ms ? ms.blocked !== "" : true
    readonly property real labelWidth: Math.min(112, Math.floor(content.width / 3))
    readonly property real padding: Metrics.space5
    readonly property alias keyField: keyInput
    objectName: "settings-provider-sheet"

    function t(source, args) { return services.text(source, args); }
    function dismiss() {
        keyInput.clear();
        services.settings.flow = "";
    }
    function patch(fields) {
        draft = Object.assign({}, draft, fields);
    }
    function choosePreset(id) {
        presetId = id;
        const preset = Rules.presetFor(id);
        if (editing) patch({ kind: preset.kind });
        else draft = Rules.draftFor(null, id);
    }
    function urlError() {
        const code = checked.errors.baseUrl;
        if (!code || (!touched && code === "required")) return "";
        if (code === "insecure-endpoint") return t("Use an https:// address. Plain http is only for this computer.");
        if (code === "required") return t("Enter an address.");
        return t("This is not an http(s) address, like https://openrouter.ai/api/v1.");
    }
    function save() {
        touched = true;
        if (!checked.ok || !ms || busy) return false;
        // The key is read once, handed on and cleared; nothing else keeps it.
        const started = editing ? ms.updateProvider(providerId, draft, keyInput.text) : ms.addProvider(draft, keyInput.text);
        keyInput.clear();
        failure = "";
        return started;
    }
    function failureText(result) {
        if (!result || result.ok) return "";
        const reason = result.reason || "";
        if (reason === "document-invalid" || reason === "document-unreadable" || reason === "document-loading")
            return t("The models file has an error. Fix models.json.");
        if (reason === "safe-mode" || reason === "preview") return t("Keys are not stored in safe mode.");
        if (reason === "unavailable" || reason === "service-missing")
            return t("The keyring is unavailable. It needs secret-tool and a Secret Service.");
        if (reason === "id-taken") return t("That provider already exists.");
        return t("Could not save: ") + (result.message || reason);
    }
    Connections {
        target: root.ms
        function onFinished(action, result) {
            if (action === "add-provider" && result.ok && result.providerId) {
                root.failure = "";
                root.addedProviderId = result.providerId;
                modelStep.forceActiveFocus(Qt.TabFocusReason);
            } else if (action === "edit-provider" || action === "add-provider" || (root.choosingModel && action === "role:chat")) {
                if (result.ok) root.dismiss();
                else root.failure = root.failureText(result);
            }
        }
    }

    focus: true
    Component.onCompleted: {
        if (request.keyFirst === true && keyInput.visible && keyInput.enabled) keyInput.forceActiveFocus();
        else nameField.forceActiveFocus();
    }
    Component.onDestruction: keyInput.clear()
    Keys.onEscapePressed: function(event) {
        root.dismiss();
        event.accepted = true;
    }

    Rectangle {
        id: scrim
        anchors.fill: parent
        color: Qt.alpha(Theme.tokens.surface, 0.72)
        // Only a tap outside the sheet dismisses it.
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
        width: Math.max(1, Math.min(520, root.width - 2 * Metrics.space6))
        readonly property real chromeHeight: 2 * root.padding + header.height + footer.height + 2 * Metrics.space3
        height: Math.max(1, Math.min(root.height - 2 * Metrics.space4, chromeHeight + content.implicitHeight))
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusPopover
        clipContent: false
        castsShadow: true
        Accessible.role: Accessible.Dialog
        Accessible.name: title.text

        Column {
            x: root.padding
            y: root.padding
            width: Math.max(0, sheet.width - 2 * root.padding)
            spacing: Metrics.space3
            Item {
                id: header
                width: parent.width
                height: Metrics.controlSmall
                PentadText {
                    id: title
                    objectName: "settings-provider-sheet-title"
                    anchors.left: parent.left
                    anchors.right: closeButton.left
                    anchors.rightMargin: Metrics.space3
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property string providerName: root.editing ? root.provider.name || root.provider.id : ""
                    text: root.choosingModel ? root.t("Choose a model for Chat")
                        : root.editing ? root.t("Edit “{name}”", { name: providerName }) : root.t("New provider")
                    textFormat: Text.PlainText
                    role: "section"
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    Accessible.role: Accessible.Heading
                }
                PentadButton {
                    id: closeButton
                    objectName: "settings-provider-close"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    controlHeight: Metrics.controlSmall
                    restFill: "transparent"
                    ink: Theme.tokens.textMuted
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/close-symbolic.svg")
                    iconSize: Metrics.panelIcon
                    accessibleName: root.t("Close")
                    onClicked: root.dismiss()
                }
            }
            PentadScrollView {
                id: scroll
                objectName: "settings-provider-scroll"
                // Keep the thumb and focus rings in the gutters, outside the fields.
                x: -Metrics.space3
                width: parent.width + 2 * Metrics.space3
                height: Math.max(0, sheet.height - sheet.chromeHeight)
                clip: true
                contentWidth: availableWidth
                contentHeight: content.implicitHeight

                function showFailure() {
                    if (root.failure && contentItem) contentItem.contentY = Math.max(0, contentHeight - height);
                }
                function revealFocus() {
                    const window = root.Window.window;
                    const item = window ? window.activeFocusItem : null;
                    if (!item || !scroll.activeFocus || !scroll.contentItem) return;
                    let field = item;
                    while (field && field.parent !== content) field = field.parent;
                    if (!field) return;
                    const flick = scroll.contentItem;
                    const top = item.mapToItem(content, 0, 0).y;
                    const bottom = top + item.height;
                    const limit = Math.max(0, contentHeight - height);
                    if (top < flick.contentY) flick.contentY = Math.max(0, top);
                    else if (bottom > flick.contentY + height) flick.contentY = Math.min(limit, bottom - height);
                }
                Connections {
                    target: root.Window.window
                    function onActiveFocusItemChanged() { Qt.callLater(scroll.revealFocus); }
                }
                onHeightChanged: Qt.callLater(scroll.revealFocus)
                onContentHeightChanged: Qt.callLater(scroll.revealFocus)

                Column {
                    id: content
                    x: Metrics.space3
                    width: Math.max(0, scroll.availableWidth - 2 * Metrics.space3)
                    spacing: Metrics.space3
                    Flow {
                        visible: !root.choosingModel
                        width: parent.width
                        spacing: Metrics.space2
                        Repeater {
                            model: Rules.providerPresets
                            delegate: PentadChip {
                                required property var modelData
                                width: Math.min(implicitWidth, content.width)
                                objectName: "settings-provider-kind-" + modelData.id
                                text: modelData.id === "openai-compatible" ? root.t("OpenAI-compatible") : modelData.name
                                checked: root.presetId !== "" ? modelData.id === root.presetId
                                    : modelData.kind === root.draft.kind && modelData.id !== "openrouter"
                                onToggled: root.choosePreset(modelData.id)
                            }
                        }
                    }
                    Column {
                        visible: !root.choosingModel
                        width: parent.width
                        spacing: Metrics.space1
                        SettingsSheetRow {
                            width: parent.width
                            labelWidth: root.labelWidth
                            label: root.t("Name")
                            PentadTextField {
                                id: nameField
                                objectName: "settings-provider-name"
                                width: parent.width
                                implicitHeight: Metrics.controlMedium
                                fill: Theme.tokens.surfaceOverlay
                                accessibleName: root.t("Name")
                                text: root.draft.name
                                error: root.touched && !!root.checked.errors.name
                                onTextEdited: root.patch({ name: text })
                            }
                        }
                        SettingsSheetRow {
                            width: parent.width
                            labelWidth: root.labelWidth
                            label: root.t("Base URL")
                            errorText: root.urlError()
                            PentadTextField {
                                objectName: "settings-provider-url"
                                width: parent.width
                                implicitHeight: Metrics.controlMedium
                                fill: Theme.tokens.surfaceOverlay
                                accessibleName: root.t("Base URL")
                                text: root.draft.baseUrl
                                error: root.urlError() !== ""
                                inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoPredictiveText
                                onTextEdited: {
                                    root.touched = true;
                                    root.patch({ baseUrl: text });
                                }
                            }
                        }
                        SettingsSheetRow {
                            width: parent.width
                            labelWidth: root.labelWidth
                            label: root.t("Key")
                            PentadSegmented {
                                segmentMinimumWidth: Metrics.controlSmall + Metrics.space2
                                objectName: "settings-provider-key-source"
                                width: parent.width
                                fill: Theme.tokens.surfaceOverlay
                                accessibleName: root.t("Where the key comes from")
                                options: [
                                    { value: "none", label: root.t("None", { context: "api key" }) },
                                    { value: "keyring", label: root.t("Keyring") },
                                    { value: "env", label: root.t("Variable") }
                                ]
                                value: root.draft.keySource
                                onActivated: function(value) { root.patch({ keySource: value }); }
                            }
                        }
                        SettingsSheetRow {
                            width: parent.width
                            visible: root.draft.keySource === "keyring"
                            labelWidth: root.labelWidth
                            label: root.t("API key")
                            errorText: root.keyringBlocked ? root.t("The keyring is off in safe mode.") : ""
                            PentadTextField {
                                id: keyInput
                                objectName: "settings-provider-key"
                                width: parent.width
                                implicitHeight: Metrics.controlMedium
                                fill: Theme.tokens.surfaceOverlay
                                enabled: !root.keyringBlocked
                                echoMode: TextInput.Password
                                passwordCharacter: "•"
                                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                                placeholderText: root.editing ? root.t("Empty keeps the stored key")
                                    : root.t("Paste the key")
                                accessibleName: root.t("API key")
                                Keys.onReturnPressed: root.save()
                                Keys.onEnterPressed: root.save()
                            }
                        }
                        SettingsSheetRow {
                            width: parent.width
                            visible: root.draft.keySource === "env"
                            labelWidth: root.labelWidth
                            label: root.t("Variable")
                            errorText: root.touched && root.checked.errors.credentialEnv
                                ? root.t("An upper-case name, like OPENROUTER_API_KEY.") : ""
                            PentadTextField {
                                objectName: "settings-provider-env"
                                width: parent.width
                                implicitHeight: Metrics.controlMedium
                                fill: Theme.tokens.surfaceOverlay
                                font.family: "monospace"
                                placeholderText: "OPENROUTER_API_KEY"
                                accessibleName: root.t("Environment variable")
                                text: root.draft.credentialEnv
                                error: root.touched && !!root.checked.errors.credentialEnv
                                inputMethodHints: Qt.ImhPreferUppercase | Qt.ImhNoPredictiveText
                                onTextEdited: root.patch({ credentialEnv: text.toUpperCase() })
                            }
                        }
                    }
                    Column {
                        id: modelStep
                        objectName: "settings-provider-model-step"
                        visible: root.choosingModel
                        width: parent.width
                        spacing: Metrics.space2
                        PentadText {
                            width: parent.width
                            wrapMode: Text.Wrap
                            role: "caption"
                            color: Theme.tokens.textMuted
                            text: !root.addedList || root.addedList.state === "loading" ? root.t("Asking the provider for models…")
                                : root.addedList.state === "error" ? (root.addedList.reason === "denied"
                                    ? root.t("The provider or your privacy settings blocked the model list.")
                                    : root.t("Could not load models. Retry or type a model name."))
                                : !root.addedChoices.length ? root.t("No chat models were listed. You can type a model name.")
                                : root.t("Choose which model Pentad will use to answer.")
                        }
                        SettingsModelPicker {
                            width: parent.width
                            services: root.services
                            role: "chat"
                            providerFilter: root.addedProviderId
                        }
                        PentadButton {
                            visible: !!root.addedList && root.addedList.state === "error"
                            text: root.t("Retry")
                            requestedEnabled: root.ms.busy === ""
                            onClicked: root.ms.refreshProvider(root.addedProviderId)
                        }
                    }
                    PentadText {
                        objectName: "settings-provider-failure"
                        visible: root.failure !== ""
                        width: parent.width
                        text: root.failure
                        textFormat: Text.PlainText
                        role: "caption"
                        color: Theme.tokens.error
                    }
                }
            }
            Item {
                id: footer
                width: parent.width
                height: Metrics.controlMedium
                Row {
                    anchors.right: parent.right
                    spacing: Metrics.space2
                    PentadButton {
                        objectName: "settings-provider-cancel"
                        text: root.choosingModel ? root.t("Choose later") : root.t("Cancel")
                        requestedEnabled: !root.savingModel
                        variant: "quiet"
                        onClicked: root.dismiss()
                    }
                    PentadButton {
                        objectName: "settings-provider-save"
                        visible: !root.choosingModel
                        text: root.editing ? root.t("Save") : root.t("Add")
                        variant: "primary"
                        pending: root.busy
                        requestedEnabled: root.checked.ok && !!root.ms && root.ms.writableState.ok
                        onClicked: root.save()
                    }
                }
            }
        }
    }
}
