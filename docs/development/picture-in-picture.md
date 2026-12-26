# Picture in picture

A small live copy of any window that stays on top: a video, a build log, a chat.

| Piece | File |
| --- | --- |
| Places, sizes, limits, and the Hyprland command that keeps a hidden window drawing | `quickshell/logic/pip.mjs` |
| The list of open pictures, `services.pip` | `quickshell/services/PictureInPicture.qml` |
| One picture | `quickshell/features/pip/PipView.qml` |
| One small layer window per picture, namespace `pentad-pip` | `quickshell/shell/PipHost.qml` |

Super+Shift+P (the `pip` action, editable in Settings → Shortcuts) opens a picture of the focused window, or closes the one it has. The app menu on the bar has the same row. A picture opens in the bottom right corner, the next ones above it; at most 4 are kept and the oldest gives way.

- A click goes to the real window, on whatever workspace it is. The picture stays until it is closed.
- A drag moves it and it settles against a near edge. The wheel and the bottom right corner resize it.
- Close shows on hover; a middle click closes too. With the keyboard on it: Enter goes to the window, Escape or Delete closes, the arrows move, + and - resize.

A window is captured only while its picture is open, by the `ScreencopyView` in its own layer window, so closing the picture ends the capture. Hyprland stops drawing windows on hidden workspaces, so an open picture sets the window's `render_unfocused` property and closing it puts it back to `unset`, which leaves the user's own rule in force; `misc:render_unfocused_fps` (15 by default) is the frame rate there. On an output with a fullscreen window the pictures move to the Overlay layer.

Only Hyprland hands single windows to the shell (`services.compositor.capabilities.windowCapture`); elsewhere the shortcut and the menu row are left out. The headless test compositor cannot capture either, so the live picture itself has to be checked on Hyprland.
