import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.theme
import qs.components
import "../logic/tool-feedback.mjs" as Feedback

// Multiple and binary codes require an explicit choice. All scan data stays
// in the desktop service's transient result, not in a file or popup history.
PanelWindow {
    id: window
    objectName: "qr-results-window"
    required property var services
    readonly property var results: services.desktop.qrResults
    readonly property var records: results ? results.records : []
    readonly property int resultToken: results ? results.token : -1
    property int selectedIndex: 0
    onResultTokenChanged: selectedIndex = 0
    readonly property var selected: selectedIndex >= 0 && selectedIndex < records.length
        ? records[selectedIndex] : null
    readonly property var geometries: Quickshell.screens.map(item => ({ x: item.x, y: item.y, width: item.width, height: item.height }))
    readonly property int target: Feedback.screenFor(results ? results.area : null, geometries)
    readonly property int margin: Metrics.space4
    readonly property var placement: target >= 0
        ? Feedback.cardPlacement(results.area, geometries[target], { height: card.height, minWidth: 340, margin: margin }) : null

    screen: Quickshell.screens[Math.max(0, target)]
    visible: results !== null
    onVisibleChanged: {
        services.popups.hostVisibility("qr-results", visible);
        if (visible) choices.forceActiveFocus();
    }
    Component.onDestruction: services.popups.hostVisibility("qr-results", false)
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "pentad-qr-results"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    function close() { services.desktop.closeQrResults(); }
    Connections {
        target: window.services.popups
        function onCapturePreparing() { window.close(); }
    }
    OutsideGrab {
        active: window.visible
        windows: [window]
        onCleared: if (window.visible) window.close()
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: window.close()
        MouseArea { anchors.fill: parent; onClicked: window.close() }

        PentadCard {
            id: card
            objectName: "qr-results-card"
            fill: Theme.menuFill
            x: window.placement ? window.placement.x : (parent.width - width) / 2
            y: window.placement ? window.placement.y : (parent.height - height) / 2
            width: window.placement ? window.placement.width : Math.max(0, Math.min(560, parent.width - 2 * window.margin))
            height: Math.min(content.implicitHeight + 2 * window.margin, Math.max(0, parent.height - 2 * window.margin))
            clip: true
            MouseArea { anchors.fill: parent }
            Column {
                id: content
                x: window.margin
                y: window.margin
                width: parent.width - 2 * window.margin
                spacing: Metrics.space2
                PentadText {
                    width: parent.width
                    text: window.services.text("Choose the code to copy")
                    role: "title"
                    wrapMode: Text.Wrap
                }
                PentadText {
                    width: parent.width
                    text: window.services.text("Nothing has been copied yet.")
                    role: "caption"
                    color: Theme.tokens.textMuted
                    wrapMode: Text.Wrap
                }
                PentadComboBox {
                    id: choices
                    objectName: "qr-result-choice"
                    width: parent.width
                    accessibleName: window.services.text("Scanned code")
                    model: window.records.map((code, index) => ({
                        value: index,
                        label: code.binary
                            ? window.services.text("Code {number} · binary", { number: index + 1 })
                            : window.services.text("Code {number} · {type}", { number: index + 1, type: code.type })
                    }))
                    textRole: "label"
                    valueRole: "value"
                    currentIndex: window.records.length ? window.selectedIndex : -1
                    onActivated: function(index) {
                        window.selectedIndex = index;
                        choices.currentIndex = Qt.binding(() => window.records.length ? window.selectedIndex : -1);
                    }
                }
                PentadText {
                    width: parent.width
                    text: window.selected && window.selected.binary
                        ? window.services.text("Binary data (Base64)") : window.services.text("Decoded text")
                    role: "caption"
                    color: Theme.tokens.textMuted
                }
                PentadScrollView {
                    id: codePreview
                    width: parent.width
                    height: Math.max(Metrics.controlLarge, Math.min(180, window.height - 15 * Metrics.space4))
                    contentWidth: availableWidth
                    PentadText {
                        width: codePreview.availableWidth
                        text: window.selected
                            ? !window.selected.binary && /^WIFI:/i.test(window.selected.text)
                                ? window.services.text("Wi-Fi code (credentials hidden)")
                                : window.selected.text || window.services.text("Empty code")
                            : ""
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                    }
                }
                PentadText {
                    visible: window.results && window.results.error
                    width: parent.width
                    text: window.services.text("Could not copy. Try again.")
                    role: "caption"
                    color: Theme.tokens.error
                    wrapMode: Text.Wrap
                }
                Row {
                    width: parent.width
                    spacing: Metrics.space2
                    PentadButton {
                        width: Math.max(0, (parent.width - parent.spacing) / 2)
                        text: window.services.text("Close")
                        onClicked: window.close()
                    }
                    PentadButton {
                        objectName: "qr-copy-selected"
                        width: Math.max(0, (parent.width - parent.spacing) / 2)
                        variant: "primary"
                        text: window.selected && window.selected.binary
                            ? window.services.text("Copy Base64") : window.services.text("Copy code")
                        requestedEnabled: !!window.selected && window.selected.text !== ""
                        pending: window.services.desktop.qrPendingCopy !== null
                        onClicked: if (window.results)
                            window.services.desktop.copyQrResult(window.results.token, window.selectedIndex)
                    }
                }
            }
        }
    }
}
