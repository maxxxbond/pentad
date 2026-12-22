pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import QtQuick.Effects
import qs.theme
import '../../logic/lock-screen.mjs' as LockLogic

// The password field: typed characters show as dots, never as text, unless PAM asks a question
// whose answer it marks visible. The text lives in one TextInput per screen and in auth.draft.
FocusScope {
    id: root

    required property var context
    required property var auth
    readonly property int length: input.text.length
    readonly property bool acceptingInput: !auth.busy && !auth.banned
    readonly property bool failed: !auth.busy && auth.state.notice !== "" && (auth.state.notice !== "pam" || auth.state.pamError)
    readonly property bool visibleAnswer: auth.asking && auth.state.promptVisible
    // The eye button: the typed password as text, until it is sent or cleared.
    property bool reveal: false
    readonly property bool showsText: visibleAnswer || reveal
    readonly property string placeholder: auth.asking && auth.state.prompt !== "" ? auth.state.prompt
        : context.text("Password")

    // At rest the capsule hugs the name, like the bar's island; it opens to a field once there is
    // something to show, and stays open through a check and its answer.
    readonly property bool open: length > 0 || auth.busy || failed || auth.asking
    readonly property real restWidth: inset + disc + Metrics.activityPadding + nameText.implicitWidth
        + Metrics.space4 + disc + inset
    implicitWidth: open ? Metrics.lockCardWidth - Metrics.space6 : restWidth
    Behavior on implicitWidth { PentadSpatialAnimation { speed: "fast" } }
    implicitHeight: Metrics.controlLarge + Metrics.space2
    // The avatar and the unlock circle sit this far inside the capsule, concentric with it.
    readonly property int disc: Metrics.controlLarge - Metrics.capsulePadding
    readonly property int inset: Math.round((implicitHeight - disc) / 2)

    function focusEditor(reason: int): void {
        root.focus = true;
        if (root.activeFocus)
            input.forceActiveFocus(reason);
        else
            input.focus = true;
    }

    function submit(): void {
        if (input.text.length > 0 && root.acceptingInput) {
            root.reveal = false;
            root.focusEditor(Qt.OtherFocusReason);
            root.auth.submit(input.text);
        }
    }

    // A password revealed on purpose stays visible only while its own field group has focus.
    onActiveFocusChanged: if (!activeFocus) reveal = false
    onVisibleChanged: if (!visible) reveal = false
    onVisibleAnswerChanged: reveal = false
    onAcceptingInputChanged: if (!acceptingInput) reveal = false

    Connections {
        target: root.auth
        function onDraftChanged() {
            if (input.text !== root.auth.draft)
                input.text = root.auth.draft;
        }
        function onAttemptsChanged() {
            shake.restart();
        }
    }

    // The highest dot count still on screen, so removed dots can animate out.
    property int shown: 0
    // A ListModel, not an integer: a changing integer model would rebuild every dot on each key.
    ListModel {
        id: dots
    }
    onShownChanged: {
        while (dots.count < shown)
            dots.append({});
        if (dots.count > shown)
            dots.remove(shown, dots.count - shown);
    }
    onLengthChanged: {
        // The next password starts hidden again.
        if (length === 0)
            reveal = false;
        if (length > shown)
            shown = length;
        if (length === 0)
            settle.restart();
        else
            settle.stop();
    }
    Timer {
        id: settle
        interval: Motion.medium
        onTriggered: root.shown = root.length
    }

    readonly property real dotSize: Metrics.space3 + 2
    readonly property real dotStep: dotSize + Metrics.statusGap

    opacity: auth.busy || auth.banned ? 0.6 : 1
    Behavior on opacity { NumberAnimation { duration: Motion.short } }

    transform: Translate { id: offset }
    SequentialAnimation {
        id: shake
        NumberAnimation { target: offset; property: "x"; to: -Metrics.activityPadding; duration: Motion.press }
        NumberAnimation { target: offset; property: "x"; to: Metrics.activityPadding; duration: Motion.press }
        NumberAnimation { target: offset; property: "x"; to: -Metrics.activityPadding / 2; duration: Motion.press }
        NumberAnimation { target: offset; property: "x"; to: 0; duration: Motion.press }
    }

    ContinuousSurface {
        id: field
        anchors.fill: parent
        capsule: true
        fill: Theme.tokens.surface
        castsShadow: true
        // Borderless; only an error draws an edge, in the softened status red.
        edge: root.failed ? Qt.alpha(Theme.tokens.error, 0.7) : "transparent"

        TextInput {
            id: input
            objectName: "lock-password-input"
            // Kept on screen but invisible: an invisible item would lose keyboard focus.
            width: 1
            height: 1
            opacity: 0
            focus: true
            activeFocusOnTab: true
            echoMode: root.showsText ? TextInput.Normal : TextInput.Password
            maximumLength: LockLogic.maxInputLength
            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhHiddenText
            // During a faillock ban nothing typed could unlock, so nothing is taken.
            readOnly: !root.acceptingInput
            selectByMouse: false
            Accessible.role: Accessible.EditableText
            Accessible.passwordEdit: !root.showsText
            Accessible.name: root.placeholder
            onTextChanged: if (text !== root.auth.draft) root.auth.draft = text
            onAccepted: root.submit()
            // The session clipboard may hold the password (copied from a password manager):
            // nothing is pasted in, and a visible answer is never copied out.
            Keys.onPressed: event => {
                // Any key may be a layout toggle (Caps Lock with grp:caps_toggle): re-read it.
                root.context.refreshLayout();
                if (event.matches(StandardKey.Paste) || event.matches(StandardKey.Copy) || event.matches(StandardKey.Cut))
                    event.accepted = true;
            }
            Keys.onEscapePressed: {
                if (root.auth.asking)
                    root.auth.cancel();
                else
                    root.auth.draft = "";
            }
            onActiveFocusChanged: if (activeFocus) root.context.refreshLayout()
        }

        TapHandler {
            onTapped: root.focusEditor(Qt.MouseFocusReason)
        }

        // Who is locked: the Pentad mark, or ~/.face, at the start of the capsule.
        Item {
            id: lead
            anchors.left: parent.left
            anchors.leftMargin: root.inset
            anchors.verticalCenter: parent.verticalCenter
            width: root.disc
            height: root.disc

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: Theme.tokens.surfaceRaised
                visible: face.status !== Image.Ready

                PentadLogo {
                    anchors.centerIn: parent
                    pixelSize: Metrics.logo - Metrics.capsulePadding
                    color: input.activeFocus ? Theme.tokens.accent : Theme.tokens.textStrong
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

        Item {
            id: dotArea
            anchors.left: lead.right
            anchors.right: eye.visible ? eye.left : send.left
            anchors.leftMargin: Metrics.activityPadding
            anchors.rightMargin: Metrics.statusGap
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            clip: true
            visible: !root.showsText

            // Whole dots that fit; older ones scroll out to the left in whole steps.
            readonly property int capacity: Math.max(1, Math.floor(width / root.dotStep))

            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: -Math.max(0, root.length - dotArea.capacity) * root.dotStep
                Behavior on x { NumberAnimation { duration: Motion.state; easing.type: Motion.easeStandard } }

                Repeater {
                    model: dots

                    Item {
                        id: slot
                        required property int index
                        readonly property bool on: index < root.length
                        // Starts off and follows `on` after creation so a new dot animates in.
                        property bool lit: false
                        Component.onCompleted: lit = Qt.binding(() => slot.on)
                        width: root.dotStep
                        height: root.dotSize

                        // Every character is the same plain dot, so the row says nothing about
                        // what was typed. A new dot grows in; a removed one shrinks away.
                        Rectangle {
                            x: Math.round((root.dotSize - width) / 2)
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.round(root.dotSize * 0.75)
                            height: width
                            radius: width / 2
                            color: Theme.tokens.text
                            opacity: slot.lit ? 1 : 0
                            scale: slot.lit ? 1 : 0.5
                            Behavior on opacity { NumberAnimation { duration: Motion.state; easing.type: Motion.easeStandard } }
                            Behavior on scale { NumberAnimation { duration: Motion.state; easing.type: Motion.easeStandard } }
                        }
                    }
                }
            }
        }

        PentadText {
            anchors.left: dotArea.left
            anchors.right: dotArea.right
            anchors.verticalCenter: parent.verticalCenter
            visible: root.showsText && root.length > 0
            role: "section"
            wrapMode: Text.NoWrap
            elide: Text.ElideLeft
            textFormat: Text.PlainText
            text: input.text
        }

        PentadText {
            id: nameText
            anchors.left: dotArea.left
            anchors.right: dotArea.right
            anchors.verticalCenter: parent.verticalCenter
            visible: root.length === 0
            role: "section"
            // At rest the capsule names whose session this is; a PAM question takes its place.
            readonly property bool named: !(root.auth.asking && root.auth.state.prompt !== "") && root.context.userName !== ""
            font.weight: named ? Font.DemiBold : Font.Normal
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            textFormat: Text.PlainText
            color: named ? Theme.tokens.text : Theme.tokens.textMuted
            text: named ? root.context.userName : root.placeholder
        }

        // Show or hide the typed password; quiet, beside the unlock circle it belongs with.
        PentadButton {
            id: eye
            objectName: "lock-password-reveal"
            anchors.right: send.left
            anchors.verticalCenter: parent.verticalCenter
            visible: root.length > 0 && !root.visibleAnswer
            controlHeight: root.disc
            iconSource: Qt.resolvedUrl(root.reveal
                ? "../../assets/icons/material/network/visibility-off-symbolic.svg"
                : "../../assets/icons/material/network/visibility-symbolic.svg")
            focusPolicy: Qt.TabFocus
            requestedEnabled: root.acceptingInput
            restFill: "transparent"
            ink: Theme.tokens.textMuted
            accessibleName: root.reveal ? root.context.text("Hide password") : root.context.text("Show password")
            onClicked: {
                root.reveal = !root.reveal;
                if (!activeFocus)
                    root.focusEditor(Qt.MouseFocusReason);
            }
        }

        PentadButton {
            id: send
            objectName: "lock-password-submit"
            anchors.right: parent.right
            anchors.rightMargin: root.inset
            anchors.verticalCenter: parent.verticalCenter
            controlHeight: root.disc
            chevron: "right"
            focusPolicy: Qt.TabFocus
            restFill: Theme.tokens.surfaceRaised
            requestedEnabled: root.length > 0 && root.acceptingInput
            accessibleName: root.context.text("Unlock")
            onClicked: root.submit()
        }
    }
}
