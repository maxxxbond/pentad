pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/video-marks.mjs' as Marks
import '../../logic/i18n.mjs' as I18n

// Where the marks of a vertical video go: a small 9:16 picture of the frame with the marks drawn by
// the export's own code (services/VideoMarks.qml), each of them dragged into place, and the list that
// turns them on and sizes them. The same places serve the game hub's clip editor.
Column {
    id: root
    required property var services
    // The tool's choices: how the picture fits, the first file, and the caption typed for it.
    property string fit: 'crop'
    property var file: null
    property string title: ''
    property bool interactive: true

    readonly property var store: services && services.videoMarks ? services.videoMarks : null
    readonly property var marks: store ? store.marks : Marks.template('stamp')
    readonly property string fitKey: Marks.fitKey(fit)
    readonly property var items: marks[fitKey]
    readonly property var drawn: store ? store.drawn : null
    readonly property var info: file && services && services.toolPreviews ? services.toolPreviews.metadata[file.uri] || ({}) : ({})
    readonly property string thumbnail: info.thumbnail || ''
    // The video's own size, from its picture; a 16:9 frame stands in until there is one.
    readonly property int pictureWidth: thumbImage.status === Image.Ready && thumbImage.implicitWidth > 0 ? thumbImage.implicitWidth : 1920
    readonly property int pictureHeight: thumbImage.status === Image.Ready && thumbImage.implicitHeight > 0 ? thumbImage.implicitHeight : 1080
    readonly property var picture: Marks.pictureBox(fit, pictureWidth, pictureHeight)
    readonly property real ratio: frame.width / Marks.FRAME.width

    spacing: Metrics.space2

    function t(source, args) {
        return services && typeof services.text === 'function' ? services.text(source, args) : I18n.english.text(source, args);
    }
    function localPath(uri) {
        const text = String(uri || '');
        if (!text.startsWith('file://')) return '';
        try { return decodeURIComponent(text.slice(7)); } catch (error) { return ''; }
    }
    function change(id, changes) {
        if (store) store.save(Marks.withItem(marks, fitKey, id, changes));
    }
    // A mark let go at `box` (frame pixels) settles on the nearest guide.
    function drop(id, box) {
        change(id, Marks.place(box, picture));
    }
    function redraw() {
        if (!store || !visible) return;
        store.draw(marks, {
            fit: fitKey, width: pictureWidth, height: pictureHeight, path: file ? localPath(file.uri) : '',
            title: title,
            samples: { game: t('Game'), moment: t('3 kills'), caption: t('Your caption'), text: t('Your text') }
        });
    }
    onMarksChanged: redrawTimer.restart()
    onFitKeyChanged: redrawTimer.restart()
    onTitleChanged: redrawTimer.restart()
    onFileChanged: redrawTimer.restart()
    onPictureWidthChanged: redrawTimer.restart()
    onVisibleChanged: if (visible) redrawTimer.restart()
    Component.onCompleted: redrawTimer.restart()
    Timer {
        id: redrawTimer
        interval: 150
        onTriggered: root.redraw()
    }

    PentadText {
        role: 'caption'
        color: Theme.tokens.textMuted
        width: parent.width
        wrapMode: Text.Wrap
        text: root.t('Drag a mark to move it. Short-video apps cover the shaded parts with their buttons.')
    }

    // The frame, at the width of a phone held at arm's length.
    Item {
        width: parent.width
        height: frame.height
        Rectangle {
            id: frame
            width: Math.min(parent.width, 216)
            height: Math.round(width * Marks.FRAME.height / Marks.FRAME.width)
            anchors.horizontalCenter: parent.horizontalCenter
            radius: Metrics.radiusMedium
            color: Theme.tokens.surfaceRaised
            clip: true

            // Behind a whole picture its blurred copy fills the frame; here a dimmed copy stands in.
            Image {
                anchors.fill: parent
                visible: root.fitKey === 'whole' && root.thumbnail !== ''
                source: root.thumbnail
                fillMode: Image.PreserveAspectCrop
                opacity: 0.35
                asynchronous: true
            }
            Image {
                id: thumbImage
                x: 0
                y: root.picture.top * root.ratio
                width: parent.width
                height: root.picture.height * root.ratio
                source: root.thumbnail
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
            Rectangle {
                visible: !root.thumbnail
                x: 0
                y: root.picture.top * root.ratio
                width: parent.width
                height: root.picture.height * root.ratio
                color: Theme.tokens.layerWell
            }
            Repeater {
                model: Marks.coveredBands()
                delegate: Rectangle {
                    required property var modelData
                    x: 0
                    y: modelData.top * root.ratio
                    width: frame.width
                    height: modelData.height * root.ratio
                    color: Qt.alpha(Theme.tokens.shadow, 0.32)
                }
            }
            Image {
                anchors.fill: parent
                source: root.drawn && root.drawn.file ? root.drawn.file : ''
                cache: false
                smooth: true
                mipmap: true
            }
            Repeater {
                model: root.drawn ? root.drawn.boxes : []
                delegate: Item {
                    id: handle
                    required property var modelData
                    readonly property string markId: modelData.id
                    property real dragX: 0
                    property real dragY: 0
                    readonly property real pad: 4
                    x: modelData.x * root.ratio - pad + dragX
                    y: modelData.y * root.ratio - pad + dragY
                    width: modelData.width * root.ratio + 2 * pad
                    height: modelData.height * root.ratio + 2 * pad
                    activeFocusOnTab: root.interactive
                    Accessible.role: Accessible.Button
                    Accessible.name: root.t(Marks.LABELS[markId] || markId)
                    Accessible.description: root.t('Arrow keys move it')
                    function dropAt(dx, dy) {
                        root.drop(markId, { x: modelData.x + dx, y: modelData.y + dy, width: modelData.width, height: modelData.height });
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Metrics.radiusTag
                        visible: hover.hovered || drag.active || handle.activeFocus
                        color: Qt.alpha(Theme.tokens.accent, drag.active ? 0.28 : 0.18)
                    }
                    HoverHandler {
                        id: hover
                        enabled: root.interactive
                        cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    }
                    DragHandler {
                        id: drag
                        target: null
                        enabled: root.interactive
                        onActiveTranslationChanged: if (active) { handle.dragX = activeTranslation.x; handle.dragY = activeTranslation.y; }
                        onActiveChanged: {
                            if (active) return;
                            const dx = handle.dragX / root.ratio, dy = handle.dragY / root.ratio;
                            if (Math.abs(dx) >= 2 || Math.abs(dy) >= 2) handle.dropAt(dx, dy);
                            else { handle.dragX = 0; handle.dragY = 0; }
                        }
                    }
                    // A tenth of the frame's margin each press, a margin with Shift.
                    Keys.onPressed: function(event) {
                        const step = event.modifiers & Qt.ShiftModifier ? Marks.FRAME.margin : Marks.FRAME.margin / 4;
                        const moves = { [Qt.Key_Left]: [-step, 0], [Qt.Key_Right]: [step, 0], [Qt.Key_Up]: [0, -step], [Qt.Key_Down]: [0, step] };
                        const move = moves[event.key];
                        if (!move || !root.interactive) return;
                        handle.dropAt(move[0], move[1]);
                        event.accepted = true;
                    }
                }
            }
        }
    }
    PentadText {
        role: 'caption'
        visible: !!root.store && root.store.failure !== ''
        width: parent.width
        wrapMode: Text.Wrap
        color: Theme.tokens.error
        text: root.store ? root.t(root.store.failure) : ''
    }

    // The looks Pentad had before, to start again from.
    Flow {
        width: parent.width
        spacing: Metrics.space1
        PentadText {
            role: 'caption'
            color: Theme.tokens.textMuted
            height: Metrics.controlSmall
            verticalAlignment: Text.AlignVCenter
            text: root.t('Start from')
        }
        Repeater {
            model: [{ id: 'stamp', label: 'Stamp' }, { id: 'edge', label: 'Film edge' }, { id: 'none', label: 'No marks' }]
            delegate: PentadButton {
                required property var modelData
                controlHeight: Metrics.controlSmall
                variant: 'quiet'
                text: root.t(modelData.label)
                enabled: root.interactive && !!root.store
                onClicked: root.store.save(Marks.applyTemplate(root.marks, modelData.id))
            }
        }
    }

    // Every mark: on or off, and how big.
    Repeater {
        model: root.items
        delegate: Column {
            id: row
            required property var modelData
            width: root.width
            spacing: Metrics.space1
            Item {
                width: parent.width
                height: Metrics.controlSmall
                PentadText {
                    anchors.left: parent.left
                    anchors.right: sizes.left
                    anchors.rightMargin: Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    color: row.modelData.on ? Theme.tokens.text : Theme.tokens.textMuted
                    text: root.t(Marks.LABELS[row.modelData.id])
                }
                PentadSegmented {
                    id: sizes
                    anchors.right: toggle.left
                    anchors.rightMargin: Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 96
                    height: Metrics.controlSmall
                    segmentMinimumWidth: 28
                    fill: Theme.tokens.surfaceRaised
                    visible: row.modelData.on
                    enabled: root.interactive
                    accessibleName: root.t('Size of {name}', { name: root.t(Marks.LABELS[row.modelData.id]) })
                    options: [{ value: 's', label: root.t('S') }, { value: 'm', label: root.t('M') }, { value: 'l', label: root.t('L') }]
                    value: row.modelData.size
                    onActivated: function(value) { root.change(row.modelData.id, { size: value }); }
                }
                PentadToggle {
                    id: toggle
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    implicitHeight: Metrics.controlSmall
                    accessibleName: root.t(Marks.LABELS[row.modelData.id])
                    checked: row.modelData.on
                    requestedEnabled: root.interactive && !!root.store
                    onToggled: root.change(row.modelData.id, { on: checked })
                }
            }
            // Your own words go with every video, unlike the caption, which is typed for each one.
            PentadTextField {
                visible: row.modelData.id === 'text' && row.modelData.on
                width: parent.width
                maximumLength: Marks.TEXT_MAX
                enabled: root.interactive && !!root.store
                placeholderText: root.t('Your name or handle')
                text: root.marks.text
                onEditingFinished: if (root.store && Marks.cleanText(text) !== root.marks.text) root.store.save(Marks.withText(root.marks, text))
            }
        }
    }
}
