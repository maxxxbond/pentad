pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme

// Every tool job in one place: what is working, what waits for a free slot and what is done. A
// done row gives the result back (open, drag out, show in folder, copy) for as long as the job is
// kept; a stopped one says why and starts over on Retry.
Column {
    id: root
    required property var services
    // How many done rows show before "Show all".
    property int doneLimit: 4
    property bool showAll: false
    property real now: Date.now()
    // Titles start on the catalog's text line, past the 32 px well.
    readonly property int textLine: Metrics.space6 + Metrics.space4
    readonly property var jobs: services.jobs || null
    readonly property var groups: jobs ? jobs.groups : ({ working: [], waiting: [], done: [] })
    readonly property int count: groups.working.length + groups.waiting.length + groups.done.length
    readonly property var doneRows: showAll ? groups.done : groups.done.slice(0, doneLimit)

    visible: count > 0
    spacing: Metrics.space1

    function t(source, args) {
        if (services && typeof services.text === 'function') return services.text(source, args);
        return String(source).replace(/\{(\w+)\}/g, (match, key) => args && args[key] !== undefined ? String(args[key]) : match);
    }
    function plural(count, one, other) {
        if (services && typeof services.plural === 'function') return services.plural(count, one, other);
        return (count === 1 ? one : other).replace('{count}', String(count));
    }

    // "2 min ago" only has to move while someone is looking.
    Timer {
        interval: 30000
        repeat: true
        running: root.visible && root.groups.done.length > 0
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }

    component GroupHeader: Item {
        id: header
        property string title: ''
        property string action: ''
        signal triggered()
        width: root.width
        height: 28
        PentadText {
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            text: header.title
            role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
        }
        PentadButton {
            visible: header.action !== ''
            anchors { right: parent.right; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
            controlHeight: Metrics.controlSmall
            restFill: 'transparent'
            ink: Theme.tokens.textMuted
            text: header.action
            onClicked: header.triggered()
        }
    }

    GroupHeader {
        visible: root.groups.working.length > 0
        title: root.t('Working')
        action: root.groups.working.length + root.groups.waiting.length > 1 ? root.t('Cancel all') : ''
        onTriggered: root.jobs.cancelAll()
    }
    Repeater {
        model: root.groups.working
        delegate: JobRow {
            services: root.services
            now: root.now
            width: root.width
        }
    }
    GroupHeader {
        visible: root.groups.waiting.length > 0
        title: root.t('Waiting')
        action: root.groups.working.length === 0 && root.groups.waiting.length > 1 ? root.t('Cancel all') : ''
        onTriggered: root.jobs.cancelAll()
    }
    Repeater {
        model: root.groups.waiting
        delegate: JobRow {
            services: root.services
            now: root.now
            width: root.width
        }
    }
    GroupHeader {
        visible: root.groups.done.length > 0
        title: root.t('Done', { context: 'finished jobs' })
        action: root.t('Clear')
        onTriggered: { root.showAll = false; root.jobs.clearFinished(); }
    }
    Repeater {
        model: root.doneRows
        delegate: JobRow {
            services: root.services
            now: root.now
            width: root.width
        }
    }
    PentadButton {
        visible: root.groups.done.length > root.doneLimit
        x: root.textLine
        controlHeight: Metrics.controlSmall
        text: root.showAll ? root.t('Show fewer') : root.t('Show all {count}', { count: root.groups.done.length })
        onClicked: root.showAll = !root.showAll
    }
}
