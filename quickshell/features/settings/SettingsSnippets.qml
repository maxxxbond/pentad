pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/snippets.mjs" as Model

// Settings → Snippets: the saved texts with their keywords, and the form that adds or changes one
// (services/Snippets.qml). The form opens in place of the row it changes.
Item {
    id: root
    required property var services
    readonly property var snippets: services.snippets || null
    readonly property var list: snippets ? snippets.items : []
    readonly property bool locked: !snippets || !snippets.writable
    // The row being changed, -1 for a new snippet, or -2 while the form is closed.
    property int editing: -2
    property string problem: ""
    objectName: "settings-panel-snippets"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function edit(index) {
        const item = index >= 0 ? root.list[index] : null;
        root.problem = "";
        root.editing = index;
        keywordField.text = item ? item.keyword : ";";
        textField.text = item ? item.text : "";
        keywordField.forceActiveFocus();
        keywordField.cursorPosition = keywordField.length;
    }
    function submit() {
        if (root.locked)
            return;
        root.problem = root.snippets.put(root.editing, keywordField.text.trim(), textField.text);
        if (!root.problem)
            root.editing = -2;
    }
    function remove(index) {
        root.editing = -2;
        root.snippets.remove(index);
    }
    readonly property bool keywordProblem: ["", "empty", "text-long", "full", "failed"].indexOf(problem) < 0

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width

        // Why keywords do not expand here, when they do not.
        SettingsRow {
            readonly property string status: root.snippets ? root.snippets.status : ""
            objectName: "settings-snippets-status"
            visible: ["busy", "unsupported", "failed"].indexOf(status) >= 0
            width: rows.width
            iconSource: Qt.resolvedUrl("../../assets/icons/material/keyboard-symbolic.svg")
            label: status === "busy" ? root.t("Another input method is on") : status === "unsupported" ? root.t("Not supported on this desktop") : root.t("Could not watch for keywords")
            helpText: status === "busy" ? root.t("Fcitx, IBus and similar need the same place as snippets, so Pentad leaves it to them. Snippets still work from Spotlight.") : root.t("Snippets still work from Spotlight.")
            PentadButton {
                objectName: "settings-snippets-retry"
                visible: parent && root.snippets && root.snippets.status !== "unsupported"
                controlHeight: Metrics.controlSmall
                variant: "quiet"
                text: root.t("Try again")
                onClicked: root.snippets.restart()
            }
        }
        SettingsRow {
            objectName: "settings-snippets-empty"
            visible: root.list.length === 0 && root.editing === -2
            width: rows.width
            label: root.t("No snippets yet")
            helpText: root.t("Add your email as ;mail, for example, and it appears in full as soon as you type the last letter.")
        }

        Repeater {
            model: root.list
            delegate: SettingsRow {
                id: snippetRow
                required property var modelData
                required property int index
                objectName: "settings-snippet-" + index
                visible: root.editing !== index
                width: rows.width
                label: modelData.keyword
                controlWidth: Math.max(0, width - 2 * Metrics.settingsRowInset - 160)
                Row {
                    anchors.right: parent ? parent.right : undefined
                    spacing: Metrics.space2
                    layoutDirection: Qt.RightToLeft
                    width: parent ? parent.width : 0
                    PentadButton {
                        id: removeButton
                        objectName: "settings-snippet-remove-" + snippetRow.index
                        anchors.verticalCenter: parent.verticalCenter
                        controlHeight: Metrics.controlSmall
                        variant: "quiet"
                        text: root.t("Remove")
                        requestedEnabled: !root.locked
                        onClicked: root.remove(snippetRow.index)
                    }
                    PentadButton {
                        id: editButton
                        objectName: "settings-snippet-edit-" + snippetRow.index
                        anchors.verticalCenter: parent.verticalCenter
                        controlHeight: Metrics.controlSmall
                        variant: "quiet"
                        text: root.t("Edit")
                        requestedEnabled: !root.locked
                        onClicked: root.edit(snippetRow.index)
                    }
                    PentadText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width - removeButton.width - editButton.width - 2 * parent.spacing)
                        horizontalAlignment: Text.AlignRight
                        text: Model.oneLine(snippetRow.modelData.text, 120)
                        textFormat: Text.PlainText
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        color: Theme.tokens.textMuted
                    }
                }
            }
        }

        // ---- the form ----
        SettingsRow {
            visible: root.editing === -2
            width: rows.width
            PentadButton {
                objectName: "settings-snippet-add"
                controlHeight: Metrics.controlSmall
                variant: "quiet"
                leadingIcon: Qt.resolvedUrl("../../assets/icons/material/controls/add-symbolic.svg")
                text: root.t("Add a snippet")
                requestedEnabled: !root.locked && root.list.length < Model.MAX_SNIPPETS
                onClicked: root.edit(-1)
            }
        }
        // Both fields are marked sensitive, so a keyword typed here stays a keyword.
        SettingsRow {
            visible: root.editing !== -2
            width: rows.width
            label: root.t("Keyword")
            PentadTextField {
                id: keywordField
                objectName: "settings-snippet-keyword"
                capsule: Metrics.settingsFieldCapsule
                width: parent ? parent.width : 260
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceOverlay
                placeholderText: ";mail"
                accessibleName: root.t("Keyword")
                maximumLength: Model.MAX_KEYWORD
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhSensitiveData
                error: root.keywordProblem
                onTextEdited: root.problem = ""
                onAccepted: textField.editor.forceActiveFocus()
                Keys.onEscapePressed: root.editing = -2
            }
        }
        SettingsRow {
            visible: root.editing !== -2
            width: rows.width
            wideControl: true
            label: root.t("Text")
            PentadTextArea {
                id: textField
                objectName: "settings-snippet-text"
                width: parent ? parent.width : 260
                maximumHeight: 200
                fill: Theme.tokens.surfaceOverlay
                accessibleName: root.t("Text")
                error: root.problem === "empty" || root.problem === "text-long"
                editor.inputMethodHints: Qt.ImhSensitiveData
                // Tab leaves the field; Ctrl+Enter saves, as Enter starts a new line.
                editor.KeyNavigation.priority: KeyNavigation.BeforeItem
                editor.KeyNavigation.tab: cancelButton
                editor.KeyNavigation.backtab: keywordField
                Keys.onEscapePressed: root.editing = -2
                Keys.onPressed: event => {
                    if (!(event.modifiers & Qt.ControlModifier) || (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter))
                        return;
                    event.accepted = true;
                    root.submit();
                }
            }
        }
        SettingsRow {
            visible: root.editing !== -2
            width: rows.width
            label: root.problem ? root.t(Model.problemText(root.problem)) : ""
            error: root.problem !== ""
            Row {
                spacing: Metrics.space2
                PentadButton {
                    id: cancelButton
                    objectName: "settings-snippet-cancel"
                    controlHeight: Metrics.controlSmall
                    variant: "quiet"
                    text: root.t("Cancel")
                    onClicked: root.editing = -2
                }
                PentadButton {
                    objectName: "settings-snippet-save"
                    controlHeight: Metrics.controlSmall
                    variant: "primary"
                    text: root.editing === -1 ? root.t("Add") : root.t("Save")
                    requestedEnabled: !root.locked && keywordField.text.trim() !== "" && textField.text.trim() !== ""
                    onClicked: root.submit()
                }
            }
        }
    }
}
