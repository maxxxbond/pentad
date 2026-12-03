pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import '../../logic/file-tools.mjs' as Files
import '../../logic/tool-catalog.mjs' as Tools
import '../../logic/jobs.mjs' as Jobs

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
    // Tools that take a job's results, for "Use in another tool".
    function targetsFor(items) {
        const catalog = services.plugins ? services.plugins.catalog : null;
        return catalog && items.length ? Tools.compatibleTools(Tools.toolEntries(catalog), items).map(entry => entry.manifest.id) : [];
    }
    function icon(symbol) { return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg'); }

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

    component JobRow: Item {
        id: row
        required property var modelData
        readonly property var job: modelData
        // undefined while the helper has not said how far it is: the bar then only shows life.
        readonly property var progress: root.jobs && root.jobs.progress ? root.jobs.progress[job.id] : undefined
        readonly property bool measured: typeof progress === 'number'
        readonly property var view: Jobs.jobPresentation(job, root.jobs ? root.jobs.jobs : [], root.now, root.t, root.plural, progress) || ({})
        readonly property var shown: job.state === 'done' && job.outputs.length ? job.outputs[0] : job.inputs[0] || null
        readonly property bool hasFiles: job.state === 'done' && job.outputs.length > 0
        // A done job's files can also go to Stash or to another tool; those buttons show on hover.
        readonly property var items: hasFiles ? Files.outputItems({ outputs: job.outputs }) : []
        readonly property var targets: rowHover.hovered ? root.targetsFor(items) : []
        readonly property bool extras: hasFiles && rowHover.hovered
        readonly property color toneColor: view.tone === 'success' ? Theme.tokens.success : view.tone === 'error' ? Theme.tokens.error : Theme.tokens.text
        width: root.width
        height: 56
        Accessible.role: Accessible.ListItem
        Accessible.name: [view.title, view.state, view.detail].filter(Boolean).join(', ')

        function act() {
            if (view.action === 'cancel') root.jobs.cancel(job.id);
            else if (view.action === 'retry') root.jobs.retry(job.id);
            else if (view.action === 'copy') root.jobs.copyText(job.text);
            else if (view.action === 'show') Qt.openUrlExternally(Files.parentUri(job.outputs[0].uri));
        }

        HoverHandler { id: rowHover }
        Rectangle {
            anchors.fill: parent
            radius: Metrics.radiusMedium
            color: rowHover.hovered && row.hasFiles ? Theme.tokens.layerHover : 'transparent'
        }
        Rectangle {
            x: Metrics.space2
            anchors.verticalCenter: parent.verticalCenter
            width: 32; height: 32
            radius: Metrics.radiusMedium
            color: Theme.tokens.layerWell
            FileThumb {
                anchors.fill: parent
                visible: !!row.shown
                services: root.services
                uri: row.shown ? row.shown.uri : ''
                mimeType: row.shown ? row.shown.mimeType || '' : ''
                kind: row.shown ? row.shown.kind || 'file' : 'file'
                radius: Metrics.radiusMedium
            }
        }
        Column {
            anchors { left: parent.left; leftMargin: root.textLine; right: extraButtons.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
            spacing: Metrics.space1 / 2
            PentadText {
                width: parent.width
                text: row.view.title || ''
                // One line: a long file name keeps its start and its extension.
                wrapMode: Text.NoWrap
                maximumLineCount: 1
                elide: Text.ElideMiddle
            }
            Row {
                width: parent.width
                spacing: 0
                PentadText {
                    id: stateWord
                    text: row.view.state || ''
                    role: 'caption'
                    color: row.toneColor
                }
                PentadText {
                    width: Math.max(0, parent.width - stateWord.width)
                    text: row.view.detail ? ' · ' + row.view.detail : ''
                    role: 'caption'
                    color: Theme.tokens.textMuted
                    wrapMode: Text.NoWrap
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
            }
            Rectangle {
                id: track
                visible: row.job.state === 'running'
                width: parent.width; height: 3
                radius: 1.5
                color: Theme.tokens.layerTrack
                clip: true
                Rectangle {
                    id: runner
                    property real slide: 0
                    // Measured: the bar fills. Otherwise a piece of it travels (or, with reduced
                    // motion, the whole track is tinted) to show the job is alive.
                    width: row.measured ? parent.width * row.progress : Theme.tokens.reducedMotion ? parent.width : parent.width * 0.35
                    height: parent.height
                    radius: 1.5
                    color: Theme.tokens.accent
                    opacity: !row.measured && Theme.tokens.reducedMotion ? 0.5 : 1
                    x: row.measured ? 0 : slide
                    Behavior on width { enabled: row.measured; NumberAnimation { duration: Motion.state } }
                    NumberAnimation on slide {
                        running: track.visible && !row.measured && !Theme.tokens.reducedMotion
                        loops: Animation.Infinite
                        from: -runner.width; to: track.width
                        duration: Motion.longDuration * 4
                    }
                }
            }
        }
        // The whole row opens the result and drags it out; the trailing button stays on top.
        FileDragSource {
            id: rowDrag
            enabled: row.hasFiles
            services: root.services
            uris: row.hasFiles ? row.job.outputs.map(item => item.uri) : []
            onActivated: Qt.openUrlExternally(row.job.outputs[0].uri)
        }
        Row {
            id: extraButtons
            anchors { right: action.left; rightMargin: row.extras ? Metrics.space1 : 0; verticalCenter: parent.verticalCenter }
            spacing: Metrics.space1
            PentadButton {
                objectName: 'activity-keep-in-stash'
                visible: row.extras && !!root.services.shelf
                controlHeight: Metrics.controlSmall
                width: Metrics.controlSmall
                iconSource: root.icon('stash/push-pin')
                iconSize: Metrics.panelIcon
                accessibleName: root.t('Keep in Stash')
                onClicked: root.services.shelf.addUris(row.job.outputs.map(item => item.uri))
                PentadToolTip { visible: parent.hovered; text: parent.accessibleName }
            }
            PentadButton {
                objectName: 'activity-use-in-tool'
                visible: row.extras && row.targets.length > 0 && !!root.services.toolWorkspace
                controlHeight: Metrics.controlSmall
                width: Metrics.controlSmall
                iconSource: root.icon('tools/input')
                iconSize: Metrics.panelIcon
                accessibleName: root.t('Use in another tool')
                onClicked: root.services.toolWorkspace.receive(row.items, row.targets, '')
                PentadToolTip { visible: parent.hovered; text: parent.accessibleName }
            }
        }
        PentadButton {
            id: action
            readonly property bool worded: row.view.action === 'retry'
            visible: !!row.view.action
            anchors { right: dismiss.left; rightMargin: dismiss.visible ? Metrics.space1 : 0; verticalCenter: parent.verticalCenter }
            controlHeight: Metrics.controlSmall
            width: worded ? implicitWidth : visible ? Metrics.controlSmall : 0
            text: worded ? root.t('Try again') : ''
            iconSource: worded ? '' : root.icon(row.view.action === 'cancel' ? 'close'
                : row.view.action === 'copy' ? 'screenshot/content-copy' : 'tools/folder-open')
            iconSize: Metrics.panelIcon
            accessibleName: row.view.action === 'cancel' ? root.t('Cancel')
                : row.view.action === 'copy' ? root.t('Copy')
                : row.view.action === 'show' ? root.t('Show in folder') : root.t('Try again')
            onClicked: row.act()
        }
        // A finished job leaves the list on its own; the files it made stay where they are.
        PentadButton {
            id: dismiss
            objectName: 'activity-remove'
            visible: !Jobs.isActive(row.job)
            anchors { right: parent.right; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
            controlHeight: Metrics.controlSmall
            width: visible ? Metrics.controlSmall : 0
            restFill: 'transparent'
            ink: Theme.tokens.textMuted
            iconSource: root.icon('close')
            iconSize: Metrics.panelIcon
            accessibleName: root.t('Remove from the list')
            onClicked: root.jobs.remove(row.job.id)
            PentadToolTip { visible: parent.hovered; text: parent.accessibleName }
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
        delegate: JobRow {}
    }
    GroupHeader {
        visible: root.groups.waiting.length > 0
        title: root.t('Waiting')
        action: root.groups.working.length === 0 && root.groups.waiting.length > 1 ? root.t('Cancel all') : ''
        onTriggered: root.jobs.cancelAll()
    }
    Repeater {
        model: root.groups.waiting
        delegate: JobRow {}
    }
    GroupHeader {
        visible: root.groups.done.length > 0
        title: root.t('Done', { context: 'finished jobs' })
        action: root.t('Clear')
        onTriggered: { root.showAll = false; root.jobs.clearFinished(); }
    }
    Repeater {
        model: root.doneRows
        delegate: JobRow {}
    }
    PentadButton {
        visible: root.groups.done.length > root.doneLimit
        x: root.textLine
        controlHeight: Metrics.controlSmall
        text: root.showAll ? root.t('Show fewer') : root.t('Show all {count}', { count: root.groups.done.length })
        onClicked: root.showAll = !root.showAll
    }
}
