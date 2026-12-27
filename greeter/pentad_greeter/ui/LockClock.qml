pragma ComponentBehavior: Bound
import QtQuick

// Standalone equivalent of features/lock/LockClock.qml. The date hangs from
// the font baseline (rather than the line box) and each digit owns one fixed cell.
Item {
    id: root
    required property date now
    required property string family
    required property color ink
    required property color muted
    required property int pixelSize
    required property string localeName
    required property bool clock24h
    required property bool showDate
    readonly property string time: Qt.formatTime(now, clock24h ? "HH:mm" : "h:mm")
    readonly property string paddedTime:time.padStart(5," ")
    readonly property string suffix: clock24h ? "" : Qt.formatTime(now,"AP")
    implicitWidth: Math.max(digits.width,dateLabel.implicitWidth)
    implicitHeight: showDate ? dateLabel.y+dateLabel.implicitHeight : Math.ceil(digitMetrics.height)
    FontMetrics { id: clockFont; font:digitMetrics.font }
    TextMetrics {
        id:digitMetrics
        font.family:root.family;font.pixelSize:root.pixelSize;font.weight:Font.Light
        text:"0"
    }
    component Glyph: Text {
        color:root.ink;horizontalAlignment:Text.AlignHCenter;textFormat:Text.PlainText
        font.family:root.family;font.pixelSize:root.pixelSize;font.weight:Font.Light
    }
    component Digit: Item {
        id:cell
        required property string value
        property string shown:""
        property string previous:""
        width:Math.ceil(digitMetrics.advanceWidth)
        height:Math.ceil(digitMetrics.height)
        clip:true
        Glyph {id:current;width:cell.width;text:cell.shown}
        Glyph {id:old;width:cell.width;text:cell.previous;opacity:0}
        onValueChanged:{
            if(!shown){shown=value;return}
            if(value===shown)return
            previous=shown;shown=value;roll.restart()
        }
        Component.onCompleted: shown=value
        ParallelAnimation {
            id:roll
            NumberAnimation {target:current;property:"y";from:cell.height/2;to:0;duration:260;easing.type:Easing.OutCubic}
            NumberAnimation {target:current;property:"opacity";from:0;to:1;duration:260}
            NumberAnimation {target:old;property:"y";from:0;to:-cell.height/2;duration:260}
            NumberAnimation {target:old;property:"opacity";from:1;to:0;duration:260}
        }
    }
    Row {
        id:digits
        anchors.horizontalCenter:parent.horizontalCenter
        Digit { value:root.paddedTime.charAt(0);visible:value!==" " }
        Digit { value:root.paddedTime.charAt(1) }
        Glyph {width:Math.ceil(digitMetrics.advanceWidth/2);height:Math.ceil(digitMetrics.height);text:":"}
        Digit { value:root.paddedTime.charAt(3) }
        Digit { value:root.paddedTime.charAt(4) }
        Text {
            visible:root.suffix!==""
            anchors.bottom:parent.bottom
            text:root.suffix;color:root.muted;font.family:root.family;font.pixelSize:16;font.weight:Font.Medium
            leftPadding:8;bottomPadding:Math.round(root.pixelSize*.22)
        }
    }
    Text {
        id:dateLabel
        visible:root.showDate
        y:Math.round(clockFont.ascent+12)
        anchors.horizontalCenter:parent.horizontalCenter
        font.family:root.family;font.pixelSize:16
        bottomPadding:Math.min(0,font.pixelSize-Math.ceil(dateMetrics.height))
        FontMetrics {id:dateMetrics;font:dateLabel.font}
        color:root.muted;textFormat:Text.PlainText
        text:root.now.toLocaleDateString(Qt.locale(root.localeName),"dddd, MMMM d")
    }
}
