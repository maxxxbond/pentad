pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/self-check.mjs" as Check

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
        if (status.state === 'taken') {
            const holder = Check.holderFor(status.combo, status.label, hotkeys.binds || [], hotkeys.actions);
            return holder ? t('{keys} is used by “{what}”. Choose an unused shortcut.', {
                keys: keysText(status.combo), what: holder
            }) : t('{keys} is already in use. Choose an unused shortcut.', {keys: keysText(status.combo)});
        }
        if (status.state === 'pending')
            return hotkeys.lastError ? t('Could not verify the shortcut. Try again.') : t('Waiting for the compositor to confirm this shortcut.');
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
    function safeMessage(id, combo) {
        const conflict = hotkeys && typeof hotkeys.safeConflict === 'function' ? hotkeys.safeConflict(id, combo) : {kind:'unknown'};
        return conflictMessage(conflict);
    }
    function conflictMessage(conflict) {
        if (!conflict) return '';
        if (conflict.kind === 'unknown') return t('Checking existing shortcuts. Try again in a moment.');
        if (conflict.kind === 'pentad') return t('Used by {name}. Choose another shortcut.', {name:t(conflict.label)});
        return t('That shortcut is already in use. Choose another.');
    }
    function overrideMessage(message) {
        switch (message) {
        case 'checking': return t('Checking the live binding…');
        case 'owned': return t('Active in Pentad for this session. Hyprland config unchanged.');
        case 'changed': return t('The binding changed. Review it again.');
        case 'not-removed': return t('The original binding is still present. Nothing was replaced.');
        case 'restored': return t('The previous binding was restored.');
        case 'reloaded': return t('The previous registration is visible after reload; its hidden command is not verified.');
        case 'reload-unverified': return t('Reloaded, but the previous binding could not be verified.');
        case 'failed-restored': return t('Replacement failed. The previous binding was restored.');
        case 'uncertain': return t('Could not verify the change. Review the current binding before retrying.');
        case 'unsupported': return t('This binding cannot be replaced safely.');
        default: return '';
        }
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
                readonly property bool targeted: !!root.services.settings && root.services.settings.shortcutRequest === modelData.id
                readonly property var previous: !!root.hotkeys && typeof root.hotkeys.recoveryFor === 'function' ? root.hotkeys.recoveryFor(modelData.id) : null
                readonly property var candidate: !!root.hotkeys && typeof root.hotkeys.describeTakeover === 'function' ? root.hotkeys.describeTakeover(modelData.id) : null
                readonly property bool repairVisible: !!candidate && (root.problem(modelData) || !!previous || confirming !== '')
                readonly property bool working: !!root.hotkeys && !!root.hotkeys.overrideJob
                property string confirming: ''
                property string confirmStamp: ''
                readonly property bool safeEdit: targeted || root.problem(modelData) || !!previous || (!!root.hotkeys && typeof root.hotkeys.isProtected === 'function' && root.hotkeys.isProtected(modelData.id))
                function revealRequested() {
                    if (!targeted || !visible) return;
                    let ancestor = parent;
                    while (ancestor) {
                        if (typeof ancestor.reveal === 'function') { ancestor.reveal(row); break; }
                        ancestor = ancestor.parent;
                    }
                    shortcutField.focusCaps();
                }
                Component.onCompleted: Qt.callLater(row.revealRequested)
                onTargetedChanged: if (targeted) Qt.callLater(row.revealRequested)
                onVisibleChanged: if (visible && targeted) Qt.callLater(row.revealRequested)
                objectName: "settings-hotkey-" + modelData.id
                width: column.width
                label: modelData.group === 'tools' ? modelData.label : root.t(modelData.label)
                helpText: row.safeEdit && shortcutField.errorText ? shortcutField.errorText
                    : row.safeEdit && root.hotkeys.safeChoice && root.hotkeys.safeChoice.id === row.modelData.id
                        ? root.t('Checking existing shortcuts…') : row.repairVisible ? '' : root.note(modelData)
                wideControl: row.repairVisible
                controlWidth: row.repairVisible ? row.innerWidth : -1
                error: root.problem(modelData) || (row.safeEdit && shortcutField.errorText !== '')
                errorText: helpText
                showErrorOutline: false
                modified: !!root.hotkeys && root.hotkeys.isExplicit(modelData.id) && !row.previous
                reviewAccessibleName: root.t('Back to the default key')
                onResetRequested: {
                    root.movedId = '';
                    root.hotkeys.reset(modelData.id);
                }
                Connections {
                    target: root.hotkeys
                    ignoreUnknownSignals: true
                    function onSafeChoiceFailed(id, conflict) {
                        if (id === row.modelData.id) shortcutField.errorText = root.conflictMessage(conflict);
                    }
                }
                SettingsShortcutField {
                    id: shortcutField
                    objectName: "settings-hotkey-field-" + row.modelData.id
                    Component.onCompleted: if (root.recordNext === row.modelData.id) {
                        root.recordNext = '';
                        Qt.callLater(shortcutField.start);
                    }
                    value: row.combo
                    enabled: !row.modelData.fixed && !!root.hotkeys && root.hotkeys.enabled && !row.working && !row.previous
                    accessibleName: row.label
                    recordLabel: root.t('Record')
                    cancelLabel: root.t('Cancel')
                    clearLabel: root.t('Clear')
                    pressText: root.t('Press keys')
                    disabledText: root.t('None')
                    modifierText: root.t('Add a modifier, like Super or Alt.')
                    invalidText: root.t('That key cannot be bound.')
                    compact: true
                    clearable: !row.modelData.fixed && !row.previous
                    showErrorHint: !row.safeEdit
                    validateShortcut: row.safeEdit ? shortcut => root.safeMessage(row.modelData.id, shortcut) : null
                    onCommitted: function (shortcut) {
                        if (row.safeEdit) {
                            if (!root.hotkeys.setSafe(row.modelData.id, shortcut)) {
                                shortcutField.errorText = root.safeMessage(row.modelData.id, shortcut) || root.t('Could not save this shortcut. Try again.');
                            }
                            return;
                        }
                        const from = root.hotkeys.set(row.modelData.id, shortcut);
                        root.movedId = from ? row.modelData.id : '';
                        root.movedFrom = from;
                    }
                }
                Column {
                    id: repair
                    width: parent.width
                    visible: row.repairVisible
                    spacing: Metrics.space2
                    property var detail: row.candidate && row.candidate.details.length ? row.candidate.details[0] : null
                    PentadText {
                        width: parent.width
                        visible: root.problem(row.modelData)
                        role: "body"
                        font.weight: Font.Medium
                        textFormat: Text.PlainText
                        text: row.candidate.details.length>1 ? root.t('{count} bindings share this shortcut', {count:row.candidate.details.length})
                            : repair.detail && repair.detail.owner ? root.t('Current binding: {name}', {name:repair.detail.owner})
                            : root.t('Current binding: application unknown')
                    }
                    PentadText {
                        width: parent.width
                        visible: root.problem(row.modelData) && !!repair.detail
                        role: "caption"
                        color: Theme.tokens.textMuted
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        text: repair.detail ? (repair.detail.dispatcher || root.t('Unknown dispatcher'))
                            + (repair.detail.reference ? ' · ' + root.t('Lua reference {id} (command hidden)', {id:repair.detail.reference})
                                : repair.detail.argument ? ' · ' + repair.detail.argument : '') : ''
                    }
                    PentadText {
                        width: parent.width
                        visible: text !== ''
                        role: "caption"
                        color: Theme.tokens.textMuted
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        text: row.confirming === 'take' ? (row.candidate.recoverable
                            ? root.t('Replace this shortcut for the current session? Undo restores the previous binding. Hyprland configuration stays unchanged.')
                            : root.t('Replace this shortcut for the current session? Undo can reload Hyprland’s configuration, but a hidden runtime-only binding may not return.'))
                            : row.confirming === 'undo' ? (row.previous && row.previous.recoverable
                                ? root.t('Restore the captured previous binding?')
                                : root.t('Reload Hyprland’s configuration? Other runtime-only changes may reset; the previous hidden command cannot be guaranteed.'))
                            : row.previous ? (root.hotkeys.overrideMessages[row.modelData.id] ? '' : root.t('Current session only. Hyprland config unchanged.'))
                            : row.candidate && !row.candidate.ok ? root.t('Cannot safely replace this binding. Choose another shortcut.') : ''
                    }
                    PentadText {
                        width:parent.width
                        visible:text!==''
                        role:"caption"
                        color: root.problem(row.modelData) ? Theme.tokens.error : Theme.tokens.textMuted
                        textFormat:Text.PlainText
                        wrapMode:Text.Wrap
                        text: root.hotkeys && root.hotkeys.overrideMessages ? root.overrideMessage(root.hotkeys.overrideMessages[row.modelData.id]||'') : ''
                    }
                    Flow {
                        width: parent.width; spacing: Metrics.space2
                        PentadButton {
                            objectName:"shortcut-use-exact"
                            visible: root.problem(row.modelData) && row.candidate.ok && row.confirming===''
                            controlHeight:Metrics.controlSmall;variant:"primary"
                            text:root.t('Use this shortcut')
                            requestedEnabled:!row.working && root.hotkeys.overrideIdle()
                            onClicked:{row.confirmStamp=row.candidate.stamp;row.confirming='take';}
                        }
                        PentadButton {
                            objectName:"shortcut-choose-another"
                            visible: root.problem(row.modelData) && row.confirming==='' && !row.previous
                            controlHeight:Metrics.controlSmall
                            text:root.t('Choose another')
                            requestedEnabled:!row.working
                            onClicked:shortcutField.start()
                        }
                        PentadButton {
                            objectName:"shortcut-undo-exact"
                            visible: !!row.previous && row.confirming===''
                            controlHeight:Metrics.controlSmall
                            text:row.previous && row.previous.recoverable ? root.t('Undo') : root.t('Reload to recover')
                            requestedEnabled:!row.working && root.hotkeys.overrideIdle()
                            onClicked:row.confirming='undo'
                        }
                        PentadButton {
                            objectName:"shortcut-confirm-exact"
                            visible:row.confirming!==''
                            controlHeight:Metrics.controlSmall;variant:"primary"
                            text:row.confirming==='take'?root.t('Replace'):row.previous && row.previous.recoverable?root.t('Restore'):root.t('Reload')
                            requestedEnabled:!row.working && root.hotkeys.overrideIdle()
                            onClicked:{
                                if(row.confirming==='take')root.hotkeys.confirmTakeover(row.modelData.id,row.confirmStamp);
                                else root.hotkeys.confirmRecovery(row.modelData.id);
                                row.confirming='';row.confirmStamp='';
                            }
                        }
                        PentadButton {
                            objectName:"shortcut-cancel-exact"
                            visible:row.confirming!==''
                            controlHeight:Metrics.controlSmall; text:root.t('Cancel')
                            onClicked:{row.confirming='';row.confirmStamp='';}
                        }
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
