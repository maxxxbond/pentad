import QtQml
// Standalone equivalents of Pentad's lock-specific Metrics.qml values.
// Keep the lock clock, capsule, and dock in the same visual system without QS runtime.
QtObject {
    readonly property int caption:12
    readonly property int body:14
    readonly property int section:16
    readonly property int title:20
    readonly property int display:32
    readonly property int clock:display*3
    readonly property int space1:4
    readonly property int space2:8
    readonly property int space3:12
    readonly property int space4:16
    readonly property int space5:24
    readonly property int space6:32
    readonly property int controlSmall:28
    readonly property int controlMedium:34
    readonly property int controlLarge:44
    readonly property int capsulePadding:4
    readonly property int passwordHeight:controlLarge+space2
    readonly property int disc:controlLarge-capsulePadding
    readonly property int passwordWidth:400-space6
    readonly property int popover:16
    readonly property int dotSize:space3+2
    readonly property int dotGap:space2
}
