pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.components
import qs.theme

// One screen of the lock: the blurred wallpaper, the clock and the card with the password field.
// It shows nothing from the session behind it: no notifications, media or window titles.
Item {
    id: root

    required property var context
    required property var auth
    property string output: ""

    // Emitted once the exit fade has finished after a successful unlock.
    signal finished

    readonly property string wallpaper: context.wallpaperFor(output)
    readonly property string notice: auth.noticeText()
    readonly property bool showNotice: notice !== "" && (auth.busy || auth.draft.length === 0)

    Component.onCompleted: enter.start()

    Connections {
        target: root.auth
        function onUnlocked() {
            leave.start();
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.tokens.surface
    }

    Item {
        id: backdrop
        anchors.fill: parent

        // The blur is drawn at a quarter of the screen size and scaled up: a blurred image has no
        // detail a full-size copy would keep, and the decoded wallpaper, the effect's source copy
        // and its blur passes then take a sixteenth of the video memory. The radius is scaled with
        // it, so the look matches a full-size blur of 64 px.
        Item {
            id: blurStage
            readonly property int factor: 4
            width: Math.ceil(parent.width / factor)
            height: Math.ceil(parent.height / factor)
            scale: factor
            transformOrigin: Item.TopLeft

            Image {
                id: picture
                anchors.fill: parent
                source: root.wallpaper !== "" ? "file://" + root.wallpaper.split("/").map(encodeURIComponent).join("/") : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                // Unset until the surface has a size, so the file is never decoded at full size.
                sourceSize: Qt.size(blurStage.width, blurStage.height)
                visible: false
            }

            MultiEffect {
                anchors.fill: parent
                source: picture
                visible: picture.status === Image.Ready
                blurEnabled: true
                blurMax: 64 / blurStage.factor
                blur: 1
            }
        }

        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Theme.tokens.surface, 0.45)
        }
    }

    // Clock and card scale down together on short screens.
    Item {
        id: stage
        anchors.fill: parent
        scale: Math.min(1, root.height / 900)
        opacity: 0

        LockClock {
            id: clock
            context: root.context
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(parent.height * 0.28 - implicitHeight / 2)
        }

        ContinuousSurface {
            id: card
            width: Metrics.lockCardWidth
            height: content.implicitHeight + 2 * content.inset
            anchors.horizontalCenter: parent.horizontalCenter
            y: clock.y + clock.implicitHeight + Metrics.attachedShoulder + slide.offset
            extent: Metrics.radiusPopover
            fill: Theme.tokens.surface
            castsShadow: true

            QtObject {
                id: slide
                property real offset: Metrics.activityPadding * 2
            }

            Column {
                id: content
                readonly property int inset: Metrics.activityPadding + Metrics.capsulePadding
                x: inset
                y: inset
                width: card.width - 2 * inset
                spacing: Metrics.activityPadding

                // The session header of the control centre: a disc, the name over the host, and
                // the session actions in one capsule.
                Item {
                    width: parent.width
                    height: Metrics.controlLarge + Metrics.capsulePadding

                    Item {
                        id: avatar
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: Metrics.controlLarge - Metrics.capsulePadding
                        height: width

                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: Theme.tokens.surfaceRaised
                            visible: face.status !== Image.Ready

                            PentadLogo {
                                anchors.centerIn: parent
                                pixelSize: Metrics.logo - Metrics.capsulePadding
                                color: Theme.tokens.textStrong
                                Accessible.ignored: true
                            }
                        }

                        Image {
                            id: face
                            anchors.fill: parent
                            source: root.context.hasFace ? "file://" + root.context.facePath.split("/").map(encodeURIComponent).join("/") : ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: false
                            visible: false
                            sourceSize: Qt.size(width * 2, height * 2)
                        }

                        MultiEffect {
                            anchors.fill: parent
                            source: face
                            visible: face.status === Image.Ready
                            maskEnabled: true
                            maskSource: faceMask
                        }

                        Rectangle {
                            id: faceMask
                            anchors.fill: parent
                            radius: width / 2
                            layer.enabled: true
                            visible: false
                        }
                    }

                    Column {
                        anchors.left: avatar.right
                        anchors.leftMargin: Metrics.space3
                        anchors.right: sessionGroup.left
                        anchors.rightMargin: Metrics.space3
                        anchors.verticalCenter: parent.verticalCenter

                        PentadText {
                            width: parent.width
                            role: "section"
                            solid: true
                            font.weight: Font.DemiBold
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: root.context.userName
                        }
                        PentadText {
                            width: parent.width
                            visible: text !== ""
                            role: "caption"
                            solid: true
                            color: Theme.tokens.textMuted
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: root.context.hostName
                        }
                    }

                    Rectangle {
                        id: sessionGroup
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: sessionRow.width + 2 * Metrics.capsulePadding
                        height: Metrics.controlLarge - Metrics.capsulePadding
                        radius: height / 2
                        color: Theme.tokens.surfaceRaised
                        visible: root.context.power.suspend || root.context.power.reboot || root.context.power.poweroff

                        Row {
                            id: sessionRow
                            x: Metrics.capsulePadding
                            anchors.verticalCenter: parent.verticalCenter

                            LockPowerButton {
                                context: root.context
                                visible: root.context.power.suspend
                                implicitWidth: sessionGroup.height - 2 * Metrics.capsulePadding
                                iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/bedtime-symbolic.svg")
                                label: root.context.text("Sleep")
                                onConfirmed: root.context.runPower("suspend")
                            }
                            LockPowerButton {
                                context: root.context
                                visible: root.context.power.reboot
                                implicitWidth: sessionGroup.height - 2 * Metrics.capsulePadding
                                iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/restart-alt-symbolic.svg")
                                label: root.context.text("Restart")
                                onConfirmed: root.context.runPower("reboot")
                            }
                            LockPowerButton {
                                context: root.context
                                visible: root.context.power.poweroff
                                implicitWidth: sessionGroup.height - 2 * Metrics.capsulePadding
                                iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/power-settings-new-symbolic.svg")
                                label: root.context.text("Shut down")
                                onConfirmed: root.context.runPower("poweroff")
                            }
                        }
                    }
                }

                LockPasswordField {
                    objectName: "lockPasswordField"
                    width: parent.width
                    context: root.context
                    auth: root.auth
                }

                // One line for the PAM question, a notice or Caps Lock; it takes room only when shown.
                Item {
                    width: parent.width
                    height: root.showNotice || root.context.capsLock ? noticeText.implicitHeight : 0
                    Behavior on height { NumberAnimation { duration: Motion.state; easing.type: Motion.easeStandard } }
                    clip: true

                    PentadText {
                        id: noticeText
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        role: "caption"
                        color: root.showNotice
                            ? (root.auth.state.notice === "pam" && !root.auth.state.pamError ? Theme.tokens.textMuted : Theme.tokens.error)
                            : Theme.tokens.warning
                        text: root.showNotice ? root.notice : root.context.text("Caps Lock is on")
                        Accessible.role: Accessible.AlertMessage
                        Accessible.name: text
                    }
                }
            }
        }
    }

    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Metrics.attachedShoulder
        spacing: Metrics.statusGap
        visible: root.context.layout !== ""
        opacity: stage.opacity

        // The layout as the bar shows it: the code alone, no glyph.
        PentadText {
            anchors.verticalCenter: parent.verticalCenter
            role: "section"
            color: Theme.tokens.textStrong
            Accessible.name: root.context.text("Keyboard layout") + ": " + text
            wrapMode: Text.NoWrap
            textFormat: Text.PlainText
            text: root.context.layout
        }
    }

    ParallelAnimation {
        id: enter
        NumberAnimation { target: backdrop; property: "scale"; from: 1; to: 1.06; duration: Motion.long * 4; easing.type: Motion.easeStandard }
        NumberAnimation { target: stage; property: "opacity"; from: 0; to: 1; duration: Motion.long * 2; easing.type: Motion.easeStandard }
        NumberAnimation { target: slide; property: "offset"; to: 0; duration: Motion.long * 2; easing.type: Motion.easeStandard }
    }

    SequentialAnimation {
        id: leave
        NumberAnimation { target: root; property: "opacity"; to: 0; duration: Motion.long; easing.type: Motion.easeExit }
        ScriptAction { script: root.finished() }
    }
}
