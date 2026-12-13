pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.components
import qs.theme
import '../../logic/lock-screen.mjs' as LockLogic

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
    // A faillock ban outranks every other line; before one, a wrong password says how many
    // tries are left once only a couple remain.
    readonly property string banText: !auth.banned ? ""
        : auth.banUntil > 0 ? context.text("Too many attempts. Try again in {time}", { time: LockLogic.countdownText(auth.banLeft) })
        : context.text("Too many attempts. An administrator has to unlock this account.")
    readonly property string triesText: auth.state.notice === "wrong" && auth.triesLeft > 0 && auth.triesLeft <= 2
        ? context.plural(auth.triesLeft, "{count} try left", "{count} tries left") : ""
    readonly property string notice: banText !== "" ? banText
        : triesText !== "" ? auth.noticeText() + " · " + triesText
        : auth.noticeText()
    readonly property bool showNotice: notice !== "" && (auth.busy || auth.banned || auth.draft.length === 0)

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
                // Softened, not erased: the wallpaper's shapes stay readable behind the clock.
                blur: 0.6
            }
        }

        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Theme.tokens.surface, 0.45)
        }
    }

    // The clock and the capsule scale down together on short screens.
    Item {
        id: stage
        anchors.fill: parent
        scale: Math.min(1, root.height / 900)
        opacity: 0

        // Two groups, one above the other: what time it is, and who may come back in.
        LockClock {
            id: clock
            context: root.context
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(parent.height * 0.42 - implicitHeight - Metrics.space6 / 2 + slide.offset / 2)
        }

        Column {
            id: entry
            anchors.horizontalCenter: parent.horizontalCenter
            y: clock.y + clock.implicitHeight + Metrics.space6 * 2 + slide.offset
            width: password.implicitWidth
            spacing: Metrics.space2

            QtObject {
                id: slide
                property real offset: Metrics.space4
            }

            LockPasswordField {
                id: password
                objectName: "lockPasswordField"
                width: parent.width
                context: root.context
                auth: root.auth
            }

            // One line for the PAM question, a notice or Caps Lock, right under the capsule.
            PentadText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: Text.PlainText
                role: "caption"
                opacity: root.showNotice || root.context.capsLock ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.state; easing.type: Motion.easeStandard } }
                color: root.showNotice
                    ? (root.auth.state.notice === "pam" && !root.auth.state.pamError ? Theme.tokens.textMuted : Theme.tokens.error)
                    : Theme.tokens.warning
                text: root.showNotice ? root.notice : root.context.text("Caps Lock is on")
                Accessible.role: Accessible.AlertMessage
                Accessible.name: text
            }
        }
    }

    // The session dock: the keyboard layout and the power actions in one floating capsule, the
    // way the bar groups its status items.
    ContinuousSurface {
        id: dock
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Metrics.space6
        width: dockRow.width + 2 * Metrics.capsulePadding
        height: Metrics.controlLarge
        capsule: true
        fill: Theme.tokens.surface
        castsShadow: true
        opacity: stage.opacity
        // From the data, not from the children: a child of a hidden item reads as hidden, so a dock
        // hidden before the layout and logind answered would never come back.
        visible: root.context.layout !== "" || root.context.power.suspend || root.context.power.reboot
            || root.context.power.poweroff

        Row {
            id: dockRow
            x: Metrics.capsulePadding
            anchors.verticalCenter: parent.verticalCenter
            spacing: Metrics.capsulePadding

            PentadText {
                id: layoutLabel
                anchors.verticalCenter: parent.verticalCenter
                visible: root.context.layout !== ""
                width: Math.max(implicitWidth + Metrics.space4, dock.height - 2 * Metrics.capsulePadding)
                horizontalAlignment: Text.AlignHCenter
                role: "body"
                font.weight: Font.DemiBold
                color: Theme.tokens.textStrong
                wrapMode: Text.NoWrap
                textFormat: Text.PlainText
                text: root.context.layout
                Accessible.name: root.context.text("Keyboard layout") + ": " + text
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: layoutLabel.visible && sessionRow.visible
                width: 1
                height: Metrics.space4
                color: Theme.tokens.outline
            }

            Row {
                id: sessionRow
                anchors.verticalCenter: parent.verticalCenter
                visible: root.context.power.suspend || root.context.power.reboot || root.context.power.poweroff

                LockPowerButton {
                    context: root.context
                    visible: root.context.power.suspend
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/bedtime-symbolic.svg")
                    label: root.context.text("Sleep")
                    onConfirmed: root.context.runPower("suspend")
                }
                LockPowerButton {
                    context: root.context
                    visible: root.context.power.reboot
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/restart-alt-symbolic.svg")
                    label: root.context.text("Restart")
                    onConfirmed: root.context.runPower("reboot")
                }
                LockPowerButton {
                    context: root.context
                    visible: root.context.power.poweroff
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/power-settings-new-symbolic.svg")
                    label: root.context.text("Shut down")
                    onConfirmed: root.context.runPower("poweroff")
                }
            }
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
