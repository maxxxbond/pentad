import QtQuick
import "../../logic/game-library.mjs" as Library

// One tab of the game hub (GameHubView.qml) and the focus that a gamepad or the arrow keys move
// through it. `rows` lists the tab's focusable items row by row; an item is a button (PentadButton)
// or anything else with a `clicked` signal. GameHubView passes every command to command().
Item {
    id: tab
    required property var services
    // Whether the hub shows on screen; a tab loads its data when it does.
    property bool presented: false
    property var rows: []
    property int focusRow: 0
    property int focusCol: 0
    readonly property var lengths: rows.map(row => Array.isArray(row) ? row.filter(Boolean).length : 0)
    readonly property var focusedItem: {
        const spot = Library.clampFocus(lengths, { row: focusRow, col: focusCol });
        return spot.row < 0 ? null : rows[spot.row].filter(Boolean)[spot.col] || null;
    }
    // X on a gamepad.
    signal secondary
    // B or Esc inside the tab: return true when the tab went back a step itself (an editor closed).
    property var backHandler: null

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
                return;
            }
        }
    }
    function command(name) {
        if (name === 'up' || name === 'down' || name === 'left' || name === 'right') {
            const spot = Library.moveFocus(lengths, Library.clampFocus(lengths, { row: focusRow, col: focusCol }), name);
            focusRow = spot.row;
            focusCol = spot.col;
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
