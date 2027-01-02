import QtQuick
import qs.theme

// The stage of a text tool: the input once more, small and struck through, over the result,
// already made and selectable. A short result is set large; a long one scrolls inside the well.
// With no result the stage shows `hint` (what to type) or `problem` (why there is no result).
PentadStage {
    id: root
    property string sourceText: ''
    property string resultText: ''
    property string hint: ''
    property string problem: ''
    readonly property alias resultEdit: result

    readonly property bool shortResult: resultText.length <= 64 && resultText.indexOf('\n') < 0

    Text {
        id: struck
        visible: root.sourceText !== '' && root.resultText !== ''
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Metrics.space3 }
        text: root.sourceText.replace(/\s+/g, ' ')
        elide: Text.ElideRight
        maximumLineCount: 1
        textFormat: Text.PlainText
        font.family: Theme.tokens.fontFamily
        font.pixelSize: Metrics.textCaption
        font.strikeout: true
        color: Theme.tokens.textMuted
    }
    Flickable {
        id: scroller
        anchors {
            left: parent.left; right: parent.right; top: struck.visible ? struck.bottom : parent.top
            leftMargin: Metrics.space3; rightMargin: Metrics.space3; topMargin: struck.visible ? Metrics.space2 : Metrics.space3
        }
        height: Math.max(0, root.contentHeight - y - Metrics.space2)
        contentWidth: width
        contentHeight: result.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        TextEdit {
            id: result
            objectName: 'text-stage-result'
            width: scroller.width
            visible: root.resultText !== ''
            text: root.resultText
            readOnly: true
            selectByMouse: true
            wrapMode: TextEdit.WrapAnywhere
            color: Theme.tokens.textStrong
            selectionColor: Qt.alpha(Theme.tokens.accent, 0.35)
            selectedTextColor: Theme.tokens.textStrong
            font.family: Theme.tokens.fontFamily
            font.pixelSize: root.shortResult ? Metrics.textTitle : Metrics.textBody
            font.features: ({ tnum: 1 })
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }
    }
    PentadText {
        objectName: 'text-stage-empty'
        visible: root.resultText === '' && (root.hint !== '' || root.problem !== '')
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Metrics.space4 }
        horizontalAlignment: Text.AlignHCenter
        text: root.problem || root.hint
        role: 'caption'
        color: root.problem ? Theme.tokens.error : Theme.tokens.textMuted
        wrapMode: Text.Wrap
    }
}
