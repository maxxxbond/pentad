pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// One audio device section of AudioControls (output or input): the default-device selector,
// the compact device list, request status and the volume row. `owner` is the AudioControls
// root, which keeps all request state and actions.
Column {
    id: section
    required property var owner
    required property string kind
    readonly property var device: owner.deviceFor(kind)
    readonly property var devices: owner.devicesFor(kind)
    spacing: Metrics.space2

            PentadText {
                visible: !section.owner.compact
                text: section.kind === "output" ? "Output" : "Input"
                role: "section"
            }
            PentadComboBox {
                id: selector
                visible: !section.owner.compact
                width: section.width
                fill: Theme.tokens.surfaceOverlay
                model: section.devices
                textRole: "label"
                displayText: currentIndex >= 0 && currentIndex < section.devices.length
                    ? (section.devices[currentIndex].shortLabel || section.devices[currentIndex].label)
                    : (section.kind === "output" ? section.owner.services.text("No output devices")
                        : section.owner.services.text("No input devices"))
                currentIndex: section.devices.findIndex(function(item) {
                    return section.device && item.id === section.device.id;
                })
                enabled: section.owner.services.audio.active && !section.owner.services.audio.safeMode && section.devices.length > 0
                Accessible.name: section.kind === "output" ? "Default audio output" : "Default audio input"
                Accessible.description: section.device ? section.device.label : ""
                onActivated: function(index) { section.owner.requestDefault(section.kind, index); }
                PentadHint {
                    text: section.device ? section.device.label : ""
                    shown: (selector.hovered || selector.activeFocus) && !selector.popup.visible
                }
                delegate: ItemDelegate {
                    id: deviceOption
                    required property int index
                    required property var modelData
                    readonly property bool selected: !!section.device && modelData.id === section.device.id
                    width: ListView.view ? ListView.view.width : selector.width
                    implicitHeight: 52
                    highlighted: selector.highlightedIndex === index
                    Accessible.name: modelData.label
                    Accessible.description: selected ? section.owner.services.text("Selected") : ""
                    // PentadComboBox's moving highlight marks the row; the row falls in with the list.
                    background: null
                    opacity: selector.rowLevel(index)
                    transform: Translate { y: selector.rowDrop(deviceOption.index) }
                    PentadHint {
                        axis: "horizontal"
                        text: deviceOption.modelData.label
                        shown: deviceOption.hovered || deviceOption.activeFocus
                    }
                    contentItem: Row {
                        spacing: Metrics.space3
                        PentadIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            source: Qt.resolvedUrl("../../assets/icons/" + (deviceOption.modelData.icon
                                || (section.kind === "input" ? "material/media/mic-symbolic.svg" : "material/volume-up-symbolic.svg")))
                            pixelSize: Metrics.menuIcon
                            color: deviceOption.selected ? Theme.tokens.accent : Theme.tokens.textMuted
                            Accessible.ignored: true
                        }
                        Text {
                            textFormat: Text.PlainText
                            width: Math.max(0, parent.width - Metrics.menuIcon - 38)
                            anchors.verticalCenter: parent.verticalCenter
                            text: deviceOption.modelData.shortLabel || deviceOption.modelData.label
                            elide: Text.ElideRight
                            color: Theme.tokens.text
                            font.family: Theme.tokens.fontFamily
                            font.pixelSize: Metrics.textBody
                            Accessible.ignored: true
                        }
                        PentadIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: deviceOption.selected
                            source: Qt.resolvedUrl("../../assets/icons/material/screenshot/check-symbolic.svg")
                            pixelSize: Metrics.textBody
                            color: Theme.tokens.accent
                            Accessible.ignored: true
                        }
                    }
                    MouseArea {
                        cursorShape: Qt.PointingHandCursor
                        anchors.fill: parent
                        enabled: selector.listOpen
                        onPressed: {
                            selector.currentIndex = deviceOption.index;
                            selector.activated(deviceOption.index);
                            selector.popup.close();
                        }
                    }
                }
            }
            // Kept by device: a moving level changes the device list many times a second, and
            // rebuilt rows would lose hover and press under the pointer (components/KeyedRows.qml).
            KeyedRows {
                id: deviceRows
                items: section.owner.compact ? section.devices : []
            }
            Repeater {
                model: deviceRows.model
                delegate: PentadListRow {
                    id: routeOption
                    required property string key
                    required property int index
                    readonly property var modelData: deviceRows.item(key) || ({ id: key, label: "" })
                    readonly property bool selected: !!section.device && modelData.id === section.device.id
                    readonly property string accessibleName: String(modelData.label || title)
                    width: section.width
                    height: Math.max(implicitHeight, Metrics.controlLarge + Metrics.space1)
                    title: modelData.shortLabel || modelData.label
                    iconSource: Qt.resolvedUrl("../../assets/icons/" + (modelData.icon
                        || (section.kind === "input" ? "material/media/mic-symbolic.svg" : "material/volume-up-symbolic.svg")))
                    Accessible.name: accessibleName
                    Accessible.role: Accessible.RadioButton
                    Accessible.checkable: true
                    Accessible.checked: selected
                    enabled: section.owner.services.audio.active && !section.owner.services.audio.safeMode
                        && !(section.kind === "output" ? section.owner.outputDefaultRequest : section.owner.inputDefaultRequest)
                    onActivated: section.owner.requestDefault(section.kind, index)
                    background: Rectangle {
                        radius: Metrics.radiusMedium
                        color: Qt.alpha(Theme.tokens.text, routeOption.visualFocus ? Metrics.trackRest
                            : routeOption.down ? Metrics.statePressed : routeOption.hovered ? Metrics.stateHover : 0)
                    }
                    readonly property PentadHint deviceHint: PentadHint {
                        parent: routeOption
                        text: routeOption.accessibleName
                        shown: routeOption.enabled && routeOption.visible && (routeOption.hovered || routeOption.visualFocus)
                    }
                    // Reserve the same trailing column in every row. Only the backend's current route is marked.
                    Item {
                        implicitWidth: Metrics.statusIcon
                        implicitHeight: implicitWidth
                        width: implicitWidth
                        height: implicitHeight
                        PentadIcon {
                            objectName: "audio-route-confirmed"
                            anchors.centerIn: parent
                            visible: routeOption.selected
                            source: Qt.resolvedUrl("../../assets/icons/material/screenshot/check-symbolic.svg")
                            pixelSize: Metrics.panelIcon
                            color: Theme.tokens.accent
                            Accessible.ignored: true
                        }
                    }
                }
            }
            PentadText {
                visible: section.owner.compact && section.devices.length === 0
                text: section.kind === "output"
                    ? section.owner.services.text("No audio outputs")
                    : section.owner.services.text("No microphones")
                role: "caption"
                color: Theme.tokens.textMuted
            }
            PentadText {
                visible: section.kind === "output" ? !!section.owner.outputDefaultRequest : !!section.owner.inputDefaultRequest
                text: section.owner.defaultStatus(section.kind)
                color: Theme.tokens.textMuted
                role: "caption"
            }
            Row {
                id: volumeRow
                visible: !section.owner.compact
                width: section.width
                spacing: Metrics.space2
                PentadButton {
                    id: muteButton
                    text: ""
                    accessibleName: section.kind === "output" ? "Toggle output mute" : "Toggle input mute"
                    contentItem: Text {
                        textFormat: Text.PlainText
                        text: section.kind === "output"
                        ? (section.device && section.device.muted ? "volume_off" : "volume_up")
                        : (section.device && section.device.muted ? "mic_off" : "mic")
                        color: parent.enabled ? Theme.tokens.text : Theme.tokens.textMuted
                        font.family: "Material Symbols Rounded"
                        font.pixelSize: Metrics.statusIcon
                        font.weight: Font.Medium
                        font.variableAxes: ({ FILL: 1, wght: 500, GRAD: 0, opsz: Metrics.statusIcon })
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    requestedEnabled: section.owner.services.audio.active && !section.owner.services.audio.safeMode && !!section.device
                    pending: section.kind === "output" ? !!section.owner.outputMuteRequest : !!section.owner.inputMuteRequest
                    onPressed: section.owner.requestMute(section.kind)
                }
                PentadSlider {
                    id: volumeSlider
                    visible: !section.owner.compact || section.kind === "input"
                    width: visible ? Math.max(0, section.width - muteButton.width - volumeValue.width - 2 * volumeRow.spacing) : 0
                    from: 0
                    to: 1
                    stepSize: 0.01
                    wheelStepSize: 0.02
                    accessibleName: section.kind === "output" ? "Output volume" : "Input volume"
                    enabled: section.owner.services.audio.active && !section.owner.services.audio.safeMode && !!section.device
                    onMoved: section.owner.requestVolume(section.kind, value)
                    Binding {
                        target: volumeSlider
                        property: "value"
                        value: section.owner.volumeRequest(section.kind)
                            ? section.owner.desiredVolume(section.kind)
                            : (section.device ? section.device.volume : 0)
                    }
                }
                PentadText {
                    id: volumeValue
                    visible: volumeSlider.visible
                    anchors.verticalCenter: parent.verticalCenter
                    width: 48
                    horizontalAlignment: Text.AlignRight
                    text: {
                        const actual = section.device ? Math.round(section.device.volume * 100) : 0;
                        const desired = Math.round(section.owner.desiredVolume(section.kind) * 100);
                        return section.owner.volumeRequest(section.kind)
                            ? `${desired}% → ${actual}%` : `${actual}%`;
                    }
                    role: "caption"
                }
            }
            Rectangle {
                width: section.width
                height: 1
                color: Theme.tokens.outline
                opacity: 0.35
                visible: !section.owner.compact && section.kind === "output"
            }
}
