pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.features.shelf
import qs.features.system
import qs.theme
import "../../logic/center-panel.mjs" as CenterLogic
import "../../logic/drag-drop.mjs" as DropLogic
import "../../logic/phone.mjs" as PhoneLogic
import "../../logic/shelf.mjs" as ShelfLogic

// The island's menu: one panel of cards on a grid of square cells (logic/center-panel.mjs). The Stash
// hangs in the middle under the island; music, focus, the phone and the sound mix stand on the left,
// the calendar, the weather and the next event on the right. A card with nothing to show (no player,
// no paired phone, no weather city, no event) takes no cells, so the panel narrows by whole bands and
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
    readonly property alias musicCard: musicTile
    readonly property bool dragHovered: quick.dragHovered || phoneCard.dragHovered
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

    readonly property var organizer: stashServices ? stashServices.organizer || null : null
    readonly property date now: stashServices && stashServices.clock ? stashServices.clock.date : new Date()
    readonly property var event: organizer ? CenterLogic.nextEvent(organizer.events, now) : null
    readonly property var weatherSettings: stashServices && stashServices.config ? CenterLogic.weatherSettings(stashServices.config.documents.layout) : null
    readonly property var available: ({
            music: !!musicTile.player,
            focus: !!stashServices.focusSessions,
            phone: !!phone,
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

    // idle, working, done: the phone card shows it after a drop.
    property string phonePhase: "idle"
    function sendToPhone(uris) {
        if (readOnly || !phone || !PhoneLogic.can(phone, "share") || phonePhase === "working")
            return false;
        const checked = PhoneLogic.shareableUris(uris);
        if (!checked.ok) {
            message = tr("Only files and links can go to the phone.");
            return false;
        }
        message = "";
        phonePhase = "working";
        const name = phone.name;
        phoneService.share(phone.id, checked.uris, function (result) {
            root.phonePhase = result && result.ok ? "done" : "idle";
            if (result && result.ok)
                phoneDoneShown.restart();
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
    function receivePhoneDrop(drop) {
        const offer = DropLogic.readOffer(drop, true);
        const parsed = offer.ok ? ShelfLogic.parseUriList(offer.value) : {
            ok: false
        };
        if (parsed.ok && sendToPhone(parsed.uris))
            drop.accept(Qt.CopyAction);
        else
            drop.accepted = false;
    }
    Timer {
        id: phoneDoneShown
        interval: 2600
        onTriggered: root.phonePhase = "idle"
    }
    onVisibleChanged: if (!visible)
        message = ""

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
        MusicTile {
            id: musicTile
            objectName: "center-card-music"
            box: root.place("music")
            services: root.services
            text: root.tr
            outputId: root.outputId
            presented: root.visible
        }
        FocusTile {
            objectName: "center-card-focus"
            box: root.place("focus")
            sessions: root.stashServices.focusSessions || null
            text: root.tr
            enabled: !root.readOnly
        }
        PhoneTile {
            id: phoneCard
            objectName: "center-card-phone"
            box: root.place("phone")
            phone: root.phone
            text: root.tr
            readOnly: root.readOnly
            dragAwake: root.dragAwake
            phase: root.phonePhase
            onAction: name => root.phoneAction(name)
            onFilesDropped: drop => root.receivePhoneDrop(drop)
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
