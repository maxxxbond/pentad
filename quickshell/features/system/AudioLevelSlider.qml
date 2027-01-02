pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// One compact level row of AudioControls: the volume/microphone slider with the mute halo,
// the device chevron and the right-click / menu-key appearance menu. `owner` is the
// AudioControls root (request state and actions live there), `menu` its appearance popover.
Row {
    id: row
    required property var owner
    required property var menu
    required property string kind
    readonly property bool isOutput: kind === "output"
    // The horizontal row is a scrubber; the upright capsule of the vertical layout stays a PentadSlider.
    readonly property var slider: owner.vertical ? levelSlider : levelScrubber
    readonly property bool endOnFill: !!slider && slider.endOnFill === true
    readonly property var device: owner.deviceFor(kind)
    readonly property bool muted: !!device && device.muted
    readonly property bool joined: menu.opened && menu.anchorItem === sliderHost
    readonly property string roleIcon: isOutput ? "material/volume-up-symbolic.svg" : "material/media/mic-symbolic.svg"
    readonly property string muteIcon: isOutput ? "material/volume-off-symbolic.svg" : "material/media/mic-off-symbolic.svg"
    // The device is shown once. A muted route always uses the explicit off symbol.
    readonly property url iconPath: Qt.resolvedUrl("../../assets/icons/" +
        (muted ? muteIcon : (device && device.icon ? device.icon : roleIcon)))
    readonly property string levelLabel: owner.layoutManaged && owner.error ? owner.error
        : isOutput
            ? (muted ? owner.services.text("Muted") : owner.services.text("Volume"))
            : (muted ? owner.services.text("Microphone muted") : owner.services.text("Microphone"))
    readonly property real levelValue: owner.volumeRequest(kind) ? owner.desiredVolume(kind) : (device ? device.volume : 0)
    readonly property string levelText: device ? `${Math.round(levelValue * 100)}%` : "—"
    readonly property string levelName: isOutput ? owner.services.text("Output volume")
        : owner.services.text("Microphone level")
    readonly property bool levelEnabled: owner.services.audio.active && !owner.services.audio.safeMode && !!device
    // Mute, level and route selection keep their independent, fixed hit areas.
    readonly property real trailingSlot: !owner.vertical ? sliderHost.height : owner.verticalPicker ? 44 : 0
    spacing: isOutput ? 8 : 0

    Item {
        id: sliderHost
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                row.owner.showContext(row.kind, sliderHost);
                event.accepted = true;
            }
        }
        width: row.width
        height: row.owner.vertical ? row.owner.levelHeight : 48

        PentadSlider {
            id: levelSlider
            visible: row.owner.vertical
            joined: row.joined
            width: sliderHost.width
            height: sliderHost.height
            orientation: Qt.Vertical
            thick: true
            referenceStyle: true
            trailingSlot: row.trailingSlot
            muted: row.muted
            iconSource: row.iconPath
            from: 0
            to: 1
            stepSize: 0.01
            wheelStepSize: 0.02
            label: row.levelLabel
            valueKnown: !!row.device
            unknownDescription: row.owner.services.text("Unknown")
            confirmedValue: row.device ? row.device.volume : NaN
            valueText: row.levelText
            accessibleName: row.levelName
            enabled: row.levelEnabled
            onMoved: row.owner.requestVolume(row.kind, value)
            Binding {
                target: levelSlider
                property: "value"
                value: row.levelValue
            }
        }
        // A press only grabs the bar and a click sets the value under it, as before, so touching the
        // bar never jumps the volume.
        PentadScrubber {
            id: levelScrubber
            visible: !row.owner.vertical
            boundedRegulator: row.owner.boundedRegulatorPreview
            regulatorIconSize: row.isOutput ? Metrics.menuIcon : Metrics.menuIcon - 2
            joined: row.joined
            relativeDrag: true
            width: sliderHost.width
            height: sliderHost.height
            trailingSlot: row.trailingSlot
            muted: row.muted
            iconSource: row.iconPath
            from: 0
            to: 1
            stepSize: 0.01
            wheelStepSize: 0.02
            // The icon and the percentage identify the control. Words are reserved for an actionable state.
            label: row.muted || (row.owner.layoutManaged && row.owner.error) ? row.levelLabel : ""
            valueKnown: !!row.device
            unknownDescription: row.owner.services.text("Unknown")
            confirmedValue: row.device ? row.device.volume : NaN
            valueText: row.levelText
            accessibleName: row.levelName
            enabled: row.levelEnabled
            onMoved: function(next) { row.owner.requestVolume(row.kind, next) }
            Binding {
                target: levelScrubber
                property: "value"
                value: row.levelValue
            }
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onPressed: row.owner.showContext(row.kind, sliderHost)
        }
        Button {
            id: muteButton
            objectName: "control-center-toggle-audio-" + row.kind
            x: row.owner.vertical ? (sliderHost.width - width) / 2
                : levelScrubber.regulatorActive ? levelScrubber.regulatorLayout.leading.x : 0
            y: row.owner.vertical ? sliderHost.height - height : 0
            width: row.owner.vertical ? 44 : sliderHost.height
            height: 48
            enabled: row.owner.services.audio.active && !row.owner.services.audio.safeMode && !!row.owner.deviceFor(row.kind)
                && !(row.isOutput ? row.owner.outputMuteRequest : row.owner.inputMuteRequest)
            Accessible.name: row.isOutput
                ? (row.muted ? row.owner.services.text("Unmute output")
                    : row.owner.services.text("Mute output"))
                : (row.muted ? row.owner.services.text("Unmute microphone")
                    : row.owner.services.text("Mute microphone"))
            PentadHint {
                text: muteButton.Accessible.name
                shown: muteButton.enabled && muteButton.visible && (muteButton.hovered || muteButton.visualFocus)
                    && !row.owner.detailsExpanded
            }
            onPressed: row.owner.requestMute(row.kind)
            // A round halo around the icon says it is a button of its own, on the fill and the track alike.
            background: Item {
                Rectangle {
                    anchors.centerIn: parent
                    width: 40
                    height: 40
                    radius: width / 2
                    color: muteButton.pressed || muteButton.visualFocus ? Theme.tokens.layerHandle : Theme.tokens.layerTrack
                    opacity: muteButton.enabled && (muteButton.hovered || muteButton.pressed || muteButton.visualFocus) ? 1 : 0
                    Behavior on opacity {
                        enabled: !Theme.tokens.reducedMotion
                        NumberAnimation { duration: Motion.state }
                    }
                }
            }
            contentItem: Item { }
            HoverHandler { cursorShape: muteButton.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
        }
        PentadButton {
            id: picker
            objectName: "control-center-details-audio-" + row.kind
            visible: !row.owner.vertical || row.owner.verticalPicker
            x: row.owner.vertical ? 0 : levelScrubber.regulatorActive
                ? levelScrubber.regulatorLayout.trailing.x : sliderHost.width - width
            width: row.owner.vertical ? sliderHost.width : sliderHost.height
            controlHeight: row.owner.vertical ? 44 : 48
            text: ""
            variant: "quiet"
            chevron: levelScrubber.regulatorActive && levelScrubber.mirrored ? "left" : "right"
            iconSize: Metrics.chevronIcon
            ink: Theme.tokens.text
            accessibleName: row.isOutput ? row.owner.services.text("Choose audio output")
                : row.owner.services.text("Choose microphone")
            feedbackDescription: row.device ? String(row.device.label || row.device.shortLabel || "") : ""
            requestedEnabled: row.owner.services.audio.active
            background: Rectangle {
                radius: height / 2
                color: Qt.alpha(picker.ink, picker.visualFocus ? Metrics.trackRest
                    : picker.down ? Metrics.statePressed : picker.hovered ? Metrics.stateHover : 0)
            }
            PentadHint {
                text: picker.feedbackDescription !== "" ? picker.accessibleName + "\n" + picker.feedbackDescription : picker.accessibleName
                shown: picker.enabled && picker.visible && (picker.hovered || picker.visualFocus)
                    && !row.owner.detailsExpanded
            }
            onPressed: row.owner.detailsRequested("audio-" + row.kind)
        }
    }
}
