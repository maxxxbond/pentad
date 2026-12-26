pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/instant-replay.mjs" as Rules
import "../../logic/timeline.mjs" as Timeline

// The replay buffer as one line across the game hub's Now tab, from its oldest second to the moment the hub
// opened. The moments still in it (highlights, marks, loud moments, screenshots) stand over their time as
// frames of the game; the chosen one is larger. The accent stretch is what Save keeps: a press on a frame
// puts it around that moment, a press on the line around that time, a drag moves it, the handles move
// its ends. The rules are in logic/timeline.mjs (strip…).
// The owner keeps the stretch: bind `range` and write it back from the signals. With a pad the frames and the
// handles are focus stops, as in the clip editor's TrimBar: A takes a handle, left and right move it.
Item {
    id: root
    required property var services
    property var tokens: Theme.tokens
    property real zoom: 1
    // { start, end, kept } in ms (Timeline.stripWindow) and the buffer's length in seconds.
    property var line: null
    property int total: 0
    property var moments: []
    // { start, end, t } in ms; `t` is the chosen moment's time, 0 for none.
    property var range: null
    property string frameFolder: ''
    property int frameWidth: 236
    property int chosenWidth: 340
    property var focusedItem: null
    signal rangeMoved(real start, real end)
    signal momentPicked(var moment)
    signal placePicked(real time)
    signal accepted

    readonly property int selected: range && range.t > 0 ? moments.findIndex(moment => moment.t === range.t) : -1
    readonly property var places: moments.map(moment => Timeline.stripPlace(moment.ago, total))
    readonly property var frames: framesFor(selected)
    readonly property int gap: Metrics.space3
    readonly property int stem: Metrics.space5 - Metrics.space1
    readonly property int framesHeight: moments.length && frameWidth > 0 ? Math.round(chosenWidth * 9 / 16) + stem : 0
    // The room at the left that no frame takes, whichever moment is chosen: the title may stand there.
    readonly property real clearLeft: {
        let left = width;
        if (frameWidth > 0)
            for (let index = -1; index < moments.length; index++)
                for (const frame of framesFor(index)) left = Math.min(left, frame.x);
        return left;
    }
    readonly property var frameItems: {
        const list = [];
        for (let index = 0; index < repeater.count; index++) {
            const item = repeater.itemAt(index);
            if (item && item.frame) list.push(item);
        }
        return list;
    }
    readonly property var handleItems: range ? [handles.itemAt(0), handles.itemAt(1)].filter(Boolean) : []

    function t(source, args) {
        return typeof services.text === 'function' ? services.text(source, args) : source;
    }
    function framesFor(index) {
        return frameWidth > 0 ? Timeline.stripFrames(places, { width: width, frame: frameWidth, chosen: chosenWidth, gap: gap, selected: index }) : [];
    }
    function xOf(time) {
        return line ? Timeline.stripPlace((line.end - time) / 1000, total) * width : 0;
    }
    function timeAt(x) {
        return line ? line.end - Timeline.stripAgo(x / Math.max(1, width), total) * 1000 : 0;
    }
    function ago(seconds) {
        return seconds < 60 ? t('{count} s', { count: Math.max(1, Math.round(seconds)) }) : Rules.formatClock(seconds);
    }
    function move(which, time) {
        const next = which === 'start' ? Timeline.stripClamp({ start: Math.min(time, range.end - 1000), end: range.end }, line)
            : Timeline.stripClamp({ start: range.start, end: Math.max(time, range.start + 1000) }, line);
        rangeMoved(next.start, next.end);
    }
    implicitHeight: framesHeight + track.height + Metrics.space3 + Metrics.space5

    // ---- the moments ----
    Repeater {
        id: repeater
        model: root.moments.length
        delegate: Item {
            id: moment
            required property int index
            readonly property var mark: root.moments[index] || null
            readonly property var frame: root.frames.find(item => item.index === index) || null
            readonly property bool chosen: index === root.selected
            readonly property string tone: mark ? Timeline.markTone(mark) : 'muted'
            readonly property string picture: !mark ? '' : mark.kind === 'shot' && mark.detail && typeof mark.detail.path === 'string' ? mark.detail.path
                : Timeline.wantsFrame(mark.kind) ? Timeline.framePath(root.frameFolder, mark.t) : ''
            readonly property string hint: 'save'
            // The pad and Enter save the moment the focus is on; a pointer chooses it first.
            signal clicked
            onClicked: root.accepted()
            objectName: 'game-hub-moment-' + index
            visible: !!frame
            x: frame ? frame.x : 0
            y: root.framesHeight - root.stem - height
            width: frame ? frame.width : 0
            height: Math.round(width * 9 / 16)
            Accessible.role: Accessible.Button
            Accessible.name: mark ? Timeline.markText(mark, root.t) + ', ' + root.t('{count} s ago', { count: Math.round(mark.ago) }) : ''
            Accessible.onPressAction: root.momentPicked(mark)
            Behavior on x {
                enabled: !Theme.tokens.reducedMotion
                NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
            }
            Behavior on width {
                enabled: !Theme.tokens.reducedMotion
                NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
            }
            // The stem down to the moment's own second on the line; it leans where the frame had to move aside.
            Rectangle {
                readonly property real over: root.xOf(moment.mark ? moment.mark.t : 0) - moment.x
                readonly property real foot: Math.max(Metrics.space4, Math.min(moment.width - Metrics.space4, over))
                x: foot - width / 2
                y: moment.height
                width: 2
                height: Math.hypot(over - foot, root.stem)
                transformOrigin: Item.Top
                rotation: -Math.atan2(over - foot, root.stem) * 180 / Math.PI
                antialiasing: true
                color: Qt.alpha(root.tokens.text, 0.5)
            }
            ContinuousSurface {
                anchors.fill: parent
                extent: Metrics.radiusCard
                rasterScale: root.zoom
                fill: root.tokens.surfaceOverlay
                // Without a picture, the moment's own sign stands in the frame.
                PentadIcon {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -Metrics.space3
                    visible: shot.status !== Image.Ready
                    source: moment.mark ? Qt.resolvedUrl('../../assets/icons/material/' + Timeline.markIcon(moment.mark) + '-symbolic.svg') : ''
                    pixelSize: Math.round(moment.height * 0.26)
                    rasterScale: root.zoom
                    color: Qt.alpha(moment.tone === 'error' ? root.tokens.error : moment.tone === 'warning' ? root.tokens.warning : root.tokens.text, 0.7)
                }
                Image {
                    id: shot
                    anchors.fill: parent
                    source: moment.picture ? 'file://' + moment.picture : ''
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: Math.ceil(root.chosenWidth * root.zoom)
                    visible: status === Image.Ready
                    // The ones not chosen step back.
                    opacity: moment.chosen ? 1 : 0.8
                }
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: caption.height + Metrics.space6 + Metrics.space2
                    visible: shot.visible
                    gradient: Gradient {
                        GradientStop { position: 0; color: 'transparent' }
                        GradientStop { position: 1; color: Qt.alpha(Theme.tokens.scrim, 0.85) }
                    }
                }
                Item {
                    id: caption
                    readonly property color ink: shot.visible ? Theme.tokens.onGlass : root.tokens.text
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: moment.chosen ? Metrics.space4 : Metrics.space3
                    height: Metrics.statusIcon
                    PentadIcon {
                        id: sign
                        anchors.verticalCenter: parent.verticalCenter
                        visible: shot.visible
                        width: visible ? pixelSize : 0
                        source: moment.mark ? Qt.resolvedUrl('../../assets/icons/material/' + Timeline.markIcon(moment.mark) + '-symbolic.svg') : ''
                        pixelSize: Metrics.statusIcon
                        rasterScale: root.zoom
                        color: caption.ink
                    }
                    PentadText {
                        anchors.left: sign.right
                        anchors.leftMargin: sign.visible ? Metrics.space2 : 0
                        anchors.right: age.left
                        anchors.rightMargin: Metrics.space2
                        anchors.verticalCenter: parent.verticalCenter
                        font.pixelSize: moment.chosen ? Metrics.textTitle : Metrics.textSection
                        font.weight: moment.chosen ? Font.DemiBold : Font.Medium
                        color: caption.ink
                        text: moment.mark ? Timeline.markText(moment.mark, root.t) : ''
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }
                    PentadText {
                        id: age
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        font.pixelSize: moment.chosen ? Metrics.textTitle : Metrics.textSection
                        font.features: { 'tnum': 1 }
                        color: Qt.alpha(caption.ink, 0.75)
                        text: moment.mark ? root.ago(moment.mark.ago) : ''
                    }
                }
            }
            HubFocusRing { shown: root.focusedItem === moment; lift: true; grow: 1.03 }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: root.momentPicked(moment.mark) }
        }
    }

    // ---- the line ----
    Item {
        id: track
        y: root.framesHeight
        width: parent.width
        height: Metrics.controlMedium + 2
        // The whole buffer, and brighter what it holds now.
        Rectangle {
            anchors.fill: parent
            radius: Metrics.space3 - 2
            color: Qt.alpha(root.tokens.text, 0.06)
        }
        Rectangle {
            x: root.line ? Math.round(root.xOf(root.line.kept)) : 0
            width: parent.width - x
            height: parent.height
            radius: Metrics.space3 - 2
            color: Qt.alpha(root.tokens.text, 0.1)
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => root.placePicked(root.timeAt(mouse.x))
        }
        // What Save keeps.
        Rectangle {
            id: stretch
            objectName: 'game-hub-range'
            readonly property real from: root.range ? root.xOf(root.range.start) : 0
            readonly property real to: root.range ? root.xOf(root.range.end) : 0
            // Never narrower than its two grips, whatever the buffer's length.
            readonly property real least: Metrics.space5
            visible: !!root.range
            width: Math.round(Math.max(least, to - from))
            x: Math.round(Math.max(0, Math.min(root.width - width, (from + to) / 2 - width / 2)))
            height: parent.height
            radius: Metrics.space3 - 2
            color: root.tokens.accent
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.SizeAllCursor
                preventStealing: true
                property real grabbed: 0
                property real length: 0
                onPressed: mouse => {
                    grabbed = mapToItem(track, mouse.x, 0).x - stretch.from;
                    length = root.range.end - root.range.start;
                }
                onPositionChanged: mouse => {
                    if (!pressed) return;
                    const start = Math.max(root.line.kept, Math.min(root.line.end - length, root.timeAt(mapToItem(track, mouse.x, 0).x - grabbed)));
                    root.rangeMoved(start, start + length);
                }
            }
        }
        // Each moment's second, also of one whose frame did not fit.
        Repeater {
            model: root.moments.length
            delegate: Rectangle {
                required property int index
                readonly property var mark: root.moments[index] || null
                readonly property bool inside: !!mark && !!root.range && mark.t >= root.range.start && mark.t <= root.range.end
                x: Math.round(root.xOf(mark ? mark.t : 0) - width / 2)
                anchors.verticalCenter: parent.verticalCenter
                width: Metrics.space2 - 2
                height: width
                radius: width / 2
                color: inside ? root.tokens.onAccent : Qt.alpha(root.tokens.text, 0.75)
            }
        }
        Repeater {
            id: handles
            model: ['start', 'end']
            delegate: Item {
                id: handle
                required property string modelData
                readonly property bool atStart: modelData === 'start'
                readonly property bool marked: root.focusedItem === handle
                property bool held: false
                property int streak: 0
                property double lastNudge: 0
                readonly property string hint: held ? 'done' : 'move'
                signal clicked
                onClicked: {
                    held = !held;
                    streak = 0;
                }
                onMarkedChanged: if (!marked) held = false
                function nudge(name) {
                    if (!held) return false;
                    if (name !== 'left' && name !== 'right') {
                        held = false;
                        return false;
                    }
                    const now = Date.now();
                    streak = now - lastNudge < 250 ? streak + 1 : 0;
                    lastNudge = now;
                    const step = Math.max(0.5, Rules.nudgeSeconds(streak, false)) * (name === 'left' ? -1000 : 1000);
                    root.move(modelData, (atStart ? root.range.start : root.range.end) + step);
                    return true;
                }
                function release() {
                    if (!held) return false;
                    held = false;
                    return true;
                }
                objectName: 'game-hub-range-' + modelData
                visible: stretch.visible
                width: Metrics.space3
                height: track.height
                x: atStart ? stretch.x : stretch.x + stretch.width - width
                Accessible.role: Accessible.Slider
                Accessible.name: atStart ? root.t('Start of the clip') : root.t('End of the clip')
                Accessible.description: clock.text
                Rectangle {
                    anchors.centerIn: parent
                    width: 3
                    height: Metrics.space4
                    radius: width / 2
                    color: Qt.alpha(root.tokens.onAccent, 0.75)
                }
                // The hub's focus: the handle stands out of the line, with its time under it.
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width
                    height: parent.height + Metrics.space3
                    radius: width / 2
                    visible: handle.marked
                    color: handle.held ? root.tokens.accent : root.tokens.text
                    Rectangle {
                        anchors.centerIn: parent
                        width: 3
                        height: Metrics.space4
                        radius: width / 2
                        color: handle.held ? root.tokens.onAccent : root.tokens.surface
                    }
                }
                Rectangle {
                    visible: handle.marked || grip.pressed
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.bottom
                    anchors.topMargin: Metrics.space2
                    width: clock.implicitWidth + 2 * Metrics.space3
                    height: Metrics.controlSmall
                    radius: height / 2
                    color: Theme.tokens.glass
                    PentadText {
                        id: clock
                        anchors.centerIn: parent
                        role: 'body'
                        color: Theme.tokens.onGlass
                        font.features: { 'tnum': 1 }
                        text: root.range && root.line ? '−' + Rules.formatClock((root.line.end - (handle.atStart ? root.range.start : root.range.end)) / 1000) : ''
                    }
                }
                MouseArea {
                    id: grip
                    anchors.fill: parent
                    anchors.leftMargin: handle.atStart ? -Metrics.space2 : 0
                    anchors.rightMargin: handle.atStart ? 0 : -Metrics.space2
                    cursorShape: Qt.SizeHorCursor
                    preventStealing: true
                    onPositionChanged: mouse => {
                        if (pressed) root.move(handle.modelData, root.timeAt(mapToItem(track, mouse.x, 0).x));
                    }
                }
            }
        }
    }

    // ---- the times under it ----
    Repeater {
        model: Timeline.stripTicks(root.total, Math.max(0.14, 110 / Math.max(1, root.width)))
        delegate: PentadText {
            required property var modelData
            readonly property real at: Timeline.stripPlace(modelData, root.total) * root.width
            x: Math.round(Math.max(0, Math.min(root.width - implicitWidth, at - implicitWidth / 2)))
            anchors.top: track.bottom
            anchors.topMargin: Metrics.space3
            font.pixelSize: Metrics.textSection
            font.features: { 'tnum': 1 }
            color: root.tokens.textMuted
            text: modelData > 0 ? '−' + Rules.formatLength(modelData, root.t) : root.t('Now')
        }
    }
}
