pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.components
import qs.features.media
import qs.features.system
import qs.theme
import "../../logic/center-panel.mjs" as CenterLogic

// The island's menu, built from the control center's own parts: one card per widget, 8 px apart, sized
// by what it holds (logic/center-panel.mjs cardLayout). It shows what is happening now: the player
// stands in the middle with its song text inside it, small widgets fill the room left beside the player
// and then make a row below. Things you keep are not here: the Stash lives at the top of the left
// drawer, the calendar, tasks and focus in the right panel's organizer,
// and the phone with the other devices there too; sending files is a destination in the left drawer.
// A widget with nothing to show (no player, no weather city) takes no room.
Item {
    id: root
    // The activity facade: media, artwork, the karaoke switch.
    required property var services
    // The full shell services: weather, audio, text.
    required property var stashServices
    property string outputId: "default"
    property bool readOnly: true
    // The widest the sheet may grow, in pixels; outer lists drop first beyond it.
    property real maxWidth: Infinity
    property string message: ""
    signal closeRequested
    readonly property alias musicCard: musicPlayer
    readonly property bool presented: visible && !readOnly

    readonly property var weatherSettings: stashServices && stashServices.config ? CenterLogic.weatherSettings(stashServices.config.documents.layout) : null
    readonly property var available: ({
            // With nothing playing the player keeps its place to start music, unless that is switched off.
            music: !!musicPlayer.player || !(stashServices && stashServices.config && stashServices.config.documents.interface && stashServices.config.documents.interface.idlePlayer === false),
            weather: !!weatherSettings && !!stashServices.weather,
            // Sending is a destination in the left drawer, and the phone a device in the right panel.
            send: false,
            "sound-mix": soundMix.groups.length > 0,
            // The Stash moved to the left drawer (2026-12-10).
            stash: false
        })
    // The song text takes the room under the player while it is switched on and there is some.
    // Set from the player's own signals: bound straight to it, the sheet would wait on a player that
    // waits on the sheet for its box.
    property bool lyricsShown: false
    readonly property var layout: CenterLogic.cardLayout(CenterLogic.defaultSheet(), available, {
        sourcesHeight: musicPlayer.sourcesHeight,
        lyricsHeight: lyricsShown ? CenterLogic.LYRICS_HEIGHT : 0,
        // One 44 px level per sound role, 4 px apart, with the sheet's inset above and below.
        underHeight: soundMix.groups.length * (Metrics.controlLarge + Metrics.space1) - Metrics.space1 + 2 * Metrics.space3,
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

    onVisibleChanged: if (!visible)
        message = ""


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
            delegate: Rectangle {
                required property var modelData
                x: modelData.x
                y: modelData.y
                width: modelData.width
                height: modelData.height
                radius: Metrics.radiusBlock
                color: Theme.tokens.surfaceRaised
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
                sheet: true
                lyricsRoom: Math.max(0, musicBox.height - CenterLogic.PLAYER_HEIGHT - sourcesHeight - Metrics.space5)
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
        WeatherTile {
            objectName: "center-card-weather"
            box: root.card("weather")
            weather: root.stashServices.weather || null
            settings: root.weatherSettings
            text: root.tr
            presented: root.presented && !!root.weatherSettings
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
