pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../services" as ReplayServices
import "../../logic/instant-replay.mjs" as Rules
import "../../logic/timeline.mjs" as Timeline
import "../../logic/phone.mjs" as PhoneLogic

// The game overlay's clip editor: the clip plays above a range bar, and the kept stretch becomes a
// trimmed clip, a GIF or a vertical 9:16 video. Exports run as tool jobs (services/Jobs.qml), so
// the island shows their progress too; the hub stays open and lists them under the buttons
// (ClipExports.qml) with the finished file to watch, so another format can be started meanwhile. Copy puts the whole clip on the clipboard as a file. In the game hub a gamepad works it
// too: `rows` are its focus stops (HubTab), on the picture left and right wind the clip and A plays,
// The clip's moments (logic/timeline.mjs) sit on the range bar: highlights, marks, loud moments, voice
// notes, screenshots and the game diagnostics' stutters. N and P jump to the next and previous one, a
// row under the bar names the one at the playhead and cuts the clip around it.
// on a trim handle A picks it up and the d-pad moves it; X plays from anywhere (GameHubReplays).
Item {
    id: root
    // The hub's zoom (GameHubView.qml stage), for sharp icons.
    property real zoom: 1
    // The logical viewport, not implicitHeight, which includes offscreen rows.
    property real viewportHeight: -1
    required property var services
    // { path, kind, modified, bytes } from services.instantReplay.captures, or a path alone.
    property var capture: null
    // Starts playing once the clip has loaded (Watch), instead of waiting at the trim handles.
    property bool autoplay: false
    property bool presented: visible
    // Where autoplay starts, in seconds (the killcam's moment before a death).
    property real playFrom: 0
    // The game hub's focus (HubTab.focusedItem), to mark it.
    property var focusedItem: null
    signal backRequested
    signal exportStarted(string kind)
    // A finished export: to watch here, or to show in the file manager.
    signal watchRequested(string path)
    signal folderRequested(string path)
    // Another version of this clip (the original, a trimmed, vertical, 10 MB or GIF one) to open.
    signal versionRequested(string path)
    // Moves the open file to the trash.
    signal deleteRequested(string path)
    // The versions of this clip ({ path, … }, the original first) and how to name one.
    property var versions: []
    property var versionLabel: path => ''
    property var versionClue: path => ''

    readonly property var exportButtons: [saveButton, gifButton, verticalButton, wholeButton, shareButton, copy].concat(phoneButton.visible ? [phoneButton] : []).concat([linkButton, folder, trash]).concat(linkPanel.visible ? [stopLink] : [])
    readonly property var versionChips: {
        const list = [];
        for (let index = 0; index < versionRepeater.count; index++)
            list.push(versionRepeater.itemAt(index));
        return list.filter(Boolean);
    }
    readonly property var momentStops: marks.length ? [previousMoment, nextMoment].concat(aroundButton.visible ? [aroundButton] : []).concat(noteButton.visible ? [noteButton] : []) : []
    readonly property var angleStops: angle ? [angleButton].concat(angleOn ? [earlier, later] : []) : []
    readonly property var rows: [[back]].concat(versionChips.length > 1 ? [versionChips] : []).concat([[screen], [trim.startHandle, trim.endHandle]]).concat(audioControls.stops).concat(momentStops.length ? [momentStops] : []).concat(angleStops.length ? [angleStops] : []).concat([exportButtons]).concat(exports.stops)
    // Where the hub's focus starts: the picture for watching, the first handle for trimming.
    readonly property Item firstStop: autoplay ? screen : trim.startHandle
    // A line of help for the stop the gamepad is on.
    readonly property string padHelp: focusedItem === screen ? t('Left and right wind the clip') : trim.held ? t('Left and right move it; put it down when it is right') : focusedItem === trim.startHandle || focusedItem === trim.endHandle ? t('Pick up this end of the clip, then move it with left and right') : ''
    property bool started: false

    readonly property var player: playerLoader.item
    // The player is optional (QtMultimedia): without it the length comes from ffprobe.
    readonly property bool playable: playerLoader.status === Loader.Ready && !!player && !player.broken
    readonly property var probed: services.instantReplay && services.instantReplay.durations ? services.instantReplay.durations : ({})
    readonly property real duration: player && player.duration > 0 ? player.duration : capture && probed[capture.path] > 0 ? probed[capture.path] : previewDuration
    property real start: 0
    property real end: 0
    readonly property real length: Math.max(0, end - start)
    readonly property bool hasRange: duration > 0
    readonly property string fileName: capture ? String(capture.path).split('/').pop() : ''
    // Set for a picture of the editor with no clip to play.
    property real previewDuration: 0

    // The clip's moments: read from the timeline once its length is known (marks come by time, and
    // some only after the game closed, so every open reads them again).
    readonly property var readMarks: capture && services.instantReplay && services.instantReplay.clipMarks ? services.instantReplay.clipMarks[path] || [] : []
    // Set for a picture of the editor: marks as the timeline helper prints them.
    property var previewMarks: null
    readonly property var clipSpan: capture && typeof capture === 'object' ? Timeline.clipWindow(capture, duration) : null
    readonly property var clipMarks: Timeline.marksInClip(previewMarks || readMarks, clipSpan, duration, t)
    // The dots on the bar; the game's state (rounds, deaths) is the band under it instead.
    readonly property var marks: clipMarks.filter(mark => mark.kind !== 'state')
    readonly property var stateBand: Timeline.stateBand(clipMarks, duration)
    // A friend's clip of the same moments (Timeline.angleCandidates), shown in the corner and kept in
    // step with this one; `angleShift` corrects clocks that differ between the two computers.
    readonly property var angle: {
        const list = Timeline.angleCandidates(capture, duration, services.instantReplay && services.instantReplay.captures ? services.instantReplay.captures : []);
        return list.length ? list[0] : null;
    }
    property bool angleOn: false
    property real angleShift: 0
    // Whether the other clip holds the moment playing now.
    property bool angleCovers: true
    readonly property var anglePlayer: angleLoader.item
    function syncAngle() {
        if (!angleOn || !anglePlayer || !player || !(anglePlayer.duration > 0))
            return;
        const there = Timeline.anglePosition(player.position, { end: Timeline.clipEnd(path, capture ? capture.modified : 0), seconds: duration },
            { end: Timeline.clipEnd(angle.path, angle.modified), seconds: anglePlayer.duration }, angleShift);
        angleCovers = there >= 0;
        if (there < 0) {
            anglePlayer.pause();
            return;
        }
        if (Math.abs(anglePlayer.position - there) > 0.3)
            anglePlayer.seek(there);
        if (player.playing && !anglePlayer.playing)
            anglePlayer.play();
        else if (!player.playing && anglePlayer.playing)
            anglePlayer.pause();
    }
    Timer {
        interval: 250
        repeat: true
        running: root.angleOn && root.visible
        onTriggered: root.syncAngle()
    }
    readonly property real playhead: player ? player.position : previewPosition
    property real previewPosition: 0
    // The moment the playhead is at: the nearest within five seconds.
    readonly property int currentMark: {
        let best = -1;
        for (let index = 0; index < marks.length; index++) {
            const distance = Math.abs(marks[index].at - playhead);
            if (distance <= 5 && (best < 0 || distance < Math.abs(marks[best].at - playhead)))
                best = index;
        }
        return best;
    }
    readonly property int shownMark: trim.hovered >= 0 ? trim.hovered : currentMark
    readonly property var shown: shownMark >= 0 && shownMark < marks.length ? marks[shownMark] : null
    function askMarks() {
        if (!clipSpan || !visible || previewMarks || !services.instantReplay || typeof services.instantReplay.marksFor !== 'function')
            return;
        services.instantReplay.marksFor(capture, duration);
    }
    onClipSpanChanged: Qt.callLater(askMarks)
    onVisibleChanged: {
        if (!visible && player) player.pause();
        Qt.callLater(askMarks);
        holdPhone();
    }

    // The phone paired through KDE Connect (services/Phone.qml): its list is read while the editor is open,
    // and "To phone" sends the file shown now, an export as well as the clip.
    readonly property var phoneService: services.phone || null
    readonly property var phone: phoneService ? phoneService.primary : null
    // '', 'sending', 'sent' or 'failed' for the file shown now.
    property string phoneState: ''
    function holdPhone() {
        if (!phoneService)
            return;
        if (visible)
            phoneService.acquire('clip-editor');
        else
            phoneService.release('clip-editor');
    }
    function sendToPhone() {
        if (!canShareSource || !PhoneLogic.can(phone, 'share') || path === '' || phoneState === 'sending')
            return;
        const sent = path;
        phoneState = 'sending';
        phoneService.share(phone.id, [Rules.fileUri(sent)], function (result) {
            if (root.path !== sent)
                return;
            root.phoneState = result && result.ok ? 'sent' : 'failed';
        });
    }
    // The phone link (services/InstantReplay.qml shareLink()) while it lends the file shown now.
    // These copy/share the actual source file, never the temporary playback mix.
    readonly property bool needsAudioCopy: clipAudio.status === "ready" && clipAudio.audioMix.some(item => item.gain < 1)
    readonly property bool canShareSource: clipAudio.status === "ready" && !needsAudioCopy
    readonly property var replay: services.instantReplay || null
    ReplayServices.ClipAudioSession {
        id: clipAudio
        path: root.path
        helpersDir: root.replay && root.replay.helpersDir ? root.replay.helpersDir : ""
        enabled: root.presented && root.visible && root.previewDuration <= 0 && !!root.replay
            && !root.replay.preview && !root.replay.safeMode
        wantsPlayback: !!root.player && root.player.wantsPlay
    }
    onPresentedChanged: if (!presented && player) player.pause()
    readonly property bool linkShown: !!replay && replay.linkPath !== '' && replay.linkPath === path
    onLinkShownChanged: linkNow = Date.now()
    property double linkNow: Date.now()
    readonly property int linkMinutes: replay && replay.linkUntil > 0 ? Math.max(1, Math.ceil((replay.linkUntil - linkNow) / 60000)) : 0
    readonly property string linkTitle: {
        const state = replay ? replay.linkState : '';
        if (state === 'starting') return t('Starting the link…');
        if (state === 'no-network') return t('No network connection');
        if (state === 'missing' || state === 'failed') return t('Could not share this file');
        return t('Open it on your phone');
    }
    readonly property string linkDetail: {
        const state = replay ? replay.linkState : '';
        if (state === 'no-network') return t('Connect to Wi-Fi or a cable, then try again.');
        if (state === 'missing' || state === 'failed' || state === 'starting') return '';
        if (state === 'missing-qrencode') return t('Install qrencode to see a QR code; the link below works too.');
        return plural(linkMinutes, 'Scan it with a phone on the same network. The link stops in {count} minute.', 'Scan it with a phone on the same network. The link stops in {count} minutes.');
    }
    Timer {
        running: root.linkShown && root.visible
        interval: 15000
        repeat: true
        onTriggered: root.linkNow = Date.now()
    }
    Component.onCompleted: holdPhone()
    Component.onDestruction: if (phoneService) phoneService.release('clip-editor')
    function jumpTo(mark) {
        if (!mark || !player)
            return;
        player.seek(Timeline.playFrom(mark));
        if (!player.playing)
            player.play();
    }
    function stepMoment(direction) {
        jumpTo(Timeline.stepMark(marks, playhead, direction));
    }
    function keepAround(mark) {
        if (!mark || !hasRange)
            return;
        const range = Timeline.rangeAround(mark.at, duration);
        start = range.start;
        end = range.end;
        if (player)
            player.seek(start);
    }

    function t(source, args) {
        return typeof services.text === 'function' ? services.text(source, args) : source;
    }
    function plural(count, one, other) {
        return typeof services.plural === 'function' ? services.plural(count, one, other, { count: count }) : (count === 1 ? one : other).replace('{count}', count);
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }

    onDurationChanged: if (duration > 0 && end <= 0) {
        start = 0;
        end = duration;
    }
    // Another clip (Watch on a finished export): its own range, and it plays like a fresh open. The
    // same clip given again (the list caught up with a new file) keeps the range.
    readonly property string path: capture ? String(capture.path) : ''
    onPathChanged: {
        start = 0;
        end = probed[path] > 0 ? probed[path] : 0;
        started = false;
        phoneState = '';
        angleOn = false;
        angleShift = 0;
    }
    Connections {
        target: root.player
        ignoreUnknownSignals: true
        function onMixRejected() { clipAudio.rejectMix(); }
        function onReadyChanged() {
            // A new clip as long as the last one leaves `duration` unchanged; take its range here.
            if (root.player.ready && root.end <= 0 && root.duration > 0)
                root.end = root.duration;
            if (root.autoplay && root.presented && root.visible && !root.started && root.player.ready) {
                root.started = true;
                if (root.playFrom > 0 && root.duration > root.playFrom)
                    root.player.seek(root.playFrom);
                root.player.play();
            }
        }
    }
    // Presses in a row on the picture, for a held d-pad (Rules.nudgeSeconds).
    property int streak: 0
    property double lastNudge: 0
    function wind(direction) {
        if (!player)
            return;
        const now = Date.now();
        streak = now - lastNudge < 250 ? streak + 1 : 0;
        lastNudge = now;
        player.seek(Math.max(0, Math.min(duration, player.position + direction * Rules.nudgeSeconds(streak, false))));
    }

    function togglePlay() {
        if (!player)
            return;
        started = true;
        if (player.playing) {
            player.pause();
            return;
        }
        if (player.position < start || player.position >= end - 0.05)
            player.seek(start);
        player.play();
    }
    function exportAs(kind) {
        const jobs = services.jobs;
        const job = Rules.exportJob(kind, capture, {
            start: start,
            end: end
        }, duration, true, titleField.text, clipAudio.audioMix, clipAudio.sourceId);
        if (!jobs || !job || (kind !== "gif" && clipAudio.status !== "ready"))
            return;
        if (player)
            player.pause();
        job.label = t(job.label);
        jobs.start(job);
        exportStarted(kind);
    }

    // The player's keys, taken by the hub before its own (GameHubReplays keyHandler): Space or K
    // plays and pauses, J and L wind 5 s, Home and End go to the kept stretch's ends, I and O set
    // them at the playhead. The arrows still move the hub's focus.
    function handleKey(event) {
        if (titleField.activeFocus)
            return false;
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;
        const at = player ? player.position : 0;
        switch (event.key) {
        case Qt.Key_Space:
        case Qt.Key_K:
            togglePlay();
            return true;
        case Qt.Key_J:
        case Qt.Key_L:
            if (player)
                player.seek(Math.max(0, Math.min(duration, at + (event.key === Qt.Key_J ? -5 : 5))));
            return true;
        case Qt.Key_Home:
        case Qt.Key_End:
            if (player)
                player.seek(event.key === Qt.Key_Home ? start : Math.max(start, end - 0.05));
            return true;
        case Qt.Key_I:
            if (hasRange && at < end)
                start = Math.max(0, at);
            return true;
        case Qt.Key_O:
            if (hasRange && at > start)
                end = Math.min(duration, at);
            return true;
        case Qt.Key_N:
        case Qt.Key_P:
            stepMoment(event.key === Qt.Key_N ? 1 : -1);
            return true;
        }
        return false;
    }

    implicitHeight: column.implicitHeight

    Column {
        id: column
        width: parent.width
        spacing: Metrics.space3

        // Back, the file and its length.
        Item {
            width: parent.width
            height: Metrics.controlMedium
            PentadButton {
                iconRasterScale: root.zoom
                id: back
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Metrics.controlMedium
                iconSource: root.icon('media/arrow-back')
                iconSize: Metrics.statusIcon
                accessibleName: root.t('Back to captures')
                onClicked: root.backRequested()
                HubFocusRing { shown: root.focusedItem === back }
            }
            Column {
                anchors.left: back.right
                anchors.leftMargin: Metrics.space3
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space1
                PentadText {
                    width: parent.width
                    role: 'section'
                    solid: true
                    text: root.t('Edit clip')
                    color: Theme.tokens.textStrong
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
                PentadText {
                    width: parent.width
                    role: 'caption'
                    solid: true
                    text: root.fileName + (root.hasRange ? '  ·  ' + Rules.formatClock(root.duration) : '')
                    color: Theme.tokens.textMuted
                    elide: Text.ElideMiddle
                    wrapMode: Text.NoWrap
                }
            }
        }

        // The versions made of this clip, to switch between.
        Flow {
            id: versionFlow
            objectName: 'game-replay-version-selector'
            width: parent.width
            visible: root.versions.length > 1
            spacing: Metrics.space2
            Repeater {
                id: versionRepeater
                model: root.versions.length > 1 ? root.versions : []
                delegate: PentadChip {
                    id: versionChip
                    required property var modelData
                    readonly property string kindLabel: root.versionLabel(modelData.path)
                    readonly property string clue: root.versionClue(modelData.path)
                    readonly property string fullLabel: [kindLabel, clue].filter(Boolean).join('  ·  ')
                    // Keep the clue readable before the type when the translated chip cannot fit.
                    // Measure the full label independently so switching order cannot affect the fit.
                    readonly property bool cueFirst: clue !== '' && labelMetrics.advanceWidth(fullLabel)
                        + leftPadding + rightPadding + Metrics.panelIcon + Metrics.space1 > versionFlow.width
                    text: cueFirst ? clue + '  ·  ' + kindLabel : fullLabel
                    Accessible.name: fullLabel
                    checked: modelData.path === root.path
                    font.weight: Font.Medium
                    FontMetrics {
                        id: labelMetrics
                        font.family: Theme.tokens.fontFamily
                        font.pixelSize: Metrics.textCaption
                        font.weight: Font.Medium
                    }
                    // Reserve the check's space in both states: choosing a revision must not
                    // move the next target or rewrap a row. The full label stays accessible.
                    readonly property real stableWidth: implicitWidth + (checked ? 0 : Metrics.panelIcon + Metrics.space1)
                    width: Math.min(versionFlow.width, stableWidth)
                    onToggled: {
                        checked = Qt.binding(() => versionChip.modelData.path === root.path);
                        if (versionChip.modelData.path !== root.path)
                            root.versionRequested(versionChip.modelData.path);
                    }
                    HubFocusRing { shown: root.focusedItem === versionChip }
                }
            }
        }

        // The clip itself.
        // Rounded like the cards around it; the picture is clipped to the same corners.
        ContinuousSurface {
            rasterScale: root.zoom
            id: screen
            width: parent.width
            height: Math.round(width * 9 / 16)
            extent: Metrics.radiusMedium
            fill: Theme.tokens.layerWell
            // A gamepad stop: A plays or pauses, left and right wind.
            signal clicked
            readonly property string hint: root.player && root.player.playing ? 'pause' : 'play'
            onClicked: root.togglePlay()
            function nudge(name) {
                if (name !== 'left' && name !== 'right')
                    return false;
                root.wind(name === 'left' ? -1 : 1);
                return true;
            }
            Loader {
                id: playerLoader
                anchors.fill: parent
                active: !!root.capture && root.previewDuration <= 0
                source: Qt.resolvedUrl('ClipPlayer.qml')
                onLoaded: {
                    item.source = Qt.binding(() => root.path ? Rules.fileUri(root.path) : "");
                    item.mixSource = Qt.binding(() => clipAudio.mixUri);
                    item.holdPlayback = Qt.binding(() => clipAudio.holding || !root.presented || !root.visible);
                    item.audioOrdinal = Qt.binding(() => clipAudio.mixFailed ? -1 : clipAudio.route.ordinal);
                    item.gain = Qt.binding(() => clipAudio.route.gain);
                    item.stopAt = Qt.binding(() => root.end);
                }
            }
            Image {
                // Until the first frame plays, and for a picture of the editor.
                anchors.fill: parent
                visible: !root.player || !root.player.ready
                source: root.capture ? root.services.instantReplay.thumbnailFor(root.capture) : ''
                fillMode: Image.PreserveAspectFit
                asynchronous: true
            }
            // The friend's angle, in the corner.
            Rectangle {
                id: angleFrame
                z: 2
                visible: root.angleOn && !!root.angle
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Metrics.space3
                width: Math.round(parent.width * 0.32)
                height: Math.round(width * 9 / 16)
                radius: Metrics.radiusSmall
                // A thin frame of the surface's colour sets it off the clip behind it.
                readonly property int frame: Metrics.space1 / 2
                color: Theme.tokens.surface
                clip: true
                Loader {
                    id: angleLoader
                    anchors.fill: parent
                    anchors.margins: angleFrame.frame
                    active: angleFrame.visible && root.previewDuration <= 0
                    source: Qt.resolvedUrl('ClipPlayer.qml')
                    onLoaded: {
                        item.muted = true;
                        item.source = Qt.binding(() => root.angle ? Rules.fileUri(root.angle.path) : "");
                    }
                }
                Image {
                    anchors.fill: parent
                    anchors.margins: angleFrame.frame
                    visible: !root.anglePlayer || !root.anglePlayer.ready || !root.angleCovers
                    opacity: root.angleCovers ? 1 : 0.35
                    source: root.angle ? root.services.instantReplay.thumbnailFor(root.angle) : ''
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
                PentadText {
                    anchors.centerIn: parent
                    visible: !root.angleCovers
                    role: 'caption'
                    color: Theme.tokens.onGlass
                    text: root.t('Not in their clip here')
                }
            }
            PentadText {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Metrics.space3
                visible: !root.playable && root.previewDuration <= 0
                role: 'caption'
                color: Theme.tokens.onGlass
                text: root.t('No preview here; trimming still works')
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.togglePlay()
            }
            // Play or pause, in the middle while the clip is paused.
            Rectangle {
                anchors.centerIn: parent
                visible: (root.playable || root.previewDuration > 0) && (!root.player || !root.player.playing)
                width: Metrics.controlLarge + Metrics.space3
                height: width
                radius: width / 2
                color: Theme.tokens.glass
                PentadIcon {
                    rasterScale: root.zoom
                    anchors.centerIn: parent
                    source: root.icon('media/play-arrow')
                    pixelSize: Metrics.statusIcon + 4
                    color: Theme.tokens.onGlass
                }
            }
            HubFocusRing {
                lift: true
                grow: 1.015
                shown: root.focusedItem === screen
            }
        }

        TrimBar {
            id: trim
            width: parent.width
            marked: root.focusedItem && root.focusedItem === startHandle ? "start" : root.focusedItem && root.focusedItem === endHandle ? "end" : ""
            total: root.duration
            start: root.start
            end: root.end
            position: root.player ? root.player.position : root.previewPosition > 0 ? root.previewPosition : root.start
            marks: root.marks
            band: root.stateBand
            current: root.currentMark
            onMarkPressed: function (index) {
                root.jumpTo(root.marks[index]);
            }
            startName: root.t('Start of the clip')
            endName: root.t('End of the clip')
            onRangeMoved: function (from, to) {
                root.start = from;
                root.end = to;
            }
            onSeekRequested: function (seconds) {
                if (root.player)
                    root.player.seek(seconds);
            }
        }

        // From, length, to.
        Item {
            width: parent.width
            height: Metrics.textCaption + 2
            PentadText {
                anchors.left: parent.left
                role: 'caption'
                solid: true
                color: Theme.tokens.textMuted
                text: Rules.formatClock(root.start, true)
            }
            PentadText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: 'caption'
                solid: true
                color: Theme.tokens.text
                text: root.t('{length} kept', {
                    length: Rules.formatClock(root.length, true)
                })
            }
            PentadText {
                anchors.right: parent.right
                role: 'caption'
                solid: true
                color: Theme.tokens.textMuted
                text: Rules.formatClock(root.end, true)
            }
        }

        ClipAudioControls {
            id: audioControls
            width: parent.width
            availableHeight: root.viewportHeight < 0 ? -1 : Math.max(0, root.viewportHeight - y)
            session: clipAudio
            trackUnavailable: !!root.player && root.player.trackUnavailable
            textFor: (source, args) => root.t(source, args)
            zoom: root.zoom
            focusedItem: root.focusedItem
        }

        // The moment at the playhead: back and forward between moments, what it is, and the clip cut
        // around it (or a voice note to hear).
        Item {
            id: momentRow
            width: parent.width
            height: Metrics.controlMedium
            visible: root.marks.length > 0
            PentadButton {
                iconRasterScale: root.zoom
                id: previousMoment
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Metrics.controlMedium
                restFill: Theme.tokens.surfaceOverlay
                iconSource: root.icon('media/skip-previous')
                iconSize: Metrics.statusIcon
                accessibleName: root.t('Previous moment')
                onClicked: root.stepMoment(-1)
                HubFocusRing { shown: root.focusedItem === previousMoment }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: nextMoment
                anchors.left: previousMoment.right
                anchors.leftMargin: Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                width: Metrics.controlMedium
                restFill: Theme.tokens.surfaceOverlay
                iconSource: root.icon('media/skip-next')
                iconSize: Metrics.statusIcon
                accessibleName: root.t('Next moment')
                onClicked: root.stepMoment(1)
                HubFocusRing { shown: root.focusedItem === nextMoment }
            }
            Rectangle {
                id: momentDot
                anchors.left: nextMoment.right
                anchors.leftMargin: Metrics.space4
                anchors.verticalCenter: parent.verticalCenter
                // On the middle of the figures beside it, which sit a pixel above the box's centre.
                anchors.verticalCenterOffset: -1
                visible: !!root.shown
                width: 10
                height: 10
                radius: width / 2
                readonly property string tone: root.shown ? root.shown.tone : 'muted'
                color: tone === 'accent' ? Theme.tokens.accent : tone === 'strong' ? Theme.tokens.textStrong : tone === 'warning' ? Theme.tokens.warning : tone === 'error' ? Theme.tokens.error : Theme.tokens.textMuted
            }
            PentadText {
                anchors.left: root.shown ? momentDot.right : nextMoment.right
                anchors.leftMargin: root.shown ? Metrics.space2 : Metrics.space4
                anchors.right: momentActions.left
                anchors.rightMargin: Metrics.space3
                anchors.verticalCenter: parent.verticalCenter
                // Not solid: centred like the buttons' labels beside it.
                role: 'body'
                color: root.shown ? Theme.tokens.text : Theme.tokens.textMuted
                text: root.shown ? Rules.formatClock(root.shown.at) + '  ·  ' + root.shown.text
                    : root.plural(root.marks.length, '{count} moment on this clip', '{count} moments on this clip')
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            Row {
                id: momentActions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space2
                PentadButton {
                    iconRasterScale: root.zoom
                    id: noteButton
                    visible: !!root.shown && root.shown.kind === 'note' && !!root.shown.detail && typeof root.shown.detail.audio === 'string'
                    restFill: Theme.tokens.surfaceOverlay
                    leadingIcon: root.icon('media/mic')
                    text: root.t('Hear the note')
                    onClicked: root.services.instantReplay.playNote(root.shown.detail.audio)
                    HubFocusRing { shown: root.focusedItem === noteButton }
                }
                PentadButton {
                    iconRasterScale: root.zoom
                    id: aroundButton
                    visible: !!root.shown
                    restFill: Theme.tokens.surfaceOverlay
                    leadingIcon: root.icon('tools/content-cut')
                    text: root.t('Keep this moment')
                    accessibleName: root.t('Keep 10 seconds before this moment and 5 after')
                    onClicked: root.keepAround(root.shown)
                    HubFocusRing { shown: root.focusedItem === aroundButton }
                }
            }
        }

        // A friend's angle of the same moments: on and off, and nudged when their clock runs apart.
        Item {
            id: angleRow
            width: parent.width
            height: Metrics.controlMedium
            visible: !!root.angle
            PentadButton {
                iconRasterScale: root.zoom
                id: angleButton
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                restFill: Theme.tokens.surfaceOverlay
                filledChecked: true
                checkable: true
                checked: root.angleOn
                leadingIcon: root.icon('media/photo-camera')
                text: root.t('Their angle')
                accessibleName: root.t("Show your friend's clip of the same moments")
                onClicked: {
                    root.angleOn = !root.angleOn;
                    checked = Qt.binding(() => root.angleOn);
                    root.syncAngle();
                }
                HubFocusRing { shown: root.focusedItem === angleButton }
            }
            PentadText {
                anchors.left: angleButton.right
                anchors.leftMargin: Metrics.space3
                anchors.right: angleTools.left
                anchors.rightMargin: Metrics.space3
                anchors.verticalCenter: parent.verticalCenter
                role: 'body'
                color: Theme.tokens.textMuted
                elide: Text.ElideMiddle
                wrapMode: Text.NoWrap
                text: root.angle ? root.angle.path.split('/').pop() : ''
            }
            Row {
                id: angleTools
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space2
                visible: root.angleOn
                PentadButton {
                    iconRasterScale: root.zoom
                    id: earlier
                    width: Metrics.controlMedium
                    restFill: Theme.tokens.surfaceOverlay
                    iconSource: root.icon('media/remove')
                    accessibleName: root.t('Their clip a tenth of a second earlier')
                    onClicked: {
                        root.angleShift = Math.round((root.angleShift - 0.1) * 10) / 10;
                        root.syncAngle();
                    }
                    HubFocusRing { shown: root.focusedItem === earlier }
                }
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.controlLarge * 2
                    horizontalAlignment: Text.AlignHCenter
                    role: 'body'
                    font.features: { 'tnum': 1 }
                    color: Theme.tokens.text
                    text: root.angleShift === 0 ? root.t('In sync') : root.t('{seconds} s', { seconds: (root.angleShift > 0 ? '+' : '−') + Math.abs(root.angleShift).toFixed(1) })
                }
                PentadButton {
                    iconRasterScale: root.zoom
                    id: later
                    width: Metrics.controlMedium
                    restFill: Theme.tokens.surfaceOverlay
                    iconSource: root.icon('media/add')
                    accessibleName: root.t('Their clip a tenth of a second later')
                    onClicked: {
                        root.angleShift = Math.round((root.angleShift + 0.1) * 10) / 10;
                        root.syncAngle();
                    }
                    HubFocusRing { shown: root.focusedItem === later }
                }
            }
        }

        // Words under the picture of a vertical video.
        PentadTextField {
            id: titleField
            width: parent.width
            maximumLength: Rules.TITLE_MAX
            placeholderText: root.t('Title for vertical videos')
        }

        // What to make of it.
        Flow {
            width: parent.width
            spacing: Metrics.space2
            PentadButton {
                iconRasterScale: root.zoom
                id: saveButton
                variant: 'primary'
                leadingIcon: root.icon('tools/content-cut')
                text: root.t('Save trimmed')
                enabled: root.length > 0 && !!root.services.jobs && clipAudio.status === "ready"
                onClicked: root.exportAs('trim')
                HubFocusRing { shown: root.focusedItem === saveButton }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: gifButton
                leadingIcon: root.icon('tools/gif-box')
                text: root.t('GIF')
                enabled: root.length > 0 && !!root.services.jobs
                onClicked: root.exportAs('gif')
                HubFocusRing { shown: root.focusedItem === gifButton }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: verticalButton
                leadingIcon: root.icon('tools/aspect-ratio')
                text: root.t('Vertical video')
                enabled: root.length > 0 && !!root.services.jobs && clipAudio.status === "ready"
                onClicked: root.exportAs('vertical')
                HubFocusRing { shown: root.focusedItem === verticalButton }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: wholeButton
                leadingIcon: root.icon('tools/aspect-ratio')
                text: root.t('Vertical, whole picture')
                enabled: root.length > 0 && !!root.services.jobs && clipAudio.status === "ready"
                onClicked: root.exportAs('verticalWhole')
                HubFocusRing { shown: root.focusedItem === wholeButton }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: shareButton
                leadingIcon: root.icon('tools/compress')
                text: root.t('10 MB for chat')
                accessibleName: root.t('Fit in 10 MB for Discord and other chats')
                enabled: root.length > 0 && !!root.services.jobs && clipAudio.status === "ready"
                onClicked: root.exportAs('share')
                HubFocusRing { shown: root.focusedItem === shareButton }
            }
            CaptureCopyButton {
                id: copy
                iconRasterScale: root.zoom
                services: root.services
                capturePath: root.path
                allowed: root.canShareSource
                variant: 'quiet'
                accessibleName: root.t('Copy the whole clip')
                HubFocusRing { shown: root.focusedItem === copy }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: phoneButton
                variant: 'quiet'
                visible: PhoneLogic.can(root.phone, 'share')
                leadingIcon: root.icon('devices/smartphone')
                text: root.phoneState === 'sending' ? root.t('Sending…') : root.phoneState === 'sent' ? root.t('Sent') : root.phoneState === 'failed' ? root.t('Not sent') : root.t('To phone')
                accessibleName: root.t('Send this file to {name}', {
                    name: root.phone ? root.phone.name : ''
                })
                enabled: root.canShareSource && root.path !== '' && root.phoneState !== 'sending'
                onClicked: root.sendToPhone()
                HubFocusRing { shown: root.focusedItem === phoneButton }
                Timer {
                    running: root.phoneState === 'sent' || root.phoneState === 'failed'
                    interval: 3000
                    onTriggered: root.phoneState = ''
                }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: linkButton
                variant: 'quiet'
                leadingIcon: root.icon('tools/qr-code-2')
                text: root.t('Phone link')
                accessibleName: root.t('Show a QR code that opens this file on a phone on the same network')
                enabled: root.path !== '' && !!root.replay && root.replay.linkHelper !== '' && (root.linkShown || root.canShareSource)
                onClicked: root.linkShown ? root.replay.stopLink() : root.replay.shareLink(root.path)
                HubFocusRing { shown: root.focusedItem === linkButton }
            }
            PentadButton {
                iconRasterScale: root.zoom
                id: folder
                variant: 'quiet'
                leadingIcon: root.icon('tools/folder-open')
                text: root.t('Show in folder')
                enabled: root.path !== ''
                onClicked: root.folderRequested(root.path)
                HubFocusRing { shown: root.focusedItem === folder }
            }
            // A second press within a few seconds moves the file to the trash.
            PentadButton {
                iconRasterScale: root.zoom
                id: trash
                property bool asking: false
                variant: asking ? 'danger' : 'quiet'
                leadingIcon: root.icon('tools/delete')
                text: asking ? root.t('Move to trash?') : root.t('Delete')
                accessibleName: asking ? root.t('Press again to move this file to the trash') : root.t('Delete')
                enabled: root.path !== ''
                onClicked: {
                    if (!asking) {
                        asking = true;
                        return;
                    }
                    asking = false;
                    if (root.player)
                        root.player.pause();
                    root.deleteRequested(root.path);
                }
                HubFocusRing { shown: root.focusedItem === trash }
                Timer {
                    running: trash.asking
                    interval: 4000
                    onTriggered: trash.asking = false
                }
                Connections {
                    target: root
                    function onPathChanged() {
                        trash.asking = false;
                    }
                }
            }
        }
        PentadText {
            width: parent.width
            visible: root.needsAudioCopy
            role: "caption"
            color: Theme.tokens.textMuted
            wrapMode: Text.Wrap
            text: root.linkShown ? root.t("The current link still shares the original. Stop it, then save an edited copy to share this mix.")
                                  : root.t("Save an edited copy to copy or share this mix without the original audio.")
        }
        // The phone link: a QR code for the file shown now, served on this network for ten minutes.
        Item {
            id: linkPanel
            width: parent.width
            height: visible ? Math.max(linkCode.height, linkWords.implicitHeight) : 0
            visible: root.linkShown
            ContinuousSurface {
                id: linkCode
                visible: root.replay.linkSvg !== ''
                width: visible ? 132 : 0
                height: 132
                extent: Metrics.radiusMedium
                fill: Theme.tokens.textStrong
                Accessible.role: Accessible.Graphic
                Accessible.name: root.t('QR code')
                Image {
                    anchors.fill: parent
                    anchors.margins: Metrics.space2
                    source: root.replay.linkSvg ? 'data:image/svg+xml,' + encodeURIComponent(root.replay.linkSvg) : ''
                    sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
                    fillMode: Image.PreserveAspectFit
                    smooth: false
                    cache: false
                }
            }
            Column {
                id: linkWords
                anchors.left: linkCode.right
                anchors.leftMargin: linkCode.visible ? Metrics.space4 : 0
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space2
                PentadText {
                    width: parent.width
                    role: 'section'
                    font.weight: Font.DemiBold
                    color: Theme.tokens.textStrong
                    text: root.linkTitle
                }
                PentadText {
                    width: parent.width
                    role: 'body'
                    color: Theme.tokens.textMuted
                    wrapMode: Text.Wrap
                    text: root.linkDetail
                }
                PentadText {
                    width: parent.width
                    visible: root.replay.linkUrl !== ''
                    role: 'caption'
                    color: Theme.tokens.textMuted
                    elide: Text.ElideMiddle
                    wrapMode: Text.NoWrap
                    text: root.replay.linkUrl
                }
                PentadButton {
                    iconRasterScale: root.zoom
                    id: stopLink
                    restFill: Theme.tokens.surfaceOverlay
                    leadingIcon: root.icon('close')
                    text: root.replay.linkUrl !== '' ? root.t('Stop sharing') : root.t('Close')
                    onClicked: root.replay.stopLink()
                    HubFocusRing { shown: root.focusedItem === stopLink }
                }
            }
        }
        // What is being made of this clip, and what is ready.
        ClipExports {
            id: exports
            zoom: root.zoom
            width: parent.width
            services: root.services
            path: root.path
            focusedItem: root.focusedItem
            onWatchRequested: path => root.watchRequested(path)
            onFolderRequested: path => root.folderRequested(path)
        }
        PentadText {
            width: parent.width
            visible: text !== ''
            role: 'body'
            color: Theme.tokens.textMuted
            text: root.padHelp
        }
        PentadText {
            width: parent.width
            visible: root.length > Rules.GIF_MAX_SECONDS
            role: 'caption'
            color: Theme.tokens.textMuted
            text: root.t('A GIF is best under {count} s; longer ones get large.', {
                count: Rules.GIF_MAX_SECONDS
            })
        }
    }
}
