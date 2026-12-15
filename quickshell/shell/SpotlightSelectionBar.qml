import QtQuick
import qs.components
import qs.theme
import '../logic/spotlight-providers.mjs' as Search
import '../logic/stash-view.mjs' as Stash

// A basket of local references for this opening of Spotlight, not a second Stash.
Item {
    id: bar
    objectName: 'spotlight-file-selection'
    required property var services
    readonly property var spotlight: services.spotlight
    readonly property bool writable: !services.preview && !services.safeMode && !!services.shelf?.writable
    property var uris: []
    property string requestId: ''
    readonly property int count: uris.length
    readonly property bool busy: !!requestId
    visible: count > 0
    implicitHeight: add.implicitHeight + Metrics.space2
    function reset() {
        requestId = '';
        uris = [];
    }
    function clear() {
        if (busy) return;
        uris = [];
        spotlight.error = '';
        spotlight.status = '';
    }
    function toggle(result) {
        if (!writable || busy || !spotlight.visible || spotlight.pending || spotlight.page !== 'results') return;
        const uri = Search.selectionUri(result);
        if (!uri) return;
        spotlight.error = '';
        spotlight.status = '';
        if (uris.includes(uri)) uris = uris.filter(item => item !== uri);
        else if (count < 100) uris = uris.concat([uri]);
        else spotlight.error = services.text('Select up to 100 files at a time.');
    }
    function stash() {
        if (!writable || busy || !count || !visible || !spotlight.visible || spotlight.page !== 'results') return;
        spotlight.error = '';
        spotlight.status = '';
        requestId = services.shelf.addUris(uris.slice());
        if (!requestId) spotlight.error = services.text('Could not add this to Stash.');
    }
    Connections {
        target: bar.services.shelf || null
        function onCommandFinished(id, reply) {
            if (!bar.busy || id !== bar.requestId) return;
            bar.requestId = '';
            if (!reply.ok) {
                bar.spotlight.error = Stash.stashFailureText(reply.reason, bar.services.i18n)
                    || bar.services.text('Could not add this to Stash.');
                return;
            }
            bar.uris = [];
            bar.spotlight.status = reply.added?.length === 0 ? bar.services.text('Already in Stash') : bar.services.text('Added to Stash');
        }
    }
    PentadButton {
        id: clearButton
        objectName: 'spotlight-clear-selection'
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        focusPolicy: Qt.NoFocus
        text: bar.services.text('Clear')
        requestedEnabled: !bar.busy
        variant: 'quiet'
        accessibleName: bar.services.text('Clear selection')
        onClicked: bar.clear()
        PentadHint { text: bar.services.text('Clear selection') + ' · Ctrl+Shift+M'; shown: clearButton.hovered }
    }
    PentadButton {
        id: add
        objectName: 'spotlight-stash-selection'
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, Math.max(0, bar.width - clearButton.width - Metrics.space2))
        focusPolicy: Qt.NoFocus
        text: bar.services.text('Add to Stash ({count})', { count: bar.count })
        pending: bar.busy
        requestedEnabled: bar.writable
        variant: 'primary'
        onClicked: bar.stash()
        PentadHint { text: add.text + ' · Ctrl+S'; shown: add.hovered }
    }
}
