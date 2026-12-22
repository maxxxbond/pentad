import QtQuick
import qs.components
import qs.theme
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/phone.mjs" as PhoneLogic

// The send card (S, one cell): files dropped on it leave the computer the way Settings → Network →
// Sending files chooses (logic/center-panel.mjs sendTarget). To the phone it shows the paired phone, its
// battery, Find my phone and Send clipboard; to LocalSend it opens LocalSend; with "Ask each time" a
// drop waits on the card for one of the two buttons. When the firewall keeps KDE Connect out it says so in
// amber and offers to let it in, which asks for the administrator password.
CenterCard {
    id: root
    // 'phone', 'localsend', 'ask' or 'blocked'.
    property string target: "phone"
    // The primary phone from services.phone, or null.
    property var phone: null
    required property var text
    property bool readOnly: true
    property bool dragAwake: false
    // idle, working, done, failed (presentation only; phone transport is owned by CenterPanel).
    property string phase: "idle"
    property string doneText: ""
    // A request to let KDE Connect through the firewall is on its way.
    property bool allowing: false
    readonly property bool blocked: target === "blocked"
    // With "Ask each time": the dropped files waiting for a choice.
    property var waiting: []
    readonly property bool asking: target === "ask" && waiting.length > 0
    readonly property bool toPhone: target !== "localsend" && PhoneLogic.can(phone, "share")
    readonly property bool dragHovered: drop.containsDrag
    readonly property string destination: target === "localsend" ? "LocalSend" : blocked ? "KDE Connect" : phone ? phone.name : text("Send")
    readonly property string charge: target === "localsend" || blocked ? "" : PhoneLogic.batteryLabel(phone)
    readonly property string status: {
        if (phase === "working")
            return text("Sending…");
        if (blocked) {
            if (allowing)
                return text("Waiting for permission…");
            if (phase === "done" && doneText)
                return doneText;
            return text("Firewall blocked");
        }
        if (asking)
            return text("Send with");
        if (dragHovered)
            return text("Release to send");
        if (dragAwake && !readOnly)
            return text("Drop to send");
        if (phase === "done" && doneText)
            return doneText;
        if (phase === "failed")
            return text("Not sent");
        if (!toPhone && target !== "localsend")
            return text("No phone connected");
        if (readOnly && toPhone)
            return text("Connected");
        return text("Drop files to send");
    }
    readonly property bool failed: phase === "failed" && !asking && !dragHovered && !dragAwake
    readonly property bool statusFirst: phase !== "idle" || blocked || asking || dragHovered || dragAwake
    signal action(string name)
    signal filesDropped(var drop)
    signal chosen(string target)
    signal localSendRequested
    signal allowRequested
    accessibleName: destination
    Accessible.description: line ? status : ""
    highlighted: drop.containsDrag || phase === "done" || asking
    icon: root.icon(target === "localsend" ? "activity/cast" : "media/smartphone")
    iconColor: blocked ? Theme.tokens.warning : Theme.tokens.textMuted
    title: line && statusFirst ? status : destination
    lineValue: statusFirst ? "" : charge

    function icon(path) {
        return Qt.resolvedUrl("../../assets/icons/material/" + path + "-symbolic.svg");
    }

    PentadText {
        id: headline
        objectName: "center-send-status"
        visible: !root.line
        x: root.padding
        y: root.contentY
        width: root.width - 2 * root.padding
        height: Math.max(root.valueLine, root.height - y - Metrics.controlSmall - Metrics.space2)
        text: root.status
        color: root.blocked ? Theme.tokens.warning : root.failed ? Theme.tokens.error
            : root.statusFirst ? Theme.tokens.text : Theme.tokens.textMuted
        verticalAlignment: Text.AlignVCenter
        role: "title"
        font.weight: Font.DemiBold
        fontSizeMode: Text.Fit
        minimumPixelSize: Metrics.textSection
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
        renderType: Text.NativeRendering
        HoverHandler { id: textHover }
        PentadToolTip {
            visible: textHover.hovered && headline.truncated
            text: headline.text
        }
    }
    // A real battery glyph distinguishes the percent from upload progress without a second meter.
    Rectangle {
        objectName: "center-send-battery"
        anchors.right: parent.right
        anchors.rightMargin: root.padding
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Metrics.space2
        width: chargeContent.implicitWidth + 2 * Metrics.space2
        height: Metrics.controlSmall
        radius: height / 2
        visible: !root.line && root.charge !== ""
        color: Theme.tokens.surfaceOverlay
        Accessible.role: Accessible.StaticText
        Accessible.name: visible ? root.text("Battery {percent}%", {percent: root.phone.battery.percent}) : ""
        Row {
            id: chargeContent
            anchors.centerIn: parent
            spacing: Metrics.space1
            PentadIcon {
                anchors.verticalCenter: parent.verticalCenter
                source: root.charge && root.phone.battery.charging
                    ? Qt.resolvedUrl("../../assets/icons/tabler/battery-charging-symbolic.svg")
                    : Qt.resolvedUrl("../../assets/icons/tabler/battery-symbolic.svg")
                pixelSize: Metrics.panelIcon
                color: Theme.tokens.textMuted
                Accessible.ignored: true
            }
            PentadText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.charge
                role: "caption"
                color: Theme.tokens.textMuted
                font.features: {"tnum": 1}
                Accessible.ignored: true
            }
        }
    }
    HoverHandler {
        id: pointerOn
    }
    Row {
        id: actions
        // The action rail and the battery chip keep their slots while the status changes above.
        readonly property bool shown: root.asking || pointerOn.hovered || root.target === "localsend" || root.blocked || root.activeFocus
        visible: !root.line && shown
        x: root.padding
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Metrics.space2
        spacing: Metrics.space1
        // "Ask each time": the two ways for the files waiting on the card.
        PentadButton {
            objectName: "center-send-to-phone"
            controlHeight: Metrics.controlSmall
            width: Metrics.controlMedium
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
            width: Metrics.controlMedium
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
            width: Metrics.controlMedium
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
            width: Metrics.controlMedium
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
        // Needs you, so it stays in sight and takes the amber of the line above it.
        PentadButton {
            objectName: "center-send-allow"
            controlHeight: Metrics.controlSmall
            restFill: Qt.alpha(Theme.tokens.warning, 0.16)
            ink: Theme.tokens.warning
            visible: root.blocked
            text: root.text("Let in")
            accessibleName: root.text("Let KDE Connect through the firewall")
            pending: root.allowing
            requestedEnabled: !root.readOnly && !root.allowing
            onPressed: root.allowRequested()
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
            drag.accepted = !root.readOnly && !root.blocked && root.phase !== "working" && !!DropLogic.offerMime(drag.formats, true);
            if (drag.accepted)
                drag.accept(Qt.CopyAction);
        }
        onDropped: event => root.filesDropped(event)
    }
}
