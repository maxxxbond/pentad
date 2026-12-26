import QtQuick
import qs.components
import qs.theme
import '../../logic/center-panel.mjs' as CenterLogic
import '../../logic/island-activities.mjs' as IslandLogic

// The island on a side bar: one disc for what runs now (the music, an activity, or the logo at rest)
// and under it a second one for the next activity. A disc says what it is and how far it is; its card
// (IslandEdgeCard) says the rest on hover or when something happens. A press does what it does on the
// top bar's island (LiveIsland).
Item {
    id: root
    objectName: 'island-column'
    required property var services
    required property string outputId
    signal activated()

    readonly property int disc: 32
    readonly property var mediaState: services.media.state
    readonly property bool musicReady: mediaState.kind === 'ready' && !!mediaState.value.current
    readonly property var player: musicReady && !slots.main ? mediaState.value.current : null
    readonly property bool playing: !!player && player.playback === 'playing'
    readonly property var slots: IslandLogic.islandSlots(activityState.liveActivities, musicReady)
    readonly property var mainView: IslandLogic.activityPresentation(slots.main, text, plural)
    readonly property var sideView: IslandLogic.activityPresentation(slots.side, text, plural)
    readonly property bool menuOpen: services.popups.isOpen('activity', outputId)
    readonly property var musicView: player ? { icon: 'media/' + (playing ? 'music-note' : 'pause'), tone: 'text', title: player.title || player.name || '' } : null
    readonly property var importantLight: services.notifications && services.notifications.importantLight ? services.notifications.importantLight : null

    function text(source, args) { return typeof services.text === 'function' ? services.text(source, args) : source }
    function plural(count, one, other, args) {
        return typeof services.plural === 'function' ? services.plural(count, one, other, args)
            : (count === 1 ? one : other).replace('{count}', count);
    }
    IslandActivityState {
        id: activityState
        services: root.services
        outputId: root.outputId
        recordingVisible: root.visible && [root.slots.main, root.slots.side].some(item => !!item && item.kind === 'recording')
        text: root.text
        plural: root.plural
    }
    readonly property var panelActivities: activityState.panelActivities
    onPanelActivitiesChanged: activityState.publishProcesses()

    implicitWidth: disc
    implicitHeight: discs.implicitHeight

    // ---- the card ----
    // The disc under the pointer or with the keyboard, '' for none.
    property string pointed: ''
    readonly property string wanted: menuOpen ? ''
        : pointed === 'side' && drops(sideView) ? 'side' : pointed === 'main' && drops(mainView) ? 'main'
        : edgeCard.hovered && shownPart ? shownPart
        : passing(slots.main) && drops(mainView) ? 'main' : passing(slots.side) && drops(sideView) ? 'side' : ''
    property string shownPart: ''
    property var shownView: null
    readonly property var wantedView: wanted === 'side' ? sideView : wanted === 'main' ? mainView : null
    onWantedViewChanged: if (wantedView) { shownView = wantedView; shownPart = wanted; }
    function drops(view) { return !!view && view.inline !== true && view.drops === true; }
    function passing(activity) { return !!activity && activity.until !== undefined; }
    // The gap between a disc and its card keeps the card for a moment.
    property bool cardOpen: false
    onWantedChanged: {
        if (wanted) { closeDelay.stop(); cardOpen = true; }
        else if (menuOpen) cardOpen = false;
        else closeDelay.restart();
    }
    Timer { id: closeDelay; interval: 120; onTriggered: if (!root.wanted) root.cardOpen = false }
    PentadEasedValue { id: cardProgress; to: root.cardOpen ? 1 : 0 }
    IslandEdgeCard {
        id: edgeCard
        barItem: root
        progress: cardProgress.value
        visible: cardProgress.value > 0 && root.visible && !!root.shownView
        presentation: root.shownView
        onPressed: button => root.press(button, root.shownPart, false)
        onWheelMoved: wheel => root.handleWheel(wheel)
        onActionRequested: id => root.press(Qt.LeftButton, root.shownPart, true)
    }

    // ---- presses, as on the top bar's island ----
    function press(button, part, direct) {
        if (button === Qt.RightButton) { activated(); return; }
        const activity = part === 'side' ? slots.side : slots.main;
        if (!direct && CenterLogic.opensScene(activity)) openScene(activity.kind);
        else if (!direct && !activity && player) openScene('music');
        else if (!activityState.activate(activity)) activated();
    }
    function openScene(key) {
        if (!services.activity) { activated(); return; }
        const shown = services.activity.scene || (player ? 'music' : '');
        services.activity.scene = key;
        if (!menuOpen || shown === key) activated();
    }
    property real wheelPending: 0
    function handleWheel(wheel) {
        wheel.accepted = true;
        wheelPending += wheel.angleDelta.y;
        if (Math.abs(wheelPending) < 120) return;
        const step = wheelPending < 0 ? 1 : -1;
        wheelPending = 0;
        const activity = slots.main;
        if (activity && activity.kind === 'game' && activity.count > 1) activityState.cycleGames(step);
    }
    function keyPress(event, part) {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) press(Qt.LeftButton, part, false);
        else if (event.key === Qt.Key_Menu) press(Qt.RightButton, part, false);
        else return;
        event.accepted = true;
    }

    component Disc: Item {
        id: slot
        required property string part
        property var view: null
        property bool logo: false
        property string name: ''
        width: root.disc
        height: root.disc
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: pointer.containsMouse ? Theme.tokens.surfaceOverlay : slot.logo ? 'transparent' : Theme.tokens.surfaceRaised
            Behavior on color { ColorAnimation { duration: Motion.state } }
        }
        IslandBadge {
            anchors.centerIn: parent
            visible: !!slot.view
            size: Metrics.space6
            presentation: slot.view
            progressAccessibleName: root.text('In progress')
        }
        PentadLogo {
            objectName: 'idle-logo'
            anchors.centerIn: parent
            visible: slot.logo
            width: Metrics.logo
            height: Metrics.logo
            pixelSize: Metrics.logo
            accessibleName: root.text('Pentad activity')
        }
        MouseArea {
            id: pointer
            objectName: slot.part === 'main' ? 'island-menu-trigger' : 'island-side-trigger'
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: slot.name
            Accessible.onPressAction: root.press(Qt.LeftButton, slot.part, false)
            Keys.onPressed: function(event) { root.keyPress(event, slot.part) }
            readonly property bool pointed: containsMouse || activeFocus
            onPointedChanged: if (pointed) root.pointed = slot.part; else if (root.pointed === slot.part) root.pointed = ''
            onPressed: function(mouse) { root.press(mouse.button, slot.part, false) }
            onWheel: function(wheel) { root.handleWheel(wheel) }
        }
        PentadToolTip {
            visible: pointer.containsMouse && slot.part === 'main' && !!root.player && !root.menuOpen
            sizeMode: 'status'
            text: root.player ? root.player.title || root.player.name || '' : ''
            detail: root.player ? root.player.artist || '' : ''
        }
    }
    Column {
        id: discs
        width: parent.width
        spacing: Metrics.space1
        Disc {
            part: 'main'
            view: root.mainView || root.musicView
            logo: !view
            name: IslandLogic.spokenName(root.mainView, root.player, root.text)
            // Results nobody has seen yet.
            Rectangle {
                objectName: 'island-unseen-mark'
                readonly property var unseen: activityState.unseen
                visible: parent.logo && unseen.count > 0
                width: Metrics.space2
                height: width
                radius: width / 2
                x: parent.width - width - Metrics.space1 / 2
                y: Metrics.space1 / 2
                color: unseen.failed > 0 ? Theme.tokens.error : Theme.tokens.success
            }
        }
        Disc {
            part: 'side'
            visible: !!root.sideView
            view: root.sideView
            name: IslandLogic.spokenName(root.sideView, null, root.text)
        }
        Item {
            objectName: 'island-important'
            visible: !!root.importantLight && root.importantLight.visible === true
            width: root.disc
            height: Metrics.space6
            Rectangle { anchors.fill: parent; radius: height / 2; color: Theme.tokens.surfaceRaised }
            ImportantLight {
                anchors.centerIn: parent
                light: root.importantLight
                hidden: !!root.services.notifications && root.services.notifications.importantHidden === true
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: root.importantLight ? root.plural(root.importantLight.count, '{count} important notification', '{count} important notifications') : ''
                Accessible.onPressAction: root.openScene('important')
                Keys.onPressed: function(event) {
                    if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Space) return;
                    root.openScene('important');
                    event.accepted = true;
                }
                onPressed: root.openScene('important')
            }
        }
    }
    Component.onCompleted: activityState.publishProcesses()
}
