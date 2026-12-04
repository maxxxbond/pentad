pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import '../../logic/file-tools.mjs' as Files

// Choosing what a file tool will do. The first file stands on a stage that already shows the
// chosen action's outcome (a resize shrinks the frame, a rotation turns it, a line under it says
// before and after), and the actions sit on a dial below it, the chosen one centred and lit,
// the others fading towards the edges. Click, drag, scroll or the arrow keys turn the dial.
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
    readonly property int index: Math.max(0, actions.findIndex(item => item.id === actionId))
    readonly property bool calm: Theme.tokens.reducedMotion

    implicitWidth: 340
    implicitHeight: (first ? stage.height + Metrics.space3 : 0) + (actions.length > 1 ? dial.height : 0)

    function icon(symbol) { return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg'); }
    function request() { if (first && services && services.toolPreviews) services.toolPreviews.want([first.uri]); }
    function step(delta) {
        const next = Math.max(0, Math.min(actions.length - 1, index + delta));
        if (next !== index && interactive) picked(actions[next].id);
    }
    onFirstChanged: request()
    Component.onCompleted: request()

    // The stage: the file, already changed the way the action will change it.
    ContinuousSurface {
        id: stage
        objectName: 'action-stage'
        visible: !!root.first
        width: root.width
        height: Math.round(width * 0.56)
        extent: Metrics.radiusCard
        fill: Theme.tokens.layerWell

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
            readonly property real room: Math.min(stage.width * 0.62, (stage.height - pill.height - 2 * Metrics.space3) * 1.6)
            readonly property real fit: Math.max(0.32, root.outcome.scale)
            readonly property bool sideways: root.outcome.turn % 180 !== 0
            width: room * fit
            height: width * (root.pictured && picture.implicitWidth > 0 ? picture.implicitHeight / picture.implicitWidth : 0.62)
            x: (stage.width - width) / 2
            y: (stage.height - pill.height - Metrics.space2 - height) / 2
            rotation: root.outcome.turn
            transform: Scale {
                origin.x: subject.width / 2; origin.y: subject.height / 2
                xScale: root.outcome.mirror === 'h' ? -1 : 1
                yScale: root.outcome.mirror === 'v' ? -1 : 1
                Behavior on xScale { enabled: !root.calm; NumberAnimation { duration: Motion.mediumDuration; easing.type: Motion.easeStandard } }
                Behavior on yScale { enabled: !root.calm; NumberAnimation { duration: Motion.mediumDuration; easing.type: Motion.easeStandard } }
            }
            scale: sideways ? Math.min(1, (stage.height - pill.height - 4 * Metrics.space3) / width) : 1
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
        // Before and after, the after in accent.
        Rectangle {
            id: pill
            objectName: 'action-outcome'
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Metrics.space3 }
            width: Math.min(parent.width - 2 * Metrics.space3, outcomeRow.implicitWidth + 2 * Metrics.space3)
            height: Metrics.controlSmall
            radius: height / 2
            color: Qt.alpha(Theme.tokens.surface, 0.72)
            Row {
                id: outcomeRow
                anchors.centerIn: parent
                spacing: Metrics.space2
                PentadText {
                    text: root.outcome.before
                    role: 'caption'; color: Theme.tokens.textMuted
                    wrapMode: Text.NoWrap; font.features: ({ tnum: 1 })
                }
                PentadIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    source: root.icon('chevron-right')
                    pixelSize: Metrics.panelIcon
                    color: Theme.tokens.textMuted
                }
                PentadText {
                    text: root.outcome.after
                    role: 'caption'; font.weight: Font.DemiBold; color: Theme.tokens.accent
                    wrapMode: Text.NoWrap; font.features: ({ tnum: 1 })
                }
            }
        }
    }

    // The dial.
    ListView {
        id: dial
        objectName: 'action-dial'
        readonly property int cell: 76
        visible: root.actions.length > 1
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Metrics.controlLarge + Metrics.space1 + 2 * Metrics.space4 + Metrics.space1
        orientation: ListView.Horizontal
        clip: true
        interactive: root.interactive
        model: root.actions
        currentIndex: root.index
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: (width - cell) / 2
        preferredHighlightEnd: (width + cell) / 2
        highlightMoveDuration: root.calm ? 0 : Motion.mediumDuration
        snapMode: ListView.SnapToItem
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: true
        keyNavigationEnabled: false
        Keys.onLeftPressed: root.step(-1)
        Keys.onRightPressed: root.step(1)
        Accessible.role: Accessible.PageTabList
        Accessible.name: 'Action'
        // A drag ends where it settles: that action becomes the chosen one.
        onMovementEnded: if (currentIndex !== root.index && root.actions[currentIndex]) root.picked(root.actions[currentIndex].id)
        Connections {
            target: root
            function onIndexChanged() { if (dial.currentIndex !== root.index) dial.currentIndex = root.index; }
        }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            property real gathered: 0
            onWheel: function(event) {
                gathered += event.angleDelta.y !== 0 ? -event.angleDelta.y : event.angleDelta.x;
                if (Math.abs(gathered) < 120) return;
                root.step(gathered > 0 ? 1 : -1);
                gathered = 0;
            }
        }

        delegate: Item {
            id: cellItem
            required property var modelData
            required property int index
            readonly property bool chosen: modelData.id === root.actionId
            // Fades with distance from the centre of the dial.
            readonly property real away: Math.abs(x - dial.contentX + width / 2 - dial.width / 2) / (dial.width / 2)
            width: dial.cell
            height: dial.height
            opacity: chosen ? 1 : Math.max(0.25, 0.9 - 0.55 * away)
            Accessible.role: Accessible.PageTab
            Accessible.name: modelData.label
            Accessible.selected: chosen

            ContinuousSurface {
                id: disc
                anchors.horizontalCenter: parent.horizontalCenter
                y: cellItem.chosen ? 0 : (Metrics.controlLarge - Metrics.controlMedium) / 2
                width: cellItem.chosen ? Metrics.controlLarge : Metrics.controlMedium
                height: width
                extent: width / 2
                fill: cellItem.chosen ? Theme.tokens.accent : tap.hovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
                Behavior on width { enabled: !root.calm; NumberAnimation { duration: Motion.mediumDuration; easing.type: Motion.easeStandard } }
                Behavior on y { enabled: !root.calm; NumberAnimation { duration: Motion.mediumDuration; easing.type: Motion.easeStandard } }
                PentadIcon {
                    anchors.centerIn: parent
                    source: root.icon(Files.actionSymbol(cellItem.modelData))
                    pixelSize: cellItem.chosen ? Metrics.statusIcon : Metrics.exposedIcon
                    color: cellItem.chosen ? Theme.tokens.onAccent : Theme.tokens.textMuted
                }
            }
            PentadText {
                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: Metrics.controlLarge + Metrics.space1 }
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: cellItem.modelData.label
                role: 'caption'
                font.weight: cellItem.chosen ? Font.DemiBold : Font.Normal
                color: cellItem.chosen ? Theme.tokens.textStrong : Theme.tokens.textMuted
                wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                lineHeight: 0.9
            }
            HoverHandler { id: tap; enabled: root.interactive }
            TapHandler {
                enabled: root.interactive
                onTapped: if (!cellItem.chosen) root.picked(cellItem.modelData.id)
            }
        }
    }
}
