pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../logic/spotlight-contributions.mjs' as ContributionLogic

Item {
    id: pane
    objectName: 'spotlight-menu'
    required property var services
    required property var result
    required property var rows
    required property var capture
    required property var keyLabel
    property string query: ''
    property int selection: -1
    property bool busy: false
    property url targetIcon
    property bool symbolicIcon: true
    property url targetImage
    readonly property bool rtl: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property alias searchField: actionSearch
    readonly property alias actionList: actionList
    readonly property int inset: Metrics.space2
    signal edited(string text)
    signal chosen(var receipt)
    signal keyPressed(var event)
    signal backRequested()
    clip: true
    Item {
        id: header
        x: pane.inset; y: pane.inset
        width: Math.max(0, parent.width - 2 * x); height: 40
        Item {
            id: target
            width: 36; height: 36
            x: pane.rtl ? Math.max(0, parent.width - width) : 0
            anchors.verticalCenter: parent.verticalCenter
            ContinuousSurface {
                anchors.fill: parent; extent: Metrics.radiusMedium; clipContent: false
                fill: Theme.tokens.layerWell
                PentadIcon {
                    anchors.centerIn: parent; pixelSize: Metrics.space5
                    source: pane.targetIcon; symbolic: pane.symbolicIcon
                    visible: picture.status !== Image.Ready || !pane.targetImage.toString()
                }
                Image {
                    id: picture
                    objectName: 'spotlight-action-target-image'
                    anchors.fill: parent; anchors.margins: Metrics.space1
                    visible: status === Image.Ready
                    source: pane.visible ? pane.targetImage : ''
                    asynchronous: true; cache: false
                    sourceSize: Qt.size(80, 80)
                    fillMode: Image.PreserveAspectFit
                }
            }
        }
        Column {
            x: pane.rtl ? 0 : target.width + Metrics.space2
            width: Math.max(0, parent.width - target.width - Metrics.space2)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.space1 / 2
            PentadText {
                width: parent.width; text: pane.result?.title || ''
                font.weight: Font.Medium; textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
            }
            PentadText {
                width: parent.width; text: pane.services.text('Actions')
                role: 'caption'; color: Theme.tokens.textMuted
            }
        }
    }
    PentadTextField {
        id: actionSearch
        objectName: 'spotlight-action-search'
        x: pane.inset; y: header.y + header.height + Metrics.space2
        width: Math.max(0, parent.width - 2 * x); height: 32
        text: pane.query
        placeholderText: pane.services.text('Find an action…')
        maximumLength: ContributionLogic.actionFilterLimit
        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData
        font.pixelSize: Metrics.textBody
        leftPadding: pane.rtl ? Metrics.space2 : 32
        rightPadding: pane.rtl ? 32 : Metrics.space2
        onTextEdited: pane.edited(text)
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: event => pane.keyPressed(event)
        background: ContinuousSurface {
            extent: Metrics.radiusSmall; clipContent: false
            fill: Theme.tokens.layerWell
            Rectangle {
                objectName: 'spotlight-action-focus'
                x: pane.rtl ? Math.max(0, parent.width - 32 - width) : 32
                y: parent.height - 4; width: Math.min(24, Math.max(0, parent.width - 40)); height: 2
                radius: height / 2
                visible: actionSearch.visualFocus
                // Theme text is contrasted against the field surface, including high contrast palettes.
                color: Theme.tokens.text
            }
        }
        PentadIcon {
            x: pane.rtl ? Math.max(0, parent.width - 24) : 8
            anchors.verticalCenter: parent.verticalCenter
            pixelSize: Metrics.panelIcon
            source: Qt.resolvedUrl('../assets/icons/material/media/search-symbolic.svg')
            color: Theme.tokens.textMuted
        }
    }
    SpotlightActionList {
        id: actionList
        x: pane.inset; y: actionSearch.y + actionSearch.height + Metrics.space1
        width: Math.max(0, parent.width - 2 * x)
        height: Math.max(0, (footer.visible ? footer.y - Metrics.space1 : parent.height - pane.inset) - y)
        services: pane.services
        model: pane.rows
        category: pane.result?.category || ''
        keyLabel: pane.keyLabel
        currentIndex: pane.selection
        capture: pane.capture
        busy: pane.busy
        onChosen: choice => pane.chosen(choice)
    }
    PentadText {
        objectName: 'spotlight-action-empty'
        x: pane.inset; width: Math.max(0, parent.width - 2 * x)
        y: actionList.y + Metrics.space3
        visible: actionList.count === 0 && actionList.height >= implicitHeight
        text: pane.services.text('No matching actions')
        role: 'caption'; color: Theme.tokens.textMuted
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
    }
    Item {
        id: footer
        x: pane.inset; width: Math.max(0, parent.width - 2 * x)
        y: parent.height - pane.inset - height; height: 28
        visible: pane.height >= 180
        Rectangle { width: parent.width; height: 1; color: Theme.tokens.layerTrack }
        ToolButton {
            id: backButton
            objectName: 'spotlight-actions-back'
            x: pane.rtl ? Math.max(0, parent.width - width) : 0
            width: Math.min(implicitWidth, parent.width)
            height: parent.height
            focusPolicy: Qt.NoFocus
            Accessible.name: pane.services.text('Back')
            onClicked: pane.backRequested()
            background: ContinuousSurface { fill: backButton.hovered ? Theme.tokens.layerHover : 'transparent'; extent: Metrics.radiusSmall }
            contentItem: PentadText {
                text: 'Esc · ' + pane.services.text('Back')
                role: 'caption'; color: Theme.tokens.textMuted
                verticalAlignment: Text.AlignVCenter
            }
        }
        PentadText {
            x: pane.rtl ? 0 : Math.max(0, parent.width - width)
            width: Math.min(implicitWidth, parent.width * 0.55)
            height: parent.height
            verticalAlignment: Text.AlignVCenter
            text: '↑ ↓  ·  ↵'; role: 'caption'; color: Theme.tokens.textMuted
            horizontalAlignment: pane.rtl ? Text.AlignLeft : Text.AlignRight
        }
    }
}
