pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../logic/launch-profile-view.mjs" as LaunchProfiles

ContinuousSurface {
    id: menu
    objectName: 'spotlight-launch-menu'
    required property var services
    property string appTitle: ''
    property var rows: []
    property string error: ''
    property int selection: 0
    property bool pending: false
    property bool loading: false
    property real availableHeight: 420
    readonly property real inset: Metrics.space3
    signal chosen(string profileId)
    signal manage()
    implicitHeight: Math.min(launchContent.implicitHeight + 2 * inset, availableHeight)
    fill: Theme.tokens.surfaceOverlay
    extent: Metrics.radiusLarge; clipContent: false
    castsShadow: true; singlePassShadow: true
    Column {
        id: launchContent
        x: menu.inset; y: menu.inset
        width: parent.width - 2 * menu.inset
        spacing: Metrics.space2
        PentadText {
            width: parent.width
            text: menu.services.text('Open with…')
            role: 'caption'; color: Theme.tokens.textMuted
        }
        PentadText {
            width: parent.width
            text: menu.appTitle
            role: 'section'; font.weight: Font.Medium
            textFormat: Text.PlainText
            elide: Text.ElideRight; wrapMode: Text.NoWrap
        }
        PentadText {
            width: parent.width; role: 'caption'; color: Theme.tokens.textMuted
            text: menu.services.text('For this launch only. Existing windows keep their route.')
            wrapMode: Text.WordWrap
        }
        ListView {
            id: profileList
            objectName: 'spotlight-launch-profiles'
            width: parent.width
            model: menu.rows
            height: Math.min(contentHeight, 240, Math.max(0, menu.availableHeight - 224))
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: menu.selection < count ? menu.selection : -1
            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            delegate: ItemDelegate {
                id: profileRow
                required property var modelData
                required property int index
                objectName: 'spotlight-launch-profile-' + modelData.id
                width: profileList.width; height: modelData.detail ? 66 : 48
                leftPadding: Metrics.space2; rightPadding: Metrics.space2
                topPadding: 0; bottomPadding: 0
                focusPolicy: Qt.NoFocus; hoverEnabled: true
                enabled: modelData.ready && !menu.pending
                Accessible.name: modelData.name
                Accessible.description: modelData.label + (modelData.detail ? ' · ' + modelData.detail : '')
                onClicked: menu.chosen(modelData.id)
                contentItem: Row {
                    spacing: Metrics.space2
                    PentadIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        pixelSize: Metrics.panelIcon
                        source: Qt.resolvedUrl('../assets/icons/' + LaunchProfiles.iconPath(profileRow.modelData.kind))
                        color: profileRow.enabled ? Theme.tokens.accent : Theme.tokens.textMuted
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width - Metrics.panelIcon - parent.spacing)
                        PentadText {
                            width: parent.width; text: profileRow.modelData.name
                            color: profileRow.enabled ? Theme.tokens.text : Theme.tokens.textMuted
                            textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                        }
                        PentadText {
                            width: parent.width; text: profileRow.modelData.label
                            role: 'caption'; color: Theme.tokens.textMuted
                            wrapMode: Text.NoWrap; elide: Text.ElideRight
                        }
                        PentadText {
                            width: parent.width; visible: !!text; text: profileRow.modelData.detail
                            role: 'caption'; color: Theme.tokens.textMuted
                            maximumLineCount: 2; wrapMode: Text.WordWrap; elide: Text.ElideRight
                        }
                    }
                }
                background: ContinuousSurface {
                    extent: Metrics.radiusRow; clipContent: false
                    fill: profileRow.index === menu.selection || profileRow.hovered
                        ? Theme.tokens.layerSelected : 'transparent'
                }
            }
        }
        PentadText {
            width: parent.width; role: 'caption'; color: Theme.tokens.textMuted
            visible: profileList.count === 0
            text: menu.services.text(menu.loading ? 'Checking launch profiles…' : 'No application launch profiles yet.')
            wrapMode: Text.WordWrap
        }
        PentadText {
            width: parent.width; role: 'caption'; color: Theme.tokens.error
            visible: !!menu.error
            text: menu.error || ''
            wrapMode: Text.WordWrap
        }
        PentadButton {
            objectName: 'spotlight-launch-manage'
            width: parent.width
            text: menu.services.text(menu.rows && LaunchProfiles.needsTailscaleSetup(menu.rows) ? 'Set up isolated Tailscale' : profileList.count === 0 && !menu.loading ? 'Create a launch profile' : 'Manage launch profiles')
            restFill: menu.selection === profileList.count ? Theme.tokens.layerSelected : Theme.tokens.surfaceRaised
            focusPolicy: Qt.NoFocus
            onClicked: menu.manage()
        }
    }
}
