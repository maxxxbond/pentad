import QtQuick
import qs.components
import qs.theme
import '../../logic/island-activities.mjs' as IslandLogic
import '../../logic/jobs.mjs' as JobsLogic

// A bar widget for activities that last, so they have a place of their own instead of queueing for the
// island: `moduleId` names which (logic/island-activities.mjs widgetKinds), pentad.focus for a focus
// session, its break and the timer, pentad.work for downloads and file jobs. It looks like the island's
// own row (IslandActivity: a toned disc whose rim shows how far, and one fact) and takes no room at all
// while there is nothing to show. The tooltip says what the bar does not.
Item {
    id: root
    objectName: 'activity-widget'
    required property var services
    property string moduleId: ''
    property string outputId: ''
    // On a side bar the ring says it alone; the fact is in the tooltip.
    property bool vertical: false
    signal activated(string action)

    function text(source, args) { return typeof services.text === 'function' ? services.text(source, args) : source }
    function plural(count, one, other, args) {
        return typeof services.plural === 'function' ? services.plural(count, one, other, args)
            : (count === 1 ? one : other).replace('{count}', count);
    }

    // The timer's state as the island reads it (with its short "finished" moment), from the placed island
    // widget's controller; without one, straight from the clock widget's timer.
    readonly property var placedWidgets: services.config && services.config.documents && services.config.documents.layout
        ? services.config.documents.layout.widgets || [] : []
    function controllerOf(moduleId) {
        if (!services.plugins || !services.plugins.controllers) return null;
        for (let i = 0; i < placedWidgets.length; i++) {
            if (placedWidgets[i].enabled && placedWidgets[i].moduleId === moduleId) {
                const wrapper = services.plugins.controllers[placedWidgets[i].instanceId];
                if (wrapper && wrapper.item) return wrapper.item;
            }
        }
        return null;
    }
    readonly property var timerState: {
        const island = controllerOf('pentad.activity');
        if (island && island.activity && island.activity.timerState) return island.activity.timerState;
        const clock = controllerOf('pentad.clock');
        return clock && clock.timerState ? clock.timerState : { status: 'idle' };
    }
    readonly property var focusSessions: services.focusSessions || null
    readonly property var jobs: services.jobs || null
    readonly property var activities: IslandLogic.widgetActivities(moduleId, {
        focus: focusSessions && focusSessions.phase !== 'idle'
            ? { phase: focusSessions.phase, remainingSeconds: focusSessions.remaining,
                totalSeconds: focusSessions.session ? (focusSessions.session.endsAt - focusSessions.session.startedAt) / 1000 : 0 } : null,
        timerVisible: ['running', 'paused', 'finished'].indexOf(timerState.status) >= 0,
        timer: timerState,
        jobs: jobs ? JobsLogic.islandJobs(jobs.jobs, jobs.progress, text, plural) : null,
        fileJobs: services.fileTools ? services.fileTools.activeCount : 0,
        downloads: services.gameHub ? services.gameHub.downloadActivity : null })
    readonly property var activity: activities.length ? activities[0] : null
    // Everything that waits counts on the ring: a download and three file jobs turn as four segments.
    readonly property var presentation: {
        const view = IslandLogic.activityPresentation(activity, text, plural);
        if (!view || !view.busy || activities.length < 2) return view;
        let total = 0;
        for (const item of activities) total += Math.max(1, item.count || 1);
        return Object.assign({}, view, { segments: total });
    }
    readonly property bool shown: !!presentation

    visible: shown
    implicitWidth: shown ? row.implicitWidth : 0
    implicitHeight: shown ? row.implicitHeight : 0

    Rectangle {
        objectName: 'activity-widget-capsule'
        anchors.fill: parent
        radius: height / 2
        color: area.containsMouse ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
        Behavior on color { ColorAnimation { duration: Motion.state } }
    }
    IslandActivity {
        id: row
        anchors.fill: parent
        presentation: root.vertical && root.presentation ? Object.assign({}, root.presentation, { value: '' }) : root.presentation
        progressAccessibleName: root.text("In progress")
        maximumWidth: 200
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.open()
    }
    PentadToolTip {
        objectName: 'activity-widget-tooltip'
        visible: area.containsMouse && !!root.presentation
        sizeMode: 'status'
        text: root.presentation ? root.presentation.title || '' : ''
        detail: root.presentation ? [root.vertical ? root.presentation.value : '', root.presentation.detail, root.activities.length > 1
            ? root.plural(root.activities.length - 1, '{count} more', '{count} more') : ''].filter(Boolean).join(' · ') : ''
    }

    // Work opens the Activity feed in the left menu; focus and the timer open the menu with the clock.
    function open() {
        if (root.moduleId === 'pentad.work') {
            if (services.toolWorkspace) services.toolWorkspace.showActivity();
            if (services.popups) services.popups.open('left', root.outputId);
            if (jobs) jobs.markSeen();
        } else {
            root.activated('right');
        }
    }
}
