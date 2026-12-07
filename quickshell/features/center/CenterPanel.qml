pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.components
import qs.features.media
import qs.features.shelf
import qs.features.system
import qs.theme
import "../../logic/center-panel.mjs" as CenterLogic
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/phone.mjs" as PhoneLogic
import "../../logic/shelf.mjs" as ShelfLogic

// The island's menu: one panel of cards on a grid of square cells (logic/center-panel.mjs). The Stash
// hangs in the middle under the island; music, focus, sending files and the sound mix stand on the left,
// the calendar, the weather and the next event on the right. A card with nothing to show (no player,
// nothing to send with, no weather city, no event) takes no cells, so the panel narrows by whole bands and
// stays centred under the island.
Item {
    id: root
    // The activity facade: media, artwork, the karaoke switch.
    required property var services
    // The full shell services: Stash, phone, focus, weather, organizer, audio, text.
    required property var stashServices
    property string outputId: "default"
    property bool readOnly: true
    // The widest the grid may grow, in pixels; outer bands drop first beyond it.
    property real maxWidth: Infinity
    property string message: ""
    // The bar holds a file over the activity side: the drop targets are awake before the pointer arrives.
    property bool dragAwake: false
    signal closeRequested
    // The bar's drag ingress hands drops over the activity side to this.
    readonly property alias shelfGrid: quick
    readonly property alias musicCard: musicPlayer
    readonly property bool dragHovered: quick.dragHovered || sendCard.dragHovered
    readonly property bool dragOutActive: quick.exportInProgress
    readonly property bool presented: visible && !readOnly

    readonly property var phoneService: stashServices && stashServices.phone ? stashServices.phone : null
    readonly property var phone: phoneService ? phoneService.primary : null
    readonly property string phoneConsumer: "center-phone:" + outputId
    readonly property bool phoneWanted: presented && !!phoneService
    onPhoneWantedChanged: if (phoneService) {
        if (phoneWanted)
            phoneService.acquire(phoneConsumer);
        else
            phoneService.release(phoneConsumer);
    }
    Component.onDestruction: if (phoneService)
        phoneService.release(phoneConsumer)

    // How a drop on the send card leaves: Settings → Network → Sending files, or the way that works.
    readonly property string sendMethod: stashServices && stashServices.config && stashServices.config.documents.interface ? stashServices.config.documents.interface.sendFiles || CenterLogic.SEND_DEFAULT : CenterLogic.SEND_DEFAULT
    property bool localSendInstalled: false
    property string localSendExecutable: "localsend"
    readonly property string sendTarget: CenterLogic.sendTarget(sendMethod, PhoneLogic.can(phone, "share"), localSendInstalled)
    // LocalSend is looked up each time the panel opens, so installing it needs no restart.
    Process {
        id: localSendProbe
        command: ["sh", "-c", "command -v \"$1\" >/dev/null", "pentad", root.localSendExecutable]
        onExited: code => root.localSendInstalled = code === 0
    }
    function probeLocalSend() {
        if (presented && !localSendProbe.running)
            localSendProbe.running = true;
    }
    onPresentedChanged: probeLocalSend()
    Component.onCompleted: probeLocalSend()
    // What the send card says once the files are on their way.
    property string sendDoneText: ""

    readonly property var organizer: stashServices ? stashServices.organizer || null : null
    readonly property date now: stashServices && stashServices.clock ? stashServices.clock.date : new Date()
    readonly property var event: organizer ? CenterLogic.nextEvent(organizer.events, now) : null
    readonly property var weatherSettings: stashServices && stashServices.config ? CenterLogic.weatherSettings(stashServices.config.documents.layout) : null
    readonly property var available: ({
            music: !!musicPlayer.player,
            focus: !!stashServices.focusSessions,
            send: sendTarget !== "",
            "sound-mix": soundMix.groups.length > 0,
            calendar: !!organizer,
            weather: !!weatherSettings && !!stashServices.weather,
            event: !!event
        })
    // Three sound roles do not fit one row of cells: the card grows to two.
    readonly property var layout: CenterLogic.panelLayout(CenterLogic.resize(CenterLogic.defaultLayout(), {
        "sound-mix": soundMix.groups.length > 2 ? "L" : "M"
    }), available, maxWidth)
    implicitWidth: layout.width
    implicitHeight: layout.height + (messageText.visible ? Metrics.space2 + messageText.implicitHeight : 0)

    // The activity facade has no text(); the full services carry the shell language.
    function tr(source, args) {
        return stashServices.text(source, args);
    }
    function place(id) {
        const cards = layout.cards;
        for (let i = 0; i < cards.length; i++)
            if (cards[i].id === id)
                return cards[i];
        return null;
    }

    // idle, working, done: the send card shows it after a drop.
    property string sendPhase: "idle"
    function sendToPhone(uris) {
        if (readOnly || !phone || !PhoneLogic.can(phone, "share") || sendPhase === "working")
            return false;
        const checked = PhoneLogic.shareableUris(uris);
        if (!checked.ok) {
            message = tr("Only files and links can go to the phone.");
            return false;
        }
        message = "";
        sendPhase = "working";
        const name = phone.name;
        phoneService.share(phone.id, checked.uris, function (result) {
            root.sendDoneText = root.tr("Sent");
            root.sendPhase = result && result.ok ? "done" : "idle";
            if (result && result.ok)
                sendDoneShown.restart();
            else
                root.message = root.tr("Could not send to {name}.", {
                    name: name
                });
        });
        return true;
    }
    function phoneAction(action) {
        if (readOnly || !phone || !PhoneLogic.can(phone, action))
            return;
        const name = phone.name;
        const done = function (result) {
            if (!result || !result.ok)
                root.message = root.tr("Could not reach {name}.", {
                    name: name
                });
        };
        message = "";
        if (action === "ring")
            phoneService.ring(phone.id, done);
        else if (action === "clipboard")
            phoneService.sendClipboard(phone.id, done);
    }
    // LocalSend opens with the files as separate decoded paths; the user picks the device there.
    function openLocalSend(uris) {
        if (readOnly || !localSendInstalled)
            return false;
        let paths = [];
        if (uris && uris.length) {
            const parsed = ShelfLogic.localFilePaths(uris);
            if (!parsed.ok) {
                message = tr("Only local files can go to LocalSend.");
                return false;
            }
            paths = parsed.paths;
        }
        message = "";
        Quickshell.execDetached([localSendExecutable].concat(paths));
        sendDoneText = tr("Opened in LocalSend");
        sendPhase = "done";
        sendDoneShown.restart();
        return true;
    }
    function sendWith(target, uris) {
        return target === "localsend" ? openLocalSend(uris) : sendToPhone(uris);
    }
    function receiveSendDrop(drop) {
        const offer = DropLogic.readOffer(drop, true);
        const parsed = offer.ok ? ShelfLogic.parseUriList(offer.value) : {
            ok: false
        };
        if (!parsed.ok || readOnly) {
            drop.accepted = false;
            return;
        }
        if (sendTarget === "ask") {
            sendCard.waiting = parsed.uris;
            askExpiry.restart();
            drop.accept(Qt.CopyAction);
            return;
        }
        if (sendWith(sendTarget, parsed.uris))
            drop.accept(Qt.CopyAction);
        else
            drop.accepted = false;
    }
    // Files left waiting for a choice are let go after a while, and when the panel closes.
    Timer {
        id: askExpiry
        interval: 20000
        onTriggered: sendCard.waiting = []
    }
    Timer {
        id: sendDoneShown
        interval: 2600
        onTriggered: root.sendPhase = "idle"
    }
    onVisibleChanged: if (!visible) {
        message = "";
        sendCard.waiting = [];
    }

    Item {
        id: grid
        objectName: "center-grid"
        x: Math.round((root.width - width) / 2)
        width: root.layout.width
        height: root.layout.height

        CenterCard {
            id: stashCard
            objectName: "center-card-stash"
            box: root.place("stash")
            StashQuick {
                id: quick
                objectName: "stash-quick"
                x: stashCard.padding
                y: stashCard.padding
                width: stashCard.width - 2 * stashCard.padding
                height: stashCard.height - 2 * stashCard.padding
                clip: true
                services: root.stashServices
                readOnly: root.readOnly
                dragAwake: root.dragAwake || root.dragHovered
                onCloseRequested: root.closeRequested()
            }
        }
        // The full player: sources, cover, seek, transport and the synced lyrics.
        CenterCard {
            id: musicBox
            objectName: "center-card-music"
            box: root.place("music")
            MusicCard {
                id: musicPlayer
                x: musicBox.padding
                y: musicBox.padding
                width: musicBox.width - 2 * musicBox.padding
                height: musicBox.height - 2 * musicBox.padding
                clip: true
                services: root.services
                outputId: root.outputId
                karaokeEnabled: root.services.activity ? root.services.activity.karaoke : false
                onKaraokeChanged: enabled => {
                    if (root.services.activity)
                        root.services.activity.karaoke = enabled;
                }
            }
        }
        FocusTile {
            objectName: "center-card-focus"
            box: root.place("focus")
            sessions: root.stashServices.focusSessions || null
            text: root.tr
            enabled: !root.readOnly
        }
        SendTile {
            id: sendCard
            objectName: "center-card-send"
            box: root.place("send")
            target: root.sendTarget || "phone"
            phone: root.phone
            text: root.tr
            readOnly: root.readOnly
            dragAwake: root.dragAwake
            phase: root.sendPhase
            doneText: root.sendDoneText
            onAction: name => root.phoneAction(name)
            onFilesDropped: drop => root.receiveSendDrop(drop)
            onChosen: target => {
                const uris = sendCard.waiting;
                sendCard.waiting = [];
                askExpiry.stop();
                root.sendWith(target, uris);
            }
            onLocalSendRequested: if (root.openLocalSend([]))
                root.closeRequested()
        }
        CenterCard {
            id: mixCard
            objectName: "center-card-sound-mix"
            box: root.place("sound-mix")
            accessibleName: root.tr("Sound mix")
            // The game, voice chat and music, one level each, and where each plays.
            SoundMix {
                id: soundMix
                x: mixCard.padding
                y: Math.max(mixCard.padding, Math.round((mixCard.height - implicitHeight) / 2))
                width: mixCard.width - 2 * mixCard.padding
                services: root.stashServices
                consumerId: "center-sound-mix:" + root.outputId
                presented: root.presented
            }
        }
        CenterCard {
            id: calendarCard
            objectName: "center-card-calendar"
            box: root.place("calendar")
            accessibleName: root.tr("Calendar")
            Loader {
                x: calendarCard.padding
                y: calendarCard.padding
                width: calendarCard.width - 2 * calendarCard.padding
                height: calendarCard.height - 2 * calendarCard.padding
                active: !!root.organizer
                sourceComponent: PanelCalendar {
                    organizer: root.organizer
                    services: root.stashServices
                    enabled: root.organizer.initialized
                }
            }
        }
        WeatherTile {
            objectName: "center-card-weather"
            box: root.place("weather")
            weather: root.stashServices.weather || null
            settings: root.weatherSettings
            text: root.tr
            presented: root.presented && !!root.weatherSettings
        }
        EventTile {
            objectName: "center-card-event"
            box: root.place("event")
            event: root.event
            when: CenterLogic.eventWhen(root.event, root.now)
            text: root.tr
        }
    }
    PentadText {
        id: messageText
        y: grid.height + Metrics.space2
        x: grid.x
        width: grid.width
        visible: !!root.message
        text: root.message
        role: "caption"
        color: Theme.tokens.error
        renderType: Text.NativeRendering
    }
}
