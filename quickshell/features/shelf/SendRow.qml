pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.components
import qs.theme
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/phone.mjs" as PhoneLogic
import "../../logic/shelf.mjs" as ShelfLogic

// Where a thing goes from the left drawer: one capsule per way to send it, under the Stash. A file or a
// Stash entry dropped on the phone's capsule goes to the phone over KDE Connect; one dropped on LocalSend
// opens LocalSend with it, and a press opens LocalSend to pick files there. Shown while one of them works.
Item {
    id: root
    required property var services
    property string outputId: ""
    property bool presented: false
    property bool readOnly: false
    // A file is held over the bar or the drawer: the capsules show they take it.
    property bool dragAwake: false

    readonly property var phoneService: services && services.phone ? services.phone : null
    readonly property var phone: phoneService ? phoneService.primary : null
    readonly property bool phoneShown: PhoneLogic.can(phone, "share")
    readonly property string consumer: "sidebar-send:" + outputId
    readonly property bool wanted: presented && !!phoneService
    onWantedChanged: if (phoneService) {
        if (wanted)
            phoneService.acquire(consumer);
        else
            phoneService.release(consumer);
    }
    Component.onDestruction: if (phoneService)
        phoneService.release(consumer)

    property bool localSendInstalled: false
    property string localSendExecutable: "localsend"
    // LocalSend is looked up each time the drawer opens, so installing it needs no restart.
    Process {
        id: probe
        command: ["sh", "-c", "command -v \"$1\" >/dev/null", "pentad", root.localSendExecutable]
        onExited: code => root.localSendInstalled = code === 0
    }
    onPresentedChanged: if (presented && !probe.running)
        probe.running = true
    Component.onCompleted: if (!probe.running)
        probe.running = true

    // idle, working, done or failed, with the word the phone's capsule shows meanwhile.
    property string phase: "idle"
    property string note: ""
    Timer {
        id: settle
        interval: 2600
        onTriggered: {
            root.phase = "idle";
            root.note = "";
        }
    }
    function text(source, args) {
        return services && typeof services.text === "function" ? services.text(source, args) : source;
    }
    function icon(path) {
        return Qt.resolvedUrl("../../assets/icons/material/" + path + "-symbolic.svg");
    }
    function finish(ok, word) {
        phase = ok ? "done" : "failed";
        note = word;
        settle.restart();
    }
    function urisOf(drop) {
        const offer = DropLogic.readOffer(drop, true);
        const parsed = offer.ok ? ShelfLogic.parseUriList(offer.value) : {
            ok: false
        };
        return parsed.ok ? parsed.uris : null;
    }
    function sendToPhone(drop) {
        const uris = urisOf(drop);
        if (readOnly || !uris || !phoneShown || phase === "working") {
            drop.accepted = false;
            return;
        }
        const checked = PhoneLogic.shareableUris(uris);
        if (!checked.ok) {
            drop.accepted = false;
            finish(false, text("Only files and links can go to the phone."));
            return;
        }
        drop.accept(Qt.CopyAction);
        phase = "working";
        note = text("Sending…");
        settle.stop();
        const name = phone.name;
        phoneService.share(phone.id, checked.uris, function (result) {
            root.finish(!!result && result.ok, result && result.ok ? root.text("Sent") : root.text("Could not send to {name}.", {
                name: name
            }));
        });
    }
    function openLocalSend(uris) {
        if (readOnly || !localSendInstalled)
            return false;
        let paths = [];
        if (uris && uris.length) {
            const parsed = ShelfLogic.localFilePaths(uris);
            if (!parsed.ok)
                return false;
            paths = parsed.paths;
        }
        Quickshell.execDetached([localSendExecutable].concat(paths));
        return true;
    }

    objectName: "sidebar-send-row"
    visible: phoneShown || localSendInstalled
    implicitHeight: visible ? Metrics.controlSmall : 0

    PentadText {
        id: label
        anchors.verticalCenter: parent.verticalCenter
        role: "caption"
        color: Theme.tokens.textMuted
        text: root.text("Send to")
    }
    Row {
        anchors.left: label.right
        anchors.leftMargin: Metrics.space3
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.space1
        PentadButton {
            id: phoneTarget
            objectName: "sidebar-send-phone"
            visible: root.phoneShown
            controlHeight: Metrics.controlSmall
            restFill: phoneDrop.containsDrag || root.dragAwake ? Qt.alpha(Theme.tokens.accent, 0.16) : Theme.tokens.surfaceOverlay
            ink: root.phase === "failed" ? Theme.tokens.error : Theme.tokens.textStrong
            text: root.note || (root.phone ? root.phone.name : "")
            requestedEnabled: !root.readOnly
            PentadToolTip {
                visible: parent.hovered && root.phase === "idle"
                text: root.text("Drop files here to send them to {name}", {
                    name: root.phone ? root.phone.name : ""
                })
            }
            DropArea {
                id: phoneDrop
                anchors.fill: parent
                onEntered: drag => {
                    drag.accepted = !root.readOnly && root.phase !== "working" && !!DropLogic.offerMime(drag.formats, true);
                    if (drag.accepted)
                        drag.accept(Qt.CopyAction);
                }
                onDropped: event => root.sendToPhone(event)
            }
        }
        PentadButton {
            objectName: "sidebar-send-localsend"
            visible: root.localSendInstalled
            controlHeight: Metrics.controlSmall
            restFill: localDrop.containsDrag || root.dragAwake ? Qt.alpha(Theme.tokens.accent, 0.16) : Theme.tokens.surfaceOverlay
            text: "LocalSend"
            requestedEnabled: !root.readOnly
            onPressed: root.openLocalSend([])
            DropArea {
                id: localDrop
                anchors.fill: parent
                onEntered: drag => {
                    drag.accepted = !root.readOnly && !!DropLogic.offerMime(drag.formats, true);
                    if (drag.accepted)
                        drag.accept(Qt.CopyAction);
                }
                onDropped: event => {
                    const uris = root.urisOf(event);
                    if (uris && root.openLocalSend(uris))
                        event.accept(Qt.CopyAction);
                    else
                        event.accepted = false;
                }
            }
        }
    }
}
