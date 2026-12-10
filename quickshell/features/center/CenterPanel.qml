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
import "../../logic/firewall.mjs" as FirewallLogic
import "../../logic/phone.mjs" as PhoneLogic
import "../../logic/shelf.mjs" as ShelfLogic

// The island's menu, built from the control center's own parts: one card per widget, 8 px apart, sized
// by what it holds (logic/center-panel.mjs cardLayout). It shows what goes on now: the player stands in
// the middle with its song text inside it; under it one card lists what runs now (a recording, a match,
// a download) with a quiet line of batteries and weather; a running focus session and the small widgets
// fill the room left beside the player and then make a row below. The calendar and tasks are in the right panel and
// the Stash in the left one. A widget with nothing to show (no player, nothing to send with, no weather
// city, no focus session running) takes no room.
Item {
    id: root
    // The activity facade: media, artwork, the karaoke switch.
    required property var services
    // The full shell services: Stash, phone, focus, weather, organizer, audio, text.
    required property var stashServices
    property string outputId: "default"
    property bool readOnly: true
    // The widest the sheet may grow, in pixels; outer lists drop first beyond it.
    property real maxWidth: Infinity
    property string message: ""
    // The bar holds a file over the activity side: the drop targets are awake before the pointer arrives.
    property bool dragAwake: false
    signal closeRequested
    readonly property alias musicCard: musicPlayer
    readonly property bool dragHovered: sendCard.dragHovered
    readonly property bool dragOutActive: false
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
    Component.onDestruction: {
        if (phoneService)
            phoneService.release(phoneConsumer);
        if (firewallService)
            firewallService.release(firewallConsumer);
    }

    // With KDE Connect running and no phone in reach, a firewall that keeps KDE Connect out is the
    // likely reason; the firewall is read only then, while the panel is open.
    readonly property var firewallService: stashServices && stashServices.firewall ? stashServices.firewall : null
    readonly property string firewallConsumer: "center-firewall:" + outputId
    readonly property bool firewallWanted: presented && !!firewallService && !!phoneService && phoneService.state.kind === "ready" && !phone
    onFirewallWantedChanged: if (firewallService) {
        if (firewallWanted)
            firewallService.acquire(firewallConsumer);
        else
            firewallService.release(firewallConsumer);
    }
    readonly property bool phoneBlocked: firewallWanted && FirewallLogic.blocks(firewallService.state, "kdeconnect")
    property string firewallRequest: ""
    Connections {
        target: root.firewallService
        function onCommandFinished(requestId, result) {
            if (requestId !== root.firewallRequest)
                return;
            root.firewallRequest = "";
            if (result.ok) {
                // Ask KDE Connect to look for phones again now that they can answer.
                if (root.phoneService)
                    root.phoneService.discover();
            } else if (result.reason !== "denied") {
                root.sendDoneText = root.tr(FirewallLogic.errorText(result.reason));
                root.sendPhase = "done";
                sendDoneShown.restart();
            }
        }
    }
    function allowPhone() {
        if (readOnly || !firewallService || firewallRequest !== "")
            return;
        firewallRequest = firewallService.allow("kdeconnect");
    }

    // How a drop on the send card leaves: Settings → Network → Sending files, or the way that works.
    readonly property string sendMethod: stashServices && stashServices.config && stashServices.config.documents.interface ? stashServices.config.documents.interface.sendFiles || CenterLogic.SEND_DEFAULT : CenterLogic.SEND_DEFAULT
    property bool localSendInstalled: false
    property string localSendExecutable: "localsend"
    readonly property string sendTarget: CenterLogic.sendTarget(sendMethod, PhoneLogic.can(phone, "share"), localSendInstalled, phoneBlocked)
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
    readonly property var weatherSettings: stashServices && stashServices.config ? CenterLogic.weatherSettings(stashServices.config.documents.layout) : null
    readonly property var available: ({
            // With nothing playing the player keeps its place to start music, unless that is switched off.
            music: !!musicPlayer.player || !(stashServices && stashServices.config && stashServices.config.documents.interface && stashServices.config.documents.interface.idlePlayer === false),
            agenda: !!organizer,
            // Focus is a process here: it shows while a session or its break runs, and starts from the
            // right panel.
            focus: !!stashServices.focusSessions && stashServices.focusSessions.phase !== "idle",
            stash: false,
            weather: !!weatherSettings && !!stashServices.weather,
            send: sendTarget !== "",
            "sound-mix": soundMix.groups.length > 0
        })
    // The song text takes the room under the player while it is switched on and there is some.
    // Set from the player's own signals: bound straight to it, the sheet would wait on a player that
    // waits on the sheet for its box.
    property bool lyricsShown: false
    // Set from the agenda's own count, which does not depend on its box.
    property int agendaCount: 0
    readonly property var layout: CenterLogic.cardLayout(CenterLogic.nowSheet(), available, {
        // Nothing playing: no song text either, so the idle player stays short.
        lyricsHeight: 0,
        // The full player with its own card, wave and song text sets its height; idle, the short row.
        playerHeight: musicPlayer.player ? Math.ceil(musicPlayer.implicitHeight) : CenterLogic.PLAYER_HEIGHT,
        listRows: {
            agenda: agendaCount
        },
        // One 44 px level per sound role, 4 px apart, with the sheet's inset above and below.
        underHeight: soundMix.groups.length * (Metrics.controlLarge + Metrics.space1) - Metrics.space1 + 2 * Metrics.space3,
        processRows: nowCard.rowCount,
        statusLine: nowCard.lineShown,
        maxWidth: maxWidth
    })
    readonly property string shownMessage: message
    implicitWidth: layout.width
    implicitHeight: layout.height + (messageText.visible ? Metrics.space2 + messageText.implicitHeight : 0)

    // The activity facade has no text(); the full services carry the shell language.
    function tr(source, args) {
        return stashServices.text(source, args);
    }
    function card(id) {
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

        // One raised card under each widget, as the control center draws its own. The corners are
        // concentric with the panel's: its radius less the padding between them.
        Repeater {
            model: root.layout.cards
            // The same continuous corners as the player's own card and the panel, not round ones.
            delegate: ContinuousSurface {
                required property var modelData
                // The playing player draws its own card in the cover's colour.
                visible: modelData.id !== "music" || !musicPlayer.player
                x: modelData.x
                y: modelData.y
                width: modelData.width
                height: modelData.height
                extent: Metrics.radiusBlock
                fill: Theme.tokens.surfaceRaised
                clipContent: false
            }
        }
        // The full player on its card: cover, title, seek, transport, and the song text inside it.
        Item {
            id: musicBox
            objectName: "center-card-music"
            readonly property var box: root.card("music")
            visible: !!box
            x: box ? box.x : 0
            y: box ? box.y : 0
            width: box ? box.width : 0
            height: box ? box.height : 0
            clip: true
            MusicCard {
                id: musicPlayer
                width: parent.width
                // The full player: its card takes the cover's colour with the live sound wave behind
                // the controls, the source on top, the song text with its search and timing below.
                sheet: false
                // No source row above it: the sources show over the cover on hover.
                coverSources: true
                // The song text keeps one room from track to track (its tools, then 180 px of lines), so
                // the panel does not jump while it loads or between songs of different lengths.
                lyricsSteadyHeight: 220
                services: root.services
                outputId: root.outputId
                karaokeEnabled: root.services.activity ? root.services.activity.karaoke : false
                function syncLyrics() {
                    root.lyricsShown = lyricsOpen && (lyricsMode === "synced" || lyricsMode === "plain");
                }
                onLyricsOpenChanged: syncLyrics()
                onLyricsModeChanged: syncLyrics()
                Component.onCompleted: syncLyrics()
                onKaraokeChanged: enabled => {
                    if (root.services.activity)
                        root.services.activity.karaoke = enabled;
                }
            }
            // Nothing playing: a blank cover where the cover stands, and the ways to start music.
            Item {
                id: idlePlayer
                objectName: "center-music-empty"
                readonly property var prefs: root.stashServices && root.stashServices.config && root.stashServices.config.documents.interface ? root.stashServices.config.documents.interface : ({})
                visible: !musicPlayer.player
                width: parent.width
                height: CenterLogic.PLAYER_HEIGHT
                function run(argv) {
                    Quickshell.execDetached(argv);
                    root.closeRequested();
                }
                Column {
                    // No blank cover: it read as a broken player. The words and the ways to start music,
                    // on the player's own left line.
                    anchors.left: parent.left
                    anchors.leftMargin: Metrics.space4 + Metrics.space1
                    anchors.right: parent.right
                    anchors.rightMargin: Metrics.space4 + Metrics.space1
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space3
                    PentadText {
                        width: parent.width
                        text: root.tr("Nothing playing")
                        role: "title"
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        renderType: Text.NativeRendering
                    }
                    Flow {
                        width: parent.width
                        spacing: Metrics.space1
                        // The app set to open music files, or the Music folder when there is none.
                        PentadButton {
                            objectName: "center-music-open"
                            controlHeight: Metrics.controlSmall
                            restFill: Theme.tokens.surfaceOverlay
                            enabled: !root.readOnly
                            text: root.tr("Music app")
                            onPressed: idlePlayer.run(["sh", "-c", 'app=$(xdg-mime query default audio/mpeg 2>/dev/null); if [ -n "$app" ]; then exec gtk-launch "${app%.desktop}"; fi; exec xdg-open "${XDG_MUSIC_DIR:-$HOME/Music}"'])
                        }
                        // The installed app (native or Flatpak), else the web player.
                        PentadButton {
                            objectName: "center-music-spotify"
                            visible: idlePlayer.prefs.idleSpotify !== false
                            controlHeight: Metrics.controlSmall
                            restFill: Theme.tokens.surfaceOverlay
                            enabled: !root.readOnly
                            text: "Spotify"
                            onPressed: idlePlayer.run(["sh", "-c", 'gtk-launch spotify 2>/dev/null || gtk-launch com.spotify.Client 2>/dev/null || exec xdg-open https://open.spotify.com'])
                        }
                        PentadButton {
                            objectName: "center-music-youtube"
                            visible: idlePlayer.prefs.idleYouTubeMusic !== false
                            controlHeight: Metrics.controlSmall
                            restFill: Theme.tokens.surfaceOverlay
                            enabled: !root.readOnly
                            text: "YouTube Music"
                            onPressed: idlePlayer.run(["xdg-open", "https://music.youtube.com"])
                        }
                    }
                }
            }
        }
        // The game, voice chat and music, one level each: under the player while the song text is off.
        Item {
            id: mixCard
            objectName: "center-card-sound-mix"
            readonly property var box: root.card("sound-mix")
            visible: !!box
            x: box ? box.x : 0
            y: box ? box.y : 0
            width: box ? box.width : 0
            height: box ? box.height : 0
            clip: true
            Accessible.role: Accessible.Grouping
            Accessible.name: root.tr("Sound mix")
            SoundMix {
                id: soundMix
                x: Metrics.space4 + Metrics.space1
                y: Math.max(Metrics.space2, Math.round((mixCard.height - implicitHeight) / 2))
                width: mixCard.width - 2 * x
                services: root.stashServices
                consumerId: "center-sound-mix:" + root.outputId
                presented: root.presented
            }
        }
        // What runs now and the quiet line of batteries and weather, under the player.
        ProcessCard {
            id: nowCard
            box: root.card("now")
            activities: root.services.activity && root.services.activity.processes ? root.services.activity.processes : []
            phone: root.phone
            devices: root.stashServices && root.stashServices.deviceBatteries && root.stashServices.deviceBatteries.state && root.stashServices.deviceBatteries.state.kind === "ready" ? root.stashServices.deviceBatteries.state.value.devices || [] : []
            weather: root.stashServices ? root.stashServices.weather || null : null
            weatherSettings: root.weatherSettings
            presented: root.presented
            text: root.tr
            plural: function (count, one, other) {
                return typeof root.stashServices.plural === "function" ? root.stashServices.plural(count, one, other) : (count === 1 ? one : other).replace("{count}", count);
            }
        }
        AgendaList {
            objectName: "center-card-agenda"
            box: root.card("agenda")
            organizer: root.organizer
            text: root.tr
            plural: function (count, one, other) {
                return typeof root.stashServices.plural === "function" ? root.stashServices.plural(count, one, other) : (count === 1 ? one : other).replace("{count}", count);
            }
            now: root.now
            readOnly: root.readOnly
            onCountChanged: root.agendaCount = count
            Component.onCompleted: root.agendaCount = count
        }
        FocusTile {
            objectName: "center-card-focus"
            box: root.card("focus")
            sessions: root.stashServices.focusSessions || null
            text: root.tr
            enabled: !root.readOnly
        }
        WeatherTile {
            objectName: "center-card-weather"
            box: root.card("weather")
            weather: root.stashServices.weather || null
            settings: root.weatherSettings
            text: root.tr
            presented: root.presented && !!root.weatherSettings
        }
        SendTile {
            id: sendCard
            objectName: "center-card-send"
            box: root.card("send")
            target: root.sendTarget || "phone"
            phone: root.phone
            text: root.tr
            readOnly: root.readOnly
            dragAwake: root.dragAwake
            phase: root.sendPhase
            doneText: root.sendDoneText
            allowing: root.firewallRequest !== ""
            onAction: name => root.phoneAction(name)
            onAllowRequested: root.allowPhone()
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
    }
    PentadText {
        id: messageText
        y: grid.height + Metrics.space2
        x: grid.x
        width: grid.width
        visible: !!root.shownMessage
        text: root.shownMessage
        role: "caption"
        color: Theme.tokens.error
        renderType: Text.NativeRendering
    }
}
