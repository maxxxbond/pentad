pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.components
import qs.theme
import '../../logic/lock-screen.mjs' as LockLogic

// One screen of the lock: the blurred wallpaper, the clock and the card with the password field.
// It shows nothing from the session behind it: no notifications, media or window titles.
FocusScope {
    id: root

    focus: true

    required property var context
    required property var auth
    property string output: ""

    property LockPowerButton powerTrigger: null
    readonly property bool canConfirmPower: powerTrigger !== null && visible && powerTrigger.visible
        && context.power[powerTrigger.powerAction] && !auth.unlockedState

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

    function requestPower(trigger: LockPowerButton): void {
        if (root.powerTrigger !== null || !root.activeFocus || !trigger.visible
                || !root.context.power[trigger.powerAction] || root.auth.unlockedState)
            return;
        const reason = trigger.visualFocus ? Qt.TabFocusReason : Qt.OtherFocusReason;
        root.powerTrigger = trigger;
        cancelPower.forceActiveFocus(reason);
    }

    function dismissPower(restoreTrigger: bool, keyboard: bool): void {
        const original = root.powerTrigger;
        if (original === null)
            return;
        const restore = restoreTrigger && root.activeFocus && original.visible;
        root.powerTrigger = null;
        if (root.auth.unlockedState)
            return;
        if (restore)
            original.forceActiveFocus(keyboard ? Qt.TabFocusReason : Qt.OtherFocusReason);
        else
            password.focusEditor(Qt.OtherFocusReason);
    }

    function confirmPower(keyboard: bool): void {
        if (!root.canConfirmPower || !root.activeFocus)
            return;
        const action = root.powerTrigger.powerAction;
        root.dismissPower(true, keyboard);
        root.context.runPower(action);
    }

    // A pending decision belongs to this visible, focused lock surface and available action.
    onCanConfirmPowerChanged: {
        const original = root.powerTrigger;
        if (!canConfirmPower && original !== null) {
            // The confirmation is already disabled. Clear it after the availability binding settles.
            Qt.callLater(() => {
                if (root.powerTrigger === original)
                    root.dismissPower(false, false);
            });
        }
    }
    onActiveFocusChanged: if (!activeFocus) dismissPower(false, false)
    onOutputChanged: dismissPower(false, false)
    onVisibleChanged: if (!visible) dismissPower(false, false)

    Keys.onPressed: event => {
        root.context.refreshLayout();
        event.accepted = false;
    }

    Component.onCompleted: enter.start()

    Connections {
        target: root.auth
        function onUnlocked() {
            root.dismissPower(false, false);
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
                focus: true
                enabled: !confirmation.visible && !leave.running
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
        enabled: !confirmation.visible && !leave.running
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
                    id: sleepButton
                    objectName: "lock-power-suspend"
                    powerAction: "suspend"
                    question: root.context.text("Sleep?")
                    visible: root.context.power.suspend
                    controlHeight: dock.height - 2 * Metrics.capsulePadding
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/bedtime-symbolic.svg")
                    text: root.context.text("Sleep")
                    onClicked: root.requestPower(sleepButton)
                }
                LockPowerButton {
                    id: restartButton
                    objectName: "lock-power-reboot"
                    powerAction: "reboot"
                    question: root.context.text("Restart?")
                    visible: root.context.power.reboot
                    controlHeight: dock.height - 2 * Metrics.capsulePadding
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/restart-alt-symbolic.svg")
                    text: root.context.text("Restart")
                    onClicked: root.requestPower(restartButton)
                }
                LockPowerButton {
                    id: shutdownButton
                    objectName: "lock-power-poweroff"
                    powerAction: "poweroff"
                    question: root.context.text("Shut down?")
                    visible: root.context.power.poweroff
                    controlHeight: dock.height - 2 * Metrics.capsulePadding
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/power-settings-new-symbolic.svg")
                    text: root.context.text("Shut down")
                    onClicked: root.requestPower(shutdownButton)
                }
            }
        }
    }

    // The trigger never confirms its own action. A separate, deliberately focused control does.
    MouseArea {
        anchors.fill: parent
        z: 1
        visible: confirmation.visible
        onClicked: root.dismissPower(true, false)
    }

    FocusScope {
        id: confirmation
        objectName: "lock-power-confirmation"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: dock.top
        anchors.bottomMargin: Metrics.space2
        z: 2
        visible: root.powerTrigger !== null
        width: Math.min(Metrics.lockCardWidth - Metrics.space6, Math.max(0, root.width - 2 * Metrics.space4))
        height: body.implicitHeight + 2 * Metrics.space4

        Accessible.role: Accessible.Dialog
        Accessible.name: prompt.text

        Keys.onEscapePressed: root.dismissPower(true, true)
        Keys.onPressed: event => {
            if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
                return;
            event.accepted = true;
            if (event.isAutoRepeat)
                return;
            if (cancelPower.activeFocus)
                root.dismissPower(true, true);
            else if (applyPower.activeFocus)
                root.confirmPower(true);
        }

        ContinuousSurface {
            anchors.fill: parent
            fill: Theme.tokens.surfaceRaised
            extent: Metrics.radiusPopover
            castsShadow: true

            // Do not turn a click inside the card into a backdrop click.
            MouseArea { anchors.fill: parent }

            Column {
                id: body
                x: Metrics.space4
                y: Metrics.space4
                width: confirmation.width - 2 * Metrics.space4
                spacing: Metrics.space2

                PentadText {
                    id: prompt
                    width: parent.width
                    role: "section"
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: root.powerTrigger !== null ? root.powerTrigger.question : ""
                    Accessible.ignored: true
                }

                Row {
                    width: parent.width
                    spacing: Metrics.space2

                    PentadButton {
                        id: cancelPower
                        objectName: "lock-power-cancel"
                        width: (parent.width - Metrics.space2) / 2
                        focus: true
                        text: root.context.text("Cancel")
                        restFill: Theme.tokens.surfaceOverlay
                        KeyNavigation.tab: applyPower
                        KeyNavigation.backtab: applyPower
                        onClicked: root.dismissPower(true, visualFocus)
                    }
                    PentadButton {
                        id: applyPower
                        objectName: "lock-power-confirm"
                        width: cancelPower.width
                        text: root.powerTrigger !== null ? root.powerTrigger.text : ""
                        variant: root.powerTrigger !== null && root.powerTrigger.powerAction === "suspend" ? "primary" : "danger"
                        restFill: Theme.tokens.surfaceOverlay
                        requestedEnabled: root.canConfirmPower
                        KeyNavigation.tab: cancelPower
                        KeyNavigation.backtab: cancelPower
                        onClicked: root.confirmPower(visualFocus)
                    }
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
