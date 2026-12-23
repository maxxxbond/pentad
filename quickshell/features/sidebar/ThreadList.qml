pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/assistant-threads.mjs" as Threads

// Every assistant thread: the open ones (working or waiting for a click) first, then the finished
// ones, newest first. A row opens its thread; the bin on hover deletes it.
Item {
    id: root
    required property var services
    readonly property var assistant: services.assistant || null
    readonly property var threads: assistant ? assistant.threads : []
    property bool fromThread: false
    readonly property var groups: Threads.groupThreadRows(threads)
    readonly property var rows: (groups.needs.length ? [{ heading: t('Needs you') }].concat(groups.needs) : [])
        .concat(groups.working.length ? [{ heading: t('Working') }].concat(groups.working) : [],
            groups.done.length ? [{ heading: t('Finished', { context: 'finished chats' }) }].concat(groups.done) : [])
    signal back
    signal openThread(string id)
    signal newThread

    function t(source, args) {
        if (services && typeof services.text === 'function')
            return services.text(source, args);
        return String(source).replace(/\{(\w+)\}/g, (match, key) => args && args[key] !== undefined ? String(args[key]) : match);
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }

    component RoundButton: PentadButton {
        property string symbol: ''
        width: Metrics.controlMedium
        controlHeight: Metrics.controlMedium
        restFill: 'transparent'
        iconSource: root.icon(symbol)
        iconSize: Metrics.statusIcon
        PentadToolTip {
            visible: parent.hovered
            text: parent.accessibleName
        }
    }

    Item {
        id: topBar
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
        }
        height: Metrics.controlMedium
        // The icon buttons sit on the rows' well line, 24 px in from each side; the title on the text line.
        RoundButton {
            id: backButton
            objectName: 'threads-back'
            x: Metrics.space5 - width / 2
            anchors.verticalCenter: parent.verticalCenter
            symbol: 'media/arrow-back'
            accessibleName: root.t(root.fromThread ? 'Back to chat' : 'Back to Activity')
            onClicked: root.back()
        }
        PentadText {
            anchors {
                left: parent.left
                leftMargin: Metrics.space6 + Metrics.space4
                verticalCenter: parent.verticalCenter
            }
            text: root.t('Threads')
            role: 'section'
            font.weight: Font.Medium
        }
        RoundButton {
            objectName: 'threads-new'
            anchors {
                right: parent.right
                rightMargin: Metrics.space5 - width / 2
                verticalCenter: parent.verticalCenter
            }
            visible: !!root.assistant
            symbol: 'controls/add'
            accessibleName: root.t('New chat')
            onClicked: root.newThread()
        }
    }
    PentadText {
        anchors.centerIn: parent
        visible: !root.rows.length
        text: root.t('No chats yet.')
        color: Theme.tokens.textMuted
        role: 'caption'
    }
    ListView {
        id: list
        objectName: 'threads-list'
        anchors {
            left: parent.left
            right: parent.right
            top: topBar.bottom
            topMargin: Metrics.space2
            bottom: deletionNotice.visible ? deletionNotice.top : parent.bottom
        }
        clip: true
        spacing: Metrics.space1
        boundsBehavior: Flickable.StopAtBounds
        model: root.rows
        delegate: Loader {
            id: slot
            required property var modelData
            width: list.width
            sourceComponent: modelData.heading ? headingRow : threadRow
            Component {
                id: headingRow
                Item {
                    height: 28
                    PentadText {
                        x: 14
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Metrics.space1
                        text: slot.modelData.heading
                        role: 'caption'
                        font.weight: Font.Medium
                        color: Theme.tokens.textMuted
                        Accessible.role: Accessible.Heading
                    }
                }
            }
            Component {
                id: threadRow
                AbstractButton {
                    id: row
                    readonly property var thread: slot.modelData
                    objectName: "thread-branch-" + thread.id
                    height: Math.max(56, words.implicitHeight + 2 * Metrics.space3)
                    hoverEnabled: true
                    padding: 0
                    horizontalPadding: 0
                    Accessible.name: [thread.title, status.text, thread.summary].filter(Boolean).join(', ')
                    PentadButtonCursor {}
                    onClicked: root.openThread(thread.id)
                    background: ContinuousSurface {
                        fill: row.down ? Theme.tokens.layerPressed : row.hovered || row.visualFocus ? Theme.tokens.layerHover : 'transparent'
                        extent: Metrics.radiusMedium
                    }
                    contentItem: Item {
                        Rectangle {
                            id: well
                            x: Metrics.space2
                            anchors.verticalCenter: parent.verticalCenter
                            width: 32
                            height: 32
                            radius: Metrics.radiusMedium
                            color: Theme.tokens.layerWell
                            PentadIcon {
                                anchors.centerIn: parent
                                source: root.icon('tools/chat-bubble')
                                pixelSize: Metrics.statusIcon
                                color: Theme.tokens.textStrong
                                Accessible.ignored: true
                            }
                        }
                        Column {
                            id: words
                            anchors {
                                left: parent.left
                                leftMargin: Metrics.space6 + Metrics.space4
                                right: status.left
                                rightMargin: Metrics.space2
                                verticalCenter: parent.verticalCenter
                            }
                            spacing: Metrics.space1 / 2
                            PentadText {
                                width: parent.width
                                text: row.thread.title
                                font.weight: Font.Medium
                                textFormat: Text.PlainText
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                            PentadText {
                                width: parent.width
                                visible: text !== ''
                                text: row.thread.summary
                                role: 'caption'
                                color: Theme.tokens.textMuted
                                textFormat: Text.PlainText
                                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            }
                        }
                        PentadText {
                            id: status
                            visible: !remove.visible
                            anchors {
                                right: parent.right
                                rightMargin: Metrics.space3
                                verticalCenter: parent.verticalCenter
                            }
                            text: row.thread.status === 'needs' ? root.t('Needs you') : row.thread.status === 'working' ? root.t('Working') : ''
                            role: 'caption'
                            font.weight: Font.Medium
                            color: row.thread.status === 'needs' ? Theme.tokens.warning : Theme.tokens.textMuted
                        }
                        RoundButton {
                            id: remove
                            objectName: 'threads-remove'
                            visible: (row.hovered || row.visualFocus || activeFocus) && root.assistant.canForget(row.thread.id)
                            anchors {
                                right: parent.right
                                rightMargin: Metrics.space1
                                verticalCenter: parent.verticalCenter
                            }
                            width: Metrics.controlSmall
                            controlHeight: Metrics.controlSmall
                            symbol: 'tools/delete'
                            iconSize: Metrics.panelIcon
                            accessibleName: root.t('Delete {title}', {
                                title: row.thread.title
                            })
                            onClicked: root.assistant.removeThread(row.thread.id)
                        }
                    }
                }
            }
        }
    }
    ThreadRemovalNotice {
        id: deletionNotice
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Metrics.space1 }
        services: root.services
        onRestored: id => root.openThread(id)
    }
    PentadText {
        visible: root.rows.length === 0
        anchors.centerIn: list
        width: list.width
        horizontalAlignment: Text.AlignHCenter
        text: root.t('No chats yet. Ask something in the search field.')
        role: 'caption'
        color: Theme.tokens.textMuted
        wrapMode: Text.Wrap
    }
}
