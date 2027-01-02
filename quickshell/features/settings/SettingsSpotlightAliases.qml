pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/spotlight-personalization.mjs" as Model
import "../../logic/spotlight-saved-actions.mjs" as Saved

// This editor writes only the Spotlight config document, with its confirmed revision.
// It never invokes a target, loads a provider or registers a desktop hotkey.
Item {
    id: root
    required property var services
    readonly property var config: services.config || null
    readonly property var spotlight: services.spotlight || null
    readonly property var document: config?.documents.spotlight || ({})
    readonly property var reservedKeywords: (spotlight?.sources || []).map(source => source.keyword).filter(Boolean)
    readonly property var gameItems: (spotlight?.sources || []).some(source => source.id === "games") ? spotlight?.sourceItems.games || [] : []
    readonly property var savedTargets: document.savedActions?.length ? Saved.savedAliasTargets(
        Saved.compileSavedActions(document.savedActions, spotlight?.catalog || [], gameItems, spotlight?.commands || [])) : []
    readonly property var targets: Model.aliasEditorTargets(spotlight?.catalog || [], gameItems,
        spotlight?.commands || [], savedTargets)
    readonly property var targetByKey: {
        const found = Object.create(null);
        for (const target of targets) found[Model.targetKey(target)] = target;
        return found;
    }
    readonly property var rowsModel: Model.aliasEditorRows(document, targets, reservedKeywords)
    readonly property bool writable: !!config && !services.preview && !services.safeMode
        && config.documentStates.spotlight?.kind === "ready" && !config.writing.spotlight && !pendingId
    property string pendingId: ""
    property bool editing: false
    property var original: null
    property var chosenTarget: null
    property string problem: ""
    objectName: "settings-panel-spotlight-aliases"
    implicitHeight: rows.implicitHeight
    function t(source, args) { return services.text(source, args); }
    function targetText(target) {
        const match = targetByKey[Model.targetKey(target)];
        return match ? match.label + " · " + (match.kind === "game" ? t("Steam game")
            : match.kind === "command" ? t("Command") : match.kind === "shortcut" ? t("Saved action") : t("Application")) : target?.id || "";
    }
    function start(row) {
        if (!writable) return;
        original = row || null;
        chosenTarget = row?.target || null;
        aliasField.text = row?.alias || "";
        filterField.text = "";
        problem = "";
        editing = true;
        aliasField.forceActiveFocus();
    }
    function saveEdit(remove, row) {
        if (!writable || (!remove && aliasField.inputMethodComposing)) return;
        const edit = remove ? { original: row, remove: true }
            : { original: original, alias: aliasField.text, target: chosenTarget };
        const proposed = Model.editAliasDocument(document, edit, targets, reservedKeywords);
        if (!proposed.ok) { problem = proposed.reason; return; }
        // Capture the current revision; Config validates the whole document, then CAS writes.
        // Do not automatically retry with a stale list after a conflict.
        pendingId = config.save("spotlight", proposed.document, config.revisions.spotlight || null,
            { source: "settings", label: t("Spotlight aliases") });
    }
    function problemText(reason) {
        if (reason === "conflict") return t("This alias is already used or reserved.");
        if (reason === "stale") return t("The alias changed. Choose it again.");
        if (reason === "unavailable") return t("Choose an available target.");
        if (reason === "limit") return t("The alias limit has been reached.");
        if (reason === "invalid") return t("Use a short alias and choose a target.");
        if (reason === "write-conflict") return t("Settings changed. Review before saving again.");
        return t("Could not save aliases.");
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
            label: root.t("Search aliases")
            helpText: root.t("Type an alias in Spotlight, then choose the result. No system hotkeys are registered.")
            PentadButton {
                text: root.t("Add alias")
                requestedEnabled: root.writable
                onClicked: root.start(null)
            }
        }
        SettingsRow {
            width: parent.width
            visible: !root.rowsModel.length && !root.editing
            label: root.t("No aliases yet")
            helpText: root.t("Add a shortcut to an application, a Steam game, or a built-in command. Open Spotlight once to list installed games.")
        }
        Repeater {
            model: root.rowsModel
            delegate: SettingsRow {
                id: aliasRow
                required property var modelData
                width: rows.width
                label: aliasRow.modelData.alias
                helpText: root.targetText(aliasRow.modelData.target) + (aliasRow.modelData.problem ? " · " + root.t(aliasRow.modelData.problem === "conflict" ? "Conflict" : "Unavailable") : "")
                Row {
                    spacing: Metrics.space2
                    PentadButton {
                        text: root.t("Edit")
                        variant: "quiet"
                        requestedEnabled: root.writable
                        onClicked: root.start(aliasRow.modelData)
                    }
                    PentadButton {
                        text: root.t("Remove")
                        variant: "quiet"
                        requestedEnabled: root.writable
                        onClicked: root.saveEdit(true, aliasRow.modelData)
                    }
                }
            }
        }
        SettingsRow {
            width: parent.width
            visible: root.editing
            wideControl: true
            label: root.t("Edit alias")
            Column {
                width: parent.width
                spacing: Metrics.space2
                PentadTextField {
                    id: aliasField
                    width: parent.width
                    maximumLength: 64
                    placeholderText: root.t("Alias, e.g. cs2")
                    accessibleName: root.t("Search alias")
                    enabled: root.writable
                }
                PentadTextField {
                    id: filterField
                    width: parent.width
                    placeholderText: root.t("Find a target")
                    accessibleName: root.t("Filter alias targets")
                    enabled: root.writable
                }
                PentadComboBox {
                    id: picker
                    width: parent.width
                    readonly property var choices: root.targets.filter(item => root.targetText(item).toLowerCase().includes(filterField.text.toLowerCase()))
                    model: choices.map(item => root.targetText(item))
                    currentIndex: choices.findIndex(item => Model.targetKey(item) === Model.targetKey(root.chosenTarget))
                    accessibleName: root.t("Alias target")
                    enabled: root.writable
                    onActivated: function(index) {
                        root.chosenTarget = choices[index] || null;
                        currentIndex = Qt.binding(() => choices.findIndex(item => Model.targetKey(item) === Model.targetKey(root.chosenTarget)));
                    }
                }
                PentadText {
                    width: parent.width
                    text: root.chosenTarget ? root.targetText(root.chosenTarget) : root.t("Choose a target")
                    role: "caption"
                    color: Theme.tokens.textMuted
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                }
                Row {
                    spacing: Metrics.space2
                    PentadButton {
                        text: root.pendingId ? root.t("Saving") : root.t("Save")
                        requestedEnabled: root.writable && !aliasField.inputMethodComposing && !!root.chosenTarget
                        onClicked: root.saveEdit(false, null)
                    }
                    PentadButton {
                        text: root.t("Cancel")
                        variant: "quiet"
                        requestedEnabled: !root.pendingId
                        onClicked: { root.editing = false; root.problem = ""; }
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
