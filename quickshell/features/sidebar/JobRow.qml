pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/file-tools.mjs' as Files
import '../../logic/quick-look.mjs' as Preview
import '../../logic/tool-catalog.mjs' as Tools
import '../../logic/jobs.mjs' as Jobs
import '../../logic/result-text.mjs' as ResultText

// One tool job as a row: what it works on, how far it is, and its result to open, drag out, keep in
// Stash or hand to another tool. Used by the Activity feed.
Control {
    id: row
    required property var services
    required property var modelData
    readonly property var job: modelData
    property real now: Date.now()
    // Titles start on the catalog's text line, past the 32 px well.
    readonly property int textLine: Metrics.space6 + Metrics.space4
    readonly property var jobs: services.jobs || null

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

    // undefined while the helper has not said how far it is: the bar then only shows life.
    readonly property var progress: row.jobs && row.jobs.progress ? row.jobs.progress[job.id] : undefined
    readonly property bool measured: typeof progress === 'number'
    readonly property var view: Jobs.jobPresentation(job, row.jobs ? row.jobs.jobs : [], row.now, row.t, row.plural, progress) || ({})
    readonly property var shown: job.state === 'done' && job.outputs.length ? job.outputs[0] : job.inputs[0] || null
    readonly property bool hasFiles: job.state === 'done' && job.outputs.length > 0
    // A done job's files can also go to Stash or to another tool; those buttons show on hover.
    readonly property var items: hasFiles ? Files.outputItems({ outputs: job.outputs }) : []
    readonly property var targets: rowHover.hovered ? row.targetsFor(items) : []
    readonly property bool extras: hasFiles && rowHover.hovered
    readonly property color toneColor: view.tone === 'success' ? Theme.tokens.success : view.tone === 'error' ? Theme.tokens.error : Theme.tokens.text
    implicitWidth: 320
    // Names and details wrap instead of being cut; the row grows and keeps 12 px above and below.
    height: Math.max(56, words.implicitHeight + 2 * Metrics.space3)
    focusPolicy: Preview.previewUri(row.shown) ? Qt.TabFocus : Qt.NoFocus
    Keys.onPressed: event => {
        if (!row.activeFocus || event.modifiers !== Qt.NoModifier || !Preview.previewUri(row.shown)) return;
        if (event.key === Qt.Key_Space) {
            if (!event.isAutoRepeat) quickLook.showFile(':0', row);
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!event.isAutoRepeat) Qt.openUrlExternally(row.shown.uri);
        } else return;
        event.accepted = true;
    }
    Accessible.role: Accessible.ListItem
    Accessible.name: [view.title, view.state, view.detail].filter(Boolean).join(', ')

    function act() {
        if (view.action === 'cancel') row.jobs.cancel(job.id);
        else if (view.action === 'retry') row.jobs.retry(job.id);
        else if (view.action === 'copy') row.jobs.copyText(job.text);
        else if (view.action === 'show') Qt.openUrlExternally(Files.parentUri(job.outputs[0].uri));
    }

    QuickLookPopup {
        id: quickLook
        parent: row
        owner: row
        services: row.services
        files: row.visible ? Preview.previewFiles(row.hasFiles ? row.job.outputs : row.job.inputs) : []
    }

    HoverHandler { id: rowHover }
    ContinuousSurface {
        anchors.fill: parent
        extent: Metrics.radiusMedium
        clipContent: false
        fill: rowHover.hovered && row.hasFiles ? Theme.tokens.layerHover : 'transparent'
        edge: row.visualFocus ? Theme.tokens.accent : 'transparent'
        edgeWidth: Metrics.focusRing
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
            services: row.services
            uri: row.shown ? row.shown.uri : ''
            mimeType: row.shown ? row.shown.mimeType || '' : ''
            kind: row.shown ? row.shown.kind || 'file' : 'file'
            radius: Metrics.radiusMedium
        }
    }
    Column {
        id: words
        anchors { left: parent.left; leftMargin: row.textLine; right: extraButtons.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
        spacing: Metrics.space1 / 2
        PentadText {
            width: parent.width
            text: row.view.title || ''
            // The whole name, on as many lines as it needs: a file name breaks anywhere.
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            textFormat: Text.PlainText
        }
        // The state word in its tone, then the detail: on the same line when it fits, under it in
        // full when it does not. Plain text only: a detail can hold a file name.
        Item {
            id: stateLine
            readonly property string detail: row.view.detail || ''
            readonly property bool inline: !detail || stateWord.implicitWidth + Metrics.space1 + detailMetrics.advanceWidth <= width
            width: parent.width
            height: stateWord.height + (detail && !inline ? detailText.height : 0)
            PentadText {
                id: stateWord
                text: row.view.state || ''
                role: 'caption'
                color: row.toneColor
                wrapMode: Text.NoWrap
            }
            TextMetrics {
                id: detailMetrics
                font: detailText.font
                text: '· ' + stateLine.detail
            }
            PentadText {
                id: detailText
                visible: stateLine.detail !== ''
                x: stateLine.inline ? stateWord.implicitWidth + Metrics.space1 : 0
                y: stateLine.inline ? 0 : stateWord.height
                width: stateLine.width - x
                text: stateLine.inline ? '· ' + stateLine.detail : stateLine.detail
                role: 'caption'
                color: Theme.tokens.textMuted
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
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
        services: row.services
        uris: row.hasFiles ? row.job.outputs.map(item => item.uri) : []
        onActivated: Qt.openUrlExternally(row.job.outputs[0].uri)
    }
    Row {
        id: extraButtons
        anchors { right: action.left; rightMargin: row.extras || stashButton.feedbackActive ? Metrics.space1 : 0; verticalCenter: parent.verticalCenter }
        spacing: Metrics.space1
        KeepInStashButton {
            id: stashButton
            objectName: 'activity-keep-in-stash'
            visible: (row.extras || feedbackActive) && !!row.services.shelf
            services: row.services
            uris: row.hasFiles ? row.job.outputs.map(item => item.uri) : []
        }
        PentadButton {
            objectName: 'activity-use-in-tool'
            visible: row.extras && row.targets.length > 0 && !!row.services.toolWorkspace
            controlHeight: Metrics.controlSmall
            width: Metrics.controlSmall
            iconSource: row.icon('tools/input')
            iconSize: Metrics.panelIcon
            accessibleName: row.t('Use in another tool')
            onClicked: row.services.toolWorkspace.receive(row.items, row.targets, '')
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
        text: worded ? row.t('Try again') : ''
        iconSource: worded ? '' : row.icon(row.view.action === 'cancel' ? 'close'
            : row.view.action === 'copy' ? 'screenshot/content-copy' : 'tools/folder-open')
        iconSize: Metrics.panelIcon
        accessibleName: row.view.action === 'cancel' ? row.t('Cancel')
            : row.view.action === 'copy' ? row.t(ResultText.completeArchivedText(row.job) ? 'Copy' : 'Copy preview')
            : row.view.action === 'show' ? row.t('Show in folder') : row.t('Try again')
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
        iconSource: row.icon('close')
        iconSize: Metrics.panelIcon
        accessibleName: row.t('Remove from the list')
        onClicked: row.jobs.remove(row.job.id)
        PentadToolTip { visible: parent.hovered; text: parent.accessibleName }
    }
}
