pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/screenshot-settings.mjs" as Settings

// The screenshot settings dialog body: title row, sectioned form (saving, global and editor
// shortcuts, the Hyprland fragment) and an action bar. Edits land in a draft; Save validates
// and writes the `screenshots` document, Export writes the Hyprland fragment.
Item {
    id: root
    required property var services
    property bool ownerVisible: true
    signal closeRequested()

    readonly property var stored: services.config.documents.screenshots || Settings.screenshotDefaults
    property var draft: JSON.parse(JSON.stringify(stored))
    property string pendingId: ''
    property bool exporting: false
    property string message: ''
    property bool failed: false
    readonly property bool dirty: JSON.stringify(draft) !== JSON.stringify(stored)
    readonly property real gutter: 24
    readonly property real barHeight: 64

    function tr(source, args) { return services.text(source, args); }
    function edit(key, value) {
        draft = Object.assign({}, draft, { [key]: value });
        message = '';
        failed = false;
    }
    function shortcut(group, key, value) {
        edit(group, Object.assign({}, draft[group], { [key]: value }));
    }
    function validated() {
        try {
            const value = Settings.parseScreenshotSettings(draft);
            failed = false;
            message = '';
            return value;
        } catch (error) {
            failed = true;
            message = tr('Check shortcuts and values: ') + error.message;
            return null;
        }
    }
    function save() {
        const value = validated();
        if (value && !pendingId) pendingId = services.config.save('screenshots', value);
    }
    function exportBindings() {
        const value = validated();
        if (!value) return;
        if (services.screenshot.exportBindings(Settings.hyprlandScreenshotBindings(value))) exporting = true;
        else {
            failed = true;
            message = tr('Export is unavailable.');
        }
    }
    function restoreDefaults() {
        draft = JSON.parse(JSON.stringify(Settings.screenshotDefaults));
        failed = false;
        message = tr('Defaults restored. Save to apply.');
    }

    readonly property var localLabels: ({
        select: tr('Select'), brush: tr('Brush'), line: tr('Line'), arrow: tr('Arrow'),
        rectangle: tr('Rectangle'), ellipse: tr('Ellipse'), text: tr('Text'),
        highlight: tr('Highlight'), redact: tr('Redact'), crop: tr('Crop'),
        undo: tr('Undo'), redo: tr('Redo'), copy: tr('Copy'),
        save: tr('Save'), accept: tr('Copy and close'), cancel: tr('Close'),
        delete: tr('Delete')
    })
    readonly property var globalLabels: ({
        edit: tr('Region and editor'), copy: tr('Quick region'),
        window: tr('Active window'), monitor: tr('Current monitor')
    })
    readonly property var globalKeys: Object.keys(Settings.screenshotDefaults.globalKeys)
    readonly property var localKeys: Object.keys(Settings.screenshotDefaults.localKeys)

    Connections {
        target: root.services.config
        function onCommandFinished(id, result) {
            if (id !== root.pendingId) return;
            root.pendingId = '';
            root.failed = !result.ok;
            root.message = result.ok ? root.tr('Settings saved.') : result.message || result.reason;
            if (result.ok) root.draft = JSON.parse(JSON.stringify(root.stored));
        }
    }
    Connections {
        target: root.services.screenshot
        function onBindingsExported(result) {
            root.exporting = false;
            root.failed = !result.ok;
            root.message = result.ok ? root.tr('Fragment saved: ') + result.path
                : result.error || root.tr('Could not export.');
        }
    }

    Item {
        id: header
        objectName: "screenshot-settings-header"
        x: 0
        y: 0
        width: parent.width
        height: root.barHeight
        PentadIcon {
            id: titleIcon
            x: root.gutter
            anchors.verticalCenter: parent.verticalCenter
            source: Qt.resolvedUrl("../../assets/icons/material/screenshot-region-symbolic.svg")
            pixelSize: Metrics.statusIcon
            color: Theme.tokens.accent
        }
        PentadText {
            anchors.left: titleIcon.right
            anchors.leftMargin: Metrics.space3
            anchors.right: closeButton.left
            anchors.rightMargin: Metrics.space3
            anchors.verticalCenter: parent.verticalCenter
            text: root.tr('Screenshots')
            textFormat: Text.PlainText
            role: "title"
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            Accessible.role: Accessible.Heading
        }
        PentadButton {
            id: closeButton
            objectName: "screenshot-settings-close"
            anchors.right: parent.right
            anchors.rightMargin: root.gutter - 4
            anchors.verticalCenter: parent.verticalCenter
            iconSource: Qt.resolvedUrl('../../assets/icons/material/close-symbolic.svg')
            iconSize: Metrics.panelIcon
            controlHeight: Metrics.controlSmall
            implicitWidth: Metrics.controlSmall
            accessibleName: root.tr('Close')
            background: Rectangle {
                radius: height / 2
                color: closeButton.down ? Theme.tokens.surfaceOverlay : closeButton.hovered ? Theme.tokens.layerHover : "transparent"
                border.width: closeButton.visualFocus ? Metrics.focusRing : 0
                border.color: Theme.tokens.accent
            }
            onClicked: root.closeRequested()
        }
    }

    PentadScrollView {
        id: scroll
        x: 0
        y: header.height
        width: parent.width
        height: Math.max(0, parent.height - header.height - footer.height)
        contentWidth: availableWidth
        clip: true
        Column {
            id: body
            x: root.gutter
            width: Math.max(0, scroll.availableWidth - 2 * root.gutter)
            topPadding: 20
            bottomPadding: Metrics.space5
            spacing: Metrics.space5

            SettingsSection {
                width: body.width
                title: root.tr('Saving')
                SettingsRow {
                    width: parent.width
                    label: root.tr('Folder')
                    helpText: root.tr('An absolute path. Empty means Pictures/Pentad.')
                    infoAccessibleName: root.tr('About the folder')
                    PentadTextField {
                        id: directoryField
                        objectName: "screenshot-directory"
                        width: parent.width
                        implicitWidth: Metrics.settingsFieldWidth
                        implicitHeight: Metrics.controlSmall
                        capsule: Metrics.settingsFieldCapsule
                        fill: Theme.tokens.surfaceOverlay
                        text: root.draft.directory
                        accessibleName: root.tr('Screenshot folder')
                        placeholderText: root.tr('Pictures/Pentad')
                        onTextEdited: root.edit('directory', text)
                    }
                }
                SettingsRow {
                    width: parent.width
                    label: root.tr('Also save a file when copying')
                    PentadToggle {
                        objectName: "screenshot-autosave"
                        anchors.right: parent ? parent.right : undefined
                        implicitHeight: Metrics.controlSmall
                        checked: root.draft.autoSave
                        accessibleName: root.tr('Also save a file when copying')
                        onToggled: root.edit('autoSave', checked)
                    }
                }
            }

            SettingsSection {
                id: globalSection
                width: body.width
                title: root.tr('Global shortcuts')
                helpText: root.tr('After changing keys, save settings and export the fragment. Source it in your Hyprland configuration. The configured combinations replace their previous bindings.')
                infoAccessibleName: root.tr('About global shortcuts')
                Repeater {
                    model: root.globalKeys
                    delegate: SettingsRow {
                        id: globalRow
                        required property string modelData
                        width: globalSection.width
                        label: root.globalLabels[modelData]
                        SettingsShortcutField {
                            objectName: "screenshot-global-" + globalRow.modelData
                            width: parent.width
                            value: root.draft.globalKeys[globalRow.modelData] || ''
                            accessibleName: globalRow.label
                            recordLabel: root.tr('Record')
                            cancelLabel: root.tr('Cancel')
                            clearLabel: root.tr('Clear')
                            pressText: root.tr('Press keys')
                            disabledText: root.tr('Off')
                            modifierText: root.tr('Add a modifier, like Super or Alt.')
                            invalidText: root.tr('That key cannot be bound.')
                            clearable: true
                            onCommitted: function(shortcut) { root.shortcut('globalKeys', globalRow.modelData, shortcut); }
                        }
                    }
                }
            }

            SettingsSection {
                id: editorSection
                width: body.width
                title: root.tr('Editor shortcuts')
                helpText: root.tr('Active only while the editor is open, so a single key is enough. Click a key to rebind it.')
                infoAccessibleName: root.tr('About editor shortcuts')
                // Editor keys on the section card as a grid, two per line where there is room;
                // cells are told apart by thin separator lines. The grid keeps the rows' two lines:
                // the first label starts and the last key ends Metrics.settingsRowInset from the card.
                Item {
                    id: editorGrid
                    objectName: "screenshot-editor-grid"
                    width: parent.width
                    readonly property int columns: width >= 520 ? 2 : 1
                    readonly property real cellHeight: Metrics.settingsRowMinHeight
                    readonly property real cellWidth: width / columns
                    readonly property int rowCount: Math.ceil(root.localKeys.length / columns)
                    implicitHeight: rowCount * cellHeight
                    Repeater {
                        model: root.localKeys
                        delegate: Item {
                            id: cell
                            required property int index
                            required property string modelData
                            readonly property int row: Math.floor(index / editorGrid.columns)
                            readonly property int column: index % editorGrid.columns
                            x: column * editorGrid.cellWidth
                            y: row * editorGrid.cellHeight
                            width: editorGrid.cellWidth
                            height: editorGrid.cellHeight
                            Rectangle {
                                visible: cell.row > 0
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: cell.column === 0 ? Metrics.settingsRowInset : Metrics.space2
                                anchors.rightMargin: cell.column === editorGrid.columns - 1 ? Metrics.settingsRowInset : Metrics.space2
                                height: 1
                                color: Theme.tokens.outline
                            }
                            Rectangle {
                                visible: cell.column > 0
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.topMargin: Metrics.space3
                                anchors.bottomMargin: Metrics.space3
                                width: 1
                                color: Theme.tokens.outline
                            }
                            PentadText {
                                anchors.left: parent.left
                                anchors.leftMargin: cell.column === 0 ? Metrics.settingsRowInset : Metrics.space4
                                anchors.right: keyField.left
                                anchors.rightMargin: Metrics.space2
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.localLabels[cell.modelData]
                                textFormat: Text.PlainText
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            SettingsShortcutField {
                                id: keyField
                                objectName: "screenshot-local-" + cell.modelData
                                anchors.right: parent.right
                                anchors.rightMargin: cell.column === editorGrid.columns - 1 ? Metrics.settingsRowInset : Metrics.space4
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(150, cell.width * 0.5)
                                value: root.draft.localKeys[cell.modelData] || ''
                                accessibleName: root.localLabels[cell.modelData]
                                recordLabel: root.tr('Record')
                                cancelLabel: root.tr('Cancel')
                                clearLabel: root.tr('Clear')
                                pressText: root.tr('Key…')
                                disabledText: root.tr('Off')
                                invalidText: root.tr('That key cannot be bound.')
                                compact: true
                                clearable: true
                                requireModifier: false
                                onCommitted: function(shortcut) { root.shortcut('localKeys', cell.modelData, shortcut); }
                            }
                        }
                    }
                }
            }

            SettingsSection {
                id: fragmentSection
                width: body.width
                title: root.tr('Hyprland fragment')
                collapsible: true
                collapsed: true
                helpText: root.tr('Generated from the global shortcuts. Export writes it to a file; source that file from your Hyprland configuration.')
                infoAccessibleName: root.tr('About the fragment')
                TextArea {
                    objectName: "screenshot-fragment"
                    width: parent.width
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    color: Theme.tokens.text
                    font.family: 'monospace'
                    font.pixelSize: Metrics.textCaption
                    padding: Metrics.space4
                    text: {
                        try {
                            return Settings.hyprlandScreenshotBindings(root.draft);
                        } catch (_error) {
                            return root.tr('Fix shortcut values first.');
                        }
                    }
                    background: Item {}
                }
            }
        }
    }

    Item {
        id: footer
        objectName: "screenshot-settings-footer"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: root.barHeight
        Row {
            id: status
            anchors.left: parent.left
            anchors.leftMargin: root.gutter
            anchors.right: actions.left
            anchors.rightMargin: Metrics.space4
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space2
            visible: root.message !== ''
            PentadIcon {
                visible: root.failed
                anchors.verticalCenter: parent.verticalCenter
                source: Qt.resolvedUrl('../../assets/icons/material/screenshot/error-symbolic.svg')
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.error
            }
            PentadText {
                objectName: "screenshot-settings-message"
                width: Math.max(0, status.width - (root.failed ? Metrics.panelIcon + status.spacing : 0))
                anchors.verticalCenter: parent.verticalCenter
                text: root.message
                textFormat: Text.PlainText
                role: "caption"
                maximumLineCount: 2
                elide: Text.ElideRight
                wrapMode: Text.Wrap
                color: root.failed ? Theme.tokens.error : Theme.tokens.textMuted
            }
        }
        Row {
            id: actions
            anchors.right: parent.right
            anchors.rightMargin: root.gutter
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space2
            PentadButton {
                id: resetButton
                objectName: "screenshot-settings-reset"
                text: root.tr('Defaults')
                accessibleName: root.tr('Restore defaults')
                controlHeight: Metrics.controlMedium
                background: Rectangle {
                    radius: height / 2
                    color: resetButton.down ? Theme.tokens.surfaceOverlay : resetButton.hovered ? Theme.tokens.layerHover : "transparent"
                    border.width: resetButton.visualFocus ? Metrics.focusRing : 0
                    border.color: Theme.tokens.accent
                }
                onClicked: root.restoreDefaults()
            }
            PentadButton {
                objectName: "screenshot-settings-export"
                text: root.tr('Export bindings')
                accessibleName: text
                controlHeight: Metrics.controlMedium
                pending: root.exporting
                onClicked: root.exportBindings()
            }
            // No accent flood: the primary action is told apart by tonal elevation and accent text.
            PentadButton {
                id: saveButton
                objectName: "screenshot-settings-save"
                text: root.tr('Save')
                accessibleName: text
                controlHeight: Metrics.controlMedium
                pending: root.pendingId !== ''
                requestedEnabled: root.dirty
                checked: root.dirty
                onClicked: root.save()
            }
        }
    }
}
