import QtQuick
import Quickshell
import Quickshell.Io
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/phone.mjs" as PhoneLogic
import "../../logic/send-files.mjs" as SendLogic
import "../../logic/shelf.mjs" as ShelfLogic

// Sends files off the computer: to the paired phone through KDE Connect, or into LocalSend, as
// Settings → Network → Sending files chooses. The left drawer uses it for its send targets and the right
// panel for the phone's own actions. It holds the phone service only while `active`.
Item {
    id: root
    required property var services
    property bool active: false
    property bool readOnly: true
    // Who holds the phone service, so two holders on two outputs do not release each other.
    property string consumer: "file-sender"
    readonly property var phoneService: services && services.phone ? services.phone : null
    readonly property var phone: phoneService ? phoneService.primary : null
    readonly property string method: services && services.config && services.config.documents.interface
        ? services.config.documents.interface.sendFiles || SendLogic.SEND_DEFAULT : SendLogic.SEND_DEFAULT
    property bool localSendInstalled: false
    property string localSendExecutable: "localsend"
    // 'phone' and/or 'localsend', in the order the drawer shows them.
    readonly property var targets: SendLogic.sendTargets(method, PhoneLogic.can(phone, "share"), localSendInstalled)
    property bool sending: false
    // Says how a send or a phone action ended: ok, and a sentence for the user.
    signal finished(bool ok, string message)

    function tr(source, args) {
        return services.text(source, args);
    }
    function label(target) {
        return target === "localsend" ? "LocalSend" : phone ? phone.name : tr("Phone");
    }
    function symbol(target) {
        return target === "localsend" ? "activity/cast" : "media/smartphone";
    }
    function takes(target, items) {
        return targets.indexOf(target) >= 0 && SendLogic.targetTakes(target, items);
    }

    onActiveChanged: {
        if (phoneService) {
            if (active)
                phoneService.acquire(consumer);
            else
                phoneService.release(consumer);
        }
        // LocalSend is looked up each time, so installing it needs no restart.
        if (active && !localSendProbe.running)
            localSendProbe.running = true;
    }
    Component.onDestruction: if (phoneService && active)
        phoneService.release(consumer)

    Process {
        id: localSendProbe
        command: ["sh", "-c", "command -v \"$1\" >/dev/null", "pentad", root.localSendExecutable]
        onExited: code => root.localSendInstalled = code === 0
    }

    // A drop released on a send target. Returns whether it was taken.
    function sendDrop(drop, target) {
        const offer = DropLogic.readOffer(drop, true);
        const parsed = offer.ok ? ShelfLogic.parseUriList(offer.value) : {
            ok: false
        };
        if (!parsed.ok || readOnly) {
            finished(false, target === "localsend" ? tr("Only local files can go to LocalSend.") : tr("Only files and links can go to the phone."));
            return false;
        }
        return target === "localsend" ? openLocalSend(parsed.uris) : sendToPhone(parsed.uris);
    }
    function sendToPhone(uris) {
        if (readOnly || !phone || !PhoneLogic.can(phone, "share") || sending)
            return false;
        const checked = PhoneLogic.shareableUris(uris);
        if (!checked.ok) {
            finished(false, tr("Only files and links can go to the phone."));
            return false;
        }
        sending = true;
        const name = phone.name;
        phoneService.share(phone.id, checked.uris, function (result) {
            root.sending = false;
            if (result && result.ok)
                root.finished(true, root.tr("Sent to {name}", {
                    name: name
                }));
            else
                root.finished(false, root.tr("Could not send to {name}.", {
                    name: name
                }));
        });
        return true;
    }
    // LocalSend opens with the files as separate decoded paths; the user picks the device there.
    function openLocalSend(uris) {
        if (readOnly || !localSendInstalled)
            return false;
        let paths = [];
        if (uris && uris.length) {
            const parsed = ShelfLogic.localFilePaths(uris);
            if (!parsed.ok) {
                finished(false, tr("Only local files can go to LocalSend."));
                return false;
            }
            paths = parsed.paths;
        }
        Quickshell.execDetached([localSendExecutable].concat(paths));
        finished(true, tr("Opened in LocalSend"));
        return true;
    }
    // "ring" (Find my phone) or "clipboard" (Send clipboard).
    function phoneAction(action) {
        if (readOnly || !phone || !PhoneLogic.can(phone, action))
            return false;
        const name = phone.name;
        const done = function (result) {
            if (!result || !result.ok)
                root.finished(false, root.tr("Could not reach {name}.", {
                    name: name
                }));
            else if (action === "clipboard")
                root.finished(true, root.tr("Clipboard sent"));
        };
        if (action === "ring")
            phoneService.ring(phone.id, done);
        else if (action === "clipboard")
            phoneService.sendClipboard(phone.id, done);
        return true;
    }
}
