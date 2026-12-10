import QtQuick

// A keyboard stop over a part of the bar that has no focusable control of its own (the logo, the
// window title, the island, the status icons, the clock). It lives on top of the bar and follows
// `cover`, because most parts are Rows that would lay a child out. It takes focus only while the bar
// has the keyboard (Settings → Shortcuts → Focus the bar), so Tab elsewhere never lands here; it
// takes no clicks and draws nothing: BarFace draws one focus ring around whatever has focus.
Item {
    id: root
    property Item cover: null
    property bool armed: false
    property string name: ""
    signal triggered()

    function sync() {
        if (!cover || !parent) return;
        const at = cover.mapToItem(parent, 0, 0);
        x = at.x;
        y = at.y;
        width = cover.width;
        height = cover.height;
    }
    readonly property bool live: armed && !!cover && cover.visible && cover.enabled && cover.width > 0
    visible: live
    activeFocusOnTab: live
    onLiveChanged: sync()
    Timer {
        interval: 120
        repeat: true
        running: root.live
        onTriggered: root.sync()
    }
    Accessible.role: Accessible.Button
    Accessible.name: name
    Accessible.onPressAction: root.triggered()
    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            root.triggered();
            event.accepted = true;
        }
    }
}
