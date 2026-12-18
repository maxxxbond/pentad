import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

// The line at the bottom of the Stash: Enter keeps the draft as a note (or a link, when it is
// one), Shift+Enter starts a new line, and "+" opens the desktop's file chooser. The draft lives
// in services.stash, so it survives a switch between the overlay and the window.
Item {
    id: root
    required property var services
    property string pendingId: ''
    property string sidebarOutput: ''
    readonly property alias input: field
    readonly property alias scroller: scroll
    implicitHeight: Math.max(add.height, box.height)

    function submit() {
        const draft = root.services.stash.draft;
        if (!draft.trim() || root.pendingId) return false;
        root.pendingId = root.services.shelf.addNote(draft) || '';
        return root.pendingId !== '';
    }

    // The overlay is a layer above normal windows and would cover the portal chooser, so it
    // steps aside while the chooser is open. Locals keep the callback valid if this view is gone.
    function pickFiles() {
        const picker = root.services.filePicker;
        if (!picker || typeof picker.pick !== 'function' || picker.busy) return false;
        const stash = root.services.stash, shelf = root.services.shelf;
        const overlay = !root.sidebarOutput && stash.mode === 'overlay';
        if (overlay) stash.hide();
        const started = picker.pick({
            title: root.services.text('Add to Stash'),
            multiple: true,
            outputId: root.sidebarOutput,
            done: function(result) {
                if (overlay) stash.show();
                if (result && result.ok && result.uris && result.uris.length)
                    shelf.addUris(Array.prototype.slice.call(result.uris));
            }
        });
        if (!started && overlay) stash.show();
        return started;
    }

    Connections {
        target: root.services.shelf
        function onCommandFinished(requestId, result) {
            if (requestId !== root.pendingId) return;
            root.pendingId = '';
            if (result.ok) root.services.stash.draft = '';
        }
    }

    // Up to about four lines, then the draft scrolls. The field draws its own surface and insets an
    // unpadded Flickable in it: a TextArea attached to a Flickable keeps the cursor in view, and with
    // no padding its scroll-to-cursor rests at the top instead of a padding's width below it.
    ContinuousSurface {
        id: box
        anchors.left: parent.left
        anchors.right: add.left
        anchors.rightMargin: Metrics.space2
        anchors.bottom: parent.bottom
        height: Math.min(Math.max(36, field.implicitHeight + 16), 116)
        extent: Metrics.radiusMedium
        clipContent: false
        // Same tones as PentadTextField; the edge only for focus that came from the keyboard.
        fill: field.activeFocus ? Qt.tint(Theme.tokens.surfaceRaised, Theme.tokens.layerHover)
            : field.hovered ? Qt.tint(Theme.tokens.surfaceRaised, Theme.tokens.layerHover) : Theme.tokens.surfaceRaised
        edge: field.keyboardFocus ? Theme.tokens.accent : 'transparent'
        edgeWidth: Metrics.focusRing
        Flickable {
            id: scroll
            x: 12
            y: 8
            width: box.width - 24
            height: box.height - 16
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            TextArea.flickable: TextArea {
                id: field
                objectName: 'stash-composer-input'
                // TextArea has no visualFocus: the edge follows focus that arrived from the keyboard.
                readonly property bool keyboardFocus: activeFocus && (focusReason === Qt.TabFocusReason
                    || focusReason === Qt.BacktabFocusReason || focusReason === Qt.ShortcutFocusReason)
                text: root.services.stash.draft
                onTextChanged: if (root.services.stash.draft !== text) root.services.stash.draft = text
                placeholderText: root.services.text('Note or link')
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                color: Theme.tokens.text
                placeholderTextColor: Theme.tokens.textMuted
                selectionColor: Theme.tokens.accent
                selectedTextColor: Theme.tokens.surface
                font.family: Theme.tokens.fontFamily
                font.pixelSize: Metrics.textBody
                padding: 0
                background: null
                Accessible.name: placeholderText
                Keys.onPressed: event => {
                    if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter) return;
                    if (event.modifiers & Qt.ShiftModifier) return;
                    root.submit();
                    event.accepted = true;
                }
            }
        }
    }
    PentadButton {
        id: add
        objectName: 'stash-composer-add'
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: 36
        controlHeight: 36
        iconSize: Metrics.statusIcon
        iconSource: Qt.resolvedUrl('../../assets/icons/material/controls/add-symbolic.svg')
        accessibleName: root.services.text('Add files')
        requestedEnabled: !!root.services.filePicker && !root.services.filePicker.busy
        onClicked: root.pickFiles()
    }
}
