import QtQuick
import qs.theme
import "../../logic/game-library.mjs" as Library

// One tab of the game hub (GameHubView.qml) and the focus that a gamepad or the arrow keys move
// through it. `rows` lists the tab's focusable items row by row (the first stop and the order for a
// screen reader); the arrows move by where the items are on screen (Library.spatialMove). An item is
// a button (PentadButton) or anything else with a `clicked` signal; one may also take the arrows
// (nudge) and B (release) while it holds them. GameHubView passes every command to command().
Item {
    id: tab
    required property var services
    // Whether the hub shows on screen; a tab loads its data when it does.
    property bool presented: false
    // How much the hub zooms its 1920×1080 stage on this screen (GameHubView.qml): pictures and icons
    // are drawn that much larger so they stay sharp.
    property real zoom: 1
    // The colours of the hub (GameHubView.qml): the shell's, or grown from the game's art.
    property var tokens: Theme.tokens
    property var rows: []
    property int focusRow: 0
    property int focusCol: 0
    readonly property var lengths: rows.map(row => Array.isArray(row) ? row.filter(Boolean).length : 0)
    readonly property var focusedItem: {
        const spot = Library.clampFocus(lengths, { row: focusRow, col: focusCol });
        return spot.row < 0 ? null : rows[spot.row].filter(Boolean)[spot.col] || null;
    }
    // X on a gamepad, and what it does now for the button hints ('' when nothing).
    signal secondary
    property string secondaryHint: ''
    // B or Esc inside the tab: return true when the tab went back a step itself (an editor closed).
    property var backHandler: null
    // A key press the tab may take before it becomes a hub command (a player's own keys): return
    // true when it used the press.
    property var keyHandler: null

    function t(source, args) {
        return typeof services.text === 'function' ? services.text(source, args) : source;
    }
    // Puts the focus on `item` (a pointer over it, or a tab choosing its first stop).
    function focusOn(item) {
        for (let row = 0; row < rows.length; row++) {
            const col = (rows[row] || []).filter(Boolean).indexOf(item);
            if (col >= 0) {
                focusRow = row;
                focusCol = col;
                return true;
            }
        }
        return false;
    }
    // When rows come or go (a clip's new version, an export's row), the focus stays on the item it
    // was on instead of on its old row and column, which may now hold another button: a press meant
    // for one button must never land on Delete. `shownRows` are the rows as they were: the row and
    // column have not moved yet when the rows change, so they still point into those.
    property var shownRows: []
    onRowsChanged: {
        const before = (shownRows || []).map(row => Array.isArray(row) ? row.filter(Boolean) : []);
        shownRows = rows;
        const spot = Library.clampFocus(before.map(row => row.length), { row: focusRow, col: focusCol });
        const held = spot.row < 0 ? null : before[spot.row][spot.col] || null;
        if (held)
            focusOn(held);
    }
    function command(name) {
        // An item that takes the arrows itself (a trim handle held, a video to wind) gets them first:
        // its nudge(name) returns true when it used the press.
        const held = focusedItem;
        if (held && typeof held.nudge === 'function' && (name === 'up' || name === 'down' || name === 'left' || name === 'right') && held.nudge(name) === true)
            return true;
        if (name === 'back' && held && typeof held.release === 'function' && held.release() === true)
            return true;
        if (name === 'up' || name === 'down' || name === 'left' || name === 'right') {
            // By where the items are on screen, so a move goes where the arrow points even when a
            // row of the list spans several cards or two rows share one line.
            const items = [];
            for (const row of rows)
                for (const item of (Array.isArray(row) ? row : []).filter(Boolean))
                    items.push(item);
            const boxes = items.map(item => {
                if (item.visible === false || !item.width || !item.height) return null;
                const point = item.mapToItem(tab, 0, 0);
                return { x: point.x, y: point.y, width: item.width, height: item.height };
            });
            const next = Library.spatialMove(boxes, items.indexOf(focusedItem), name);
            if (next >= 0 && items[next]) focusOn(items[next]);
            return true;
        }
        if (name === 'accept') {
            const item = focusedItem;
            if (item && item.enabled !== false && item.visible !== false) item.clicked();
            return true;
        }
        if (name === 'secondary') {
            secondary();
            return true;
        }
        if (name === 'back')
            return typeof backHandler === 'function' ? backHandler() === true : false;
        return false;
    }
}
