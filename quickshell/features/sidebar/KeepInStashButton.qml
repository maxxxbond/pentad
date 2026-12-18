pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import '../../logic/stash-view.mjs' as Stash

// A completed file job can be kept from three surfaces. Wait for the shelf's
// reply before showing a check: enqueueing a write isn't the same as saving it.
PentadButton {
    id: button
    required property var services
    required property var uris
    readonly property var shelf: services ? services.shelf : null
    readonly property string targetKey: JSON.stringify(uris || [])
    readonly property bool feedbackActive: pending || kept || error
    property string requestId: ''
    property bool kept: false
    property string failure: ''
    readonly property string statusText: pending ? services.text('Keeping in Stash…')
        : kept ? services.text('In Stash') : failure

    controlHeight: Metrics.controlSmall
    width: controlHeight
    iconSize: Metrics.panelIcon
    restFill: Theme.tokens.surfaceOverlay
    ink: kept ? Theme.tokens.success : error ? Theme.tokens.error : variantInk
    iconSource: Qt.resolvedUrl('../../assets/icons/material/' + (kept ? 'screenshot/check' : error ? 'screenshot/error' : 'stash/push-pin') + '-symbolic.svg')
    accessibleName: services.text('Keep in Stash')
    Accessible.description: statusText
    requestedEnabled: !!shelf && shelf.writable !== false && !!uris && uris.length > 0
    pending: requestId !== ''
    error: failure !== ''
    onClicked: keep()

    function clear() {
        requestId = '';
        kept = false;
        failure = '';
        feedback.stop();
    }
    function keep() {
        if (!requestedEnabled || pending) return false;
        clear();
        requestId = shelf.addUris(uris) || '';
        if (!requestId) {
            setFailure('');
            return false;
        }
        return true;
    }
    function setFailure(reason) {
        failure = Stash.stashFailureText(reason, services.i18n) || services.text('Could not add this to Stash.');
        feedback.restart();
    }
    onTargetKeyChanged: clear()
    onShelfChanged: clear()
    Connections {
        target: button.pending ? button.shelf : null
        ignoreUnknownSignals: true
        function onCommandFinished(id, reply) {
            if (!button.requestId || id !== button.requestId) return;
            button.requestId = '';
            if (reply && reply.ok === true) {
                button.kept = true;
                feedback.restart();
            } else {
                button.setFailure(reply ? reply.reason : '');
            }
        }
    }
    Timer {
        id: feedback
        interval: button.error ? 4200 : 1800
        onTriggered: button.clear()
    }
    PentadToolTip {
        visible: button.hovered || button.visualFocus
        text: button.statusText || button.accessibleName
    }
}
