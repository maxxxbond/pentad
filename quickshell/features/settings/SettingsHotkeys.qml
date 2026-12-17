pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// Settings > Shortcuts: one group of the hotkey registry (services/Hotkeys.qml) on a card. Each row
// records a key, clears it (the action then has none) and goes back to the default; the line under
// the label says when a key is not working and why: Hyprland already uses it, or another Pentad
// action has it. Fixed keys (the window switcher) are shown and not editable.
// Only actions with a key are listed; the rest wait as chips under "Add a shortcut", and picking
// one adds its row and starts recording.
Item {
    id: root
    required property var services
    required property string group
    readonly property var hotkeys: services.hotkeys || null
    // An action opened by a mouse button is set on its own page (the Ring), not recorded here.
    readonly property var all: hotkeys ? hotkeys.actions.filter(item => item.group === root.group && !item.pointer) : []
    // Actions added from the chips in this visit keep their row even while they have no key yet.
    property var added: []
    readonly property var rows: all.filter(item => item.fixed || added.indexOf(item.id) >= 0 || (hotkeys && hotkeys.keyFor(item.id) !== ''))
    readonly property var spare: all.filter(item => rows.indexOf(item) < 0)
    property string recordNext: ''
    // The action whose key moved here from another one, and that one's name, until the next edit.
    property string movedId: ''
    property string movedFrom: ''
    objectName: "settings-panel-hotkeys-" + group
    implicitHeight: rows.length || spare.length ? column.implicitHeight : empty.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function keysText(combo) {
        return combo.split('+').join(' + ');
    }
    function note(item) {
        if (!hotkeys)
            return '';
        const status = hotkeys.status[item.id] || {
            state: 'off',
            combo: ''
        };
        if (item.fixed)
            return t('Works with Alt held down, so it stays as it is.');
        if (movedId === item.id && movedFrom)
            return t('Taken from {name}.', {
                name: t(movedFrom)
            });
        if (status.state === 'taken')
            return t('{keys} is used by Hyprland for “{what}”. Choose another key, or record it to take it over.', {
                keys: keysText(status.combo),
                what: status.label
            });
        if (status.state === 'duplicate')
            return t('{name} already has this key.', {
                name: t(status.label)
            });
        if (status.state === 'bound' && status.label)
            return t('Took {keys} over from “{what}”.', {
                keys: keysText(status.combo),
                what: status.label
            });
        return '';
    }
    function problem(item) {
        const status = hotkeys ? hotkeys.status[item.id] : null;
        return !!status && (status.state === 'taken' || status.state === 'duplicate');
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    PentadText {
        id: empty
        visible: root.rows.length === 0 && root.spare.length === 0
        width: parent.width
        padding: Metrics.settingsRowInset
        text: root.t('No tools yet.')
        role: "caption"
        color: Theme.tokens.textMuted
    }

    Column {
        id: column
        objectName: "settings-section-fields"
        width: parent.width
        Repeater {
            model: root.rows
            delegate: SettingsRow {
                id: row
                required property var modelData
                readonly property string combo: root.hotkeys ? root.hotkeys.keyFor(modelData.id) : ''
                objectName: "settings-hotkey-" + modelData.id
                width: column.width
                label: modelData.group === 'tools' ? modelData.label : root.t(modelData.label)
                helpText: root.note(modelData)
                error: root.problem(modelData)
                errorText: helpText
                modified: !!root.hotkeys && root.hotkeys.isExplicit(modelData.id)
                reviewAccessibleName: root.t('Back to the default key')
                onResetRequested: {
                    root.movedId = '';
                    root.hotkeys.reset(modelData.id);
                }
                SettingsShortcutField {
                    id: shortcutField
                    objectName: "settings-hotkey-field-" + row.modelData.id
                    Component.onCompleted: if (root.recordNext === row.modelData.id) {
                        root.recordNext = '';
                        Qt.callLater(shortcutField.start);
                    }
                    value: row.combo
                    enabled: !row.modelData.fixed && !!root.hotkeys && root.hotkeys.enabled
                    accessibleName: row.label
                    recordLabel: root.t('Record')
                    cancelLabel: root.t('Cancel')
                    clearLabel: root.t('Clear')
                    pressText: root.t('Press keys')
                    disabledText: root.t('None')
                    modifierText: root.t('Add a modifier, like Super or Alt.')
                    invalidText: root.t('That key cannot be bound.')
                    compact: true
                    clearable: !row.modelData.fixed
                    onCommitted: function (shortcut) {
                        const from = root.hotkeys.set(row.modelData.id, shortcut);
                        root.movedId = from ? row.modelData.id : '';
                        root.movedFrom = from;
                    }
                }
            }
        }
        // The actions without a key, as chips: one press adds the row and listens for the key.
        SettingsRow {
            id: addRow
            objectName: "settings-hotkey-add-" + root.group
            visible: root.spare.length > 0
            width: column.width
            label: root.t('Add a shortcut')
            wideControl: true
            Flow {
                width: addRow.innerWidth
                spacing: Metrics.space1
                Repeater {
                    model: root.spare
                    delegate: PentadButton {
                        required property var modelData
                        objectName: "settings-hotkey-add-" + modelData.id
                        controlHeight: Metrics.controlSmall
                        // A chip on the card: the well tone, so it reads as something to press.
                        restFill: Theme.tokens.layerWash
                        leadingIcon: Qt.resolvedUrl('../../assets/icons/material/controls/add-symbolic.svg')
                        text: modelData.group === 'tools' ? modelData.label : root.t(modelData.label)
                        enabled: !!root.hotkeys && root.hotkeys.enabled
                        onClicked: {
                            root.recordNext = modelData.id;
                            root.added = root.added.concat([modelData.id]);
                        }
                    }
                }
            }
        }
    }
}
