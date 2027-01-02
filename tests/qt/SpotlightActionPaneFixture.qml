pragma ComponentBehavior: Bound
import QtQuick
import qs.shell as Shell
import qs.theme
import '../../quickshell/logic/spotlight-presentation.mjs' as Presentation
import '../../quickshell/logic/spotlight-contributions.mjs' as Contributions

Rectangle {
    id: screen
    width: 288; height: 330
    color: Theme.tokens.surfaceRaised
    property string appearance: 'dark'
    property url fixtureImage
    property string query: ''
    property int epoch: 0
    property int current: 0
    property string invoked: ''
    property bool allowed: true
    readonly property var target: ({ id: 'fixture-file', category: 'file', title: 'Ridgeline.jpg' })
    readonly property var offers: [
        { id:'primary', label:'Open file', shortcut:'Enter' },
        { id:'reveal', label:'Show in folder', shortcut:'Shift+Enter' },
        { id:'copy-path', label:'Copy path', shortcut:'Ctrl+C' },
        { id:'details', label:'Preview', shortcut:'Ctrl+Space' }
    ]
    readonly property var filtered: Contributions.filterActionRows(Contributions.compileActionFilter(Presentation.orderActions(offers, target.category)), query)
    onQueryChanged: { ++epoch; current = filtered.length ? 0 : -1; }
    function resolve() {
        Theme.resolve({ appearance, accent: '#3A937D', fontFamily: 'Geist', reducedMotion: true });
    }
    function capture(row) { return row && allowed ? { id: row.id, epoch } : null; }
    function invoke(receipt) {
        if (allowed && receipt?.epoch === epoch && filtered.some(row => row.id === receipt.id))
            invoked = receipt.id;
    }
    onAppearanceChanged: resolve()
    Component.onCompleted: { resolve(); pane.searchField.forceActiveFocus(Qt.ShortcutFocusReason); }
    QtObject { id: fakeServices; function text(source) { return source; } }
    Shell.SpotlightActionPane {
        id: pane
        anchors.fill: parent
        services: fakeServices
        result: screen.target
        rows: screen.filtered
        query: screen.query
        selection: screen.current
        targetImage: screen.fixtureImage
        targetIcon: Qt.resolvedUrl('../../quickshell/assets/icons/spotlight/image.svg')
        keyLabel: key => key === 'Enter' ? '↵' : key
        capture: row => screen.capture(row)
        onChosen: receipt => screen.invoke(receipt)
        onEdited: text => screen.query = text
        // This fixture verifies real focus and the pane's forwarded Qt key events.
        // Host routing, session and permissions are separately exercised by exact-service tests.
        onKeyPressed: event => {
            if (event.key === Qt.Key_Tab && screen.filtered.length) {
                screen.current = Math.min(screen.filtered.length - 1, screen.current + 1);
            } else if (event.key === Qt.Key_Backtab && screen.filtered.length)
                screen.current = Math.max(0, screen.current - 1);
            else if (event.key === Qt.Key_Return)
                screen.invoke(screen.capture(screen.filtered[screen.current]));
            else return;
            event.accepted = true;
        }
    }
}
