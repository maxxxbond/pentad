pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/language-picker.mjs" as Picker

// Picks the interface language. The button shows the language's own name, or "Auto · Українська"
// with the language Auto resolves to. The popover lists every language by its own name with its
// English name as a hint, and grows a filter once the list is longer than a glance, so it holds
// any number of catalogs. Drawn and driven like SettingsFontField.
Control {
    id: root
    // The rows from logic/language-picker.mjs: [{ value, label, hint, own, resolved }].
    property var choices: []
    property string value: "auto"
    property string faceLabel: ""
    property string accessibleName: ""
    property string searchPlaceholder: "Filter languages"
    property string emptyText: "No language matches"
    property string ownText: "Your file"
    signal committed(string value)

    property string filter: ""
    readonly property bool filterable: choices.length >= Picker.filterFrom
    readonly property var shown: Picker.filterChoices(choices, filter)
    readonly property bool open: picker.visible
    readonly property alias popup: picker

    function indexOf(list, value) {
        for (let i = 0; i < list.length; i++) if (list[i].value === value) return i;
        return -1;
    }

    implicitWidth: Metrics.settingsFieldWidth
    implicitHeight: Metrics.controlSmall
    activeFocusOnTab: true
    Accessible.name: accessibleName
    Accessible.role: Accessible.ComboBox
    Accessible.description: faceLabel

    function choose(value) {
        if (value !== root.value) committed(value);
        picker.close();
        root.forceActiveFocus();
    }
    function toggle() {
        if (picker.visible) picker.close();
        else picker.place(root);
    }

    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Down) {
            toggle();
            event.accepted = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Metrics.radiusPill
        color: root.open || tap.pressed || hover.hovered ? Qt.tint(Theme.tokens.surfaceOverlay, Theme.tokens.layerHover) : Theme.tokens.surfaceOverlay
        border.width: root.visualFocus ? Metrics.focusRing : 0
        border.color: Theme.tokens.accent
        opacity: root.enabled ? 1 : Metrics.stateDisabled
        Behavior on color {
            enabled: !Theme.tokens.reducedMotion
            ColorAnimation {
                duration: Motion.short
            }
        }
    }
    PentadText {
        objectName: "languageCurrent"
        anchors.left: parent.left
        anchors.right: chevron.left
        anchors.leftMargin: Metrics.space4
        anchors.rightMargin: Metrics.space2
        anchors.verticalCenter: parent.verticalCenter
        text: root.faceLabel
        textFormat: Text.PlainText
        color: root.enabled ? Theme.tokens.text : Theme.tokens.textMuted
        elide: Text.ElideRight
        wrapMode: Text.NoWrap
    }
    Rectangle {
        id: chevron
        readonly property bool engaged: hover.hovered || root.visualFocus || root.open
        anchors.right: parent.right
        anchors.rightMargin: Metrics.space1
        anchors.verticalCenter: parent.verticalCenter
        width: root.height - 8
        height: width
        radius: Metrics.radiusPill
        color: engaged ? Theme.tokens.layerPressed : Theme.tokens.layerHover
        opacity: root.enabled ? 1 : Metrics.stateDisabled
        PentadChevron {
            anchors.centerIn: parent
            direction: root.open ? "up" : "down"
            opticallyCentred: true
            pixelSize: Metrics.chevronIcon
            color: chevron.engaged ? Theme.tokens.text : Theme.tokens.textMuted
            engaged: chevron.engaged
        }
    }
    HoverHandler {
        id: hover
        enabled: root.enabled
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        id: tap
        enabled: root.enabled
        onTapped: {
            root.forceActiveFocus();
            root.toggle();
        }
    }

    PentadPopup {
        id: picker
        objectName: "languagePicker"
        padding: Metrics.space2
        margins: Metrics.space2
        implicitWidth: Math.max(root.width, 300)
        // Opens under the button, lined up with its trailing edge, since the button ends the row.
        function place(anchor) {
            picker.parent = anchor;
            picker.x = root.mirrored ? 0 : anchor.width - picker.implicitWidth;
            picker.y = anchor.height + Metrics.space1;
            picker.open();
        }
        onOpened: {
            root.filter = "";
            filterField.text = "";
            list.currentIndex = Math.max(0, root.indexOf(root.shown, root.value));
            list.positionViewAtIndex(list.currentIndex, ListView.Center);
            if (root.filterable)
                filterField.forceActiveFocus();
            else
                list.forceActiveFocus();
        }
        onClosed: root.filter = ""
        contentItem: Column {
            spacing: Metrics.space2
            PentadTextField {
                id: filterField
                objectName: "languageFilter"
                visible: root.filterable
                width: parent.width
                implicitHeight: Metrics.controlSmall + 4
                capsule: Metrics.settingsFieldCapsule
                fill: Theme.tokens.surfaceOverlay
                leftPadding: Metrics.space6
                placeholderText: root.searchPlaceholder
                accessibleName: root.searchPlaceholder
                onTextEdited: {
                    root.filter = text;
                    list.currentIndex = root.shown.length > 0 ? 0 : -1;
                }
                Keys.onDownPressed: {
                    list.currentIndex = Math.max(0, list.currentIndex);
                    list.forceActiveFocus();
                }
                Keys.onReturnPressed: if (root.shown.length > 0)
                    root.choose(root.shown[Math.max(0, list.currentIndex)].value)
                Keys.onEnterPressed: if (root.shown.length > 0)
                    root.choose(root.shown[Math.max(0, list.currentIndex)].value)
                PentadIcon {
                    x: 10
                    anchors.verticalCenter: parent.verticalCenter
                    source: Qt.resolvedUrl("../../assets/icons/material/media/search-symbolic.svg")
                    pixelSize: Metrics.panelIcon
                    color: Theme.tokens.textMuted
                }
            }
            ListView {
                id: list
                objectName: "languageList"
                width: parent.width
                height: Math.min(Metrics.controlMedium * 8, Math.max(Metrics.controlMedium, root.shown.length * Metrics.controlMedium))
                clip: true
                model: root.shown
                keyNavigationEnabled: true
                boundsBehavior: Flickable.StopAtBounds
                Accessible.role: Accessible.List
                Accessible.name: root.accessibleName
                Keys.onReturnPressed: if (currentIndex >= 0)
                    root.choose(root.shown[currentIndex].value)
                Keys.onEnterPressed: if (currentIndex >= 0)
                    root.choose(root.shown[currentIndex].value)
                Keys.onSpacePressed: if (currentIndex >= 0)
                    root.choose(root.shown[currentIndex].value)
                ScrollBar.vertical: ScrollBar {
                    policy: ScrollBar.AsNeeded
                    implicitWidth: 6
                    contentItem: Rectangle {
                        radius: Metrics.radiusTag
                        color: Theme.tokens.layerHandle
                    }
                }
                delegate: Item {
                    id: entry
                    required property int index
                    required property var modelData
                    readonly property bool current: modelData.value === root.value
                    readonly property bool highlighted: list.currentIndex === index
                    objectName: "languageChoice-" + String(modelData.value)
                    width: list.width
                    height: Metrics.controlMedium
                    Accessible.role: Accessible.ListItem
                    Accessible.name: modelData.hint !== "" ? modelData.label + ", " + modelData.hint : modelData.label
                    Accessible.selected: current
                    ContinuousSurface {
                        anchors.fill: parent
                        fill: entry.highlighted || entryHover.hovered ? Theme.tokens.surfaceOverlay : "transparent"
                        extent: Metrics.radiusSmall
                    }
                    Row {
                        anchors.left: parent.left
                        anchors.right: trail.left
                        anchors.leftMargin: Metrics.space3
                        anchors.rightMargin: Metrics.space2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Metrics.space2
                        PentadText {
                            id: name
                            width: Math.min(implicitWidth, parent.width)
                            anchors.verticalCenter: parent.verticalCenter
                            text: entry.modelData.label
                            textFormat: Text.PlainText
                            font.weight: entry.current ? Font.Medium : Font.Normal
                            color: Theme.tokens.text
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                        }
                        PentadText {
                            width: Math.max(0, parent.width - name.width - parent.spacing)
                            anchors.verticalCenter: parent.verticalCenter
                            visible: entry.modelData.hint !== ""
                            text: entry.modelData.hint
                            textFormat: Text.PlainText
                            role: "caption"
                            color: Theme.tokens.textMuted
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                            Accessible.ignored: true
                        }
                    }
                    Row {
                        id: trail
                        anchors.right: parent.right
                        anchors.rightMargin: Metrics.space3
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Metrics.space2
                        // A catalog from the user's own folder, not one Pentad ships.
                        PentadText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: entry.modelData.own === true
                            text: root.ownText
                            textFormat: Text.PlainText
                            role: "caption"
                            color: Theme.tokens.textMuted
                            wrapMode: Text.NoWrap
                        }
                        PentadIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: entry.current
                            source: Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
                            pixelSize: Metrics.panelIcon
                            color: Theme.tokens.accent
                            Accessible.ignored: true
                        }
                    }
                    HoverHandler {
                        id: entryHover
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        onTapped: root.choose(entry.modelData.value)
                    }
                }
                PentadText {
                    visible: root.shown.length === 0
                    anchors.centerIn: parent
                    text: root.emptyText
                    textFormat: Text.PlainText
                    role: "caption"
                    color: Theme.tokens.textMuted
                }
            }
        }
    }
}
