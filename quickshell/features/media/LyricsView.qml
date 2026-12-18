import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import "../../logic/lyrics.mjs" as LyricsLogic
import "../../logic/i18n.mjs" as I18n
import qs.components
import qs.theme

Column {
    id: root
    required property var services
    required property var player
    property real positionMicros: player ? Number(player.positionMicros || 0) : 0
    property color accent: Theme.tokens.accent
    property bool karaoke: false
    // On the island's sheet: the lines only, no toolbar; offset and search stay in the full player.
    property bool compact: false
    // The sing-along, search and timing row; on by default only for the scrolling list.
    property bool tools: !compact
    // The most room the lines may take.
    property real maximumListHeight: 180
    // A fixed height for the whole view (0: as tall as its lines). The island's panel sets one so the
    // player keeps its size from song to song and while the text loads, instead of jumping.
    property real steadyHeight: 0
    readonly property bool steady: steadyHeight > 0
    readonly property bool hasText: lyricsMode === "synced" || lyricsMode === "plain"
    function tr(source, args) { return services && typeof services.text === "function" ? services.text(source, args) : I18n.english.text(source, args); }
    property bool singalong: false
    property bool following: true
    property bool programmaticScroll: false
    property string searchQuery: ""
    // The search field stands in the toolbar, between the search button and the timing, while open.
    property bool searching: false
    property string consumerId: "media-card-" + (outputId || "default") + "-lyrics"
    property string outputId: "default"
    readonly property string lyricTrackKey: player ? JSON.stringify([
        player.id || "", player.trackId || "", player.trackRevision || "", player.title || "", player.artist || ""
    ]) : ""
    property string acquiredConsumerId: ""
    property bool consumerAcquired: false
    property bool lifecycleReady: false
    property var lyricState: {
        var value = services.lyrics.state;
        return value && value.kind === "ready" ? value.value : ({ lines: [], plain: "", instrumental: false });
    }
    property string lyricsMode: LyricsLogic.lyricsPresentation(services.lyrics.state)
    property var lines: lyricState.lines || []
    property var displayLines: {
        var query = searchQuery.trim().toLocaleLowerCase();
        if (!query) return lines;
        return lines.filter(function(line) { return String(line.text || "").toLocaleLowerCase().indexOf(query) >= 0; });
    }
    property int activeIndex: LyricsLogic.activeLyric(lines, positionMicros / 1000000 + Number(services.lyrics.offsetMs || 0) / 1000)
    // The lines the sheet shows, as many as its room holds (three at least): around the one being
    // sung, one before it, or the song's first lines.
    readonly property int compactCount: Math.max(3, Math.floor(maximumListHeight / 26))
    readonly property var compactLines: {
        var count = compactCount;
        if (lyricsMode === "plain")
            return String(lyricState.plain || "").split("\n").filter(function(line) { return line.trim() !== ""; })
                .slice(0, count).map(function(line) { return { text: line, current: false }; });
        if (lyricsMode !== "synced" || !lines.length) return [];
        // A search shows the first lines that match; a press on one goes there.
        if (searchQuery.trim()) return displayLines.slice(0, count).map(function(line) {
            return { text: line.text || "", current: false, at: line.at, line: line };
        });
        var start = Math.max(0, Math.min(lines.length - count, activeIndex - 1));
        return lines.slice(start, start + count).map(function(line, offset) {
            return { text: line.text || "", current: start + offset === root.activeIndex, at: line.at, line: line };
        });
    }
    spacing: Metrics.space1
    height: steady ? steadyHeight : hasText ? implicitHeight : 0

    function sync() {
        if (!lifecycleReady) return;
        if (consumerAcquired && acquiredConsumerId !== consumerId) {
            services.lyrics.release(acquiredConsumerId);
            acquiredConsumerId = "";
            consumerAcquired = false;
        }
        if (visible && player && consumerId && !consumerAcquired) {
            services.lyrics.acquire(consumerId);
            acquiredConsumerId = consumerId;
            consumerAcquired = true;
        } else if ((!visible || !player) && consumerAcquired) {
            services.lyrics.release(acquiredConsumerId);
            acquiredConsumerId = "";
            consumerAcquired = false;
        }
    }
    function lyricProgressFor(line) {
        var seconds = positionMicros / 1000000;
        var offset = Number(services.lyrics.offsetMs || 0);
        var words = line && Array.isArray(line.words) ? line.words : [];
        if (!words.length) return LyricsLogic.lyricProgress(lines, seconds, offset);
        var wordIndex = LyricsLogic.activeLyricWord(line, seconds + offset / 1000, 0);
        if (wordIndex < 0) return 0;
        var wordProgress = LyricsLogic.lyricWordProgress(line, wordIndex, seconds, offset);
        var completed = 0;
        for (var i = 0; i < wordIndex; i++) completed += String(words[i].text || "").length + 1;
        var activeLength = String(words[wordIndex].text || "").length;
        var textLength = Math.max(1, String(line.text || "").length);
        return Math.max(0, Math.min(1, (completed + activeLength * Math.max(0, wordProgress)) / textLength));
    }
    function originalIndex(line) {
        for (var i = 0; i < lines.length; i++)
            if (Number(lines[i].at) === Number(line.at) && String(lines[i].text || "") === String(line.text || "")) return i;
        return -1;
    }
    function offsetLabel() {
        var seconds = Number(services.lyrics.offsetMs || 0) / 1000;
        return (seconds > 0 ? "+" : seconds < 0 ? "−" : "") + Math.abs(seconds).toFixed(2) + "s";
    }
    function centerActive() {
        if (!following || searchQuery || activeIndex < 0) return;
        var row = lyricRepeater.itemAt(activeIndex);
        if (!row) return;
        programmaticScroll = true;
        lyricsFlick.contentY = Math.max(0, Math.min(lyricsFlick.contentHeight - lyricsFlick.height,
            row.y + row.height / 2 - lyricsFlick.height / 2));
        Qt.callLater(function() { root.programmaticScroll = false; });
    }
    function resetForTrack() {
        searchQuery = "";
        lyricsSearch.clear();
        searching = false;
        following = true;
        lyricsFlick.contentY = 0;
    }
    function restoreFollow() {
        resumeFollow.stop();
        following = true;
        centerActive();
    }
    onVisibleChanged: sync()
    onPlayerChanged: sync()
    onLyricTrackKeyChanged: Qt.callLater(resetForTrack)
    onLyricsModeChanged: if (lyricsMode !== "synced") {
        searchQuery = "";
        Qt.callLater(function() { lyricsSearch.clear(); root.searching = false; });
    }
    onOutputIdChanged: sync()
    onActiveIndexChanged: Qt.callLater(centerActive)
    onLinesChanged: Qt.callLater(centerActive)
    Component.onCompleted: { lifecycleReady = true; sync(); }
    Component.onDestruction: if (consumerAcquired) services.lyrics.release(acquiredConsumerId)

    Row {
        objectName: 'lyrics-toolbar'
        visible: root.lyricsMode === "synced" && root.tools
        width: parent.width
        height: 36
        spacing: Metrics.space2
        MediaButton {
            text: root.singalong ? root.tr("Switch to reading lyrics") : root.tr("Switch to sing-along lyrics")
            glyph: root.singalong ? "mic_external_on" : "format_align_left"
            accent: root.accent
            diameter: 32
            onPressed: root.singalong = !root.singalong
        }
        MediaButton {
            text: root.searching ? root.tr("Close lyrics search") : root.tr("Search lyrics")
            glyph: root.searching ? "close" : "search"
            accent: root.accent
            diameter: 32
            onPressed: {
                if (root.searching) {
                    lyricsSearch.clear();
                    root.searching = false;
                } else {
                    root.searching = true;
                    Qt.callLater(function() { lyricsSearch.forceActiveFocus(); });
                }
            }
        }
        // The room between the search and the timing; the search field fills it while open.
        Item {
            width: Math.max(0, parent.width - 214 - (root.following ? 0 : 104))
            height: parent.height
            PentadTextField {
                id: lyricsSearch
                visible: root.searching
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Metrics.space2
                height: Metrics.controlSmall
                capsule: true
                fill: Theme.tokens.surfaceOverlay
                placeholderText: root.tr("Search lyrics…")
                accessibleName: root.tr("Search lyrics")
                onTextChanged: root.searchQuery = text
                Keys.onEscapePressed: { clear(); root.searching = false; }
            }
        }
        MediaButton { text: root.tr("Earlier by 250 milliseconds"); glyph: "remove"; accent: root.accent; diameter: 28; onPressed: root.services.lyrics.offsetMs = Math.max(-10000, root.services.lyrics.offsetMs - 250) }
        Button {
            id: offsetReset
            text: root.offsetLabel()
            Accessible.name: root.tr("Reset lyrics offset, currently {offset}", { offset: offsetReset.text })
            Accessible.role: Accessible.Button
            implicitWidth: 54
            implicitHeight: 28
            contentItem: Text { textFormat: Text.PlainText; text: offsetReset.text; color: root.accent; font.family: Theme.tokens.fontFamily; font.features: ({ "tnum": 1 }); font.pixelSize: Metrics.textCaption; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
            background: Rectangle { color: "transparent"; radius: Metrics.radiusSmall }
            onPressed: root.services.lyrics.offsetMs = 0
        }
        MediaButton { text: root.tr("Later by 250 milliseconds"); glyph: "add"; accent: root.accent; diameter: 28; onPressed: root.services.lyrics.offsetMs = Math.min(10000, root.services.lyrics.offsetMs + 250) }
        Button {
            id: followButton
            visible: !root.following && root.lines.length > 0
            width: visible ? 96 : 0
            height: 28
            padding: 0
            text: root.tr("Follow lyrics")
            Accessible.name: text
            onPressed: root.restoreFollow()
            contentItem: Text {
                textFormat: Text.PlainText
                text: followButton.text
                color: followButton.hovered ? Theme.tokens.surface : root.accent
                font.family: Theme.tokens.fontFamily
                font.pixelSize: Metrics.textCaption
                font.weight: Font.DemiBold
                renderType: Text.NativeRendering
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                radius: Metrics.radiusMedium
                color: followButton.down ? root.accent : followButton.hovered
                    ? Qt.alpha(root.accent, 0.8) : Qt.alpha(root.accent, 0.16)
                border.width: 1
                border.color: Qt.alpha(root.accent, 0.48)
            }
        }
    }
    // On the sheet: the line being sung after the one before it, then what comes next; nothing to scroll.
    Column {
        objectName: 'lyrics-compact-lines'
        visible: root.compact && (root.lyricsMode === "synced" || root.lyricsMode === "plain")
        width: parent.width
        Repeater {
            model: root.compact ? root.compactLines : []
            delegate: PentadText {
                id: compactLine
                required property var modelData
                // Sing-along: the line being sung fills with the cover's colour as it is sung.
                readonly property real sung: root.singalong && compactLine.modelData.current && compactLine.modelData.line ? root.lyricProgressFor(compactLine.modelData.line) : -1
                width: parent ? parent.width : 0
                height: 26
                text: modelData.text
                // The line being sung larger in the cover's colour, the ones around it small and quiet.
                role: modelData.current ? "section" : "caption"
                font.weight: modelData.current ? Font.DemiBold : Font.Normal
                color: modelData.current && !root.singalong ? root.accent : Theme.tokens.textMuted
                verticalAlignment: Text.AlignVCenter
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                renderType: Text.NativeRendering
                Item {
                    width: compactLine.sung > 0 ? Math.min(compactLine.paintedWidth, compactLine.width) * compactLine.sung : 0
                    height: compactLine.height
                    clip: true
                    visible: width > 0
                    PentadText {
                        width: compactLine.width
                        height: compactLine.height
                        text: compactLine.text
                        role: "section"
                        font.weight: Font.DemiBold
                        color: root.accent
                        verticalAlignment: Text.AlignVCenter
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        renderType: Text.NativeRendering
                    }
                }
                MouseArea {
                    cursorShape: Qt.PointingHandCursor
                    anchors.fill: parent
                    enabled: modelData.at !== undefined && !!root.player && !!root.player.canSeek && !!root.player.trackId && Number(root.player.lengthMicros || 0) > 0
                    onPressed: {
                        root.services.media.seek(root.player.id, root.player.trackId,
                            Math.round(Math.max(0, Math.min(root.player.lengthMicros, modelData.at * 1000000))), root.player.trackRevision);
                        root.restoreFollow();
                    }
                    Accessible.name: "Seek to " + (modelData.text || "lyric")
                    Accessible.role: Accessible.Button
                }
            }
        }
    }
    // Steady and without text: a quiet word in the same room, so nothing moves when the text arrives.
    Item {
        objectName: 'lyrics-placeholder'
        visible: root.steady && !root.hasText
        width: parent.width
        height: root.steadyHeight
        PentadText {
            anchors.centerIn: parent
            width: parent.width - 2 * Metrics.space4
            horizontalAlignment: Text.AlignHCenter
            role: "caption"
            color: Theme.tokens.textMuted
            wrapMode: Text.WordWrap
            // A search that answers at once (the usual case, from the cache) says nothing: the words
            // would only flash before the text they announce.
            opacity: root.lyricsMode === "loading" && !searchShown.waited ? 0 : 1
            Timer {
                id: searchShown
                property bool waited: false
                interval: 700
                running: root.lyricsMode === "loading" && root.visible
                onRunningChanged: if (running) waited = false
                onTriggered: waited = true
            }
            text: root.lyricsMode === "loading" ? root.tr("Looking for the song text…") : root.lyricsMode === "instrumental" ? root.tr("Instrumental") : root.tr("No song text for this track")
        }
    }
    Item {
        id: listArea
        visible: !root.compact && root.hasText
        width: parent.width
        height: root.steady ? Math.max(0, root.steadyHeight - y) : Math.min(root.maximumListHeight, lyricList.implicitHeight)
        clip: true
        // The lines fade out at the top and bottom edges instead of being cut through the middle.
        layer.enabled: lyricsFlick.contentHeight > height
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: edgeFade
            // The mask's alpha below one half fades the lines out gradually rather than cutting them.
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
        Item {
            id: edgeFade
            anchors.fill: parent
            visible: false
            layer.enabled: true
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.alpha(Theme.tokens.text, 0) }
                    GradientStop { position: Math.min(0.5, Metrics.space4 / Math.max(1, listArea.height)); color: Theme.tokens.text }
                    GradientStop { position: Math.max(0.5, 1 - Metrics.space6 / Math.max(1, listArea.height)); color: Theme.tokens.text }
                    GradientStop { position: 1; color: Qt.alpha(Theme.tokens.text, 0) }
                }
            }
        }
        Flickable {
            id: lyricsFlick
            anchors.fill: parent
            contentWidth: width
            contentHeight: lyricList.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            onMovementStarted: {
                if (root.programmaticScroll) return;
                root.following = false;
                resumeFollow.restart();
            }
            Column {
                id: lyricList
                width: lyricsFlick.width
                spacing: Metrics.space2
                Text {
                    id: plainLyrics
                    visible: root.lyricsMode === "plain"
                    width: lyricList.width
                    text: visible ? root.lyricState.plain : ""
                    textFormat: Text.PlainText
                    color: Qt.alpha(root.accent, 0.82)
                    font.family: Theme.tokens.fontFamily
                    renderType: Text.NativeRendering
                    font.pixelSize: Metrics.textSection
                    wrapMode: Text.WordWrap
                }
                Repeater {
                    id: lyricRepeater
                    model: root.lyricsMode === "synced" ? root.displayLines : []
                    delegate: Item {
                        required property int index
                        required property var modelData
                        width: lyricList.width
                        implicitHeight: lyricText.implicitHeight + 12
                        property int sourceIndex: root.originalIndex(modelData)
                        property bool activeLine: sourceIndex === root.activeIndex
                        property real karaokeProgress: activeLine ? root.lyricProgressFor(modelData) : -1
                        Text {
                            textFormat: Text.PlainText
                            id: lyricText
                            anchors.fill: parent
                            anchors.leftMargin: Metrics.space2
                            anchors.rightMargin: Metrics.space2
                            anchors.topMargin: Metrics.space2
                            anchors.bottomMargin: Metrics.space2
                            text: modelData.text || "♪"
                            color: parent.activeLine && !root.singalong ? root.accent : Qt.alpha(root.accent, 0.62)
                            font.family: Theme.tokens.fontFamily
                            renderType: Text.NativeRendering
                            font.pixelSize: Metrics.textSection
                            font.weight: parent.activeLine ? Font.DemiBold : Font.Medium
                            wrapMode: Text.WordWrap
                        }
                        Item {
                            anchors.left: lyricText.left
                            anchors.top: lyricText.top
                            width: root.singalong && karaokeProgress >= 0 ? Math.min(lyricText.paintedWidth, lyricText.width) * karaokeProgress : 0
                            height: lyricText.height
                            clip: true
                            visible: width > 0
                            Text { textFormat: Text.PlainText; width: lyricText.width; text: modelData.text || "♪"; color: root.accent; font: lyricText.font; wrapMode: Text.WordWrap }
                        }
                        MouseArea {
                            cursorShape: Qt.PointingHandCursor
                            anchors.fill: parent
                            enabled: !!root.player && !!root.player.canSeek && !!root.player.trackId && Number(root.player.lengthMicros || 0) > 0
                            onPressed: {
                                root.services.media.seek(root.player.id, root.player.trackId,
                                    Math.round(Math.max(0, Math.min(root.player.lengthMicros, modelData.at * 1000000))), root.player.trackRevision);
                                root.restoreFollow();
                            }
                            Accessible.name: "Seek to " + (modelData.text || "lyric")
                            Accessible.role: Accessible.Button
                        }
                    }
                }
            }
            ScrollBar.vertical: ScrollBar {
                active: hovered || pressed || lyricsFlick.moving
                visible: lyricsFlick.contentHeight > lyricsFlick.height && active
            }
        }
    }
    Timer { id: resumeFollow; interval: 7000; onTriggered: root.restoreFollow() }
}
