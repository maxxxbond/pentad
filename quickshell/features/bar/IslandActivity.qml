import QtQuick
import qs.components
import qs.theme

// One activity inside the compact island, read from its two ends: at the start a bare icon, in the
// activity's tone, says what it is; at the end one short fact (`presentation.value`: a time, a percent, a
// name) and one glyph (`presentation.trail`, IslandGlyph) say its state. With neither, the island is a
// circle around the icon. Title and detail belong to the card that drops below the bar (IslandCard).
// The main island keeps one steady width (`spreadWidth`) and grows only for a long fact; the bubble
// beside it (`spread: false`) hugs its row. When the activity changes, the old row leaves upwards while
// the new one rises in. A change of the fact alone (a timer ticking, a percent growing) does not move.
// On hover an activity with a hover action and no button at its end swaps its icon for the action's.
Item {
    id: root
    objectName: 'island-activity'
    property var presentation: null
    property bool hovered: false
    property real maximumWidth: 320
    // The main island reads from its two ends at one steady width, so it does not jump from one activity
    // to the next; the bubble beside it hugs what it shows.
    property bool spread: true
    readonly property real spreadWidth: 168
    readonly property bool actionShown: hovered && !!presentation && !!presentation.hoverIcon
    readonly property bool active: !!presentation || leaveProgress < 1
    implicitWidth: current.implicitWidth
    implicitHeight: current.implicitHeight

    // The row being replaced, frozen as it was last drawn.
    property var leaving: null
    property bool leavingAction: false
    property var shown: null
    property bool shownAction: false
    property string shownKey: ''
    property real leaveProgress: 1
    property real enterProgress: 1

    function keyOf(item, action) {
        return !item ? '' : [item.icon, item.tone, item.title, item.trail ? item.trail.kind : '', action].join('|');
    }
    function refresh() {
        const key = keyOf(presentation, actionShown);
        if (key !== shownKey) {
            leaving = shown;
            leavingAction = shownAction;
            shownKey = key;
            swap.stop();
            if (Motion.reducedMotion) {
                leaveProgress = 1;
                enterProgress = 1;
            } else {
                leaveProgress = leaving ? 0 : 1;
                enterProgress = presentation ? 0 : 1;
                swap.start();
            }
            if (presentation && (presentation.tone === 'success' || presentation.tone === 'error')) current.pop();
        }
        shown = presentation;
        shownAction = actionShown;
    }
    onPresentationChanged: refresh()
    onActionShownChanged: refresh()
    Component.onCompleted: {
        shownKey = keyOf(presentation, actionShown);
        shown = presentation;
        shownAction = actionShown;
    }

    ParallelAnimation {
        id: swap
        PentadEffectsAnimation { target: root; property: 'leaveProgress'; to: 1; speed: 'fast' }
        SequentialAnimation {
            PauseAnimation { duration: Motion.fastEffects / 3 }
            PentadEffectsAnimation { target: root; property: 'enterProgress'; to: 1; speed: 'slow' }
        }
    }

    ActivityRow {
        objectName: 'island-activity-leaving'
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -Metrics.space1 * 1.5 * root.leaveProgress
        presentation: root.leaving
        actionShown: root.leavingAction
        maximumWidth: root.maximumWidth
        spread: root.spread
        spreadWidth: root.spreadWidth
        opacity: 1 - root.leaveProgress
        scale: 1 - 0.08 * root.leaveProgress
        visible: !!root.leaving && root.leaveProgress < 1
    }
    ActivityRow {
        id: current
        objectName: 'island-activity-current'
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: Metrics.space2 * (1 - root.enterProgress)
        presentation: root.presentation
        actionShown: root.actionShown
        maximumWidth: root.maximumWidth
        spread: root.spread
        spreadWidth: root.spreadWidth
        opacity: root.enterProgress
        scale: 0.94 + 0.06 * root.enterProgress
        visible: !!root.presentation
    }

    component ActivityRow: Item {
        id: row
        property var presentation: null
        property bool actionShown: false
        property real maximumWidth: 320
        property bool spread: true
        property real spreadWidth: 168
        readonly property bool pulsing: !!presentation && presentation.pulse === true
        readonly property var trail: presentation && presentation.trail ? presentation.trail : null
        // The end glyph is the action already (a stop or play button), so hover leaves the start alone;
        // otherwise hover swaps the start icon for the action's, as before.
        readonly property bool swapIcon: actionShown && !(trail && trail.kind === 'button')
        readonly property string iconPath: !presentation ? '' : (swapIcon ? presentation.hoverIcon : presentation.icon) || ''
        readonly property string valueText: presentation ? presentation.value || '' : ''
        readonly property string valueTone: presentation ? presentation.valueTone || 'text' : 'text'
        readonly property bool hasEnd: valueText !== '' || !!trail
        // The start icon and a round end glyph are both 20 px, centred on the capsule's height: (32 - 20) / 2.
        readonly property real glyphSize: Metrics.space4 + Metrics.space1
        readonly property real rim: (Metrics.space6 - glyphSize) / 2
        // The start icon stands in more room than the round end glyph, which is concentric with its end.
        readonly property real leadX: hasEnd ? Metrics.space3 : rim
        readonly property bool roundEnd: !!trail && glyph.width === glyphSize
        readonly property real endPad: roundEnd ? rim : Metrics.space3
        readonly property real trailWidth: trail ? glyph.width : 0
        readonly property real fixedWidth: leadX + glyphSize + Metrics.space2 + (trail ? trailWidth : 0)
            + (valueText !== '' && trail ? Metrics.space2 - 2 : 0) + endPad
        readonly property real valueWidth: valueText === '' ? 0 : Math.min(Math.ceil(valueMetrics.advanceWidth), maximumWidth - fixedWidth)
        readonly property real contentWidth: fixedWidth + valueWidth
        implicitWidth: !hasEnd ? Metrics.space6 : spread ? Math.min(maximumWidth, Math.max(spreadWidth, contentWidth)) : contentWidth
        implicitHeight: Metrics.space6
        width: implicitWidth
        height: implicitHeight

        // Measured apart from the label, whose width depends on it.
        TextMetrics { id: valueMetrics; font: value.font; text: row.valueText }

        function pop() {
            if (!Motion.reducedMotion) iconPop.restart();
        }
        function toneOf(tone) { return glyph.toneOf(tone); }

        // What it is: a bare icon at the start, coloured by the activity's tone, or a breathing dot for a recording.
        PentadIcon {
            id: lead
            objectName: 'island-activity-icon'
            x: row.leadX
            anchors.verticalCenter: parent.verticalCenter
            visible: !row.pulsing || row.swapIcon
            width: row.glyphSize
            height: width
            pixelSize: width
            color: row.toneOf(row.presentation ? row.presentation.tone || 'text' : 'text')
            accessibleName: row.presentation ? row.presentation.title || '' : ''
            source: row.iconPath ? Qt.resolvedUrl('../../assets/icons/material/' + row.iconPath + '-symbolic.svg') : ''
            PentadSpatialAnimation on scale {
                id: iconPop
                running: false
                speed: 'fast'
                from: 0.4
                to: 1
            }
        }
        Rectangle {
            id: pulse
            objectName: 'island-activity-pulse'
            x: row.leadX + (row.glyphSize - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            visible: row.pulsing && !row.swapIcon
            width: Metrics.space2 + 2
            height: width
            radius: width / 2
            color: row.toneOf(row.presentation ? row.presentation.tone || 'text' : 'text')
            SequentialAnimation on scale {
                running: pulse.visible && row.visible && !Motion.reducedMotion
                loops: Animation.Infinite
                onStopped: pulse.scale = 1
                PentadEffectsAnimation { to: 1.3; duration: Motion.slowSpatial * 1.4 }
                PentadEffectsAnimation { to: 1; duration: Motion.slowSpatial * 1.4 }
            }
        }
        // Its state: one short fact and one glyph, together at the end.
        PentadText {
            id: value
            objectName: 'island-activity-value'
            x: row.trail ? glyph.x - Metrics.space2 + 2 - width : row.width - row.endPad - width
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ''
            width: row.valueWidth
            text: row.valueText
            color: row.valueTone === 'text' ? Theme.tokens.text : row.toneOf(row.valueTone)
            role: 'caption'
            font.weight: row.valueTone === 'text' ? Font.Medium : Font.DemiBold
            font.features: { 'tnum': 1 }
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }
        IslandGlyph {
            id: glyph
            x: row.width - row.endPad - width
            anchors.verticalCenter: parent.verticalCenter
            size: row.glyphSize
            glyph: row.trail
        }
    }
}
