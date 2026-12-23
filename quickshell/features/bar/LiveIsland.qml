import QtQuick
import qs.components
import qs.theme
import '../media'
import '../../logic/media.mjs' as MediaLogic
import '../../logic/playback-clock.mjs' as PlaybackClock
import '../../logic/lyrics.mjs' as LyricsLogic
import '../../logic/artwork.mjs' as Artwork
import '../../logic/island-activities.mjs' as IslandLogic
import '../../logic/center-panel.mjs' as CenterLogic

Item {
    id: root
    required property var services
    property string outputId: ''
    property string consumerId: 'island:' + outputId
    property bool initialized: false
    property var acquiredServices: null
    property string acquiredConsumerId: ''
    IslandActivityState {
        id: activityState
        services: root.services
        outputId: root.outputId
        recordingVisible: root.visible && ((!!root.activity && root.activity.kind === 'recording')
            || (!!root.sideActivity && root.sideActivity.kind === 'recording'))
        text: root.text
        plural: root.plural
        takesNotices: root.takesNotices
        noticeHeld: root.islandHovered || root.replying
        onTransientArrived: if (!Motion.reducedMotion && !root.holding) arrival.restart()
    }
    // While it is on screen the island takes the notifications that are not important: they drop out
    // of it, and the corner under the bar shows only important ones (services.activity.noticeOutputs,
    // read by NotificationPopupHost).
    // A bar that hides (for a game, or by itself) leaves them to the corner, which stays in sight.
    readonly property bool barMayHide: (!!services.gameMode && services.gameMode.barHiddenOn === outputId)
        || services.config.documents.layout.barAutoHide === true
    readonly property bool takesNotices: visible && outputId !== '' && !barMayHide
    onTakesNoticesChanged: publishNotices(takesNotices)
    function publishNotices(taking) {
        if (!services.activity || services.activity.noticeOutputs === undefined || !outputId) return;
        const next = Object.assign({}, services.activity.noticeOutputs);
        if (taking) next[outputId] = true;
        else delete next[outputId];
        services.activity.noticeOutputs = next;
    }
    // A reply typed into the card: the card takes the keyboard until it is sent or put away.
    property bool replying: false
    onReplyingChanged: {
        if (replying) {
            if (!holding) { holding = true; heldSlots = liveSlots; }
        } else if (!islandHovered) {
            holding = false;
            heldSlots = null;
        }
    }
    readonly property var unseen: activityState.unseen
    readonly property alias panelActivities: activityState.panelActivities
    onPanelActivitiesChanged: activityState.publishProcesses()
    // Used by the showcase fixture to produce a recording with a known elapsed time.
    property alias areaRecordingSince: activityState.areaRecordingSince
    property alias activityNow: activityState.activityNow
    readonly property var mediaState: services.media.state
    // The island has two places: the main island and a small bubble beside it. Music keeps the main
    // island and the most important activity becomes the bubble; without music the first activity is the
    // main island and the next one the bubble (logic/island-activities.mjs islandSlots).
    readonly property bool musicReady: mediaState.kind === 'ready' && !!mediaState.value.current
    readonly property var liveSlots: IslandLogic.islandSlots(activityState.liveActivities, musicReady)
    // While the pointer rests on the island, a new activity waits instead of reshaping the island under
    // the click: the island keeps what it showed, the bubble included, and swells as if pressed from
    // inside; the change lands once the pointer leaves. Ticking numbers (time, percent) still update.
    property var heldSlots: null
    property bool holding: false
    onIslandHoveredChanged: {
        if (!islandHovered) hoverPart = '';
        // A reply being typed keeps what the card shows, wherever the pointer goes.
        if (replying) return;
        holding = islandHovered;
        heldSlots = islandHovered ? liveSlots : null;
    }
    // Nothing is held until heldSlots is set: between the two assignments above, holding is already true.
    readonly property bool changeWaiting: holding && heldSlots !== null && IslandLogic.slotsKey(liveSlots) !== IslandLogic.slotsKey(heldSlots)
    // The held slots keep their shape; their numbers come from the live ones while the shape matches.
    readonly property var slots: !changeWaiting ? liveSlots : heldSlots
    readonly property var activity: slots.main
    readonly property var sideActivity: slots.side
    readonly property var activityView: IslandLogic.activityPresentation(activity, text, plural)
    readonly property var sideView: IslandLogic.activityPresentation(sideActivity, text, plural)
    readonly property var player: !activity && mediaState.kind === 'ready' ? mediaState.value.current : null
    readonly property bool pill: !!player || !!activity
    function text(source, args) { return typeof services.text === 'function' ? services.text(source, args) : source }
    function plural(count, one, other, args) {
        return typeof services.plural === 'function' ? services.plural(count, one, other, args)
            : (count === 1 ? one : other).replace('{count}', count);
    }
    // A passing event lands with a small nudge of the island, so the eye catches it.
    property real arrivalScale: 1
    SequentialAnimation {
        id: arrival
        NumberAnimation { target: root; property: 'arrivalScale'; to: 1.06; duration: Motion.fastEffects / 2; easing.type: Motion.easeEnter }
        PentadSpatialAnimation { target: root; property: 'arrivalScale'; to: 1 }
    }
    readonly property bool playing: !!player && player.playback === 'playing'
    readonly property var players: mediaState.kind === 'ready' ? mediaState.value.players || [] : []
    readonly property bool canCycle: !!player && players.length > 1
    readonly property int playerIndex: player ? players.findIndex(function(item) { return item.id === player.id }) : -1
    // Source switching feedback: the track slides in from the scroll direction and the
    // artist line names the new source for a moment.
    property int switchDirection: 1
    property real switchProgress: 1
    property real wheelPending: 0
    readonly property bool sourceHintVisible: sourceHint.running && canCycle
    readonly property bool karaoke: services.activity.karaoke && !!player
    readonly property bool menuOpen: services.popups.isOpen('activity', outputId)
    // The notch: while the island's panel is open the island widens to the panel's width (the panel says
    // it on services.activity.notchWidth) and steps aside for the notch's row, which the panel draws over
    // it. The bubble joins the row, so it folds away.
    readonly property real askedNotchWidth: services.activity && services.activity.notchWidth > 0 ? services.activity.notchWidth : 0
    property real notchWidth: 0
    onAskedNotchWidthChanged: if (askedNotchWidth > 0) notchWidth = askedNotchWidth
    readonly property bool notchOpen: menuOpen && askedNotchWidth > 0 && !expanded
    // The island follows its own output's notch (CenterPanel lead), so it makes room and gives its face
    // away in step with the card instead of on a clock of its own.
    readonly property real notchProgress: !expanded && services.activity && services.activity.notchOutput === outputId
        ? Math.max(0, Math.min(1, services.activity.notchLead || 0)) : 0
    // The room this island has made for its notch's row, for the panel that draws the row over it.
    Binding {
        target: root.services.activity
        property: 'notchRoom'
        when: !!root.services.activity && root.services.activity.notchRoom !== undefined && root.services.activity.notchOutput === root.outputId
        value: root.implicitWidth
        restoreMode: Binding.RestoreNone
    }
    // Important notifications (logic/important.mjs): their light is the island's last cell and the
    // notch row's last item; a press on it opens their scene.
    readonly property var importantLight: services.notifications && services.notifications.importantLight
        ? services.notifications.importantLight : null
    readonly property bool importantHidden: !!services.notifications && services.notifications.importantHidden === true
    readonly property var lyricsState: services.lyrics.state
    readonly property var lines: lyricsState.kind === 'ready' ? lyricsState.value.lines : []
    readonly property bool expanded: karaoke && lines.length > 0 && !menuOpen

    // The karaoke overhang lives in its own layer surface on the bar's layer.
    readonly property var inputRegion: null
    readonly property alias overhangSurface: karaokeWindow.surface
    readonly property alias overhangRegion: karaokeWindow.region
    // 0 is the resting pill, 1 the karaoke overhang. One value drives the island width, the overhang
    // depth and the cross-fade, so the island and the overhang grow as one shape.
    readonly property real expandProgress: expandProgressEase.value
    PentadEasedValue { id: expandProgressEase; to: root.expanded ? 1 : 0 }
    readonly property alias karaokeTabTop: karaokeWindow.karaokeTabTop
    readonly property real barHeight: services.config.documents.layout.barHeight
    // The pointer crosses from the bar surface to the overhang surface at the bar's bottom edge; the
    // short grace keeps that crossing from reading as a leave.
    readonly property bool pointerInside: hover.hovered || expandedHover.hovered || dropWindow.hovered || sideHover.hovered
    property bool islandHovered: false
    onPointerInsideChanged: {
        if (pointerInside) { hoverGrace.stop(); islandHovered = true; }
        else if (expanded || dropProgress > 0) hoverGrace.restart();
        else islandHovered = false;
    }
    Timer { id: hoverGrace; interval: 120; onTriggered: root.islandHovered = root.pointerInside }
    // Which place the pointer is on: 'main', 'side', or '' off the island. On the card below the bar it
    // stays with the place the card belongs to.
    property string hoverPart: ''
    readonly property string pointerPart: sideHover.hovered ? 'side' : hover.hovered || expandedHover.hovered ? 'main'
        : dropWindow.hovered ? shownDropOwner : ''
    onPointerPartChanged: if (pointerPart) hoverPart = pointerPart
    // A place with the keyboard (the bar's Focus the bar, Super+F2) counts as one under the pointer,
    // so its card drops for the keyboard too.
    property string keyPart: ''
    readonly property bool mainHovered: (islandHovered && hoverPart === 'main') || keyPart === 'main'
    readonly property bool sideHovered: (islandHovered && hoverPart === 'side') || keyPart === 'side'
    function keyFocus(part, focused) {
        if (focused) keyPart = part;
        else if (keyPart === part) keyPart = '';
    }
    // Keys on a place of the island while the bar has the keyboard. Left and Right step between the
    // places (BarFace). Enter runs the card's action when the card has one, else does what a click does;
    // Space always does what a click does; the menu key (or Shift+F10) opens the island's menu.
    function keyPress(event, part) {
        const view = part === 'side' ? sideView : activityView;
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            press(Qt.LeftButton, part, !!view && !!view.action);
        } else if (event.key === Qt.Key_Space) {
            press(Qt.LeftButton, part);
        } else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
            press(Qt.RightButton, part);
        } else {
            return;
        }
        event.accepted = true;
    }
    readonly property real hoverProgress: hoverProgressEase.value
    PentadEasedValue { id: hoverProgressEase; kind: "effects"; to: root.mainHovered ? 1 : 0 }
    readonly property real renderedHeight: implicitHeight
    // Where the island sits in its window. Reading every ancestor's position makes this follow the bar's
    // relayout: expanding widens the island and the bar recentres it.
    readonly property point windowOrigin: {
        let offsets = 0;
        for (let item = root; item; item = item.parent) offsets += item.x + item.y;
        return isFinite(offsets) ? root.mapToItem(null, 0, 0) : Qt.point(0, 0);
    }
    readonly property alias overhangHeight: karaokeWindow.overhangHeight
    readonly property var playbackClock: PlaybackClock.createPlaybackClock()
    property double now: Date.now()
    readonly property real position: playbackClock.at(now) / 1000000
    readonly property int lineIndex: LyricsLogic.activeLyric(lines, position + services.lyrics.offsetMs / 1000)
    readonly property int gap: LyricsLogic.lyricGapSeconds(lines, position, services.lyrics.offsetMs)
    // The card that drops below the bar: a passing event or result shows in it for its moment, and
    // hovering the compact island shows the activity in it. Karaoke owns the overhang while it runs.
    // The card belongs to the main island or to the bubble: the one under the pointer, else the one with
    // a passing event.
    // A notification drops its card at once, like a passing event.
    function passing(item) { return !!item && (item.until !== undefined || item.kind === 'notice' || item.kind === 'notices') }
    readonly property bool transientShown: passing(activity)
    readonly property bool sideTransient: passing(sideActivity)
    // An activity the island says in full (a device that connected) needs no card.
    // Only an activity with something new to say or do grows a capsule; the rest stay in the bar.
    readonly property bool mainDrops: !!activityView && activityView.inline !== true && activityView.drops === true
    readonly property bool sideDrops: !!sideView && sideView.inline !== true && sideView.drops === true
    readonly property string dropOwner: expanded || notchOpen ? ''
        : sideHovered && sideDrops ? 'side'
        : mainHovered && mainDrops ? 'main'
        : transientShown && mainDrops ? 'main'
        : sideTransient && sideDrops ? 'side' : ''
    readonly property var dropActivity: dropOwner === 'side' ? sideActivity : dropOwner === 'main' ? activity : null
    readonly property var dropView: dropOwner === 'side' ? sideView : dropOwner === 'main' ? activityView : null
    property var shownDrop: null
    property string shownDropOwner: ''
    onDropViewChanged: {
        if (dropView) {
            const key = dropOwner + ':' + IslandLogic.activityKey(dropActivity);
            shownDrop = dropView;
            shownDropKey = key;
            shownDropOwner = dropOwner;
        }
    }
    property string shownDropKey: ''
    onShownDropChanged: if (!shownDrop) replying = false
    readonly property real dropProgress: dropProgressEase.value
    PentadEasedValue { id: dropProgressEase; to: root.dropView ? 1 : 0 }
    onDropProgressChanged: if (dropProgress <= 0 && !dropView) { shownDrop = null; shownDropKey = ''; shownDropOwner = '' }
    // Where the card hangs from: always the middle of the island with its bubble, so a card never
    // slides out under the bubble; the bubble it belongs to lights up instead.
    readonly property real dropAnchorWidth: mainWidth + sideRoom
    readonly property real dropAnchorCentre: mainX + (mainWidth + sideRoom) / 2
    readonly property bool sideOwnsCard: shownDropOwner === 'side' && dropProgress > 0
    signal activated()
    // The island's own action, the same from the compact island and from its card's button.
    // `part` says which place was pressed: 'main' (the default) or 'side', the bubble.
    // `direct` (the card's own button) runs the activity's action instead of opening its scene.
    function press(button, part, direct) {
        if (button === Qt.RightButton) { activated(); return; }
        // While the notch is open the island is its row: a press beside the items closes it.
        if (notchOpen && !direct) { activated(); return; }
        const activity = part === 'side' ? sideActivity : root.activity;
        // What runs (a recording, a game, a download, the timer) opens its own scene in the notch, and
        // the player opens the player's; the scene holds the buttons that act on it.
        if (!direct && CenterLogic.opensScene(activity)) openScene(activity.kind);
        else if (!direct && !activity && player) openScene('music');
        else if (!activityState.activate(activity)) activated();
        // What was pressed is done with; what waited behind it may show now.
        holding = false;
        heldSlots = null;
    }
    // Shows a scene in the notch: opens it on that scene, switches in place while it is open on another,
    // and closes it when that scene is already shown.
    function openScene(key) {
        if (!services.activity) { activated(); return; }
        const shown = services.activity.scene || (player ? 'music' : '');
        services.activity.scene = key;
        if (!menuOpen || shown === key) activated();
    }
    function cycleSource(offset) {
        var id = MediaLogic.adjacentPlayerId(players, player ? player.id : '', offset);
        if (!id) return;
        switchDirection = offset < 0 ? -1 : 1;
        switchRequested = true;
        services.media.selectPlayer(id);
    }
    function handleWheel(wheel, part) {
        const activity = part === 'side' ? sideActivity : root.activity;
        const games = !!activity && activity.kind === 'game' && activity.count > 1;
        const sources = part !== 'side' && canCycle;
        if (!sources && !games) { wheel.accepted = false; return; }
        var pixels = wheel.pixelDelta.y || wheel.pixelDelta.x;
        var delta = pixels || wheel.angleDelta.y || wheel.angleDelta.x;
        wheel.accepted = true;
        if (!delta) return;
        if (wheelPending && (wheelPending < 0) !== (delta < 0)) wheelPending = 0;
        wheelPending += delta;
        if (Math.abs(wheelPending) < (pixels ? 40 : 120)) return;
        wheelPending = 0;
        if (games) activityState.cycleGames(delta < 0 ? 1 : -1);
        else cycleSource(delta < 0 ? 1 : -1);
    }
    // The island hugs what it shows: the idle logo, the player at its fixed width, or an activity at the
    // width of its row. The resting size springs between states; the karaoke overhang grows from it.
    readonly property real activityWidth: Math.min(activityRow.maximumWidth, activityRow.implicitWidth)
    // Its sizes and its parts' coming and going follow on springs stepped with the screen's frames.
    readonly property real restWidth: restWidthSpring.value
    PentadSpringValue { id: restWidthSpring; to: root.player ? 240 : root.activity ? root.activityWidth : Metrics.logo; rest: 0.05 }
    // Under a transparent bar the island sits in its capsule one layer padding in from the edge, at
    // the height of every inner capsule on that bar (the logo's, the telemetry's, the tools').
    readonly property real restHeight: restHeightEase.value
    PentadEasedValue { id: restHeightEase; speed: 'fast'; to: root.pill && root.services.config.documents.layout.barTransparent !== true ? Metrics.space6 : Metrics.logo }
    // 1 while the island is a capsule (player or activity), 0 while it is the idle logo.
    readonly property real pillShown: pillShownEase.value
    PentadEasedValue { id: pillShownEase; kind: "effects"; to: root.pill ? 1 : 0 }
    readonly property real pillWidth: restWidth + (karaokeWindow.expandedWidth - restWidth) * expandProgress
    readonly property real mainWidth: pillWidth + (Math.max(pillWidth, notchWidth) - pillWidth) * notchProgress
    // The bubble sits to the right of the main island and the pair is centred in the bar together, so the
    // main island slides left by half the bubble's room when one comes.
    readonly property real sideGap: Metrics.space2
    property real sideRestWidth: Metrics.space6
    Binding {
        target: root
        property: 'sideRestWidth'
        when: !!root.sideView
        value: Math.max(Metrics.space6, Math.min(sideRow.maximumWidth, sideRow.implicitWidth))
        restoreMode: Binding.RestoreNone
    }
    readonly property real sideWidth: sideWidthSpring.value
    PentadSpringValue { id: sideWidthSpring; to: root.sideRestWidth; rest: 0.05 }
    readonly property real sideProgress: sideSpring.value
    PentadSpringValue { id: sideSpring; to: root.sideView && !root.notchOpen ? 1 : 0 }
    // The bubble is gone by a third of the notch's lead, before the row spreads over its place.
    // Its room goes with it: left to fold on its own clock, it pushed the bar's neighbours too far out and back.
    readonly property real sideShown: Math.min(sideProgress, Math.max(0, 1 - 3 * notchProgress))
    readonly property real sideRoom: (sideGap + sideWidth) * sideShown
    readonly property real mainX: 0
    readonly property real sideX: mainX + mainWidth + sideGap
    // The light stands after everything else, at the island's end; while the notch is open its row holds it.
    readonly property real lightProgress: lightSpring.value
    PentadSpringValue { id: lightSpring; to: !!root.importantLight && root.importantLight.visible && !root.notchOpen ? 1 : 0 }
    readonly property real lightWidth: Math.max(Metrics.space6, lightCell.width + Metrics.space1 * 2)
    readonly property real lightRoom: (sideGap + lightWidth) * Math.min(lightProgress, Math.max(0, 1 - 3 * notchProgress))
    readonly property real lightX: mainX + mainWidth + sideRoom + sideGap
    implicitWidth: mainWidth + sideRoom + lightRoom
    implicitHeight: player ? restHeight + (barHeight - restHeight) * expandProgress : restHeight
    function releaseAll() {
        if (!acquiredServices || !acquiredConsumerId) return;
        if (acquiredServices.media) acquiredServices.media.release(acquiredConsumerId);
        if (acquiredServices.lyrics) acquiredServices.lyrics.release(acquiredConsumerId);
        if (acquiredServices.visualizer) acquiredServices.visualizer.release(acquiredConsumerId);
        acquiredServices = null;
        acquiredConsumerId = '';
    }
    function sync() {
        if (!initialized) return;
        if (acquiredServices !== services || acquiredConsumerId !== consumerId) releaseAll();
        if (!services || !services.media || !services.lyrics || !services.visualizer) return;
        if (!consumerId) return;
        acquiredServices = services;
        acquiredConsumerId = consumerId;
        if (visible && player) services.media.acquire(consumerId);
        else services.media.release(consumerId);
        if (visible && karaoke) services.lyrics.acquire(consumerId);
        else services.lyrics.release(consumerId);
        if (visible && playing && !Theme.tokens.reducedMotion) services.visualizer.acquire(consumerId);
        else services.visualizer.release(consumerId);
    }
    onVisibleChanged: sync()
    onPlayerChanged: { playbackClock.sync(player, Date.now()); now = Date.now(); sync() }
    readonly property string playerId: player ? player.id : ''
    property bool switchRequested: false
    onPlayerIdChanged: {
        if (!switchRequested) return;
        switchRequested = false;
        sourceHint.restart();
        if (Theme.tokens.reducedMotion) switchProgress = 1;
        else { switchProgress = 0; switchEnter.restart(); }
    }
    NumberAnimation { id: switchEnter; target: root; property: 'switchProgress'; to: 1; duration: Motion.state; easing.type: Motion.easeStandard }
    Timer { id: sourceHint; interval: 1400 }
    onKaraokeChanged: sync()
    onPlayingChanged: sync()
    onServicesChanged: sync()
    onConsumerIdChanged: sync()
    Connections { target: Theme; function onTokensChanged() { root.sync() } }
    Component.onCompleted: { initialized = true; sync(); activityState.publishProcesses(); publishNotices(takesNotices); }
    Component.onDestruction: { releaseAll(); publishNotices(false); }
    // Karaoke lines follow the playback clock every frame; otherwise a coarse tick is enough.
    FrameAnimation {
        running: root.visible && root.playing && root.expanded && !Theme.tokens.reducedMotion
        onTriggered: root.now = Date.now()
    }
    Timer {
        interval: 1000
        running: root.visible && root.playing && (!root.expanded || Theme.tokens.reducedMotion)
        repeat: true
        onTriggered: root.now = Date.now()
    }
    Item {
        id: mainArea
        x: root.mainX
        width: root.mainWidth
        height: root.height
        MouseArea {
            cursorShape: Qt.PointingHandCursor
            anchors.fill: parent
            objectName: 'island-menu-trigger'
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: IslandLogic.spokenName(root.activityView, root.player, root.text)
            Accessible.onPressAction: root.press(Qt.LeftButton, 'main')
            Keys.onPressed: function(event) { root.keyPress(event, 'main') }
            onActiveFocusChanged: root.keyFocus('main', activeFocus)
            // While recording or in a focus session, the island is the stop button, as its hover state says.
            // A right click always opens the island's menu (the music card and the sound mix), so a game
            // waiting in the background still reaches its levels.
            onPressed: function(mouse) { root.press(mouse.button, 'main') }
            onWheel: function(wheel) { root.handleWheel(wheel, 'main') }
        }
    }
    // The pointer on any part of the island, its own controls included: the hover handler sits on the
    // root, the parent of everything the island draws, so the player's buttons that appear under the
    // pointer never take the hover away from it. The bubble is told apart by its own handler.
    HoverHandler { id: hover; blocking: false }
    HoverHandler {
        id: expandedHover
        parent: root.overhangSurface
        enabled: root.expanded
        blocking: false
    }
    // Everything the island draws in the bar. While a change waits under the pointer the face swells and
    // trembles a little, like a bubble about to burst; it never changes size for the layout.
    readonly property real pressure: pressureEase.value
    PentadEasedValue { id: pressureEase; speed: 'fast'; to: root.changeWaiting ? 1 : 0 }
    property real trembling: 0
    NumberAnimation on trembling {
        running: root.changeWaiting && root.visible && !Motion.reducedMotion
        loops: Animation.Infinite
        from: 0
        to: 2 * Math.PI
        duration: Motion.slowSpatial / 2
        onStopped: root.trembling = 0
    }
    Item {
        id: face
        objectName: 'island-face'
        readonly property var stereoBands: {
            const frame = root.services.visualizer && root.services.visualizer.state;
            return frame && frame.kind === 'ready' && frame.value ? frame.value : ({});
        }
        // Under the notch's row the island's own controls must not answer, though they are not seen.
        enabled: !root.notchOpen
        // The island's own face gives way in the first half of the notch's change and the row comes in
        // the second, so the two never show through each other.
        opacity: Math.max(0, 1 - 2 * root.notchProgress)
        visible: opacity > 0
        x: root.mainX
        width: root.mainWidth
        height: root.height
        transform: Scale {
            origin.x: face.width / 2
            origin.y: face.height / 2
            xScale: 1 + root.pressure * (0.05 + 0.012 * Math.sin(root.trembling))
            yScale: 1 + root.pressure * (0.08 - 0.02 * Math.sin(root.trembling))
        }
        Rectangle {
            objectName: 'island-capsule'
            anchors.fill: parent
            radius: Metrics.radiusPill
            color: root.mainHovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
            border.width: 0
            scale: root.transientShown ? root.arrivalScale : 1
            opacity: root.pillShown * (1 - root.expandProgress)
            visible: opacity > 0
            Behavior on color { ColorAnimation { duration: Motion.state } }
        }
        PentadLogo {
            objectName: 'idle-logo'
            anchors.centerIn: parent
            width: Metrics.logo
            height: Metrics.logo
            pixelSize: Metrics.logo
            accessibleName: root.unseen.count > 0
                ? root.plural(root.unseen.count, '{count} new result', '{count} new results') : root.text('Pentad activity')
            opacity: 1 - root.pillShown
            scale: 0.6 + 0.4 * opacity
            visible: opacity > 0
            // The unseen-results mark sits on the logo's upper trailing corner.
            Rectangle {
                objectName: 'island-unseen-mark'
                readonly property bool failed: root.unseen.failed > 0
                visible: root.unseen.count > 0
                width: failed ? 12 : 8
                height: width
                radius: width / 2
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: failed ? -3 : -1
                anchors.topMargin: failed ? -3 : -1
                color: failed ? Theme.tokens.error : Theme.tokens.success
                // "!" drawn as a stroke and a dot, so it stays crisp at this size.
                Rectangle {
                    visible: parent.failed
                    x: (parent.width - width) / 2
                    y: 2
                    width: 2
                    height: 5
                    radius: width / 2
                    color: Theme.tokens.surface
                }
                Rectangle {
                    visible: parent.failed
                    x: (parent.width - width) / 2
                    y: parent.height - 4
                    width: 2
                    height: 2
                    radius: width / 2
                    color: Theme.tokens.surface
                }
            }
        }
        IslandActivity {
            id: activityRow
            anchors.fill: parent
            clip: true
            presentation: root.activityView
            progressAccessibleName: root.text("In progress")
            hovered: root.mainHovered
            maximumWidth: 320
            scale: root.transientShown ? root.arrivalScale : 1
            visible: active
        }
        Item {
            objectName: 'left-channel-equalizer'
            x: 8
            width: 20
            height: parent.height
            opacity: 1 - root.expandProgress
            visible: !!root.player && opacity > 0
            IslandChannelBars {
                objectName: 'stereo-equalizer-left'
                levels: face.stereoBands.left || []
                restingHeights: [5, 9, 12, 7]
                playing: root.playing
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                opacity: 1 - root.hoverProgress
                visible: opacity > 0
                transform: Translate { x: -6 * root.hoverProgress }
            }
        }
        Item {
            objectName: 'right-channel-equalizer'
            anchors.right: parent.right
            anchors.rightMargin: Metrics.space2
            width: 20
            height: parent.height
            opacity: (1 - root.hoverProgress) * (1 - root.expandProgress)
            visible: !!root.player && opacity > 0
            IslandChannelBars {
                objectName: 'stereo-equalizer-right'
                levels: face.stereoBands.right || []
                restingHeights: [7, 12, 9, 5]
                playing: root.playing
                anchors.centerIn: parent
            }
        }
        Row {
            objectName: 'island-hover-controls'
            anchors.right: parent.right
            anchors.rightMargin: Metrics.space2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            opacity: root.hoverProgress * (1 - root.expandProgress) * (1 - root.notchProgress)
            visible: !!root.player && !root.expanded && !root.notchOpen && opacity > 0
            transform: Translate { x: 8 * (1 - root.hoverProgress) }
            MediaButton { diameter: 24; glyphPixelSize: 16; text: 'Previous'; glyph: 'skip_previous'; enabled: !!root.player && root.player.canPrevious; onClicked: root.services.media.command(root.player.id, 'previous') }
            MediaButton {
                diameter: 26; glyphPixelSize: 18
                prominent: true
                text: root.playing ? 'Pause' : 'Play'
                glyph: root.playing ? 'pause' : 'play_arrow'
                enabled: !!root.player && root.player.canPlayPause
                onClicked: root.services.media.command(root.player.id, 'play-pause')
            }
            MediaButton { diameter: 24; glyphPixelSize: 16; text: 'Next'; glyph: 'skip_next'; enabled: !!root.player && root.player.canNext; onClicked: root.services.media.command(root.player.id, 'next') }
        }
        Column {
            objectName: 'island-track-info'
            anchors.verticalCenter: parent.verticalCenter
            x: 36 - 22 * root.hoverProgress
            width: Math.max(0, face.width - x - 36 - 54 * root.hoverProgress)
            // The marquee clips, so its box keeps the full glyph height; overlap the boxes instead.
            spacing: -3
            opacity: root.switchProgress * (1 - root.expandProgress)
            visible: !!root.player && opacity > 0
            transform: Translate { x: 14 * root.switchDirection * (1 - root.switchProgress) }
            PentadMarquee {
                width: parent.width
                height: 17
                text: root.player ? root.player.title || root.player.name : ''
                // A long title drifts by slowly while the track plays and rests on its start, ending in an
                // ellipsis, between passes; hovering scrolls it at once.
                marqueeEnabled: !root.menuOpen && (root.mainHovered || root.playing)
                restDuration: root.mainHovered ? 600 : 4000
                xAlign: 0.5 * (1 - root.hoverProgress)
                fontSize: 13
                color: Theme.tokens.text
            }
            Text {
                textFormat: Text.PlainText
                x: (parent.width - width) * 0.5 * (1 - root.hoverProgress)
                width: Math.min(implicitWidth, parent.width)
                height: 13
                objectName: 'island-artist-or-source'
                text: !root.player ? ''
                    : root.sourceHintVisible ? Artwork.formatPlayerName(root.player.name) + '  ' + (root.playerIndex + 1) + '/' + root.players.length
                    : root.player.artist || 'Unknown artist'
                color: Theme.tokens.textMuted
                font.family: Theme.tokens.fontFamily
                font.pixelSize: 10
                renderType: Text.NativeRendering
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
        }
    }
    // The bubble: a second activity beside the main island, drawn like the compact island. It grows out
    // of the main island's edge, swells with it while a change waits, and has its own card below the bar.
    Item {
        id: sideArea
        objectName: 'island-side'
        x: root.sideX
        width: root.sideWidth
        height: Metrics.space6
        anchors.verticalCenter: parent.verticalCenter
        opacity: root.sideShown
        visible: opacity > 0
        transform: [
            Scale {
                origin.x: 0
                origin.y: sideArea.height / 2
                xScale: 0.6 + 0.4 * root.sideShown
                yScale: 0.6 + 0.4 * root.sideShown
            },
            Scale {
                origin.x: sideArea.width / 2
                origin.y: sideArea.height / 2
                xScale: 1 + root.pressure * (0.05 + 0.012 * Math.sin(root.trembling))
                yScale: 1 + root.pressure * (0.08 - 0.02 * Math.sin(root.trembling))
            }
        ]
        Rectangle {
            objectName: 'island-side-capsule'
            anchors.fill: parent
            radius: Metrics.radiusPill
            color: root.sideHovered || root.sideOwnsCard ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
            scale: root.sideTransient ? root.arrivalScale : 1
            Behavior on color { ColorAnimation { duration: Motion.state } }
        }
        IslandActivity {
            id: sideRow
            objectName: 'island-side-activity'
            anchors.fill: parent
            clip: true
            presentation: root.sideView
            progressAccessibleName: root.text("In progress")
            hovered: root.sideHovered
            maximumWidth: 160
            scale: root.sideTransient ? root.arrivalScale : 1
            visible: active
        }
        MouseArea {
            cursorShape: Qt.PointingHandCursor
            anchors.fill: parent
            objectName: 'island-side-trigger'
            enabled: !!root.sideActivity
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            activeFocusOnTab: enabled
            Accessible.role: Accessible.Button
            Accessible.name: IslandLogic.spokenName(root.sideView, null, root.text)
            Accessible.onPressAction: root.press(Qt.LeftButton, 'side')
            Keys.onPressed: function(event) { root.keyPress(event, 'side') }
            onActiveFocusChanged: root.keyFocus('side', activeFocus)
            onPressed: function(mouse) { root.press(mouse.button, 'side') }
            onWheel: function(wheel) { root.handleWheel(wheel, 'side') }
        }
        HoverHandler { id: sideHover; blocking: false; enabled: !!root.sideActivity }
    }
    // The light of important notifications: its own small capsule at the island's end, its own button.
    Item {
        id: lightArea
        objectName: 'island-important'
        x: root.lightX
        width: root.lightWidth
        height: Metrics.space6
        anchors.verticalCenter: parent.verticalCenter
        opacity: root.lightProgress
        visible: opacity > 0
        transform: Scale {
            origin.x: 0
            origin.y: lightArea.height / 2
            xScale: 0.6 + 0.4 * root.lightProgress
            yScale: 0.6 + 0.4 * root.lightProgress
        }
        Rectangle {
            anchors.fill: parent
            radius: Metrics.radiusPill
            color: lightHover.hovered ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
            Behavior on color { ColorAnimation { duration: Motion.state } }
        }
        ImportantLight {
            id: lightCell
            anchors.centerIn: parent
            light: root.importantLight
            hidden: root.importantHidden
        }
        MouseArea {
            cursorShape: Qt.PointingHandCursor
            anchors.fill: parent
            objectName: 'island-important-trigger'
            enabled: root.lightProgress > 0
            acceptedButtons: Qt.LeftButton
            activeFocusOnTab: enabled
            Keys.onPressed: function(event) {
                if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space) return;
                root.openScene('important');
                event.accepted = true;
            }
            Accessible.onPressAction: root.openScene('important')
            Accessible.role: Accessible.Button
            Accessible.name: root.importantLight ? root.plural(root.importantLight.count, '{count} important notification', '{count} important notifications') : ''
            onPressed: root.openScene('important')
        }
        HoverHandler { id: lightHover; blocking: false; enabled: root.lightProgress > 0 }
    }
    // Under the open notch the island's own pill gives way to the bar's colour. The notch itself (the
    // row of what runs now, the tab that rises from it and the card under the bar) is one shape drawn
    // above the bar in the bar's window (shell/ActivityStage.qml, features/center/CenterPanel.qml); the
    // island only makes room for it, so the bar's neighbours stand clear of the row.
    Rectangle {
        id: notchFace
        objectName: 'island-notch'
        x: root.mainX
        width: root.mainWidth
        height: root.height
        opacity: Math.max(0, 2 * root.notchProgress - 1)
        visible: root.notchProgress > 0
        // Under a transparent bar the island stays a capsule: the card hangs apart from it.
        radius: root.services.config.documents.layout.barTransparent === true ? root.height / 2
            : root.height / 2 * (1 - root.notchProgress)
        color: Theme.tokens.surface
    }
    IslandKaraokeWindow {
        id: karaokeWindow
        barItem: root
        windowOrigin: root.windowOrigin
        barHeight: root.barHeight
        mainX: root.mainX
        mainWidth: root.mainWidth
        expanded: root.expanded
        expandProgress: root.expandProgress
        hoverProgress: root.hoverProgress
        visible: root.expandProgress > 0 && root.visible
        services: root.services
        player: root.player
        consumerId: root.consumerId
        lines: root.lines
        lineIndex: root.lineIndex
        gap: root.gap
        position: root.position
        text: root.text
        plural: root.plural
        onActivated: root.activated()
        onWheelMoved: wheel => root.handleWheel(wheel, 'main')
    }
    IslandDropWindow {
        id: dropWindow
        barItem: root
        windowOrigin: root.windowOrigin
        barHeight: root.barHeight
        anchorCentre: root.dropAnchorCentre
        anchorWidth: root.dropAnchorWidth
        dropProgress: root.dropProgress
        visible: root.dropProgress > 0 && root.visible
        presentation: root.shownDrop
        replying: root.replying
        onPressed: button => root.press(button, root.shownDropOwner)
        onWheelMoved: wheel => root.handleWheel(wheel, root.shownDropOwner)
        onActionRequested: id => root.cardAction(id)
        onReplySent: message => root.cardAction('send', message)
        onReplyClosed: root.replying = false
    }
    // The card's buttons: its own action runs like a press on the island; Reply opens the field; the
    // rest belong to the notifications (logic/island-activities.mjs cardOf).
    function cardAction(id, message) {
        const part = shownDropOwner;
        const activity = part === 'side' ? sideActivity : root.activity;
        if (id === 'reply') { replying = true; return; }
        if (id === 'primary') { press(Qt.LeftButton, part, true); return; }
        if (id === 'notifications') { activityState.openMissed(); return; }
        if (id === 'send') {
            if (activityState.noticeAction(activity, 'send', message)) replying = false;
            return;
        }
        activityState.noticeAction(activity, id);
    }
}
