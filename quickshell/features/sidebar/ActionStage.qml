pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import '../../logic/file-tools.mjs' as Files

// Choosing what a file tool will do. The first file stands on a stage that already shows the
// chosen action's outcome (a resize shrinks the frame, a rotation turns it, a line under it says
// before and after), and the actions sit on a dial below it, the chosen one centred and lit,
// the others fading towards the edges (PentadStage and PentadDial of the tool template).
Item {
    id: root
    required property var services
    property var files: []
    property var actions: []
    property string actionId: ''
    property var options: ({})
    property bool interactive: true
    // Off while a result card shows the finished output, so the panel holds one big picture.
    property bool staged: true
    signal picked(string id)

    readonly property var first: staged && files.length ? files[0] : null
    readonly property var info: first && services && services.toolPreviews ? services.toolPreviews.metadata[first.uri] || ({}) : ({})
    readonly property string previewSource: !first ? ''
        : info.thumbnail || (/^image\/(?:png|jpeg|webp|gif|bmp)$/.test(first.mimeType || '') ? first.uri : '')
    readonly property bool pictured: picture.status === Image.Ready
    readonly property var action: actions.find(item => item.id === actionId) || null
    readonly property var outcome: Files.outcome(action, options, files, info.pixels || null)
    readonly property bool calm: Theme.tokens.reducedMotion

    implicitWidth: 340
    implicitHeight: (first ? stage.height + Metrics.space3 : 0) + dial.implicitHeight

    function icon(symbol) { return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg'); }
    function tr(source, args) { return root.services && typeof root.services.text === 'function' ? root.services.text(source, args) : source; }
    function request() { if (first && services && services.toolPreviews) services.toolPreviews.want([first.uri]); }
    onFirstChanged: request()
    Component.onCompleted: request()

    // The stage: the file, already changed the way the action will change it.
    PentadStage {
        id: stage
        objectName: 'action-stage'
        visible: !!root.first
        width: root.width
        before: root.outcome.before
        after: root.outcome.after

        // The untouched file, dimmed behind, so the change reads against where it started.
        Image {
            anchors.fill: parent
            source: root.previewSource
            sourceSize: Qt.size(720, 400)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            opacity: root.pictured ? 0.28 : 0
        }
        Item {
            id: subject
            readonly property real room: Math.min(stage.width * 0.62, stage.contentHeight * 1.6 - 2 * Metrics.space3)
            readonly property real fit: Math.max(0.32, root.outcome.scale)
            readonly property bool sideways: root.outcome.turn % 180 !== 0
            width: room * fit
            height: width * (root.pictured && picture.implicitWidth > 0 ? picture.implicitHeight / picture.implicitWidth : 0.62)
            x: (stage.width - width) / 2
            y: (stage.contentHeight + Metrics.space2 - height) / 2
            rotation: root.outcome.turn
            transform: Scale {
                origin.x: subject.width / 2; origin.y: subject.height / 2
                xScale: root.outcome.mirror === 'h' ? -1 : 1
                yScale: root.outcome.mirror === 'v' ? -1 : 1
                Behavior on xScale { enabled: !root.calm; NumberAnimation { duration: Motion.mediumDuration; easing.type: Motion.easeStandard } }
                Behavior on yScale { enabled: !root.calm; NumberAnimation { duration: Motion.mediumDuration; easing.type: Motion.easeStandard } }
            }
            scale: sideways ? Math.min(1, (stage.contentHeight - 2 * Metrics.space3) / width) : 1
            Behavior on width { enabled: !root.calm; NumberAnimation { duration: Motion.mediumDuration; easing.type: Motion.easeStandard } }
            Behavior on rotation { enabled: !root.calm; RotationAnimation { duration: Motion.longDuration; easing.type: Easing.OutBack; direction: RotationAnimation.Shortest } }
            Behavior on scale { enabled: !root.calm; NumberAnimation { duration: Motion.mediumDuration; easing.type: Motion.easeStandard } }

            ContinuousSurface {
                anchors.fill: parent
                anchors.margins: -2
                extent: Metrics.radiusMedium + 2
                fill: Theme.tokens.accent
                visible: root.pictured
            }
            ContinuousSurface {
                anchors.fill: parent
                extent: Metrics.radiusMedium
                fill: Theme.tokens.surfaceRaised
                Image {
                    id: picture
                    anchors.fill: parent
                    source: root.previewSource
                    sourceSize: Qt.size(720, 400)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                }
                PentadIcon {
                    visible: !root.pictured
                    anchors.centerIn: parent
                    source: root.icon(root.first ? Files.symbolForMime(root.first.mimeType || '', root.first.kind || 'file') : 'tools/input')
                    pixelSize: Metrics.menuIcon
                    color: Theme.tokens.textMuted
                }
            }
        }
    }

    // The dial.
    PentadDial {
        id: dial
        objectName: 'action-dial'
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        accessibleName: root.tr('Action')
        interactive: root.interactive
        modes: root.actions.map(item => ({ id: item.id, label: root.tr(item.label, item.id === 'archive.extract' ? { context: 'archive action' } : undefined), symbol: Files.actionSymbol(item) }))
        current: root.actionId
        onPicked: function(id) { root.picked(id); }
    }
}
