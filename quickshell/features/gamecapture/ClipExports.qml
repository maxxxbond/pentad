pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/instant-replay.mjs" as Rules

// The exports of one clip (Rules.clipExports) under the clip editor in the game hub: what is being
// made, how far it is, and the finished file: its name, Watch, Copy (to paste into a chat) and Show
// in folder. The file lands next to the clip, so it is on Replays too. The hub stays open while a
// video is made, so the person sees it working and can start another one. `stops` are the rows of
// buttons a gamepad reaches (HubTab rows); `focusedItem` marks the one it is on.
Item {
    id: root
    // The hub's zoom (GameHubView.qml stage), for sharp icons.
    property real zoom: 1
    required property var services
    property string path: ''
    property var focusedItem: null
    signal watchRequested(string path)
    signal folderRequested(string path)

    readonly property var jobs: services.jobs
    // Finished rows drop after a while (Rules.EXPORT_SHOWN_MS), so the list is read again each minute.
    property double now: Date.now()
    readonly property var items: jobs ? Rules.clipExports(jobs.jobs, path, jobs.progress, now) : []
    // Filled once the rows exist (refreshStops).
    property var stops: []
    function refreshStops() {
        const list = [];
        for (let index = 0; index < rows.count; index++) {
            const row = rows.itemAt(index);
            if (row && row.buttons.length)
                list.push(row.buttons);
        }
        stops = list;
    }
    onItemsChanged: Qt.callLater(refreshStops)

    function t(source, args) {
        return typeof services.text === 'function' ? services.text(source, args) : source;
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    function kindLabel(kind) {
        return kind === 'trim' ? t('Trimmed clip') : kind === 'gif' ? t('GIF') : kind === 'vertical' ? t('Vertical video') : kind === 'verticalWhole' ? t('Vertical, whole picture') : t('10 MB for chat');
    }
    function stateLabel(item) {
        if (item.state === 'waiting')
            return t('Waiting for the video before it');
        if (item.state === 'working')
            return item.progress >= 0 ? t('Processing · {percent}%', {
                percent: Math.min(99, Math.floor(item.progress * 100))
            }) : t('Processing');
        if (item.state === 'done')
            return t('Ready · {name}', {
                name: String(item.output).split('/').pop()
            });
        return item.reason ? t(item.reason) : t('Could not make it');
    }

    visible: items.length > 0
    implicitHeight: items.length ? column.implicitHeight : 0

    Timer {
        running: root.visible
        repeat: true
        interval: 60000
        onTriggered: root.now = Date.now()
    }
    Connections {
        target: root.jobs
        ignoreUnknownSignals: true
        function onJobFinished() {
            root.now = Date.now();
        }
    }

    Column {
        id: column
        width: parent.width
        spacing: Metrics.space2

        Repeater {
            id: rows
            model: root.items
            onItemAdded: Qt.callLater(root.refreshStops)
            onItemRemoved: Qt.callLater(root.refreshStops)
            delegate: Item {
                id: row
                required property var modelData
                readonly property bool active: modelData.state === 'waiting' || modelData.state === 'working'
                readonly property bool ready: modelData.state === 'done' && modelData.output !== ''
                readonly property var buttons: active ? [cancel] : ready ? [watch, copy, folder] : []
                width: column.width
                height: Metrics.controlMedium

                // How far it is: a ring that turns while nobody can tell and fills once ffmpeg reports.
                Item {
                    id: mark
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.statusIcon
                    height: width
                    PentadProgressRing {
                        anchors.fill: parent
                        visible: row.active
                        progress: row.modelData.progress
                    }
                    PentadIcon {
                        rasterScale: root.zoom
                        anchors.centerIn: parent
                        visible: !row.active
                        source: root.icon(row.modelData.state === 'done' ? 'controls/check' : 'screenshot/error')
                        pixelSize: Metrics.statusIcon
                        color: row.modelData.state === 'done' ? Theme.tokens.accent : Theme.tokens.error
                    }
                }
                Column {
                    anchors.left: mark.right
                    anchors.leftMargin: Metrics.space3
                    anchors.right: action.visible ? action.left : parent.right
                    anchors.rightMargin: action.visible ? Metrics.space3 : 0
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space1
                    PentadText {
                        width: parent.width
                        role: 'body'
                        solid: true
                        color: Theme.tokens.textStrong
                        text: root.kindLabel(row.modelData.kind)
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }
                    PentadText {
                        width: parent.width
                        role: 'caption'
                        solid: true
                        color: row.modelData.state === 'failed' ? Theme.tokens.error : Theme.tokens.textMuted
                        text: root.stateLabel(row.modelData)
                        elide: Text.ElideMiddle
                        wrapMode: Text.NoWrap
                    }
                }
                // Cancel while it is made; Watch, Copy and Show in folder once it is ready.
                Row {
                    id: action
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.active || row.ready
                    spacing: Metrics.space2
                    PentadButton {
                        iconRasterScale: root.zoom
                        id: cancel
                        visible: row.active
                        width: Metrics.controlMedium
                        iconSource: root.icon('media/close')
                        iconSize: Metrics.statusIcon
                        accessibleName: root.t('Cancel {name}', {
                            name: root.kindLabel(row.modelData.kind)
                        })
                        onClicked: root.jobs.cancel(row.modelData.id)
                        HubFocusRing { shown: root.focusedItem === cancel }
                    }
                    PentadButton {
                        iconRasterScale: root.zoom
                        id: watch
                        visible: row.ready
                        leadingIcon: root.icon('media/play-arrow')
                        text: root.t('Watch clip')
                        onClicked: root.watchRequested(row.modelData.output)
                        HubFocusRing { shown: root.focusedItem === watch }
                    }
                    PentadButton {
                        iconRasterScale: root.zoom
                        id: copy
                        property bool copied: false
                        visible: row.ready
                        variant: 'quiet'
                        leadingIcon: root.icon('screenshot/content-copy')
                        text: copied ? root.t('Copied') : root.t('Copy')
                        accessibleName: root.t('Copy the file to paste it into a chat')
                        enabled: !!root.services.instantReplay
                        onClicked: copied = root.services.instantReplay.copyCapture(row.modelData.output)
                        HubFocusRing { shown: root.focusedItem === copy }
                        Timer {
                            running: copy.copied
                            interval: 2000
                            onTriggered: copy.copied = false
                        }
                    }
                    PentadButton {
                        iconRasterScale: root.zoom
                        id: folder
                        visible: row.ready
                        variant: 'quiet'
                        leadingIcon: root.icon('tools/folder-open')
                        text: root.t('Show in folder')
                        onClicked: root.folderRequested(row.modelData.output)
                        HubFocusRing { shown: root.focusedItem === folder }
                    }
                }
            }
        }
    }
}
