import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.theme
import "../logic/board-gesture.mjs" as BoardGesture

// Shortcuts that only watch keys: bare Super opens search on release, and the modifier observers
// tell the window switcher when Alt or Super is let go. Every other shortcut is an action of the
// hotkey registry (shell/FeatureShortcuts.qml).
Scope {
    id: root
    required property var services
    function mediaKey(action) {
        const state = services.media.state;
        if (state.kind === 'ready' && state.value.current) services.media.command(state.value.current.id, action);
    }
    GlobalShortcut { appid: 'pentad'; name: 'search-release'; description: 'Search apps on bare Super release'; onReleased: { if (root.services.navigation.bareSuperTap()) root.services.spotlight.toggle(); } }
    GlobalShortcut { appid: 'pentad'; name: 'super-left'; description: 'Observe left Super'; onPressed: root.services.navigation.modifier('Super_L', true); onReleased: root.services.navigation.modifier('Super_L', false) }
    GlobalShortcut { appid: 'pentad'; name: 'super-right'; description: 'Observe right Super'; onPressed: root.services.navigation.modifier('Super_R', true); onReleased: root.services.navigation.modifier('Super_R', false) }
    GlobalShortcut { appid: 'pentad'; name: 'alt-left'; description: 'Observe left Alt'; onPressed: root.services.navigation.modifier('Alt_L', true); onReleased: root.services.navigation.modifier('Alt_L', false) }
    // The media keys of a keyboard, when `pentad setup` takes them over from the shell it replaces.
    GlobalShortcut { appid: 'pentad'; name: 'media-play-pause'; description: 'Play or pause'; onPressed: root.mediaKey('play-pause') }
    GlobalShortcut { appid: 'pentad'; name: 'media-next'; description: 'Next track'; onPressed: root.mediaKey('next') }
    GlobalShortcut { appid: 'pentad'; name: 'media-previous'; description: 'Previous track'; onPressed: root.mediaKey('previous') }
    // Touchpad gestures (Settings → Input → Touchpad) dispatch these; they are not keys of their own.
    GlobalShortcut { appid: 'pentad'; name: 'gesture-board-open'; description: 'Three-finger swipe up: open the Board'; onPressed: root.services.navigation.openOverview() }
    GlobalShortcut { appid: 'pentad'; name: 'gesture-board-close'; description: 'Three-finger swipe down: close the Board'; onPressed: if (root.services.navigation.mode === 'overview') root.services.navigation.cancel() }
    // On a Lua configuration the Board swipe sends its travel instead (logic/input-settings.mjs), and
    // the Board follows the fingers: it opens or closes when they lift, by how far and how fast they went.
    property var boardSwipe: null
    Connections {
        target: root.services.compositor
        function onRawEvent(event) {
            if (!event || event.name !== 'custom') return;
            const parsed = BoardGesture.parseEvent(event.data);
            if (parsed && parsed.gesture === 'board') root.boardEvent(parsed);
        }
    }
    function boardEvent(event) {
        const navigation = root.services.navigation;
        if (event.phase === 'start') {
            boardSettle.stop();
            const open = navigation.mode === 'overview';
            // The window switcher keeps the screen; a Board that cannot open leaves the swipe unanswered.
            if ((!open && navigation.active) || (!open && !navigation.openOverview())) {
                root.boardSwipe = null;
                return;
            }
            root.boardSwipe = BoardGesture.begin(open);
            navigation.boardReveal = open ? 1 : 0;
            return;
        }
        if (!root.boardSwipe || navigation.mode !== 'overview') {
            root.boardSwipe = null;
            return;
        }
        if (event.phase === 'update') {
            root.boardSwipe = BoardGesture.update(root.boardSwipe, event.dy, event.time);
            navigation.boardReveal = BoardGesture.progress(root.boardSwipe);
            return;
        }
        const stays = BoardGesture.settlesOpen(root.boardSwipe, event.cancelled);
        root.boardSwipe = null;
        boardSettle.to = stays ? 1 : 0;
        boardSettle.restart();
    }
    NumberAnimation {
        id: boardSettle
        target: root.services.navigation
        property: 'boardReveal'
        duration: Motion.reducedMotion ? 0 : Motion.mediumDuration
        easing.type: Motion.easeStandard
        onFinished: if (to === 0 && root.services.navigation.mode === 'overview') root.services.navigation.cancel()
    }
    GlobalShortcut { appid: 'pentad'; name: 'alt-right'; description: 'Observe right Alt'; onPressed: root.services.navigation.modifier('Alt_R', true); onReleased: root.services.navigation.modifier('Alt_R', false) }
}
