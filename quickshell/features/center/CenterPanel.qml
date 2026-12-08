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

// The island's menu: one sheet with no cards, divided by hairlines (logic/center-panel.mjs). The player
// lies in the middle with the song text or the sound mix under it, the agenda stands beside it, a band
// of small widgets runs below (focus, weather, sending files) and the Stash is the shelf at the bottom.
// A widget with nothing to show (no player, nothing to send with, no weather city, no organizer) takes
// no room, so the sheet narrows by whole regions and stays centred under the island.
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
    readonly property var weatherSettings: stashServices && stashServices.config ? CenterLogic.weatherSettings(stashServices.config.documents.layout) : null
    readonly property var available: ({
            // With nothing playing the player keeps its place to start music, unless that is switched off.
            music: !!musicPlayer.player || !(stashServices && stashServices.config && stashServices.config.documents.interface && stashServices.config.documents.interface.idlePlayer === false),
            agenda: !!organizer,
            focus: !!stashServices.focusSessions,
            weather: !!weatherSettings && !!stashServices.weather,
            send: sendTarget !== "",
            "sound-mix": soundMix.groups.length > 0
        })
    // The song text takes the room under the player while it is switched on and there is some.
    // Set from the player's own signals: bound straight to it, the sheet would wait on a player that
    // waits on the sheet for its box.
    property bool lyricsShown: false
    // Set from the agenda's own count for the same reason: its rows depend on the box the sheet gives it.
    property bool agendaEmpty: false
    readonly property var layout: CenterLogic.sheetLayout(CenterLogic.defaultSheet(), available, {
        lyrics: lyricsShown,
        listsEmpty: agendaEmpty,
        // One 44 px level per sound role, 4 px apart, with the sheet's inset above and below.
        underHeight: soundMix.groups.length * (Metrics.controlLarge + Metrics.space1) - Metrics.space1 + 2 * Metrics.space3,
        maxWidth: maxWidth
    })
    readonly property string shownMessage: message || quick.message
    implicitWidth: layout.width
    implicitHeight: layout.height + (messageText.visible ? Metrics.space2 + messageText.implicitHeight : 0)

    // The activity facade has no text(); the full services carry the shell language.
    function tr(source, args) {
        return stashServices.text(source, args);
    }
    function cell(id) {
        const cells = layout.band.cells;
        for (let i = 0; i < cells.length; i++)
            if (cells[i].id === id)
                return Object.assign({
                    y: layout.band.y,
                    height: layout.band.height
                }, cells[i]);
        return null;
    }
    function region(id) {
        const regions = layout.regions;
        for (let i = 0; i < regions.length; i++)
            if (regions[i].id === id)
                return regions[i];
        return null;
    }
    // Small widgets that did not get a cell of their own share one as lines.
    readonly property var folded: {
        const cells = layout.band.cells;
        for (let i = 0; i < cells.length; i++)
            if (cells[i].id === "")
                return Object.assign({
                    y: layout.band.y,
                    height: layout.band.height
                }, cells[i]);
        return null;
    }
    function foldedIndex(id) {
        return folded ? folded.lines.indexOf(id) : -1;
    }
    // A folded widget keeps its place among the lines: a third of the cell each.
    function boxOf(id) {
        const own = cell(id);
        if (own)
            return own;
        const index = foldedIndex(id);
        if (index < 0)
            return null;
        const height = Math.floor(folded.height / CenterLogic.LINES_PER_CELL);
        return {
            x: folded.x,
            y: folded.y + index * height,
            width: folded.width,
            height: height
        };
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

        // The hairlines run out to the panel's edge through the host's padding.
        Repeater {
            model: root.layout.dividers
            delegate: Rectangle {
                required property var modelData
                readonly property bool flat: modelData.height === 1
                readonly property bool outer: flat && modelData.width === root.layout.width
                x: modelData.x - (outer ? Metrics.activityPadding : 0)
                y: modelData.y - (!flat && modelData.y === 0 ? Metrics.activityPadding : 0)
                width: modelData.width + (outer ? 2 * Metrics.activityPadding : 0)
                height: modelData.height + (!flat && modelData.y === 0 ? Metrics.activityPadding : 0) + (!flat && modelData.y + modelData.height === root.layout.height ? Metrics.activityPadding : 0)
                color: Theme.tokens.text
                opacity: 0.07
            }
        }
        // The full player, flat on the sheet: cover, seek, transport, and the song text under it.
        Item {
            id: musicBox
            objectName: "center-card-music"
            readonly property var box: root.region("music")
            visible: !!box
            x: box ? box.x : 0
            width: box ? box.width : 0
            height: box ? box.height + (root.layout.under.kind === "lyrics" ? root.layout.under.height : 0) : 0
            clip: true
            MusicCard {
                id: musicPlayer
                width: parent.width
                sheet: true
                lyricsRoom: CenterLogic.UNDER_HEIGHT - Metrics.space5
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
                ContinuousSurface {
                    id: emptyCover
                    x: Metrics.space4 + Metrics.space1
                    y: 18
                    width: 104
                    height: width
                    extent: Math.max(0, Metrics.radiusBlock - 12)
                    fill: Theme.tokens.surfaceRaised
                    PentadIcon {
                        anchors.centerIn: parent
                        pixelSize: Metrics.controlMedium
                        source: Qt.resolvedUrl("../../assets/icons/material/media/music-note-symbolic.svg")
                        color: Theme.tokens.textMuted
                    }
                }
                Column {
                    anchors.left: emptyCover.right
                    anchors.leftMargin: Metrics.space4
                    anchors.right: parent.right
                    anchors.rightMargin: Metrics.space4 + Metrics.space1
                    anchors.verticalCenter: emptyCover.verticalCenter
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
                            enabled: !root.readOnly
                            iconSource: Qt.resolvedUrl("../../assets/icons/material/media/music-note-symbolic.svg")
                            text: root.tr("Music app")
                            onPressed: idlePlayer.run(["sh", "-c", 'app=$(xdg-mime query default audio/mpeg 2>/dev/null); if [ -n "$app" ]; then exec gtk-launch "${app%.desktop}"; fi; exec xdg-open "${XDG_MUSIC_DIR:-$HOME/Music}"'])
                        }
                        // The installed app (native or Flatpak), else the web player.
                        PentadButton {
                            objectName: "center-music-spotify"
                            visible: idlePlayer.prefs.idleSpotify !== false
                            controlHeight: Metrics.controlSmall
                            enabled: !root.readOnly
                            iconSource: Qt.resolvedUrl("../../assets/icons/material/stash/open-in-new-symbolic.svg")
                            text: "Spotify"
                            onPressed: idlePlayer.run(["sh", "-c", 'gtk-launch spotify 2>/dev/null || gtk-launch com.spotify.Client 2>/dev/null || exec xdg-open https://open.spotify.com'])
                        }
                        PentadButton {
                            objectName: "center-music-youtube"
                            visible: idlePlayer.prefs.idleYouTubeMusic !== false
                            controlHeight: Metrics.controlSmall
                            enabled: !root.readOnly
                            iconSource: Qt.resolvedUrl("../../assets/icons/material/stash/open-in-new-symbolic.svg")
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
            readonly property var box: root.layout.under.kind === "cells" ? root.layout.under.cells[0] : null
            visible: !!box
            x: box ? box.x : 0
            y: root.layout.under.y
            width: box ? box.width : 0
            height: root.layout.under.height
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
        AgendaList {
            objectName: "center-card-agenda"
            box: root.region("agenda")
            organizer: root.organizer
            text: root.tr
            plural: function (count, one, other) {
                return typeof root.stashServices.plural === "function" ? root.stashServices.plural(count, one, other) : (count === 1 ? one : other).replace("{count}", count);
            }
            now: root.now
            readOnly: root.readOnly
            onCountChanged: root.agendaEmpty = count === 0
            Component.onCompleted: root.agendaEmpty = count === 0
        }
        FocusTile {
            objectName: "center-card-focus"
            box: root.boxOf("focus")
            sessions: root.stashServices.focusSessions || null
            text: root.tr
            enabled: !root.readOnly
        }
        WeatherTile {
            objectName: "center-card-weather"
            box: root.boxOf("weather")
            weather: root.stashServices.weather || null
            settings: root.weatherSettings
            text: root.tr
            presented: root.presented && !!root.weatherSettings
        }
        SendTile {
            id: sendCard
            objectName: "center-card-send"
            box: root.boxOf("send")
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
        // The Stash, a shelf along the bottom: drop something in, grab something recent out.
        Item {
            id: stashCard
            objectName: "center-card-stash"
            visible: root.layout.shelf.height > 0
            y: root.layout.shelf.y
            width: root.layout.shelf.width
            height: root.layout.shelf.height
            StashQuick {
                id: quick
                objectName: "stash-quick"
                x: Metrics.space4 + Metrics.space1
                y: Metrics.space3
                width: parent.width - 2 * x
                height: implicitHeight
                strip: true
                services: root.stashServices
                readOnly: root.readOnly
                dragAwake: root.dragAwake || root.dragHovered
                onCloseRequested: root.closeRequested()
            }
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
