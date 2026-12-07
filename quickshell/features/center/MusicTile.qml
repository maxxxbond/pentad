import QtQuick
import qs.components
import qs.theme
import "../../logic/artwork.mjs" as Artwork

// The music card (M, two cells by one): the cover, the track and the three transport buttons. The
// island and its own card keep the full player (lyrics, seek, sources); this is the glance and the
// pause. It shows only while a player is there, so the panel never carries an empty media block.
CenterCard {
    id: root
    // The activity facade: media and artwork.
    required property var services
    required property var text
    property string outputId: "default"
    property bool presented: false
    readonly property var mediaState: services.media.state
    readonly property var player: mediaState && mediaState.kind === "ready" && mediaState.value ? mediaState.value.current : null
    readonly property bool playing: !!player && player.playback === "playing"
    readonly property string consumerId: "center-music:" + outputId
    readonly property string artworkConsumerId: consumerId + "-artwork"
    readonly property bool wanted: presented && !!player
    property bool acquired: false
    property string artworkHeld: ""
    readonly property var art: player ? Artwork.resolveArtwork(player.artUrl, player.url, player.name) : ({
            urls: [],
            mark: ""
        })
    readonly property string trackKey: player ? JSON.stringify([player.id || "", player.trackId || "", player.trackRevision || "", player.title || "", player.artist || ""]) : ""
    readonly property var artState: services.artwork.stateFor(artworkConsumerId)
    accessibleName: player ? text("{title} by {artist}", {
        title: player.title || "",
        artist: player.artist || ""
    }) : ""

    // The media service polls a player only while someone watches it; the panel watches while open.
    function syncMedia() {
        if (presented && !acquired) {
            services.media.acquire(consumerId);
            acquired = true;
        } else if (!presented && acquired) {
            services.media.release(consumerId);
            acquired = false;
        }
    }
    function syncArtwork() {
        if (!wanted) {
            if (artworkHeld)
                services.artwork.release(artworkHeld);
            artworkHeld = "";
            return;
        }
        artworkHeld = artworkConsumerId;
        services.artwork.request(artworkConsumerId, art.urls, trackKey);
    }
    onPresentedChanged: syncMedia()
    onWantedChanged: syncArtwork()
    onTrackKeyChanged: syncArtwork()
    Component.onCompleted: {
        syncMedia();
        syncArtwork();
    }
    Component.onDestruction: {
        if (acquired)
            services.media.release(consumerId);
        if (artworkHeld)
            services.artwork.release(artworkHeld);
    }

    ContinuousSurface {
        id: cover
        objectName: "center-music-cover"
        x: root.padding
        y: root.padding
        width: root.height - 2 * root.padding
        height: width
        // Concentric inside the card: the card's corner less the padding.
        extent: Math.max(4, Metrics.radiusBlock - root.padding)
        fill: Theme.tokens.surfaceOverlay
        PentadIcon {
            anchors.centerIn: parent
            visible: coverImage.status !== Image.Ready
            source: Qt.resolvedUrl("../../assets/icons/material/media/music-note-symbolic.svg")
            pixelSize: Metrics.space6
            color: Theme.tokens.textMuted
        }
        Image {
            id: coverImage
            anchors.fill: parent
            source: root.artState && root.artState.kind === "ready" ? root.artState.source : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize.width: 256
            sourceSize.height: 256
            visible: status === Image.Ready
        }
    }
    Item {
        id: body
        x: cover.x + cover.width + root.padding
        y: root.padding
        width: root.width - x - root.padding
        height: root.height - 2 * root.padding
        Column {
            width: parent.width
            spacing: Metrics.space1
            PentadText {
                objectName: "center-music-title"
                width: parent.width
                text: root.player ? root.player.title || root.text("Unknown track") : ""
                font.weight: Font.DemiBold
                maximumLineCount: 2
                elide: Text.ElideRight
                solid: true
                renderType: Text.NativeRendering
            }
            PentadText {
                width: parent.width
                visible: text !== ""
                text: root.player ? root.player.artist || "" : ""
                role: "caption"
                color: Theme.tokens.textMuted
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                solid: true
                renderType: Text.NativeRendering
            }
        }
        Row {
            anchors.bottom: parent.bottom
            spacing: Metrics.space1
            PentadButton {
                objectName: "center-music-previous"
                controlHeight: Metrics.controlMedium
                restFill: Theme.tokens.surfaceOverlay
                iconSource: Qt.resolvedUrl("../../assets/icons/material/media/skip-previous-symbolic.svg")
                text: root.text("Previous", {
                    context: "media"
                })
                requestedEnabled: !!root.player && root.player.canPrevious !== false
                onPressed: root.services.media.command(root.player.id, "previous")
            }
            PentadButton {
                objectName: "center-music-play"
                controlHeight: Metrics.controlMedium
                restFill: Theme.tokens.surfaceOverlay
                iconSource: Qt.resolvedUrl("../../assets/icons/material/media/" + (root.playing ? "pause" : "play-arrow") + "-symbolic.svg")
                text: root.playing ? root.text("Pause", {
                    context: "media"
                }) : root.text("Play", {
                    context: "media"
                })
                requestedEnabled: !!root.player && root.player.canPlayPause !== false
                onPressed: root.services.media.command(root.player.id, "play-pause")
            }
            PentadButton {
                objectName: "center-music-next"
                controlHeight: Metrics.controlMedium
                restFill: Theme.tokens.surfaceOverlay
                iconSource: Qt.resolvedUrl("../../assets/icons/material/media/skip-next-symbolic.svg")
                text: root.text("Next", {
                    context: "media"
                })
                requestedEnabled: !!root.player && root.player.canNext !== false
                onPressed: root.services.media.command(root.player.id, "next")
            }
        }
    }
}
