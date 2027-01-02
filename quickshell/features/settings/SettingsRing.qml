pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.components
import qs.theme
import qs.features.ring
import "../../logic/hotkeys.mjs" as Keys
import "../../logic/ring.mjs" as Ring
import "../../logic/vendor/ring-interaction-v1.mjs" as Geometry

// Settings > Ring. `panel` picks the card:
//   ring-keys    what opens the ring: a key (recorded like any shortcut) and a mouse button (chosen
//                from a list, because a button pressed here would also press this window)
//   ring-pieces  the ring itself as its own preview, with the editor of the chosen place beside it
// The ring is the `ring` config document (services/Ring.qml, logic/ring.mjs); every edit is saved at once.
Item {
    id: root
    required property var services
    required property string panel
    readonly property var ring: services.ring || null
    readonly property var hotkeys: services.hotkeys || null
    readonly property var slots: ring ? ring.slots : []
    // The place being edited.
    property int selected: 0
    readonly property bool wide: width >= 640
    readonly property var apps: (services.spotlight && services.spotlight.catalog ? services.spotlight.catalog : []).map(app => ({
                id: app.id,
                name: app.name,
                iconName: app.iconName
            })).sort((a, b) => a.name.localeCompare(b.name))
    readonly property var buttons: [{
            value: '',
            label: t('None')
        }].concat(Keys.MOUSE_BUTTONS.map((name, index) => ({
                value: name,
                label: root.t(['Middle button', 'Side button', 'Extra button', 'Forward button', 'Back button', 'Task button'][index])
            })))
    objectName: "settings-panel-" + panel
    implicitHeight: panel === 'ring-keys' ? keys.implicitHeight : pieces.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function keysText(combo) {
        return combo.split('+').join(' + ');
    }
    function note(id) {
        const status = hotkeys ? hotkeys.status[id] : null;
        if (!status)
            return '';
        if (status.state === 'taken')
            return t('{keys} is used by Hyprland for “{what}”. Choose another key, or record it to take it over.', {
                keys: keysText(status.combo),
                what: status.label
            });
        if (status.state === 'duplicate')
            return t('{name} already has this key.', {
                name: t(status.label)
            });
        return '';
    }
    function appInfo(id) {
        const app = root.apps.find(entry => entry.id === id);
        return app ? {
            name: app.name,
            icon: app.iconName ? Quickshell.iconPath(app.iconName, true) : ''
        } : null;
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: keys
        objectName: "settings-section-fields"
        visible: root.panel === 'ring-keys'
        width: parent.width
        SettingsRow {
            id: keyRow
            objectName: "settings-ring-key"
            width: keys.width
            label: root.t('Keyboard')
            helpText: root.note('ring') || root.t('Hold it, move towards a piece, let go. A short press leaves the ring open for a click.')
            error: root.note('ring') !== ''
            errorText: helpText
            modified: !!root.hotkeys && root.hotkeys.isExplicit('ring')
            reviewAccessibleName: root.t('Back to the default key')
            onResetRequested: root.hotkeys.reset('ring')
            SettingsShortcutField {
                value: root.hotkeys ? root.hotkeys.keyFor('ring') : ''
                enabled: !!root.hotkeys && root.hotkeys.enabled
                accessibleName: keyRow.label
                recordLabel: root.t('Record')
                cancelLabel: root.t('Cancel')
                clearLabel: root.t('Clear')
                pressText: root.t('Press keys')
                disabledText: root.t('None')
                modifierText: root.t('Add a modifier, like Super or Alt.')
                invalidText: root.t('That key cannot be bound.')
                compact: true
                clearable: true
                onCommitted: shortcut => root.hotkeys.set('ring', shortcut)
            }
        }
        SettingsRow {
            id: buttonRow
            objectName: "settings-ring-button"
            width: keys.width
            label: root.t('Mouse button')
            helpText: root.note('ring-button') || root.t('The button stops doing what it did in apps. Side buttons are the usual choice.')
            error: root.note('ring-button') !== ''
            errorText: helpText
            PentadComboBox {
                implicitHeight: Metrics.controlSmall
                fitContent: true
                fill: Theme.tokens.surfaceOverlay
                model: root.buttons
                textRole: "label"
                valueRole: "value"
                enabled: !!root.hotkeys && root.hotkeys.enabled
                currentIndex: Math.max(0, root.buttons.findIndex(option => option.value === (root.hotkeys ? root.hotkeys.keyFor('ring-button') : '')))
                accessibleName: buttonRow.label
                onActivated: index => root.hotkeys.set('ring-button', root.buttons[index].value)
            }
        }
    }

    Item {
        id: pieces
        visible: root.panel === 'ring-pieces'
        width: parent.width
        implicitHeight: root.wide ? Math.max(stage.height, editor.height + reset.height) : stage.height + editor.height + reset.height
        // The ring as it opens: press a place to edit it. The chosen group shows its pieces.
        Item {
            id: stage
            objectName: "settings-ring-stage"
            width: root.wide ? Math.min(2 * (Geometry.GEOMETRY.subOuter + Metrics.space4), Math.round(pieces.width * 0.48)) : pieces.width
            height: 2 * (Geometry.GEOMETRY.subOuter + Metrics.space4)
            RingView {
                id: preview
                anchors.fill: parent
                services: root.services
                slots: root.slots
                actions: root.ring ? root.ring.actions : []
                editing: true
                selected: root.selected
                showLabel: false
                appInfo: root.appInfo
                choice: {
                    const item = root.slots[root.selected];
                    return item && item.kind === 'group' ? {
                        slot: root.selected,
                        sub: editor.child,
                        group: root.selected
                    } : {
                        slot: -1,
                        sub: -1,
                        group: -1
                    };
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    const dx = (mouse.x - width / 2) / preview.geometryScale, dy = (mouse.y - height / 2) / preview.geometryScale;
                    const picked = Geometry.pick(dx, dy, root.slots, preview.openGroup);
                    if (picked.group >= 0 && picked.group === root.selected && picked.sub >= 0) {
                        editor.child = picked.sub;
                        return;
                    }
                    const place = Geometry.placeAt(dx, dy);
                    if (place < 0 || Math.sqrt(dx * dx + dy * dy) > Geometry.GEOMETRY.outer + Geometry.GEOMETRY.gap)
                        return;
                    editor.child = -1;
                    root.selected = place;
                }
            }
        }
        SettingsRingPiece {
            id: editor
            objectName: "settings-section-fields"
            x: root.wide ? stage.width : 0
            y: root.wide ? 0 : stage.height
            width: pieces.width - x
            services: root.services
            apps: root.apps
            item: root.slots[root.selected] || null
            onEdited: next => {
                // A piece that still lacks what it runs is not saved; the rows keep asking for it.
                if (root.ring && Ring.complete(next))
                    root.ring.setSlot(root.selected, next);
            }
        }
        SettingsRow {
            id: reset
            objectName: "settings-ring-reset"
            x: editor.x
            y: editor.y + editor.height
            width: editor.width
            label: root.t('Start over')
            helpText: root.ring && root.ring.lastError ? root.ring.lastError : root.t('Puts back the ring Pentad ships.')
            error: !!root.ring && root.ring.lastError !== ''
            errorText: helpText
            PentadButton {
                controlHeight: Metrics.controlSmall
                variant: 'danger'
                text: root.t('Restore the ring')
                requestedEnabled: !!root.ring && root.ring.writable
                onClicked: {
                    editor.child = -1;
                    root.ring.reset();
                }
            }
        }
    }
}
