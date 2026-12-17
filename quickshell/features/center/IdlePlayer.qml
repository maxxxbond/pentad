pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import qs.components
import qs.features.media
import qs.theme
import "../../logic/artwork.mjs" as Artwork
import "../../logic/music-sources.mjs" as Sources

// The player's place while nothing plays (CenterPanel): the song that played last, with its cover and
// a play button that starts it again through its app (services/Media.qml lastPlayed, playWhenReady),
// and under it the music sources the user keeps (logic/music-sources.mjs), small and round. Before
// any song has played, or when the last one cannot be started again, it says "Nothing playing" and
// the sources carry their names. The last disc adds a source in Settings → Sound.
Item {
    id: root
    // The activity facade (artwork) and the full services (media, config, settings).
    property var services: null
    property var stashServices: null
    property bool readOnly: true
    property string outputId: "default"
    property bool shown: visible
    property var text: function (source, args) {
        return source;
    }
    signal launched

    readonly property var media: stashServices ? stashServices.media || null : null
    readonly property var interfaceDocument: stashServices && stashServices.config && stashServices.config.documents.interface
        ? stashServices.config.documents.interface : ({})
    readonly property var sources: Sources.shownSources(interfaceDocument)
    readonly property var lastPlayed: media && media.lastPlayed ? media.lastPlayed : null
    readonly property var plan: Sources.resumePlan(lastPlayed)
    readonly property bool resumable: !!lastPlayed && !!plan
    readonly property var lastSource: lastPlayed ? Sources.sourceOfPlayer(lastPlayed.name) : null
    readonly property bool canAdd: !!stashServices && !!stashServices.settings && typeof stashServices.settings.openPage === "function"
    objectName: "center-music-empty"

    function markOf(source) {
        return Qt.resolvedUrl("../../assets/icons/" + source.mark + "-symbolic.svg");
    }
    function run(argv) {
        if (readOnly || !argv || !argv.length)
            return;
        Quickshell.execDetached(argv);
        launched();
    }
    function resume() {
        if (readOnly || !plan)
            return;
        if (plan.kind === "app" && media && typeof media.playWhenReady === "function")
            media.playWhenReady(plan.player);
        run(plan.argv);
    }
    function addSource() {
        if (readOnly || !canAdd)
            return;
        stashServices.settings.openPage("sound");
        launched();
    }

    // The cover of the last song, through the shared artwork cache.
    readonly property string artworkConsumerId: "center-last-played:" + outputId
    readonly property var art: lastPlayed ? Artwork.resolveArtwork(lastPlayed.artUrl, lastPlayed.url, lastPlayed.name) : ({
            urls: [],
            mark: ""
        })
    readonly property string artKey: lastPlayed ? Sources.lastPlayedKey(lastPlayed) : ""
    readonly property var artState: services && services.artwork ? services.artwork.stateFor(artworkConsumerId) : ({
            kind: "unavailable"
        })
    property bool artworkHeld: false
    function syncArtwork() {
        if (!services || !services.artwork)
            return;
        const want = shown && resumable && art.urls.length > 0;
        if (want) {
            services.artwork.request(artworkConsumerId, art.urls, artKey);
            artworkHeld = true;
        } else if (artworkHeld) {
            services.artwork.release(artworkConsumerId);
            artworkHeld = false;
        }
    }
    onShownChanged: syncArtwork()
    onArtKeyChanged: syncArtwork()
    onResumableChanged: syncArtwork()
    Component.onCompleted: syncArtwork()
    Component.onDestruction: if (artworkHeld && services && services.artwork) services.artwork.release(artworkConsumerId)

    Column {
        // On the player's own left line, as the playing player's cover and text.
        anchors.left: parent.left
        anchors.leftMargin: Metrics.space4 + Metrics.space1
        anchors.right: parent.right
        anchors.rightMargin: Metrics.space4 + Metrics.space1
        anchors.verticalCenter: parent.verticalCenter
        spacing: Metrics.space4

        // The last song: cover, where it came from, title, artist and the place it stopped, play.
        Item {
            objectName: "center-last-played"
            visible: root.resumable
            width: parent.width
            height: 56
            Item {
                id: coverBox
                width: 56
                height: 56
                Rectangle {
                    anchors.fill: parent
                    radius: Metrics.radiusBlock - Metrics.space2
                    color: Theme.tokens.layerWell
                }
                PentadIcon {
                    anchors.centerIn: parent
                    visible: cover.status !== Image.Ready
                    source: Qt.resolvedUrl("../../assets/icons/material/media/music-note-symbolic.svg")
                    pixelSize: Metrics.space5
                    color: Theme.tokens.textMuted
                }
                Rectangle {
                    id: coverMask
                    anchors.fill: parent
                    radius: Metrics.radiusBlock - Metrics.space2
                    visible: false
                    layer.enabled: true
                }
                Item {
                    id: coverSource
                    anchors.fill: parent
                    visible: false
                    layer.enabled: true
                    Image {
                        id: cover
                        anchors.fill: parent
                        source: root.resumable && root.artState.kind === "ready" ? root.artState.source : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        sourceSize.width: 128
                        sourceSize.height: 128
                    }
                }
                MultiEffect {
                    anchors.fill: coverSource
                    source: coverSource
                    maskEnabled: true
                    maskSource: coverMask
                    visible: cover.status === Image.Ready
                }
            }
            Column {
                anchors.left: coverBox.right
                anchors.leftMargin: Metrics.space4
                anchors.right: playButton.left
                anchors.rightMargin: Metrics.space3
                anchors.verticalCenter: parent.verticalCenter
                PentadText {
                    width: parent.width
                    role: "caption"
                    color: Theme.tokens.textMuted
                    text: root.lastSource || (root.lastPlayed && root.lastPlayed.identity)
                        ? root.text("Last played · {source}", {
                            source: root.lastSource ? root.lastSource.name : root.lastPlayed.identity
                        }) : root.text("Last played")
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    renderType: Text.NativeRendering
                }
                PentadText {
                    width: parent.width
                    role: "section"
                    font.weight: Font.Medium
                    text: root.lastPlayed ? root.lastPlayed.title : ""
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    renderType: Text.NativeRendering
                }
                PentadText {
                    width: parent.width
                    visible: text !== ""
                    color: Theme.tokens.textMuted
                    text: Sources.lastPlayedDetail(root.lastPlayed, root.text)
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    renderType: Text.NativeRendering
                }
            }
            MediaButton {
                id: playButton
                objectName: "center-last-played-play"
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.lastPlayed ? root.text("Play {title}", {
                    title: root.lastPlayed.title
                }) : ""
                glyph: "play_arrow"
                prominent: true
                diameter: Metrics.controlLarge
                glyphPixelSize: 24
                accent: Theme.tokens.text
                enabled: !root.readOnly
                onPressed: root.resume()
            }
        }

        PentadText {
            width: parent.width
            visible: !root.resumable
            text: root.text("Nothing playing")
            role: "title"
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }

        // The sources: round marks in one row with the disc that adds one, under a song or under
        // "Nothing playing" alike, so the row never wraps and looks the same in both states.
        Flow {
            objectName: "center-music-sources"
            width: parent.width
            spacing: Metrics.space2
            PentadText {
                visible: root.resumable && root.sources.length > 0
                height: Metrics.controlSmall
                verticalAlignment: Text.AlignVCenter
                rightPadding: Metrics.space1
                role: "caption"
                color: Theme.tokens.textFaint
                text: root.text("Or open")
                renderType: Text.NativeRendering
            }
            Repeater {
                model: root.sources
                delegate: PentadButton {
                    id: sourceButton
                    required property var modelData
                    objectName: "center-music-source-" + modelData.id
                    readonly property string name: modelData.id === "local" ? root.text("Music app") : modelData.name
                    controlHeight: Metrics.controlSmall
                    // Icon-only marks are round discs, as wide as they are tall.
                    width: glyph ? controlHeight : implicitWidth
                    restFill: Theme.tokens.layerWell
                    enabled: !root.readOnly
                    iconSource: root.markOf(modelData)
                    text: name
                    accessibleName: root.text("Open {name}", {
                        name: sourceButton.name
                    })
                    onPressed: root.run(Sources.launchArgv(modelData))
                }
            }
            PentadButton {
                objectName: "center-music-source-add"
                visible: root.canAdd
                controlHeight: Metrics.controlSmall
                width: controlHeight
                restFill: Theme.tokens.layerWell
                enabled: !root.readOnly
                iconSource: Qt.resolvedUrl("../../assets/icons/material/controls/add-symbolic.svg")
                text: root.text("Add a music source")
                accessibleName: text
                onPressed: root.addSource()
            }
        }
    }
}
