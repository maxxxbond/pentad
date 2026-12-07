import QtQuick
import qs.components
import qs.theme
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/phone.mjs" as PhoneLogic

// The send card (S, one cell): files dropped on it leave the computer the way Settings → Network →
// Sending files chooses (logic/center-panel.mjs sendTarget). To the phone it shows the paired phone, its
// battery, Find my phone and Send clipboard; to LocalSend it opens LocalSend; with "Ask each time" a
// drop waits on the card for one of the two buttons.
CenterCard {
    id: root
    // 'phone', 'localsend' or 'ask'.
    property string target: "phone"
    // The primary phone from services.phone, or null.
    property var phone: null
    required property var text
    property bool readOnly: true
    property bool dragAwake: false
    // idle, working, done.
    property string phase: "idle"
    property string doneText: ""
    // With "Ask each time": the dropped files waiting for a choice.
    property var waiting: []
    readonly property bool asking: target === "ask" && waiting.length > 0
    readonly property bool toPhone: target !== "localsend" && PhoneLogic.can(phone, "share")
    readonly property bool dragHovered: drop.containsDrag
    signal action(string name)
    signal filesDropped(var drop)
    signal chosen(string target)
    signal localSendRequested
    accessibleName: target === "localsend" ? "LocalSend" : phone ? phone.name : ""
    highlighted: drop.containsDrag || phase === "done" || asking
    icon: root.icon(target === "localsend" ? "activity/cast" : "media/smartphone")
    title: target === "localsend" ? "LocalSend" : phone ? phone.name : ""
    trailing: target !== "localsend" ? PhoneLogic.batteryLabel(phone) : ""
    lineValue: target !== "localsend" ? PhoneLogic.batteryLabel(phone) : ""

    function icon(path) {
        return Qt.resolvedUrl("../../assets/icons/material/" + path + "-symbolic.svg");
    }

    PentadText {
        objectName: "center-send-title"
        visible: !root.line
        x: root.padding
        y: root.contentY
        color: Theme.tokens.textMuted
        width: root.width - 2 * root.padding
        text: root.phase === "working" ? root.text("Sending…") : root.phase === "done" ? root.doneText : root.asking ? root.text("Send with") : drop.containsDrag ? root.text("Release to send") : root.dragAwake ? root.text("Drop to send") : root.text("Drop files to send")
        wrapMode: Text.NoWrap
        elide: Text.ElideRight
        solid: true
        renderType: Text.NativeRendering
    }
    Row {
        visible: !root.line
        x: root.padding
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Metrics.space3
        spacing: Metrics.space1
        // "Ask each time": the two ways for the files waiting on the card.
        PentadButton {
            objectName: "center-send-to-phone"
            controlHeight: Metrics.controlMedium
            restFill: Theme.tokens.surfaceRaised
            visible: root.asking
            iconSource: root.icon("media/smartphone")
            text: root.phone ? root.text("Send to {name}", {
                name: root.phone.name
            }) : ""
            onPressed: root.chosen("phone")
            PentadToolTip {
                visible: parent.hovered
                text: parent.text
            }
        }
        PentadButton {
            objectName: "center-send-to-localsend"
            controlHeight: Metrics.controlMedium
            restFill: Theme.tokens.surfaceRaised
            visible: root.asking
            iconSource: root.icon("activity/cast")
            text: root.text("Open in LocalSend")
            onPressed: root.chosen("localsend")
            PentadToolTip {
                visible: parent.hovered
                text: parent.text
            }
        }
        PentadButton {
            objectName: "center-send-ring"
            controlHeight: Metrics.controlMedium
            restFill: Theme.tokens.surfaceRaised
            visible: !root.asking && root.target !== "localsend" && PhoneLogic.can(root.phone, "ring")
            iconSource: root.icon("phone/phonelink-ring")
            text: root.text("Find my phone")
            requestedEnabled: !root.readOnly
            onPressed: root.action("ring")
            PentadToolTip {
                visible: parent.hovered
                text: parent.text
            }
        }
        PentadButton {
            objectName: "center-send-clipboard"
            controlHeight: Metrics.controlMedium
            restFill: Theme.tokens.surfaceRaised
            visible: !root.asking && root.target !== "localsend" && PhoneLogic.can(root.phone, "clipboard")
            iconSource: root.icon("phone/content-paste-go")
            text: root.text("Send clipboard")
            requestedEnabled: !root.readOnly
            onPressed: root.action("clipboard")
            PentadToolTip {
                visible: parent.hovered
                text: parent.text
            }
        }
        PentadButton {
            objectName: "center-send-open-localsend"
            controlHeight: Metrics.controlMedium
            restFill: Theme.tokens.surfaceRaised
            visible: !root.asking && root.target === "localsend"
            iconSource: root.icon("stash/open-in-new")
            text: root.text("Open LocalSend")
            requestedEnabled: !root.readOnly
            onPressed: root.localSendRequested()
            PentadToolTip {
                visible: parent.hovered
                text: parent.text
            }
        }
    }
    DropArea {
        id: drop
        anchors.fill: parent
        onEntered: drag => {
            drag.accepted = !root.readOnly && root.phase !== "working" && !!DropLogic.offerMime(drag.formats, true);
            if (drag.accepted)
                drag.accept(Qt.CopyAction);
        }
        onDropped: event => root.filesDropped(event)
    }
}
