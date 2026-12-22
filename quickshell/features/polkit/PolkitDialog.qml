pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/polkit-agent.mjs" as Rules

// The card of the administrator password dialog (shell/PolkitAgentSurface.qml). It draws the view
// that Rules.dialogView builds and reports what the user does; it knows nothing about polkit, so a
// fixture can draw it with a scripted view. `rejected()` clears the field and shakes the card.
ContinuousSurface {
    id: card

    property var view: ({})
    // services.text, or a stand-in that returns the English source.
    property var t: (source, args) => args ? source.replace(/\{(\w+)\}/g, (match, key) => args[key] !== undefined ? String(args[key]) : match) : source
    // A resolved image for the requesting app's icon; empty draws the shield.
    property string iconSource: ""
    readonly property real padding: Metrics.space5
    readonly property alias answer: answerField
    // A faillock lockout (Rules.lockoutMinutes): until when, and whether its length is known.
    property real lockedUntil: 0
    property bool lockedOpenEnded: false
    property real now: Date.now()
    readonly property bool locked: lockedOpenEnded || lockedUntil > now
    onViewChanged: {
        const minutes = card.view.lockMinutes;
        if (typeof minutes === "number") {
            card.now = Date.now();
            card.lockedOpenEnded = minutes === 0;
            card.lockedUntil = minutes > 0 ? card.now + minutes * 60000 : 0;
        } else if (card.view.notice && card.view.notice !== "locked") {
            card.lockedOpenEnded = false;
            card.lockedUntil = 0;
        }
    }
    Timer {
        interval: 1000
        repeat: true
        running: card.lockedUntil > card.now
        onTriggered: card.now = Date.now()
    }

    signal submitted(string answer)
    signal cancelled
    signal identityChosen(int index)

    function rejected(): void {
        answerField.text = "";
        if (!Theme.tokens.reducedMotion)
            shake.restart();
        answerField.forceActiveFocus();
    }

    function identityText(label): string {
        if (label.kind === "group")
            return card.t("Group {name}", {
                name: label.name
            });
        if (label.kind === "user-full")
            return card.t("{display} ({name})", {
                display: label.display,
                name: label.name
            });
        return label.name;
    }

    function confirm(): void {
        if (!card.view.canSubmit || card.locked || answerField.text.length === 0)
            return;
        const value = answerField.text;
        answerField.text = "";
        card.submitted(value);
    }

    objectName: "polkit-dialog"
    implicitWidth: Metrics.lockCardWidth
    implicitHeight: body.implicitHeight + 2 * padding
    fill: Theme.tokens.surface
    extent: Metrics.radiusPopover
    castsShadow: true
    clipContent: false
    Accessible.role: Accessible.Dialog
    Accessible.name: title.text
    transform: Translate {
        id: offset
    }

    // Presses inside the card never reach the dimmed screen behind it.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }

    Column {
        id: body
        x: card.padding
        y: card.padding
        width: card.width - 2 * card.padding
        spacing: Metrics.space3

        PentadIcon {
            objectName: "polkit-dialog-icon"
            source: card.iconSource !== "" ? card.iconSource : Qt.resolvedUrl("../../assets/icons/material/shield-symbolic.svg")
            symbolic: card.iconSource === ""
            pixelSize: Metrics.controlMedium
        }
        PentadText {
            id: title
            objectName: "polkit-dialog-title"
            width: parent.width
            text: card.t("Authentication required")
            textFormat: Text.PlainText
            role: "section"
            font.weight: Font.DemiBold
            wrapMode: Text.WordWrap
            Accessible.role: Accessible.Heading
        }
        PentadText {
            objectName: "polkit-dialog-message"
            width: parent.width
            text: card.view.message || ""
            textFormat: Text.PlainText
            role: "body"
            color: Theme.tokens.textMuted
            wrapMode: Text.Wrap
        }
        PentadComboBox {
            objectName: "polkit-dialog-identity"
            visible: !!card.view.chooseIdentity
            width: parent.width
            accessibleName: card.t("Account")
            model: (card.view.identities || []).map(label => card.identityText(label))
            currentIndex: card.view.selectedIndex || 0
            onActivated: index => card.identityChosen(index)
        }
        // Locked out: the field gives way to what happens and for how long, since even the right
        // password is refused until then.
        ContinuousSurface {
            objectName: "polkit-dialog-lockout"
            visible: card.locked
            width: parent.width
            height: Metrics.controlLarge
            fill: Theme.tokens.surfaceRaised
            extent: Metrics.radiusSmall
            PentadIcon {
                id: lockGlyph
                x: Metrics.space3
                anchors.verticalCenter: parent.verticalCenter
                source: Qt.resolvedUrl("../../assets/icons/material/lock-symbolic.svg")
                color: Theme.tokens.warning
                pixelSize: Metrics.statusIcon
            }
            PentadText {
                anchors.left: lockGlyph.right
                anchors.leftMargin: Metrics.space2
                anchors.right: lockTime.left
                anchors.rightMargin: Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                text: card.t("Too many wrong passwords")
                role: "body"
                elide: Text.ElideRight
            }
            PentadText {
                id: lockTime
                objectName: "polkit-dialog-lockout-time"
                visible: !card.lockedOpenEnded
                anchors.right: parent.right
                anchors.rightMargin: Metrics.space3
                anchors.verticalCenter: parent.verticalCenter
                text: visible ? Rules.countdown((card.lockedUntil - card.now) / 1000) : ""
                role: "body"
                font.features: ({ tnum: 1 })
                color: Theme.tokens.textMuted
            }
        }
        PentadTextField {
            id: answerField
            objectName: "polkit-dialog-answer"
            visible: !card.locked
            width: parent.width
            focus: true
            placeholderText: card.t(card.view.placeholder || "Password")
            echoMode: card.view.visibleAnswer ? TextInput.Normal : TextInput.Password
            passwordCharacter: "•"
            maximumLength: Rules.maxInputLength
            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | (card.view.visibleAnswer ? 0 : Qt.ImhHiddenText)
            readOnly: !!card.view.busy || !card.view.answerRequired
            error: !!card.view.noticeIsError && !!card.view.notice
            opacity: card.view.busy ? 0.6 : 1
            Accessible.passwordEdit: !card.view.visibleAnswer
            Accessible.description: notice.visible ? notice.text : ""
            onAccepted: card.confirm()
            Keys.onEscapePressed: card.cancelled()
            Component.onCompleted: forceActiveFocus()
        }
        PentadText {
            id: notice
            objectName: "polkit-dialog-notice"
            // The one-second countdown is separate. Only a new stable diagnosis is a status change.
            Accessible.role: Accessible.AlertMessage
            Accessible.name: text
            visible: text !== ""
            width: parent.width
            text: card.locked ? (card.lockedOpenEnded ? card.t("Wait a few minutes, then try again.") : card.t("Even the right password is refused until the time runs out.")) : card.view.notice === "locked" ? "" : card.view.notice === "wrong-password" ? card.t("That password did not work. Try again.") : card.view.notice || ""
            textFormat: Text.PlainText
            role: "caption"
            color: card.view.noticeIsError && !card.locked ? Theme.tokens.error : Theme.tokens.textMuted
            wrapMode: Text.Wrap
        }
        Item {
            width: parent.width
            height: Metrics.controlMedium
            Row {
                anchors.right: parent.right
                spacing: Metrics.space2
                PentadButton {
                    objectName: "polkit-dialog-cancel"
                    text: card.t("Cancel")
                    restFill: "transparent"
                    ink: Theme.tokens.textMuted
                    onClicked: card.cancelled()
                }
                PentadButton {
                    objectName: "polkit-dialog-confirm"
                    text: card.t("Authenticate")
                    restFill: Theme.tokens.surfaceOverlay
                    pending: !!card.view.busy
                    requestedEnabled: !!card.view.canSubmit && !card.locked && answerField.text.length > 0
                    onClicked: card.confirm()
                }
            }
        }
    }

    SequentialAnimation {
        id: shake
        NumberAnimation {
            target: offset
            property: "x"
            to: -Metrics.space2
            duration: Motion.press
        }
        NumberAnimation {
            target: offset
            property: "x"
            to: Metrics.space2
            duration: Motion.press
        }
        NumberAnimation {
            target: offset
            property: "x"
            to: -Metrics.space1
            duration: Motion.press
        }
        NumberAnimation {
            target: offset
            property: "x"
            to: 0
            duration: Motion.press
        }
    }
}
