import QtQuick
import qs.components
import qs.theme

// One activity inside the compact island: a toned disc whose icon says what kind of activity it is and
// whose rim says how far it is (IslandBadge), and beside it one short fact (`presentation.value`: a time,
// a percent, a name). Without a fact the island is a circle. What the island does not say, and the action,
// belong to the capsule that grows out of the bar below it (IslandCard).
// The row is only as wide as it needs (implicitWidth), so the island can hug it. When the activity
// changes, the old row leaves upwards while the new one rises in. A change of the fact alone (a timer
// ticking, a percent growing) is not a change of activity and does not move.
// On hover an activity with a hover action (stopping a recording) swaps its icon for that action's.
Item {
    id: root
    objectName: 'island-activity'
    property var presentation: null
    property bool hovered: false
    property string progressAccessibleName: "In progress"
    property real maximumWidth: 320
    // The action lives in the capsule under the island; only an activity without one shows it here.
    readonly property bool actionShown: hovered && !!presentation && !!presentation.hoverIcon && presentation.drops !== true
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
        return !item ? '' : [item.icon, item.tone, item.title, item.busy === true, action].join('|');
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
        progressAccessibleName: root.progressAccessibleName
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
        progressAccessibleName: root.progressAccessibleName
        opacity: root.enterProgress
        scale: 0.94 + 0.06 * root.enterProgress
        visible: !!root.presentation
    }

    component ActivityRow: Item {
        id: row
        property var presentation: null
        property bool actionShown: false
        required property string progressAccessibleName
        property real maximumWidth: 320
        readonly property bool busy: !!presentation && presentation.busy === true && !actionShown
        readonly property bool pulsing: !!presentation && presentation.pulse === true && !actionShown
        readonly property string iconPath: !presentation ? '' : (actionShown ? presentation.hoverIcon : presentation.icon) || ''
        readonly property string valueText: presentation ? presentation.value || '' : ''
        // The disc sits concentric in the capsule's end: (32 - 24) / 2 on every side.
        readonly property real rim: (Metrics.space6 - Metrics.space5) / 2
        readonly property real valueWidth: valueText === '' ? 0
            : Math.min(Math.ceil(valueMetrics.advanceWidth), maximumWidth - 2 * rim - badge.width - Metrics.space2 - Metrics.space3)
        implicitWidth: valueWidth > 0 ? rim + badge.width + Metrics.space2 + valueWidth + Metrics.space3 : 2 * rim + badge.width
        implicitHeight: Metrics.space6
        width: implicitWidth
        height: implicitHeight

        // Measured apart from the label, whose width depends on it.
        TextMetrics { id: valueMetrics; font: value.font; text: row.valueText }

        function pop() {
            if (Motion.reducedMotion) return;
            badge.pop();
        }

        IslandBadge {
            id: badge
            x: row.rim
            anchors.verticalCenter: parent.verticalCenter
            size: Metrics.space5
            presentation: row.presentation
            actionShown: row.actionShown
            progressAccessibleName: row.progressAccessibleName
            accessibleName: row.presentation ? row.presentation.title || '' : ''
        }
        PentadText {
            id: value
            objectName: 'island-activity-value'
            x: badge.x + badge.width + Metrics.space2
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ''
            width: row.valueWidth
            text: row.valueText
            color: Theme.tokens.text
            role: 'caption'
            font.weight: Font.Medium
            font.features: { 'tnum': 1 }
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }
    }
}
