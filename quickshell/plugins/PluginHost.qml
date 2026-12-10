import QtQuick
import qs.theme
import qs.components
Item {
    property var instanceId; property string moduleId; property var settings; property var context; property var services; property var registry; property var view: null
    implicitHeight: 96
    PentadText { text: 'Weather · 4°, light rain'; role: 'section'; color: Theme.tokens.textStrong }
    PentadText { y: 28; text: 'Berlin · feels like 1°'; role: 'caption'; color: Theme.tokens.textMuted }
}
