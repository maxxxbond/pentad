import QtQuick
import qs.features.bar

TelemetryWidget {
    required property string instanceId
    required property var context
    required property var settings
    required property var controller
    vertical: !!context && context.vertical === true
    menuFace: !!context && ['left-menu', 'right-menu'].indexOf(context.placementZone) >= 0
    menuSize: context && context.placementSize ? context.placementSize : 'row'
}
