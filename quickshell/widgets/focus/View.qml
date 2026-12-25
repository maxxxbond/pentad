import QtQuick
import qs.features.bar

ActivityWidget {
    required property string instanceId
    required property var context
    required property var settings
    required property var controller
    signal actionRequested(string action)
    moduleId: 'pentad.focus'
    outputId: context && context.outputId ? context.outputId : ''
    vertical: !!context && context.vertical === true
    onActivated: function(action) { actionRequested(action) }
}
