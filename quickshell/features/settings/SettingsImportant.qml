pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/important.mjs" as Important

// Settings → Notifications → Important: who and what lights the notch (logic/important.mjs). People
// and words are chips with a field to add one; calls, critical notifications, the light during Do not
// disturb and hiding names while the screen is shared are switches. Apps are marked important in the
// Apps panel below, from each app's menu. Every change commits interface.importantNotifications as
// one object through the settings controller, so it is validated and can be undone.
Item {
    id: root
    required property var services
    readonly property var documents: services.config ? services.config.documents : ({})
    readonly property var stored: documents.interface && documents.interface.importantNotifications ? documents.interface.importantNotifications : ({})
    readonly property var settings: Important.importantSettings(documents.interface || ({}))
    readonly property bool editable: !!services.settings && !services.safeMode
    readonly property var item: ({
            key: "importantNotifications",
            kind: "select",
            document: "interface",
            path: "importantNotifications"
        })
    objectName: "settings-panel-important"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function commit(next) {
        if (editable && Important.validImportant(next))
            services.settings.commit(root.item, next);
    }
    function withKey(key, value) {
        const next = Object.assign({}, root.stored);
        next[key] = value;
        return next;
    }
    function addPerson(name) {
        const clean = String(name || "").trim();
        if (!clean || root.settings.people.some(person => person.name.toLowerCase() === clean.toLowerCase()))
            return;
        commit(withKey("people", (root.stored.people || []).concat([
            {
                name: clean,
                tone: -1
            }
        ])));
    }
    function removePerson(name) {
        commit(withKey("people", (root.stored.people || []).filter(person => person.name.trim() !== name)));
    }
    function addWord(word) {
        const clean = String(word || "").trim();
        if (!clean || root.settings.words.some(existing => existing.toLowerCase() === clean.toLowerCase()))
            return;
        commit(withKey("words", (root.stored.words || []).concat([clean])));
    }
    function removeWord(word) {
        commit(withKey("words", (root.stored.words || []).filter(existing => existing.trim() !== word)));
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    component ChipEditor: Flow {
        id: editor
        property var values: []
        property string placeholder: ""
        property bool toned: false
        signal added(string value)
        signal removed(string value)
        width: parent ? parent.width : 320
        spacing: Metrics.space2
        Repeater {
            model: editor.values
            delegate: PentadChip {
                required property var modelData
                text: editor.toned ? modelData.name : modelData
                removable: true
                enabled: root.editable
                Accessible.name: root.t("Remove {name}", {
                    name: text
                })
                onToggled: editor.removed(editor.toned ? modelData.name : modelData)
            }
        }
        PentadTextField {
            id: field
            width: Metrics.space6 * 7
            height: Metrics.controlSmall
            capsule: true
            fill: Theme.tokens.surfaceOverlay
            enabled: root.editable
            placeholderText: editor.placeholder
            onAccepted: {
                editor.added(text);
                text = "";
            }
        }
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width
        SettingsRow {
            width: rows.width
            wideControl: true
            label: root.t("People")
            helpText: root.t("A notification whose title is one of these names lights the notch, in a colour of its own.")
            ChipEditor {
                objectName: "settings-important-people"
                values: root.settings.people
                toned: true
                placeholder: root.t("Add a name")
                onAdded: value => root.addPerson(value)
                onRemoved: value => root.removePerson(value)
            }
        }
        SettingsRow {
            width: rows.width
            wideControl: true
            label: root.t("Words")
            helpText: root.t("Whole words anywhere in a notification, such as your name or “prod”.")
            ChipEditor {
                objectName: "settings-important-words"
                values: root.settings.words
                placeholder: root.t("Add a word")
                onAdded: value => root.addWord(value)
                onRemoved: value => root.removeWord(value)
            }
        }
        Repeater {
            model: [
                {
                    key: "calls",
                    label: root.t("Calls"),
                    help: root.t("A notification that says it is a call.")
                },
                {
                    key: "critical",
                    label: root.t("Critical notifications"),
                    help: root.t("A failed backup, a battery about to run out.")
                },
                {
                    key: "breakThrough",
                    label: root.t("Light during Do not disturb"),
                    help: root.t("Also while a game, a film or a focus session keeps popups quiet. The light makes no sound.")
                },
                {
                    key: "hideWhileSharing",
                    label: root.t("Hide names while sharing the screen"),
                    help: root.t("The light turns grey and the notch says only that something waits.")
                }
            ]
            delegate: SettingsRow {
                id: switchRow
                required property var modelData
                width: rows.width
                label: modelData.label
                helpText: modelData.help
                PentadToggle {
                    implicitHeight: Metrics.controlSmall
                    objectName: "settings-important-" + switchRow.modelData.key
                    accessibleName: switchRow.modelData.label
                    checked: root.settings[switchRow.modelData.key] === true
                    enabled: root.editable
                    onToggled: root.commit(root.withKey(switchRow.modelData.key, checked))
                }
            }
        }
    }
}
