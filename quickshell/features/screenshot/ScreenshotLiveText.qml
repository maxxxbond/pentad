pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/live-text.mjs" as LiveText

// Live text over the chosen area: every recognised line is lit faintly, a drag selects words in
// reading order like text in a document, and a small bar beside the selection copies the words or
// covers them with redactions. Positions come in the frozen frame's pixels; `view` (the editor's canvas) maps them
// to the screen. While the text is read, a small card near the area says so.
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
    property var avoidStatus: null
    property bool retryAllowed: false
    required property var writeText
    readonly property var words: liveText && liveText.words ? liveText.words : []
    readonly property bool ready: liveText && liveText.state === 'ready'
    readonly property var areaView: view.viewRect(liveText ? liveText.rect : null)
    readonly property var lineIndex: LiveText.indexLines(words)
    readonly property var lines: LiveText.lineBoxes(words, lineIndex)
    readonly property var chosen: LiveText.selectionBoxes(words, range, lineIndex)
    readonly property string selectedText: LiveText.selectionText(words, range)
    signal redactRequested(var boxes)
    signal closeRequested
    signal retryRequested

    // Pointer movement within the same word does not change the selection. Avoid
    // invalidating the selected text and the line-highlight delegates in that case.
    function updateRange(next) {
        if (LiveText.sameRange(range, next))
            return;
        range = next;
    }
    function selectAll() {
        updateRange(LiveText.allRange(words));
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
            root.updateRange(LiveText.selectRange(root.words, anchorPoint, anchorPoint, root.lineIndex));
        }
        onPositionChanged: function (mouse) {
            if (pressed && anchorPoint)
                root.updateRange(LiveText.selectRange(root.words, anchorPoint, root.framePoint(x + mouse.x, y + mouse.y), root.lineIndex));
        }
        onDoubleClicked: function (mouse) {
            // A double click takes the whole line.
            const index = LiveText.wordAt(root.words, root.framePoint(x + mouse.x, y + mouse.y), root.lineIndex);
            if (index < 0)
                return;
            const row = root.words[index].row;
            const inLine = root.words.filter(word => word.row === row);
            root.updateRange({
                start: inLine[0].index,
                end: inLine[inLine.length - 1].index
            });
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

    // Keep progress, empty and diagnostic text inside the output at the same width, near the crop.
    ContinuousSurface {
        id: statusChip
        objectName: 'live-text-status'
        readonly property string phase: root.liveText ? root.liveText.state : 'idle'
        readonly property int padding: Metrics.space2
        readonly property bool failed: phase === 'failed'
        readonly property bool retryable: failed && root.liveText.retryable === true
        readonly property string title: root.services.text(phase === 'reading' ? 'Reading text…' : phase === 'empty' ? 'No text found' : 'Text recognition failed.')
        readonly property string reason: failed && root.liveText.message ? root.services.text(root.liveText.message) : ''
        readonly property var place: LiveText.statusCardPosition({width: root.width, height: root.height}, root.areaView, {width: statusChip.width, height: statusChip.height}, root.avoidStatus, padding)
        visible: !!root.areaView && (phase === 'reading' || phase === 'empty' || phase === 'failed')
        width: Math.max(0, Math.min(264, root.width - 2 * padding))
        height: body.implicitHeight + 2 * padding
        extent: Metrics.radiusCard
        fill: Theme.tokens.surface
        castsShadow: true
        clipContent: false
        x: place.x
        y: place.y
        Column {
            id: body
            width: Math.max(0, parent.width - 2 * statusChip.padding)
            x: statusChip.padding
            y: statusChip.padding
            spacing: Metrics.space1
            Item {
                width: parent.width
                height: Math.max(Metrics.exposedIcon, statusTitle.implicitHeight)
                Item {
                    id: statusGlyph
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.exposedIcon
                    height: width
                    Accessible.ignored: true
                    PentadProgressRing {
                        visible: statusChip.phase === 'reading'
                        anchors.centerIn: parent
                        Accessible.ignored: true
                    }
                    PentadIcon {
                        visible: statusChip.phase !== 'reading'
                        anchors.centerIn: parent
                        source: Qt.resolvedUrl('../../assets/icons/material/screenshot/' + (statusChip.failed ? 'error-symbolic.svg' : 'text-fields-symbolic.svg'))
                        pixelSize: Metrics.exposedIcon
                        color: statusChip.failed ? Theme.tokens.error : Theme.tokens.textMuted
                    }
                }
                PentadText {
                    id: statusTitle
                    x: statusGlyph.width + Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - x)
                    role: 'caption'
                    text: statusChip.title
                    color: statusChip.failed ? Theme.tokens.error : Theme.tokens.text
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.weight: Font.DemiBold
                }
            }
            PentadText {
                objectName: 'live-text-reason'
                visible: statusChip.reason !== '' && statusChip.reason !== statusChip.title
                width: parent.width
                role: 'caption'
                text: statusChip.reason
                color: Theme.tokens.textMuted
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                Accessible.name: text
            }
            ScreenshotIconButton {
                id: retry
                objectName: 'live-text-retry'
                visible: statusChip.retryable
                requestedEnabled: root.retryAllowed
                text: root.services.text('Try again')
                accessibleName: text
                helpText: ''
                iconSource: Qt.resolvedUrl('../../assets/icons/material/controls/restart-alt-symbolic.svg')
                emphasized: true
                background: ContinuousSurface {
                    extent: height / 2
                    fill: retry.stateFill
                }
                // Return is normally the editor's Copy shortcut. A focused Retry consumes it.
                Keys.onPressed: function (event) {
                    const held = Qt.ShiftModifier | Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier;
                    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & held)) {
                        event.accepted = true;
                        if (!event.isAutoRepeat && retry.enabled && retry.visible)
                            root.retryRequested();
                    }
                }
                onClicked: root.retryRequested()
            }
        }
    }
}
