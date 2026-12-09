pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/instant-replay.mjs" as Rules

// A screenshot in the game hub, large, with what to do with it: copy it as a picture for a chat,
// show it in its folder, open it in the image app. Left and right (the d-pad on the picture, or the
// arrows beside it) go to the picture before or after it among `captures`. `rows` are its focus
// stops for a gamepad (HubTab).
Item {
    id: root
    // The hub's zoom (GameHubView.qml stage), for sharp icons.
    property real zoom: 1
    required property var services
    // { path, kind, modified, bytes } from services.instantReplay.captures.
    property var capture: null
    // The pictures to step through, in the order the hub shows them.
    property var captures: []
    // The game hub's focus (HubTab.focusedItem), to mark it.
    property var focusedItem: null
    signal backRequested
    // Another picture to show instead (its path).
    signal moveRequested(string path)
    signal closeRequested
    // Moves the picture to the trash.
    signal deleteRequested(string path)

    readonly property var replay: services.instantReplay
    readonly property string fileName: capture ? String(capture.path).split('/').pop() : ''
    readonly property var previous: capture ? Rules.neighbourCapture(captures, capture.path, -1) : null
    readonly property var next: capture ? Rules.neighbourCapture(captures, capture.path, 1) : null
    readonly property var rows: [[back], [picture], [copyButton, folderButton, openButton, trashButton]]
    readonly property Item firstStop: picture
    property bool copied: false

    function t(source, args) {
        return typeof services.text === 'function' ? services.text(source, args) : source;
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    function step(direction) {
        const target = direction < 0 ? previous : next;
        if (target)
            moveRequested(target.path);
    }
    function copyPicture() {
        if (capture && replay)
            copied = replay.copyCapture(capture.path);
    }
    onCaptureChanged: copied = false

    implicitHeight: column.implicitHeight

    Column {
        id: column
        width: parent.width
        spacing: Metrics.space3

        // Back, the file and when it was taken.
        Item {
            width: parent.width
            height: Metrics.controlMedium
            PentadButton {
                iconRasterScale: root.zoom
                id: back
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Metrics.controlMedium
                iconSource: root.icon('media/arrow-back')
                iconSize: Metrics.statusIcon
                accessibleName: root.t('Back to captures')
                onClicked: root.backRequested()
                HubFocusRing { shown: root.focusedItem === back }
            }
            Column {
                anchors.left: back.right
                anchors.leftMargin: Metrics.space3
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space1
                PentadText {
                    width: parent.width
                    role: 'section'
                    solid: true
                    text: root.capture && root.capture.game ? root.capture.game : root.t('Screenshot')
                    color: Theme.tokens.textStrong
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
                PentadText {
                    width: parent.width
                    role: 'caption'
                    solid: true
                    text: root.fileName
                    color: Theme.tokens.textMuted
                    elide: Text.ElideMiddle
                    wrapMode: Text.NoWrap
                }
            }
        }

        // The picture, whole.
        ContinuousSurface {
            rasterScale: root.zoom
            id: picture
            width: parent.width
            height: Math.round(width * 9 / 16)
            extent: Metrics.radiusMedium
            fill: Theme.tokens.layerWell
            // A gamepad stop: left and right go to the picture before or after.
            signal clicked
            readonly property string hint: 'none'
            function nudge(name) {
                if (name !== 'left' && name !== 'right')
                    return false;
                root.step(name === 'left' ? -1 : 1);
                return true;
            }
            readonly property bool moving: !!root.capture && root.capture.kind === 'gif'
            readonly property string address: root.capture ? 'file://' + String(root.capture.path).split('/').map(encodeURIComponent).join('/') : ''
            Image {
                id: image
                anchors.fill: parent
                visible: !parent.moving
                source: parent.moving ? '' : parent.address
                sourceSize.width: Math.ceil(width * root.zoom)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
            }
            // A GIF made from a clip plays here.
            AnimatedImage {
                id: moving
                anchors.fill: parent
                visible: parent.moving
                source: parent.moving ? parent.address : ''
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                playing: visible
            }
            PentadIcon {
                rasterScale: root.zoom
                anchors.centerIn: parent
                visible: parent.moving ? moving.status !== Image.Ready : image.status !== Image.Ready
                source: root.icon('tools/image')
                pixelSize: Metrics.statusIcon
                color: Theme.tokens.textFaint
            }
            // Before and after, at the sides.
            Repeater {
                model: [-1, 1]
                delegate: Rectangle {
                    id: arrow
                    required property int modelData
                    readonly property var target: modelData < 0 ? root.previous : root.next
                    visible: !!target
                    anchors.verticalCenter: parent.verticalCenter
                    x: modelData < 0 ? Metrics.space3 : parent.width - width - Metrics.space3
                    width: Metrics.controlMedium
                    height: width
                    radius: width / 2
                    color: tap.containsMouse ? Qt.tint(Theme.tokens.glass, Theme.tokens.layerHover) : Theme.tokens.glass
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData < 0 ? root.t('Previous picture') : root.t('Next picture')
                    PentadIcon {
                        rasterScale: root.zoom
                        anchors.centerIn: parent
                        source: root.icon(arrow.modelData < 0 ? 'media/arrow-back' : 'media/arrow-forward')
                        pixelSize: Metrics.panelIcon
                        color: Theme.tokens.onGlass
                    }
                    MouseArea {
                        id: tap
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.step(arrow.modelData)
                    }
                }
            }
            HubFocusRing {
                lift: true
                grow: 1.015
                shown: root.focusedItem === picture
            }
        }

        // What to do with it.
        Row {
            spacing: Metrics.space2
            PentadButton {
                iconRasterScale: root.zoom
                id: copyButton
                variant: 'primary'
                leadingIcon: root.icon('screenshot/content-copy')
                text: root.copied ? root.t('Copied') : root.t('Copy')
                accessibleName: root.t('Copy the picture')
                enabled: !!root.capture && !!root.replay
                onClicked: root.copyPicture()
                HubFocusRing { shown: root.focusedItem === copyButton }
                Timer {
                    running: root.copied
                    interval: 2000
                    onTriggered: root.copied = false
                }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: folderButton
                leadingIcon: root.icon('tools/folder-open')
                text: root.t('Show in folder')
                enabled: !!root.capture && !!root.replay
                onClicked: {
                    root.replay.revealCapture(root.capture.path);
                    root.closeRequested();
                }
                HubFocusRing { shown: root.focusedItem === folderButton }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: openButton
                variant: 'quiet'
                leadingIcon: root.icon('controls/open-in-full')
                text: root.t('Open in image app')
                enabled: !!root.capture && !!root.replay
                onClicked: {
                    root.replay.openCapture(root.capture.path);
                    root.closeRequested();
                }
                HubFocusRing { shown: root.focusedItem === openButton }
            }
            // A second press within a few seconds moves the picture to the trash; the next one shows.
            PentadButton {
                iconRasterScale: root.zoom
                id: trashButton
                property bool asking: false
                variant: asking ? 'danger' : 'quiet'
                leadingIcon: root.icon('tools/delete')
                text: asking ? root.t('Move to trash?') : root.t('Delete')
                accessibleName: asking ? root.t('Press again to move this file to the trash') : root.t('Delete')
                enabled: !!root.capture && !!root.replay
                onClicked: {
                    if (!asking) {
                        asking = true;
                        return;
                    }
                    asking = false;
                    const path = String(root.capture.path);
                    const neighbour = root.next || root.previous;
                    if (neighbour)
                        root.moveRequested(neighbour.path);
                    root.deleteRequested(path);
                }
                HubFocusRing { shown: root.focusedItem === trashButton }
                Timer {
                    running: trashButton.asking
                    interval: 4000
                    onTriggered: trashButton.asking = false
                }
                Connections {
                    target: root
                    function onCaptureChanged() {
                        trashButton.asking = false;
                    }
                }
            }
        }
    }
}
