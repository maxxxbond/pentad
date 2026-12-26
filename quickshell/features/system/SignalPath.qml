pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/signal-path.mjs" as Rules

// The way of the sound that plays now, step by step from the player to the device, with a warning at
// the step where quality drops. It only reads (services/SoundPath.qml), and only while it shows.
Column {
    id: root
    required property var services
    readonly property var source: services.soundPath || null
    // Off, it reads nothing and takes no room: a prebuilt drawer, or a page about the microphone.
    property bool live: true
    readonly property var paths: live && source && source.known ? source.paths : []
    spacing: Metrics.space3
    visible: paths.length > 0
    objectName: "signal-path"

    function t(text, args) {
        return services.text(text, args);
    }
    property var held: null
    readonly property bool wanted: live && !!source
    onWantedChanged: hold()
    Component.onCompleted: hold()
    Component.onDestruction: if (held)
        held.release("signal-path")
    function hold() {
        if (wanted && !held) {
            held = source;
            held.acquire("signal-path");
        } else if (!wanted && held) {
            held.release("signal-path");
            held = null;
        }
    }

    PentadText {
        x: Metrics.controlLarge
        text: root.t("Signal path")
        role: "section"
    }
    Repeater {
        model: root.paths
        delegate: Column {
            id: path
            required property var modelData
            readonly property int others: root.source ? Math.max(0, root.source.othersOn(modelData)) : 0
            readonly property var verdict: Rules.pathVerdict(modelData, others, root.t)
            width: root.width
            spacing: Metrics.space2
            Repeater {
                model: Rules.pathSteps(path.modelData, path.others, !!root.source && root.source.following, root.t, function (count, one, other, args) {
                    return root.services.plural(count, one, other, args);
                })
                delegate: Row {
                    id: step
                    required property var modelData
                    width: path.width - Metrics.space3
                    // The icon and the text stand on the lines of the device rows above.
                    Item {
                        id: mark
                        width: Metrics.controlLarge
                        height: icon.height
                        PentadIcon {
                            id: icon
                            anchors.horizontalCenter: parent.horizontalCenter
                            source: Qt.resolvedUrl("../../assets/icons/material/" + step.modelData.icon + "-symbolic.svg")
                            pixelSize: Metrics.menuIcon
                            color: step.modelData.warn ? Theme.tokens.warning : Theme.tokens.textMuted
                            Accessible.ignored: true
                        }
                    }
                    Column {
                        width: step.width - mark.width
                        Item {
                            width: parent.width
                            implicitHeight: name.implicitHeight
                            PentadText {
                                id: name
                                width: parent.width - detail.width - (detail.width > 0 ? Metrics.space2 : 0)
                                text: step.modelData.title
                                elide: Text.ElideRight
                                wrapMode: Text.NoWrap
                            }
                            PentadText {
                                id: detail
                                anchors.right: parent.right
                                text: step.modelData.detail
                                color: Theme.tokens.textMuted
                                font.features: ({
                                        "tnum": 1
                                    })
                            }
                        }
                        PentadText {
                            visible: step.modelData.note !== ""
                            width: parent.width
                            role: "caption"
                            text: step.modelData.note
                            color: step.modelData.warn ? Theme.tokens.warning : Theme.tokens.textMuted
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
            PentadText {
                x: Metrics.controlLarge
                width: parent.width - x - Metrics.space3
                role: "caption"
                text: path.verdict.text
                color: path.verdict.warn ? Theme.tokens.warning : Theme.tokens.textMuted
                wrapMode: Text.Wrap
            }
        }
    }
}
