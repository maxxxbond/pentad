pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import qs.components
import "../../logic/artwork.mjs" as Artwork
import "../../logic/lyrics.mjs" as LyricsLogic
import "../../logic/media.mjs" as MediaLogic
import "../../logic/playback-clock.mjs" as PlaybackClock
import "../../theme"

Column {
    id: root
    required property var services
    property string outputId: "default"
    property string mediaConsumerId: "media-card-" + (outputId || "default")
    property string artworkConsumerId: mediaConsumerId + "-artwork"
    property string activeArtworkConsumerId: ""
    property string acquiredMediaConsumerId: ""
    property bool mediaConsumerAcquired: false
    property bool mediaLifecycleReady: false
    property bool karaokeEnabled: false
    // On the island's sheet the player lies flat: no surface of its own, no source row above it, and
    // the song text is the lines only, in the room `lyricsRoom` leaves under the player.
    property bool sheet: false
    // The sources show over the cover on hover or keyboard focus (name, dots, side arrows; a press on a
    // side, the wheel or the arrow keys switch) instead of a row above the player. Always so on the sheet.
    property bool coverSources: sheet
    property real lyricsRoom: 180
    // A fixed height for the song text and its tools (0: as tall as the lines); see LyricsView.steadyHeight.
    property real lyricsSteadyHeight: 0
    // The cover's corner, read against the card's: a continuous corner looks tighter than a round one of
    // the same size, so the card's corner less the 12 px inset (8) read as a nearly square cover. 12 reads
    // as the same curve as the card's corner, 12 px further in.
    readonly property real coverRadius: Metrics.radiusBlock - Metrics.space2
    // The card's own fill. Inside the centre notch the notch is the card, so it draws none and the live
    // sound wave lies straight on the notch's colour, fading out before the song text.
    property color cardFill: sheet ? "transparent" : Theme.tokens.surface
    readonly property bool onNotch: !sheet && cardFill.a === 0
    signal karaokeChanged(bool enabled)
    property var mediaState: services.media.state
    property var mediaValue: mediaState && mediaState.kind === "ready" ? mediaState.value : ({ players: [], current: null, selectedId: "" })
    property var players: mediaValue.players || []
    property var player: mediaValue.current
    property bool lyricsOpen: true
    property string lyricsMode: LyricsLogic.lyricsPresentation(services.lyrics.state)
    property var lyricsState: services.lyrics.state
    property string lyricsTooltip: {
        if (lyricsMode === "loading") return "Loading lyrics…";
        if (lyricsMode === "instrumental") return "Instrumental track";
        if (lyricsState.kind === "error") {
            if (lyricsState.reason === "start-failed") return "Lyrics request could not start.";
            if (lyricsState.reason === "timeout") return "Lyrics request timed out. Reopen to retry.";
            if (lyricsState.reason === "invalid-response") return "Lyrics response was invalid. Reopen to retry.";
            if (lyricsState.exitCode === 6) return "Lyrics DNS lookup failed (curl 6).";
            if (lyricsState.exitCode === 7) return "Lyrics connection failed (curl 7).";
            if (lyricsState.exitCode === 28) return "Lyrics request timed out (curl 28).";
            if (lyricsState.exitCode === 60) return "Lyrics TLS certificate check failed (curl 60).";
            if (lyricsState.httpStatus >= 400) return "Lyrics service returned HTTP " + lyricsState.httpStatus + ".";
            return "Lyrics request failed. Reopen to retry.";
        }
        if (lyricsState.kind === "unavailable") {
            if (lyricsState.reason === "rate-limited") return "Lyrics provider rate limited requests. Try later.";
            if (lyricsState.reason === "preview") return "Lyrics lookup is disabled in preview.";
            if (lyricsState.reason === "safe-mode") return "Lyrics lookup is disabled in safe mode.";
            if (lyricsState.reason === "not-loaded") return "Open lyrics to look up this track.";
            if (lyricsState.reason === "no-track") return "Track title or artist is unavailable.";
        }
        if (lyricsMode === "missing") return "No matching lyrics found.";
        return "Song lyrics";
    }
    readonly property var playbackClock: PlaybackClock.createPlaybackClock()
    property real positionMicros: 0
    function tickPosition() { positionMicros = playbackClock.at(Date.now()); }
    function seekTo(playerId, trackId, micros, revision) {
        playbackClock.seek(micros, Date.now());
        tickPosition();
        services.media.seek(playerId, trackId, micros, revision);
    }
    property var art: player ? Artwork.resolveArtwork(player.artUrl, player.url, player.name) : ({ urls: [], mark: "" })
    property string artworkTrackKey: player ? JSON.stringify([player.id || "", player.trackId || "",
        player.trackRevision || "", player.title || "", player.artist || ""]) : ""
    property var artState: services.artwork.stateFor(artworkConsumerId)
    property color artAccent: {
        const tone = String(cover.source) ? Artwork.coverAccent(artColors.colors) : null;
        // The cover's colour tints the card and draws its glyphs and lyrics, so on the light theme it
        // is deepened until it reads there.
        return Theme.readable(tone ? Qt.hsla(tone.hue, tone.saturation, tone.lightness, 1) : "#adad9e");
    }
    // In the notch the song text follows the player closely: no card edge stands between them.
    spacing: sheet ? Metrics.space2 + 2 : onNotch ? Metrics.space1 : Metrics.space3
    width: 420
    visible: !!player

    function syncMediaConsumer() {
        if (!mediaLifecycleReady) return;
        if (mediaConsumerAcquired && acquiredMediaConsumerId !== mediaConsumerId) {
            services.media.release(acquiredMediaConsumerId);
            acquiredMediaConsumerId = "";
            mediaConsumerAcquired = false;
        }
        if (visible && mediaConsumerId && !mediaConsumerAcquired) {
            services.media.acquire(mediaConsumerId);
            acquiredMediaConsumerId = mediaConsumerId;
            mediaConsumerAcquired = true;
        } else if (!visible && mediaConsumerAcquired) {
            services.media.release(acquiredMediaConsumerId);
            acquiredMediaConsumerId = "";
            mediaConsumerAcquired = false;
        }
    }
    function syncArtwork() {
        if (!mediaLifecycleReady) return;
        if (!visible || !player) {
            if (activeArtworkConsumerId) services.artwork.release(activeArtworkConsumerId);
            activeArtworkConsumerId = "";
            return;
        }
        if (activeArtworkConsumerId && activeArtworkConsumerId !== artworkConsumerId)
            services.artwork.release(activeArtworkConsumerId);
        activeArtworkConsumerId = artworkConsumerId;
        services.artwork.request(activeArtworkConsumerId, art.urls, artworkTrackKey);
    }
    onVisibleChanged: { syncMediaConsumer(); syncArtwork(); }
    onOutputIdChanged: syncMediaConsumer()
    onArtworkConsumerIdChanged: syncArtwork()
    onArtworkTrackKeyChanged: syncArtwork()
    Component.onCompleted: { playbackClock.sync(player, Date.now()); tickPosition(); mediaLifecycleReady = true; syncMediaConsumer(); syncArtwork(); }
    Component.onDestruction: {
        if (mediaConsumerAcquired) services.media.release(acquiredMediaConsumerId);
        if (activeArtworkConsumerId) services.artwork.release(activeArtworkConsumerId);
    }

    // The position is drawn every frame from the playback clock; with reduced motion
    // it only steps once a second.
    FrameAnimation {
        running: root.visible && !!root.player && root.player.playback === "playing" && !Theme.tokens.reducedMotion
        onTriggered: root.tickPosition()
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.visible && !!root.player && root.player.playback === "playing" && Theme.tokens.reducedMotion
        onTriggered: root.tickPosition()
    }
    onPlayerChanged: { playbackClock.sync(player, Date.now()); tickPosition(); }
    onArtChanged: syncArtwork()

    MediaSourceSelector {
        width: parent.width
        visible: !root.sheet && !root.coverSources
        services: root.services
        players: root.players
        currentId: root.player ? String(root.player.id) : String(root.mediaValue.selectedId || "")
        currentName: root.player ? Artwork.formatPlayerName(root.player.name) : ""
        onCycleRequested: function(offset) { root.cyclePlayer(offset); }
    }
    ContinuousSurface {
        objectName: 'music-player-surface'
        width: parent.width
        height: root.sheet ? 138 : 143
        extent: Metrics.radiusBlock
        fill: root.cardFill
        clipContent: true
        AudioWave {
            anchors.fill: parent
            visible: !root.sheet
            backdrop: !root.onNotch
            services: root.services
            consumerId: root.mediaConsumerId + "-visualizer"
            playing: root.player && root.player.playback === "playing"
            accent: root.artAccent
            artworkSource: root.artState.kind === "ready" ? root.artState.source : ""
        }
        Row {
            anchors.fill: parent
            anchors.margins: Metrics.space3
            // On the sheet the cover stands 18 px under the top line and 16 px above the next one.
            anchors.topMargin: root.sheet ? 18 : Metrics.space3
            anchors.bottomMargin: root.sheet ? Metrics.space4 : Metrics.space3
            anchors.leftMargin: root.sheet ? Metrics.space4 + Metrics.space1 : Metrics.space3
            anchors.rightMargin: root.sheet ? Metrics.space4 + Metrics.space1 : Metrics.space3
            spacing: root.sheet ? Metrics.space4 : Metrics.space3
            Item {
                id: coverBox
                objectName: 'music-player-cover'
                width: root.sheet ? 104 : 112; height: width
                anchors.verticalCenter: parent.verticalCenter
                ContinuousSurface { id: coverMask; anchors.fill: parent; extent: root.coverRadius; fill: "white"; visible: false }
                ShaderEffectSource { id: coverMaskTexture; anchors.fill: parent; sourceItem: coverMask; hideSource: true; live: true; visible: false }
                Item {
                    id: coverSource
                    anchors.fill: parent
                    layer.enabled: true
                    visible: false
                    Image {
                        id: cover
                        anchors.fill: parent
                        source: root.artState.kind === "ready" ? root.artState.source : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        sourceSize.width: 512
                        sourceSize.height: 512
                        onStatusChanged: if (status === Image.Error && String(source) === String(root.artState.source))
                            root.services.artwork.reject(root.artworkConsumerId, source)
                    }
                    ColorQuantizer {
                        id: artColors
                        // ColorQuantizer reads local files only; remote artwork keeps the fallback accent.
                        source: /^(file:|qrc:|\/)/.test(String(cover.source)) ? cover.source : ''
                        depth: 3
                        rescaleSize: 64
                    }
                }
                ContinuousSurface {
                    anchors.fill: parent
                    extent: root.coverRadius
                    fill: Theme.tokens.layerWell
                    z: 2
                    visible: cover.status !== Image.Ready
                    PentadIcon {
                        objectName: 'music-cover-fallback'
                        anchors.centerIn: parent
                        source: Qt.resolvedUrl('../../assets/icons/material/media/'
                            + (root.art.mark === 'youtube' ? 'play-arrow' : root.art.mark === 'instagram' ? 'photo-camera' : 'music-note')
                            + '-symbolic.svg')
                        color: root.artAccent
                        pixelSize: 40
                    }
                }
                MultiEffect {
                    anchors.fill: coverSource
                    source: coverSource
                    maskEnabled: true
                    maskSource: coverMaskTexture
                    visible: cover.status === Image.Ready
                }
                // With coverSources the sources have no row of their own: they show over the cover, and only
                // while the pointer or the keyboard is on it. A press on a side or the wheel switches.
                ContinuousSurface {
                    id: sourceVeil
                    objectName: 'music-cover-sources'
                    readonly property bool switchable: root.coverSources && root.players.length > 1
                    readonly property bool shown: switchable && (coverHover.hovered || coverKeys.activeFocus)
                    anchors.fill: parent
                    extent: root.coverRadius
                    fill: Theme.tokens.surface
                    z: 3
                    visible: opacity > 0
                    opacity: shown ? 0.88 : 0
                    Behavior on opacity {
                        enabled: !Theme.tokens.reducedMotion
                        NumberAnimation { duration: Motion.stateDuration }
                    }
                    PentadIcon {
                        anchors.left: parent.left
                        anchors.leftMargin: Metrics.space1
                        anchors.verticalCenter: parent.verticalCenter
                        source: Qt.resolvedUrl('../../assets/icons/material/media/arrow-back-symbolic.svg')
                        pixelSize: Metrics.panelIcon
                        color: Theme.tokens.textMuted
                    }
                    PentadIcon {
                        anchors.right: parent.right
                        anchors.rightMargin: Metrics.space1
                        anchors.verticalCenter: parent.verticalCenter
                        source: Qt.resolvedUrl('../../assets/icons/material/media/arrow-forward-symbolic.svg')
                        pixelSize: Metrics.panelIcon
                        color: Theme.tokens.textMuted
                    }
                    Column {
                        anchors.centerIn: parent
                        width: parent.width - 2 * (Metrics.panelIcon + Metrics.space2)
                        spacing: Metrics.space2
                        PentadText {
                            width: parent.width
                            text: root.player ? Artwork.formatPlayerName(root.player.name) : ""
                            font.weight: Font.Medium
                            renderType: Text.NativeRendering
                            horizontalAlignment: Text.AlignHCenter
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        // One dot for every source, the one on the card lit; a source that plays
                        // behind it keeps its dot in the playing colour.
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: Metrics.space1
                            Repeater {
                                model: sourceVeil.switchable ? root.players : []
                                Rectangle {
                                    required property var modelData
                                    readonly property bool current: !!root.player && modelData.id === root.player.id
                                    width: Metrics.radiusSmall
                                    height: width
                                    radius: width / 2
                                    color: current ? root.artAccent : modelData.playback === "playing" ? Theme.tokens.success : Theme.tokens.text
                                    opacity: current || modelData.playback === "playing" ? 1 : Metrics.trackRest
                                }
                            }
                        }
                    }
                }
                HoverHandler {
                    id: coverHover
                    enabled: sourceVeil.switchable
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    enabled: sourceVeil.switchable
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onTapped: function (point) {
                        root.cyclePlayer(point.position.x < parent.width / 2 ? -1 : 1);
                    }
                }
                WheelHandler {
                    enabled: sourceVeil.switchable
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: function (event) {
                        root.cyclePlayer(event.angleDelta.y + event.angleDelta.x < 0 ? 1 : -1);
                    }
                }
                Item {
                    id: coverKeys
                    anchors.fill: parent
                    activeFocusOnTab: sourceVeil.switchable
                    Accessible.role: Accessible.Button
                    Accessible.name: root.player ? "Audio source: " + Artwork.formatPlayerName(root.player.name) : "Audio source"
                    Accessible.ignored: !sourceVeil.switchable
                    Accessible.onPressAction: root.cyclePlayer(1)
                    Keys.onLeftPressed: root.cyclePlayer(-1)
                    Keys.onRightPressed: root.cyclePlayer(1)
                    Keys.onReturnPressed: root.cyclePlayer(1)
                    Keys.onSpacePressed: root.cyclePlayer(1)
                    ContinuousSurface {
                        anchors.fill: parent
                        extent: root.coverRadius
                        fill: "transparent"
                        edge: Theme.tokens.accent
                        edgeWidth: Metrics.focusRing
                        visible: coverKeys.activeFocus
                        z: 4
                    }
                }
            }
            // The sheet's own arrangement: the title on up to two lines with the artist under it, the
            // play button at the top right, the time with the two toggles on one quiet line and the
            // seek wave along the bottom of the cover.
            Item {
                objectName: 'music-player-sheet-controls'
                visible: root.sheet
                width: parent.width - coverBox.width - parent.spacing
                height: coverBox.height
                anchors.verticalCenter: parent.verticalCenter
                Column {
                    width: parent.width - sheetPlay.width - Metrics.space3
                    PentadText {
                        id: sheetTitle
                        objectName: 'music-player-title-lines'
                        width: parent.width
                        text: root.player ? root.player.title || "Untitled" : ""
                        role: "section"
                        font.weight: Font.Medium
                        renderType: Text.NativeRendering
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    PentadText {
                        width: parent.width
                        text: root.player ? (root.player.artist || "Unknown artist") + (root.player.album ? " · " + root.player.album : "") : ""
                        // Under a title of two lines the artist steps down a size to leave the time its line.
                        role: sheetTitle.lineCount > 1 ? "caption" : "body"
                        color: Theme.tokens.textMuted
                        renderType: Text.NativeRendering
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                }
                MediaButton {
                    id: sheetPlay
                    anchors.right: parent.right
                    text: root.player && root.player.playback === "playing" ? "Pause" : "Play"
                    glyph: root.player && root.player.playback === "playing" ? "pause" : "play_arrow"
                    prominent: true
                    diameter: Metrics.controlLarge
                    glyphPixelSize: 24
                    cornerRadius: pausedProminent ? 12 : diameter / 2
                    pausedProminent: !root.player || root.player.playback !== "playing"
                    accent: root.artAccent
                    enabled: !!root.player && !!root.player.canPlayPause
                    onClicked: root.services.media.command(root.player.id, "play-pause")
                }
                Item {
                    id: sheetTimeLine
                    anchors.bottom: sheetSeek.top
                    width: parent.width
                    height: Metrics.space4
                    PentadText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.formatTime(root.positionMicros, true) + " / " + root.formatTime(root.player ? root.player.lengthMicros || 0 : 0, true)
                        role: "caption"
                        color: Theme.tokens.textMuted
                        font.features: ({ tnum: 1 })
                        renderType: Text.NativeRendering
                        wrapMode: Text.NoWrap
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Metrics.space1
                        MediaButton {
                            text: "Song lyrics"
                            glyph: "lyrics"
                            selected: root.lyricsOpen
                            accent: root.lyricsMode === "synced" || root.lyricsMode === "plain" ? root.artAccent : Theme.tokens.textMuted
                            diameter: 24
                            glyphPixelSize: 15
                            Accessible.name: root.lyricsTooltip === "Song lyrics" ? "Song lyrics" : "Song lyrics. " + root.lyricsTooltip
                            onPressed: root.lyricsOpen = !root.lyricsOpen
                        }
                        MediaButton {
                            text: "Karaoke in Dynamic Island"
                            glyph: "mic_external_on"
                            selected: root.karaokeEnabled
                            accent: root.artAccent
                            diameter: 24
                            glyphPixelSize: 15
                            onPressed: root.karaokeChanged(!root.karaokeEnabled)
                        }
                    }
                }
                Row {
                    id: sheetSeek
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 32
                    spacing: Metrics.space2
                    MediaButton {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Previous track"
                        glyph: "skip_previous"
                        accent: root.artAccent
                        diameter: 24
                        glyphPixelSize: 22
                        enabled: !!root.player && !!root.player.canPrevious
                        onClicked: root.services.media.command(root.player.id, "previous")
                    }
                    WaveSeek {
                        objectName: "music-sheet-seek"
                        width: parent.width - 48 - 2 * parent.spacing
                        height: 24
                        anchors.verticalCenter: parent.verticalCenter
                        player: root.player
                        services: root.services
                        positionMicros: root.positionMicros
                        accent: root.artAccent
                        onSeekRequested: (playerId, trackId, micros, revision) => root.seekTo(playerId, trackId, micros, revision)
                    }
                    MediaButton {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Next track"
                        glyph: "skip_next"
                        accent: root.artAccent
                        diameter: 24
                        glyphPixelSize: 22
                        enabled: !!root.player && !!root.player.canNext
                        onClicked: root.services.media.command(root.player.id, "next")
                    }
                }
            }
            Column {
                objectName: 'music-player-controls'
                visible: !root.sheet
                width: parent.width - 124
                height: implicitHeight
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space1
                Column {
                    width: parent.width
                    Row {
                        width: parent.width
                        height: 26
                        spacing: Metrics.space2
                        PentadMarquee {
                            objectName: 'music-player-title'
                            width: parent.width - 52 - 2 * parent.spacing
                            height: parent.height
                            text: root.player ? root.player.title || "Untitled" : ""
                            xAlign: 0
                            fontSize: Metrics.textSection
                            fontWeight: Font.DemiBold
                            color: Theme.tokens.textStrong
                        }
                        MediaButton {
                            text: "Song lyrics"
                            glyph: "lyrics"
                            selected: root.lyricsOpen
                            accent: root.lyricsMode === "synced" || root.lyricsMode === "plain"
                                ? root.artAccent : Theme.tokens.textMuted
                            diameter: 26
                            cornerRadius: diameter / 2
                            glyphPixelSize: 15
                            Accessible.name: root.lyricsTooltip === "Song lyrics"
                                ? "Song lyrics" : "Song lyrics. " + root.lyricsTooltip
                            onPressed: root.lyricsOpen = !root.lyricsOpen
                        }
                        MediaButton {
                            text: "Karaoke in Dynamic Island"
                            glyph: "mic_external_on"
                            selected: root.karaokeEnabled
                            accent: root.artAccent
                            diameter: 26
                            cornerRadius: diameter / 2
                            glyphPixelSize: 15
                            // Ask the owner to flip it; assigning here would break the binding to the shared state.
                            onPressed: root.karaokeChanged(!root.karaokeEnabled)
                        }
                    }
                    // Artist and album on one quiet line, a full line under the title so neither touches.
                    Text {
                        objectName: 'music-player-artist'
                        textFormat: Text.PlainText
                        width: parent.width - 52 - 16
                        height: 16
                        text: root.player ? [root.player.artist || "Unknown artist", root.player.album || ""]
                            .filter(function(part) { return part !== ""; }).join(" · ") : ""
                        color: Theme.tokens.textMuted
                        font.family: Theme.tokens.fontFamily
                        renderType: Text.NativeRendering
                        font.pixelSize: Metrics.textCaption
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                    }
                }
                Row {
                    id: timeRow
                    objectName: 'music-player-time-row'
                    width: parent.width
                    height: 44
                    spacing: Metrics.space2
                    Row {
                        objectName: 'music-player-time'
                        width: parent.width - timeRow.spacing - playButton.width
                        height: parent.height
                        spacing: Metrics.space1
                        // The time played reads first; the track's length sits beside it, quieter.
                        PentadText {
                            height: parent.height
                            role: "body"
                            text: root.formatTime(root.positionMicros, true)
                            color: Theme.tokens.text
                            font.weight: Font.Medium
                            font.features: ({ tnum: 1 })
                            verticalAlignment: Text.AlignBottom
                            bottomPadding: Metrics.space1
                        }
                        PentadText {
                            height: parent.height
                            role: "body"
                            text: "/ " + root.formatTime(root.player ? root.player.lengthMicros || 0 : 0, true)
                            color: Theme.tokens.textMuted
                            font.features: ({ tnum: 1 })
                            verticalAlignment: Text.AlignBottom
                            bottomPadding: Metrics.space1
                        }
                        SoundFormat {
                            height: parent.height
                            services: root.services
                            player: root.player ? root.player.name : ""
                            consumerId: root.mediaConsumerId + "-format"
                            verticalAlignment: Text.AlignBottom
                            bottomPadding: Metrics.space1
                        }
                    }
                    MediaButton {
                        id: playButton
                        text: root.player && root.player.playback === "playing" ? "Pause" : "Play"
                        glyph: root.player && root.player.playback === "playing" ? "pause" : "play_arrow"
                        prominent: true
                        diameter: 40
                        glyphPixelSize: 24
                        // A rounded square while paused; it rounds up into a circle while music plays.
                        cornerRadius: pausedProminent ? 12 : diameter / 2
                        pausedProminent: !root.player || root.player.playback !== "playing"
                        accent: root.artAccent
                        enabled: !!root.player && !!root.player.canPlayPause
                        onClicked: root.services.media.command(root.player.id, "play-pause")
                    }
                }
                Row {
                    objectName: 'music-player-seek-row'
                    width: parent.width
                    height: 24
                    spacing: Metrics.space2
                    MediaButton {
                        text: "Previous track"
                        glyph: "skip_previous"
                        accent: root.artAccent
                        diameter: 24
                        glyphPixelSize: 20
                        enabled: !!root.player && !!root.player.canPrevious
                        onClicked: root.services.media.command(root.player.id, "previous")
                    }
                    WaveSeek {
                        objectName: "music-seek"
                        // Between the two 24 px skip buttons and the row's two gaps.
                        width: parent.width - 2 * 24 - 2 * parent.spacing
                        height: 24
                        anchors.verticalCenter: parent.verticalCenter
                        player: root.player
                        services: root.services
                        positionMicros: root.positionMicros
                        accent: root.artAccent
                        onSeekRequested: (playerId, trackId, micros, revision) => root.seekTo(playerId, trackId, micros, revision)
                    }
                    MediaButton {
                        text: "Next track"
                        glyph: "skip_next"
                        accent: root.artAccent
                        diameter: 24
                        glyphPixelSize: 20
                        enabled: !!root.player && !!root.player.canNext
                        onClicked: root.services.media.command(root.player.id, "next")
                    }
                }
            }
        }
    }
    LyricsView {
        x: root.sheet ? Metrics.space4 + Metrics.space1 : 12
        width: parent.width - 2 * x
        visible: root.lyricsOpen
        // Three short lines, the sung one larger in the cover's colour; the full player keeps the
        // sing-along, search and timing row above them.
        compact: true
        tools: !root.sheet
        maximumListHeight: root.sheet ? root.lyricsRoom : 3 * 26
        steadyHeight: root.sheet ? 0 : root.lyricsSteadyHeight
        services: root.services
        player: root.player
        positionMicros: root.positionMicros
        karaoke: root.karaokeEnabled
        accent: root.artAccent
        outputId: root.outputId
    }

    function cyclePlayer(offset) {
        var id = MediaLogic.adjacentPlayerId(players, player ? player.id : mediaValue.selectedId, offset);
        if (id) services.media.selectPlayer(id);
    }
    function formatTime(micros, plain) {
        var seconds = Math.max(0, Math.floor(Number(micros || 0) / 1000000));
        var minutes = Math.floor(seconds / 60);
        return (plain ? String(minutes) : String(minutes).padStart(2, "0")) + ":" + String(seconds % 60).padStart(2, "0");
    }
}
