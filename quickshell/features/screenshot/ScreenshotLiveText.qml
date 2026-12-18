pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/live-text.mjs" as LiveText

// Live text over the chosen area: every recognised line is lit faintly, a drag selects words in
// reading order like text in a document, and a small bar beside the selection copies the words or
// covers them with redactions. Positions come in the frozen frame's pixels; `view` (the editor's canvas) maps them
// to the screen. While the text is read, a chip in the area says so.
Item {
    id: root
    required property var services
    required property var view
    // Screenshot.liveText: { state, words, rect, message }.
    property var liveText: ({
            state: 'idle',
            words: [],
            rect: null,
            message: ''
        })
    property var range: null
    required property var writeText
    readonly property var words: liveText && liveText.words ? liveText.words : []
    readonly property bool ready: liveText && liveText.state === 'ready'
    readonly property var areaView: view.viewRect(liveText ? liveText.rect : null)
    readonly property var lines: LiveText.lineBoxes(words)
    readonly property var chosen: LiveText.selectionBoxes(words, range)
    readonly property string selectedText: LiveText.selectionText(words, range)
    signal redactRequested(var boxes)
    signal closeRequested

    function selectAll() {
        range = LiveText.allRange(words);
    }
    function copySelection() {
        if (!copyReceipt.value) return false;
        // Consume Ctrl+C during a write too. Falling through would copy the image instead.
        if (!services.preview && !services.safeMode) copyReceipt.copy();
        return true;
    }
    function redactSelection() {
        const boxes = LiveText.redactionBoxes(words, range, 2, view.document.crop);
        if (!boxes.length)
            return false;
        redactRequested(boxes);
        range = null;
        return true;
    }
    function framePoint(x, y) {
        return view.imagePoint(x, y);
    }
    onWordsChanged: range = null

    TextCopyFeedback {
        id: copyReceipt
        value: root.selectedText || LiveText.selectionText(root.words, LiveText.allRange(root.words))
        writeText: root.writeText
    }

    // The lit lines and the selection, in view coordinates.
    Repeater {
        model: root.ready ? root.lines : []
        delegate: Rectangle {
            required property var modelData
            readonly property var box: root.view.viewRect(modelData)
            x: box.x - 2
            y: box.y - 1
            width: box.width + 4
            height: box.height + 2
            radius: Metrics.radiusTag
            color: Qt.alpha(Theme.tokens.accent, 0.10)
        }
    }
    Repeater {
        model: root.chosen
        delegate: Rectangle {
            required property var modelData
            readonly property var box: root.view.viewRect(modelData)
            x: box.x - 2
            y: box.y - 1
            width: box.width + 4
            height: box.height + 2
            radius: Metrics.radiusTag
            color: Qt.alpha(Theme.tokens.accent, 0.45)
        }
    }

    // Drags inside the area select text; the editor's own gestures stay outside it.
    MouseArea {
        id: selector
        objectName: 'live-text-selector'
        visible: root.ready && !!root.areaView
        x: root.areaView ? root.areaView.x : 0
        y: root.areaView ? root.areaView.y : 0
        width: root.areaView ? root.areaView.width : 0
        height: root.areaView ? root.areaView.height : 0
        cursorShape: Qt.IBeamCursor
        preventStealing: true
        property var anchorPoint: null
        onPressed: function (mouse) {
            anchorPoint = root.framePoint(x + mouse.x, y + mouse.y);
            root.range = LiveText.selectRange(root.words, anchorPoint, anchorPoint);
        }
        onPositionChanged: function (mouse) {
            if (pressed && anchorPoint)
                root.range = LiveText.selectRange(root.words, anchorPoint, root.framePoint(x + mouse.x, y + mouse.y));
        }
        onDoubleClicked: function (mouse) {
            // A double click takes the whole line.
            const index = LiveText.wordAt(root.words, root.framePoint(x + mouse.x, y + mouse.y));
            if (index < 0)
                return;
            const row = root.words[index].row;
            const inLine = root.words.filter(word => word.row === row);
            root.range = {
                start: inLine[0].index,
                end: inLine[inLine.length - 1].index
            };
        }
    }

    // Beside the selection: what to do with the words.
    ContinuousSurface {
        id: selectionBar
        objectName: 'live-text-bar'
        readonly property int padding: Metrics.space1
        readonly property var last: root.chosen.length ? root.view.viewRect(root.chosen[root.chosen.length - 1]) : null
        readonly property var first: root.chosen.length ? root.view.viewRect(root.chosen[0]) : null
        visible: root.ready && !!last && !selector.pressed
        width: barRow.implicitWidth + 2 * padding
        height: Metrics.controlSmall + 2 * padding
        capsule: true
        fill: Theme.tokens.surface
        castsShadow: true
        clipContent: false
        // Right of the recognised text, level with the selection's last line, so it covers no words;
        // under the selection when there is no room at the side, and above it when there is none below.
        readonly property real textRight: {
            let right = 0;
            for (const line of root.lines)
                right = Math.max(right, line.x + line.width);
            return root.view.viewRect({
                x: right,
                y: 0,
                width: 0,
                height: 0
            }).x;
        }
        readonly property bool beside: !!last && textRight + Metrics.space3 + width <= root.width - Metrics.space2
        readonly property bool below: !!last && last.y + last.height + Metrics.space2 + height <= root.height - Metrics.space2
        x: !last ? 0 : beside ? textRight + Metrics.space3 : Math.max(Metrics.space2, Math.min(root.width - width - Metrics.space2, last.x))
        y: !last ? 0 : beside ? last.y + (last.height - height) / 2 : below ? last.y + last.height + Metrics.space2 : Math.max(Metrics.space2, first.y - height - Metrics.space2)
        Row {
            id: barRow
            x: selectionBar.padding
            y: selectionBar.padding
            spacing: Metrics.space1 / 2
            ScreenshotIconButton {
                objectName: 'live-text-copy'
                text: root.services.text('Copy text')
                iconSource: Qt.resolvedUrl('../../assets/icons/material/screenshot/content-copy-symbolic.svg')
                accessibleName: root.services.text('Copy text')
                helpText: accessibleName + ' · Ctrl+C'
                emphasized: true
                pending: copyReceipt.phase === 'pending'
                confirmed: copyReceipt.phase === 'success'
                error: copyReceipt.phase === 'error'
                feedbackDescription: pending ? root.services.text('Copying…') : error ? root.services.text('Error') : confirmed ? root.services.text('Copied') : ''
                requestedEnabled: !root.services.preview && !root.services.safeMode
                onClicked: root.copySelection()
            }
            ScreenshotIconButton {
                objectName: 'live-text-redact'
                iconSource: Qt.resolvedUrl('../../assets/icons/material/screenshot/format-color-fill-symbolic.svg')
                accessibleName: root.services.text('Redact these words')
                onClicked: root.redactSelection()
            }
        }
    }

    // While reading, or when there is nothing to select: one chip at the top of the area.
    ContinuousSurface {
        id: statusChip
        objectName: 'live-text-status'
        readonly property string phase: root.liveText ? root.liveText.state : 'idle'
        readonly property int padding: Metrics.space2
        visible: !!root.areaView && (phase === 'reading' || phase === 'empty' || phase === 'failed')
        width: statusRow.implicitWidth + 2 * Metrics.space3
        height: Metrics.controlSmall + padding
        capsule: true
        fill: Theme.tokens.surface
        castsShadow: true
        clipContent: false
        x: root.areaView ? Math.max(Metrics.space2, Math.min(root.width - width - Metrics.space2, root.areaView.x + (root.areaView.width - width) / 2)) : 0
        y: root.areaView ? Math.max(Metrics.space2, root.areaView.y + Metrics.space3) : 0
        Row {
            id: statusRow
            anchors.centerIn: parent
            spacing: Metrics.space2
            PentadProgressRing {
                visible: statusChip.phase === 'reading'
                anchors.verticalCenter: parent.verticalCenter
            }
            PentadText {
                anchors.verticalCenter: parent.verticalCenter
                role: 'caption'
                textFormat: Text.PlainText
                wrapMode: Text.NoWrap
                color: statusChip.phase === 'failed' ? Theme.tokens.error : Theme.tokens.text
                text: statusChip.phase === 'reading' ? root.services.text('Reading text…') : statusChip.phase === 'empty' ? root.services.text('No text found') : root.services.text(root.liveText.message || 'Text recognition failed.')
            }
        }
    }
}
