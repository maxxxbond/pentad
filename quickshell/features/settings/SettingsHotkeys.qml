pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// Settings > Shortcuts: one group of the hotkey registry (services/Hotkeys.qml) on a card. Each row
// records a key, clears it (the action then has none) and goes back to the default; the line under
// the label says when a key is not working and why: Hyprland already uses it, or another Pentad
// action has it. Fixed keys (the window switcher) are shown and not editable.
Item {
    id: root
    required property var services
    required property string group
    readonly property var hotkeys: services.hotkeys || null
    readonly property var rows: hotkeys ? hotkeys.actions.filter(item => item.group === root.group) : []
    // The action whose key moved here from another one, and that one's name, until the next edit.
    property string movedId: ''
    property string movedFrom: ''
    objectName: "settings-panel-hotkeys-" + group
    implicitHeight: rows.length ? column.implicitHeight : empty.implicitHeight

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
        visible: root.rows.length === 0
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
                    objectName: "settings-hotkey-field-" + row.modelData.id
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
    }
}
