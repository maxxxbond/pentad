import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.components
import "../logic/tool-feedback.mjs" as Feedback

// The translation of a picked area (services.desktop.translation), drawn over the place it was read
// from. The text is already on the clipboard; a click on the card copies it again, and Escape or a
// click anywhere else closes it.
PanelWindow {
    id: window
    objectName: "translation-window"
    required property var services
    readonly property var translation: services.desktop.translation
    readonly property string text: translation ? String(translation.text || "") : ""
    property int copySerial: 0
    property bool copyPending: false
    property bool copyFailed: false
    onTranslationChanged: { copySerial++; copyPending = false; copyFailed = false; }
    readonly property var area: translation ? translation.area : null
    readonly property var geometries: Quickshell.screens.map(function(item) {
        return { x: item.x, y: item.y, width: item.width, height: item.height };
    })
    readonly property int target: Feedback.screenFor(area, geometries)
    readonly property int margin: Metrics.space4
    readonly property var placement: target >= 0
        ? Feedback.cardPlacement(area, geometries[target], { height: card.height, margin: margin }) : null

    screen: Quickshell.screens[Math.max(0, target)]
    visible: text !== ""
    onVisibleChanged: {
        services.popups.hostVisibility('translation', visible);
        if (visible) stage.forceActiveFocus();
    }
    Component.onDestruction: services.popups.hostVisibility('translation', false)
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: 'transparent'
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: 'pentad-translation'
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    function close() { services.desktop.closeTranslation(); }
    function copyAgain() {
        if (!visible || copyPending || !text) return;
        const token = ++copySerial;
        copyPending = true;
        copyFailed = false;
        const done = reply => {
            if (window.copySerial !== token || !window.visible || !window.copyPending) return;
            window.copyPending = false;
            if (reply && reply.ok === true) window.close();
            else window.copyFailed = true;
        };
        if (!services.spotlight.copyPlainText(text, done)) done({ ok: false });
    }
    // It takes the keyboard, so a click on another output closes it too.
    OutsideGrab {
        active: window.visible
        windows: [window]
        onCleared: if (window.visible) window.close()
    }
    Item {
        id: stage
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: window.close()
        MouseArea {
            anchors.fill: parent
            onClicked: window.close()
        }
        PentadCard {
            id: card
            fill: Theme.menuFill
            objectName: "translation-card"
            x: window.placement ? window.placement.x : (parent.width - width) / 2
            y: window.placement ? window.placement.y : (parent.height - height) / 2
            width: window.placement ? window.placement.width : Math.min(560, parent.width - 2 * window.margin)
            height: Math.min(content.implicitHeight + 2 * window.margin, parent.height - 2 * window.margin)
            clip: true
            Accessible.role: Accessible.Button
            Accessible.name: window.text
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: window.copyAgain()
            }
            Column {
                id: content
                x: window.margin
                y: window.margin
                width: parent.width - 2 * window.margin
                spacing: Metrics.space2
                PentadText {
                    width: parent.width
                    text: window.services.text(window.copyFailed ? "Could not copy. Try again." : window.copyPending ? "Copying…" : "Translation")
                    role: "caption"
                    color: Theme.tokens.textMuted
                }
                PentadText {
                    objectName: "translation-text"
                    width: parent.width
                    text: window.text
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                }
            }
        }
    }
}
