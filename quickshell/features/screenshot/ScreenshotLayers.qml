pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/screenshot.mjs" as Model

// The annotations as a list of layers beside the chosen area, topmost first. A row selects its
// annotation; dragging a row changes the stacking order; double-click renames it; the two buttons
// hide it and protect it from being moved or deleted.
ContinuousSurface {
    id: root
    required property var services
    required property var document
    // Names and captions remain document data; ordinal handles only live during this capture.
    property string captureScope: ''
    property string badgeScope: ''
    property var badges: null
    function updateBadges() {
        badges = Model.layerBadgeState(document, badgeScope === captureScope ? badges : null);
        badgeScope = captureScope;
    }
    onDocumentChanged: Qt.callLater(updateBadges)
    onCaptureScopeChanged: Qt.callLater(updateBadges)
    Component.onCompleted: updateBadges()
    property string selectedId: ''
    property bool busy: false
    readonly property int padding: Metrics.space2
    readonly property int rowHeight: Metrics.controlSmall + 4
    readonly property int visibleRows: 9
    readonly property var layers: Model.layerList(document)
    readonly property var kinds: ({
            brush: {
                icon: 'edit',
                label: 'Brush'
            },
            highlight: {
                icon: 'ink-highlighter',
                label: 'Highlight'
            },
            line: {
                icon: 'horizontal-rule',
                label: 'Line'
            },
            arrow: {
                icon: 'north-east',
                label: 'Arrow'
            },
            rectangle: {
                icon: 'rectangle',
                label: 'Rectangle'
            },
            ellipse: {
                icon: 'circle',
                label: 'Ellipse'
            },
            text: {
                icon: 'text-fields',
                label: 'Text'
            },
            redact: {
                icon: 'format-color-fill',
                label: 'Redact'
            },
            step: {
                icon: 'counter-1',
                label: 'Numbered step'
            },
            blur: {
                icon: 'blur-on',
                label: 'Blur'
            },
            spotlight: {
                icon: 'flare',
                label: 'Focus area'
            }
        })
    // Row being renamed, and the row gap a dragged row would drop into (-1 when nothing is dragged).
    property string renamingId: ''
    property string dragId: ''
    property int dropGap: -1
    readonly property real panelWidth: 232
    readonly property real listHeight: Math.max(1, Math.min(visibleRows, layers.length)) * rowHeight
    readonly property real panelHeight: 2 * padding + grip.height + listHeight
    // Wanted top-left corner of the panel in the parent's coordinates.
    signal dragged(real x, real y)
    signal selected(string id)
    signal patched(string id, var patch)
    signal moved(string id, int index)
    // The panel gives keyboard focus back once a rename ends.
    signal renameFinished

    function icon(name) {
        return Qt.resolvedUrl('../../assets/icons/material/screenshot/' + name + '-symbolic.svg');
    }
    // A layer's own name, or what it is: its kind, and for text its first line.
    function label(annotation) {
        if (annotation.name)
            return annotation.name;
        const firstLine = annotation.type === 'text' ? String(annotation.text || '').split('\n')[0].trim() : '';
        if (annotation.type === 'step')
            return services.text('Step {number}', {
                number: annotation.number
            });
        return firstLine || services.text(kinds[annotation.type] ? kinds[annotation.type].label : '');
    }
    function finishRename(id, text) {
        if (renamingId !== id)
            return;
        renamingId = '';
        const annotation = document.annotations.find(function (item) {
            return item.id === id;
        });
        const name = String(text).trim().slice(0, Model.MAX_NAME_LENGTH);
        if (annotation && name !== (annotation.name || '') && name !== label(annotation))
            patched(id, {
                name: name
            });
        renameFinished();
    }
    function cancelRename() {
        renamingId = '';
        renameFinished();
    }
    // Dropping the row at `from` into the gap above row `gap` puts its annotation at this stacking index.
    function indexForDrop(from, gap) {
        const row = gap > from ? gap - 1 : gap;
        return layers.length - 1 - Math.max(0, Math.min(layers.length - 1, row));
    }

    width: panelWidth
    height: panelHeight
    extent: Metrics.radiusCard
    fill: Theme.tokens.surface
    edge: Theme.tokens.layerWell
    clipContent: false
    onVisibleChanged: {
        if (!visible && renamingId)
            cancelRename();
    }

    Column {
        x: root.padding
        y: root.padding
        width: root.width - 2 * root.padding

        Item {
            id: grip
            width: parent.width
            height: Metrics.controlSmall
            Accessible.name: root.services.text('Move panel')
            PentadIcon {
                id: gripIcon
                x: 4
                anchors.verticalCenter: parent.verticalCenter
                source: root.icon('layers')
                pixelSize: Metrics.exposedIcon
                color: Theme.tokens.textMuted
            }
            PentadText {
                anchors.verticalCenter: parent.verticalCenter
                x: gripIcon.x + gripIcon.width + Metrics.space2
                text: root.services.text('Layers')
                color: Theme.tokens.textMuted
            }
            PentadText {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: Metrics.space2
                visible: root.layers.length > 0
                role: 'caption'
                font.features: ({
                        'tnum': 1
                    })
                text: root.layers.length
                color: Theme.tokens.textMuted
            }
            MouseArea {
                property point grab: Qt.point(0, 0)
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPressed: function (mouse) {
                    grab = mapToItem(root, mouse.x, mouse.y);
                }
                onPositionChanged: function (mouse) {
                    if (!pressed || !root.parent)
                        return;
                    const p = mapToItem(root.parent, mouse.x, mouse.y);
                    root.dragged(p.x - grab.x, p.y - grab.y);
                }
            }
        }

        Flickable {
            id: list
            width: parent.width
            height: root.listHeight
            contentHeight: rows.height
            clip: true
            interactive: contentHeight > height && !root.dragId
            boundsBehavior: Flickable.StopAtBounds

            PentadText {
                visible: root.layers.length === 0
                x: 4
                height: root.rowHeight
                verticalAlignment: Text.AlignVCenter
                text: root.services.text('Nothing drawn yet')
                color: Theme.tokens.textMuted
            }
            Column {
                id: rows
                width: list.width
                Repeater {
                    model: root.layers
                    delegate: Item {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property var annotation: modelData.annotation
                        readonly property bool current: annotation.id === root.selectedId
                        readonly property bool renaming: annotation.id === root.renamingId
                        readonly property int identityNumber: Model.layerBadgeNumber(annotation, root.badges)
                        readonly property bool hovered: rowArea.containsMouse || lockButton.hovered || eyeButton.hovered
                        width: rows.width
                        height: root.rowHeight
                        Accessible.role: Accessible.ListItem
                        Accessible.name: root.label(annotation) + (identityNumber > 0 ? ' ' + identityNumber : '')
                        Accessible.selected: current
                        Rectangle {
                            y: 1
                            width: parent.width
                            height: parent.height - 2
                            radius: height / 2
                            color: row.current ? Theme.tokens.surfaceOverlay : rowArea.containsMouse ? Theme.tokens.surfaceRaised : 'transparent'
                        }
                        PentadIcon {
                            id: kindIcon
                            x: Metrics.space2
                            anchors.verticalCenter: parent.verticalCenter
                            source: root.icon(root.kinds[row.annotation.type] ? root.kinds[row.annotation.type].icon : 'edit')
                            pixelSize: Metrics.exposedIcon
                            color: Theme.tokens.text
                            opacity: row.annotation.hidden ? 0.4 : 1
                        }
                        PentadText {
                            visible: !row.renaming
                            anchors.verticalCenter: parent.verticalCenter
                            x: kindIcon.x + kindIcon.width + Metrics.space2
                            width: Math.max(0, (badge.visible ? badge.x : buttons.x) - x - Metrics.space1)
                            text: root.label(row.annotation)
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                            opacity: row.annotation.hidden ? 0.4 : 1
                        }
                        Rectangle {
                            id: badge
                            visible: row.identityNumber > 0 && !row.renaming
                            x: buttons.x - width - Metrics.space1
                            anchors.verticalCenter: parent.verticalCenter
                            width: badgeInk.implicitWidth + 2 * Metrics.space1
                            height: Metrics.exposedIcon
                            radius: Metrics.radiusSmall
                            color: Theme.tokens.layerWell
                            opacity: row.annotation.hidden ? 0.4 : 1
                            Accessible.ignored: true
                            Row {
                                id: badgeInk
                                anchors.centerIn: parent
                                spacing: Metrics.space1
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Metrics.space2 - 2
                                    height: width
                                    radius: width / 2
                                    color: row.annotation.color
                                }
                                PentadText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: 'caption'
                                    color: Theme.tokens.textMuted
                                    font.features: ({'tnum': 1})
                                    text: String(row.identityNumber)
                                    Accessible.ignored: true
                                }
                            }
                        }
                        MouseArea {
                            id: rowArea
                            property real pressY: 0
                            anchors.fill: parent
                            hoverEnabled: true
                            preventStealing: true
                            enabled: !root.busy && !row.renaming
                            onPressed: function (mouse) {
                                pressY = mouse.y;
                                root.selected(row.annotation.id);
                            }
                            onPositionChanged: function (mouse) {
                                if (!pressed || (!root.dragId && Math.abs(mouse.y - pressY) < 6))
                                    return;
                                const at = mapToItem(rows, 0, mouse.y);
                                root.dragId = row.annotation.id;
                                root.dropGap = Math.max(0, Math.min(root.layers.length, Math.round(at.y / root.rowHeight)));
                            }
                            onReleased: {
                                if (root.dragId === row.annotation.id && root.dropGap >= 0)
                                    root.moved(row.annotation.id, root.indexForDrop(row.index, root.dropGap));
                                root.dragId = '';
                                root.dropGap = -1;
                            }
                            onCanceled: {
                                root.dragId = '';
                                root.dropGap = -1;
                            }
                            onDoubleClicked: root.renamingId = row.annotation.id
                        }
                        Loader {
                            active: row.renaming
                            x: kindIcon.x + kindIcon.width + 4
                            anchors.verticalCenter: parent.verticalCenter
                            width: row.width - x - 4
                            sourceComponent: PentadTextField {
                                id: nameField
                                implicitHeight: Metrics.controlSmall
                                leftPadding: Metrics.space1
                                rightPadding: Metrics.space1
                                capsule: true
                                fill: Theme.tokens.surfaceRaised
                                maximumLength: Model.MAX_NAME_LENGTH
                                accessibleName: root.services.text('Layer name')
                                text: root.label(row.annotation)
                                Component.onCompleted: {
                                    forceActiveFocus();
                                    selectAll();
                                }
                                onAccepted: root.finishRename(row.annotation.id, text)
                                onActiveFocusChanged: {
                                    if (!activeFocus)
                                        root.finishRename(row.annotation.id, text);
                                }
                                Keys.onEscapePressed: root.cancelRename()
                            }
                        }
                        Row {
                            id: buttons
                            visible: !row.renaming
                            x: parent.width - width - 2
                            anchors.verticalCenter: parent.verticalCenter
                            ScreenshotIconButton {
                                id: lockButton
                                // Drawn only when it says something or can be reached, but always in the
                                // Tab order, so the keyboard gets to it without a pointer over the row.
                                opacity: row.annotation.locked === true || row.hovered || activeFocus ? 1 : 0
                                iconSource: root.icon('lock')
                                accessibleName: root.services.text(row.annotation.locked ? 'Unlock' : 'Lock')
                                checked: row.annotation.locked === true
                                requestedEnabled: !root.busy
                                onClicked: root.patched(row.annotation.id, {
                                    locked: !row.annotation.locked
                                })
                            }
                            ScreenshotIconButton {
                                id: eyeButton
                                iconSource: root.icon(row.annotation.hidden ? 'visibility-off' : 'visibility')
                                accessibleName: root.services.text(row.annotation.hidden ? 'Show' : 'Hide')
                                requestedEnabled: !root.busy
                                opacity: row.annotation.hidden || row.hovered ? 1 : 0.5
                                onClicked: root.patched(row.annotation.id, {
                                    hidden: !row.annotation.hidden
                                })
                            }
                        }
                    }
                }
            }
            // Where the dragged row would land.
            Rectangle {
                visible: root.dropGap >= 0
                x: 4
                y: Math.max(0, Math.min(rows.height - height, root.dropGap * root.rowHeight - height / 2))
                width: rows.width - 8
                height: 2
                radius: height / 2
                color: Theme.tokens.accent
            }
        }
    }
}
