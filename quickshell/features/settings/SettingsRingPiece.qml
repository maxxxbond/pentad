pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/ring.mjs" as Ring

// The editor of one piece of the Ring (SettingsRing.qml): what it does, and what that needs: an
// action of the shell, an app, a command line, keys to press, or a group of up to five pieces.
// A piece inside a group is edited by the same rows, without the choice of a group.
Column {
    id: root
    // Set after creation when a group loads this editor for one of its pieces.
    property var services: null
    // The piece, or null for an empty place.
    property var item: null
    property bool nested: false
    // [{ id, name }] of the installed apps.
    property var apps: []
    // The piece of this group being edited, and -1 for none.
    property int child: -1
    readonly property var ring: services ? services.ring : null
    readonly property string kind: item ? item.kind : 'none'
    readonly property var kinds: [{
            value: 'none',
            label: nested ? t('Nothing') : t('Empty')
        }, {
            value: 'action',
            label: t('Pentad action')
        }, {
            value: 'app',
            label: t('App')
        }, {
            value: 'command',
            label: t('Command')
        }, {
            value: 'keys',
            label: t('Keys')
        }].concat(nested ? [] : [{
            value: 'group',
            label: t('Group')
        }])
    readonly property var actionOptions: (ring ? ring.actions : []).map(entry => ({
                value: entry.id,
                label: entry.group === 'tools' ? entry.label : root.t(entry.label)
            }))
    // The whole piece after an edit; null empties the place.
    signal edited(var item)

    function t(source, args) {
        return services ? services.text(source, args) : source;
    }
    function indexOf(options, value) {
        for (let i = 0; i < options.length; i++)
            if (options[i].value === value)
                return i;
        return -1;
    }
    function change(fields) {
        root.edited(Object.assign({}, root.item, fields));
    }
    function setKind(kind) {
        if (kind === root.kind)
            return;
        if (kind === 'none') {
            root.edited(null);
            return;
        }
        const fresh = Ring.blank(kind);
        if (kind === 'app')
            fresh.id = root.apps.length ? root.apps[0].id : '';
        root.child = -1;
        root.edited(fresh);
    }

    SettingsRow {
        objectName: "settings-ring-kind"
        width: root.width
        label: root.nested ? root.t('This piece') : root.t('This place')
        PentadComboBox {
            implicitHeight: Metrics.controlSmall
            fitContent: true
            fill: Theme.tokens.surfaceOverlay
            model: root.kinds
            textRole: "label"
            valueRole: "value"
            currentIndex: root.indexOf(root.kinds, root.kind)
            accessibleName: root.t('What it does')
            onActivated: index => root.setKind(root.kinds[index].value)
        }
    }
    SettingsRow {
        objectName: "settings-ring-action"
        visible: root.kind === 'action'
        width: root.width
        label: root.t('Action')
        PentadComboBox {
            implicitHeight: Metrics.controlSmall
            fitContent: true
            fill: Theme.tokens.surfaceOverlay
            model: root.actionOptions
            textRole: "label"
            valueRole: "value"
            currentIndex: root.kind === 'action' ? root.indexOf(root.actionOptions, root.item.id) : -1
            accessibleName: root.t('Action')
            onActivated: index => root.change({
                    id: root.actionOptions[index].value
                })
        }
    }
    SettingsRow {
        objectName: "settings-ring-app"
        visible: root.kind === 'app'
        width: root.width
        label: root.t('App')
        helpText: root.apps.length ? '' : root.t('No apps found.')
        PentadComboBox {
            readonly property var options: root.apps.map(app => ({
                        value: app.id,
                        label: app.name
                    }))
            implicitHeight: Metrics.controlSmall
            fitContent: true
            fill: Theme.tokens.surfaceOverlay
            model: options
            textRole: "label"
            valueRole: "value"
            currentIndex: root.kind === 'app' ? root.indexOf(options, root.item.id) : -1
            accessibleName: root.t('App')
            onActivated: index => root.change({
                    id: options[index].value
                })
        }
    }
    SettingsRow {
        objectName: "settings-ring-command"
        visible: root.kind === 'command'
        width: root.width
        label: root.t('Command')
        helpText: root.t('Runs in a shell, like a command in your compositor’s config.')
        wideControl: true
        PentadTextField {
            width: parent ? parent.width : 0
            height: Metrics.controlSmall
            fill: Theme.tokens.surfaceOverlay
            placeholderText: 'firefox --new-window'
            accessibleName: root.t('Command')
            text: root.kind === 'command' ? root.item.command : ''
            onEditingFinished: if (root.kind === 'command' && text !== root.item.command)
                root.change({
                    command: text
                })
        }
    }
    SettingsRow {
        objectName: "settings-ring-keys"
        visible: root.kind === 'keys'
        width: root.width
        label: root.t('Keys')
        helpText: root.ring && !root.ring.sendsKeys ? root.t('Pentad can press keys for you on Hyprland only.') : root.t('Pressed in the window you were in.')
        SettingsShortcutField {
            value: root.kind === 'keys' ? root.item.combo : ''
            accessibleName: root.t('Keys')
            recordLabel: root.t('Record')
            cancelLabel: root.t('Cancel')
            clearLabel: root.t('Clear')
            pressText: root.t('Press keys')
            disabledText: root.t('None')
            modifierText: root.t('Add a modifier, like Super or Alt.')
            invalidText: root.t('That key cannot be bound.')
            compact: true
            onCommitted: shortcut => root.change({
                    combo: shortcut
                })
        }
    }
    SettingsRow {
        objectName: "settings-ring-name"
        visible: root.kind === 'command' || root.kind === 'keys' || root.kind === 'group'
        width: root.width
        label: root.t('Name')
        controlWidth: 6 * Metrics.space6
        PentadTextField {
            width: 6 * Metrics.space6
            height: Metrics.controlSmall
            fill: Theme.tokens.surfaceOverlay
            placeholderText: root.kind === 'group' ? root.t('Group') : root.t('Shown on the ring')
            accessibleName: root.t('Name')
            maximumLength: 40
            text: root.item && root.item.label !== undefined ? root.item.label : ''
            onEditingFinished: if (root.item && root.item.label !== undefined && text !== root.item.label)
                root.change({
                    label: text
                })
        }
    }
    SettingsRow {
        id: iconRow
        objectName: "settings-ring-icon"
        visible: root.kind === 'command' || root.kind === 'group'
        width: root.width
        label: root.t('Icon')
        wideControl: true
        Flow {
            width: iconRow.innerWidth
            spacing: Metrics.space1
            Repeater {
                model: Ring.ICON_NAMES
                delegate: PentadButton {
                    required property string modelData
                    readonly property bool current: !!root.item && (root.item.icon || (root.kind === 'group' ? 'apps' : 'code')) === modelData
                    width: Metrics.controlMedium
                    controlHeight: Metrics.controlMedium
                    iconSize: Metrics.exposedIcon
                    restFill: Theme.tokens.layerWash
                    checkable: true
                    checked: current
                    filledChecked: true
                    iconSource: Qt.resolvedUrl('../../assets/icons/' + Ring.ICONS[modelData])
                    accessibleName: modelData
                    onClicked: root.change({
                        icon: modelData
                    })
                }
            }
        }
    }
    // A group's own pieces: one chip each, and the rows of the one being edited.
    SettingsRow {
        id: piecesRow
        objectName: "settings-ring-pieces"
        visible: root.kind === 'group'
        width: root.width
        label: root.t('Pieces')
        helpText: root.t('Up to five. They open outside the group’s place.')
        wideControl: true
        Flow {
            width: piecesRow.innerWidth
            spacing: Metrics.space1
            Repeater {
                model: root.kind === 'group' ? root.item.items.length : 0
                delegate: PentadButton {
                    required property int index
                    readonly property var info: Ring.describe(root.item.items[index], root.ring ? root.ring.actions : [])
                    readonly property var app: root.item.items[index].kind === 'app' ? root.apps.find(entry => entry.id === root.item.items[index].id) : null
                    controlHeight: Metrics.controlSmall
                    restFill: Theme.tokens.layerWash
                    checkable: true
                    checked: root.child === index
                    filledChecked: true
                    text: app ? app.name : info.translate ? root.t(info.label) : info.label || root.t('New piece')
                    onClicked: root.child = root.child === index ? -1 : index
                }
            }
            PentadButton {
                objectName: "settings-ring-add-piece"
                visible: root.kind === 'group' && root.item.items.length < Ring.MAX_GROUP
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.layerWash
                leadingIcon: Qt.resolvedUrl('../../assets/icons/material/controls/add-symbolic.svg')
                text: root.t('Add a piece')
                onClicked: {
                    const at = root.item.items.length;
                    root.child = at;
                    root.edited(Ring.withChild(root.item, at, Ring.blank('action')));
                }
            }
        }
    }
    Loader {
        width: root.width
        active: !root.nested && root.kind === 'group' && root.child >= 0 && root.child < root.item.items.length
        visible: active
        source: active ? "SettingsRingPiece.qml" : ""
        onLoaded: {
            item.services = Qt.binding(() => root.services);
            item.apps = Qt.binding(() => root.apps);
            item.item = Qt.binding(() => root.kind === 'group' && root.child >= 0 ? root.item.items[root.child] || null : null);
            item.nested = true;
            item.edited.connect(function (next) {
                const at = root.child;
                if (next === null)
                    root.child = -1;
                root.edited(Ring.withChild(root.item, at, next));
            });
        }
    }
}
