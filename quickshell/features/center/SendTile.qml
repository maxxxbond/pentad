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
    lineValue: target !== "localsend" ? PhoneLogic.batteryLabel(phone) : ""

    function icon(path) {
        return Qt.resolvedUrl("../../assets/icons/material/" + path + "-symbolic.svg");
    }

    Column {
        visible: !root.line
        x: root.padding
        y: root.contentY
        width: root.width - 2 * root.padding
        // The phone's charge is the value; to LocalSend there is nothing to measure.
        PentadText {
            objectName: "center-send-value"
            visible: text !== ""
            width: parent.width
            text: root.target !== "localsend" ? PhoneLogic.batteryLabel(root.phone) : ""
            height: root.valueLine
            verticalAlignment: Text.AlignVCenter
            role: "title"
            font.weight: Font.DemiBold
            font.features: {
                "tnum": 1
            }
            wrapMode: Text.NoWrap
            renderType: Text.NativeRendering
        }
        PentadText {
            objectName: "center-send-title"
            color: Theme.tokens.textMuted
            width: parent.width
            text: root.phase === "working" ? root.text("Sending…") : root.phase === "done" ? root.doneText : root.asking ? root.text("Send with") : drop.containsDrag ? root.text("Release to send") : root.dragAwake ? root.text("Drop to send") : root.toPhone ? root.text("Connected") : root.text("Drop files to send")
            role: "caption"
            height: root.captionLine
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }
    }
    // The charge as a line, where the actions stand while the pointer is on the widget.
    Rectangle {
        id: meter
        readonly property real share: root.phone && root.phone.battery ? Math.max(0, Math.min(1, Number(root.phone.battery.percent) / 100)) : -1
        x: root.padding
        y: root.contentY + root.valueLine + root.captionLine + Metrics.space2
        width: root.width - 2 * root.padding
        height: 3
        radius: height / 2
        visible: !root.line && !actions.shown && root.target !== "localsend" && share >= 0
        color: Qt.alpha(Theme.tokens.text, Metrics.trackRest)
        Rectangle {
            width: Math.round(parent.width * Math.max(0, meter.share))
            height: parent.height
            radius: parent.radius
            color: Theme.tokens.accent
        }
    }
    HoverHandler {
        id: pointerOn
    }
    Row {
        id: actions
        // At rest the widget is its value; the buttons come with the pointer, the keyboard or a choice to make.
        readonly property bool shown: root.asking || pointerOn.hovered || root.target === "localsend" || root.activeFocus
        visible: !root.line && shown
        x: root.padding
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Metrics.space2
        spacing: Metrics.space1
        // "Ask each time": the two ways for the files waiting on the card.
        PentadButton {
            objectName: "center-send-to-phone"
            controlHeight: Metrics.controlSmall
            restFill: Theme.tokens.surfaceOverlay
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
            controlHeight: Metrics.controlSmall
            restFill: Theme.tokens.surfaceOverlay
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
            controlHeight: Metrics.controlSmall
            restFill: Theme.tokens.surfaceOverlay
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
            controlHeight: Metrics.controlSmall
            restFill: Theme.tokens.surfaceOverlay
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
            controlHeight: Metrics.controlSmall
            restFill: Theme.tokens.surfaceOverlay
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
