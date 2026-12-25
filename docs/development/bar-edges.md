# The bar on any screen edge

Settings → Bar → Position puts the bar at the top, the bottom, the left or the right (`layout.barEdge`, `top` when absent).

| Piece | File |
| --- | --- |
| Where the bar, a menu and a popup stand; the plan of a side bar | `quickshell/logic/bar-edge.mjs` |
| The current edge and what the bar takes from the screen, for everything that keeps clear of it | `quickshell/theme/BarPlace.qml` (`OutputHost` writes it) |
| The top bar | `quickshell/shell/BarWindow.qml` |
| The bar on another edge, and its free menus | `quickshell/shell/EdgeBarWindow.qml`, `EdgeSurface.qml` |
| The column of a side bar | `quickshell/features/bar/BarColumn.qml`, `BarColumnSlot.qml`, `IslandColumn.qml` |

**Top** is the reference: menus grow out of the bar in one drawing. **Bottom** shows the same row (`BarFace`); its menus are cards 8 px above the bar, the side menus on their own sides of the screen. **Left and right** show the same slots in a column 44 px wide: tools and workspaces at the top, telemetry, island and quick tools in the middle, status and clock at the bottom. All menus open next to the bar, and opening one closes the other. On a short screen the quick tools give way first, then the telemetry.

What differs away from the top:

- The window title is left out of a column, and so is any widget wider than the bar. A widget lays itself out for a column when `context.vertical` is true ([create a widget](create-a-widget.md)).
- The island is a disc with its card beside the bar (`IslandEdgeCard`). Karaoke over the bar stays a feature of the top bar.
- Hints are plain labels beside their control, and popovers are cards in line with it.
- The layout editor draws over a top bar, so the bar moves to the top while the editor is open.

New code that opens near the bar or keeps clear of it reads `BarPlace.insets`, never `layout.barHeight` alone.
