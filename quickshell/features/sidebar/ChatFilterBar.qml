pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

Item {
    id: root
    required property var services
    property string category: 'all'
    property bool finding: false
    readonly property alias query: queryInput.text
    // Additional status filters remain accessible in Find, not a second toolbar in the composer.
    property Item statusControl: null
    signal categoryChosen(string category)
    implicitHeight: head.height + (finding ? queryInput.height + Metrics.space2 : 0)
    function t(source) { return services.text(source); }
    function toggleFind() {
        finding = !finding;
        if (finding) queryInput.forceActiveFocus(Qt.ShortcutFocusReason);
        else { queryInput.text = ''; findButton.forceActiveFocus(Qt.ShortcutFocusReason); }
    }
    Item {
        id: head; width: parent.width; height: Metrics.controlLarge
        PentadText {
            x: Metrics.space2
            width: Math.max(0, choices.x - x - Metrics.space1)
            anchors.verticalCenter: parent.verticalCenter
            text: root.t('Chat'); role: 'title'; font.weight: Font.DemiBold; wrapMode: Text.NoWrap; elide: Text.ElideRight
            Accessible.role: Accessible.Heading
        }
        Row {
            id: choices
            anchors { right: parent.right; rightMargin: Metrics.space1; verticalCenter: parent.verticalCenter }
            spacing: Metrics.space1 / 2
            Repeater {
                id: filters
                model: [{k:'all',s:'screenshot/layers',title:'All',help:'Show everything'},
                    {k:'chat',s:'tools/chat-bubble',title:'Chats',help:'Show conversations'},
                    {k:'settings',s:'tools/tune',title:'Changes',help:'Show settings changes'},
                    {k:'tools',s:'media/description',title:'Tools',help:'Show tool actions'}]
                delegate: AbstractButton {
                    id: button
                    required property var modelData
                    required property int index
                    objectName: 'chat-filter-' + modelData.k
                    property bool selected: root.category === modelData.k
                    property bool showCaption: selected && root.width >= 300
                    width: showCaption ? bit.implicitWidth + Metrics.space4 : Metrics.controlSmall + 2
                    height: Metrics.controlMedium
                    padding: 0; hoverEnabled: true; focusPolicy: Qt.StrongFocus
                    Accessible.name: root.t(modelData.help)
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: selected
                    onClicked: root.categoryChosen(selected ? 'all' : modelData.k)
                    Keys.onLeftPressed: filters.itemAt((index + 3) % 4).forceActiveFocus(Qt.TabFocusReason)
                    Keys.onRightPressed: filters.itemAt((index + 1) % 4).forceActiveFocus(Qt.TabFocusReason)
                    Keys.onReturnPressed: e => { if (!e.isAutoRepeat) clicked(); }
                    Keys.onEnterPressed: e => { if (!e.isAutoRepeat) clicked(); }
                    PentadButtonCursor {}
                    background: Rectangle { radius: Metrics.radiusMedium; color: button.down || button.visualFocus ? Theme.tokens.layerPressed : button.selected ? Qt.alpha(Theme.tokens.accent, 0.14) : button.hovered ? Theme.tokens.layerHover : 'transparent' }
                    contentItem: Item { Row {
                        id: bit; anchors.centerIn: parent; spacing: Metrics.space1
                        PentadIcon { anchors.verticalCenter: parent.verticalCenter; pixelSize: Metrics.panelIcon; source: Qt.resolvedUrl('../../assets/icons/material/'+button.modelData.s+'-symbolic.svg'); color: button.selected ? Theme.tokens.accent : Theme.tokens.textMuted }
                        PentadText { anchors.verticalCenter: parent.verticalCenter; visible: button.showCaption; text: root.t(button.modelData.title); role:'caption'; color: Theme.tokens.accent; font.weight: Font.Medium }
                    }}
                    PentadToolTip { text: button.Accessible.name; visible: button.hovered || button.visualFocus }
                }
            }
            PentadButton {
                id: findButton; objectName: 'chat-find'
                width: Metrics.controlSmall + 2; controlHeight: Metrics.controlMedium; variant: 'quiet'
                ink: Theme.tokens.textMuted
                iconSize: Metrics.panelIcon
                iconSource: Qt.resolvedUrl('../../assets/icons/material/'+(root.finding ? 'close' : 'media/search')+'-symbolic.svg')
                accessibleName: root.t(root.finding ? 'Close search' : 'Find in chat')
                onClicked: root.toggleFind()
                Keys.onReturnPressed: e => { if (!e.isAutoRepeat) root.toggleFind(); }
                Keys.onEnterPressed: e => { if (!e.isAutoRepeat) root.toggleFind(); }
                PentadToolTip { text: findButton.accessibleName; visible: findButton.hovered || findButton.visualFocus }
            }
        }
    }
    PentadTextField {
        id: queryInput; objectName: 'chat-find-field'
        anchors { left: parent.left; right: parent.right; rightMargin: root.statusControl ? Metrics.controlSmall + Metrics.space2 : 0; top: head.bottom }
        height: Metrics.controlMedium; visible: root.finding
        placeholderText: root.t('Find a message or action…'); accessibleName: root.t('Find in chat')
        Keys.onEscapePressed: root.toggleFind()
    }
}
