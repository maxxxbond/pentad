import QtQuick
import Quickshell
import Quickshell.Hyprland

// Shortcuts that only watch keys: bare Super opens search on release, and the modifier observers
// tell the window switcher when Alt or Super is let go. Every other shortcut is an action of the
// hotkey registry (shell/FeatureShortcuts.qml).
Scope {
    id: root
    required property var services
    GlobalShortcut { appid: 'pentad'; name: 'search-release'; description: 'Search apps on bare Super release'; onReleased: { if (root.services.navigation.bareSuperTap()) root.services.spotlight.toggle(); } }
    GlobalShortcut { appid: 'pentad'; name: 'super-left'; description: 'Observe left Super'; onPressed: root.services.navigation.modifier('Super_L', true); onReleased: root.services.navigation.modifier('Super_L', false) }
    GlobalShortcut { appid: 'pentad'; name: 'super-right'; description: 'Observe right Super'; onPressed: root.services.navigation.modifier('Super_R', true); onReleased: root.services.navigation.modifier('Super_R', false) }
    GlobalShortcut { appid: 'pentad'; name: 'alt-left'; description: 'Observe left Alt'; onPressed: root.services.navigation.modifier('Alt_L', true); onReleased: root.services.navigation.modifier('Alt_L', false) }
    // Touchpad gestures (Settings → Input → Touchpad) dispatch these; they are not keys of their own.
    GlobalShortcut { appid: 'pentad'; name: 'gesture-board-open'; description: 'Three-finger swipe up: open the Board'; onPressed: root.services.navigation.openOverview() }
    GlobalShortcut { appid: 'pentad'; name: 'gesture-board-close'; description: 'Three-finger swipe down: close the Board'; onPressed: if (root.services.navigation.mode === 'overview') root.services.navigation.cancel() }
    GlobalShortcut { appid: 'pentad'; name: 'alt-right'; description: 'Observe right Alt'; onPressed: root.services.navigation.modifier('Alt_R', true); onReleased: root.services.navigation.modifier('Alt_R', false) }
}
