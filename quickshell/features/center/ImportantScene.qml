pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.features.bar
import qs.features.notifications
import qs.theme
import "../../logic/center-panel.mjs" as CenterLogic

// Important notifications shown in the notch (logic/important.mjs): the rows waiting behind the light,
// newest first, each the notification center's own card with its actions and reply. A row's press opens
// its app and puts its light out; rows looked at for a second go out when the scene is left. While the
// screen is shared the rows carry no names or text, only that something waits.
Item {
    id: root
    // The full services: notifications, hyprland, popups, text.
    required property var services
    property string outputId: "default"
    // True while the panel shows this scene to the user.
    property bool shown: false
    readonly property var notifications: services ? services.notifications || null : null
    readonly property var rows: notifications && notifications.importantRows ? notifications.importantRows : []
    readonly property bool hidden: !!notifications && notifications.importantHidden === true
    readonly property var light: notifications && notifications.importantLight ? notifications.importantLight : null
    // The notch's card takes the light's tone.
    readonly property color toneColor: toneProbe.toneColor
    // Keys the user has had in view for a second: read when the scene is left.
    property var seenKeys: []
    property real now: Date.now()
    signal closeRequested()

    function text(source, args) {
        return services && typeof services.text === "function" ? services.text(source, args) : source;
    }
    function recordFor(key) {
        const history = notifications && notifications.state ? notifications.state.history || [] : [];
        for (let i = 0; i < history.length; i++)
            if (history[i].key === key)
                return history[i];
        return null;
    }
    function allKeys() {
        let keys = [];
        for (let i = 0; i < rows.length; i++)
            keys = keys.concat(rows[i].keys || [rows[i].key]);
        return keys;
    }
    function markAllRead() {
        if (notifications)
            notifications.markRead(allKeys());
        seenKeys = [];
    }
    onShownChanged: {
        if (shown) {
            now = Date.now();
            seenTimer.restart();
            return;
        }
        seenTimer.stop();
        if (seenKeys.length && notifications)
            notifications.markRead(seenKeys);
        seenKeys = [];
    }
    Timer {
        id: seenTimer
        interval: 1000
        onTriggered: root.seenKeys = root.allKeys()
    }

    implicitWidth: CenterLogic.PLAYER_WIDTH
    implicitHeight: body.implicitHeight + 2 * Metrics.space4
    objectName: "center-important-scene"

    ImportantLight {
        id: toneProbe
        visible: false
        light: root.light
        hidden: root.hidden
    }

    Column {
        id: body
        x: Metrics.space4
        y: Metrics.space4
        width: parent.width - 2 * Metrics.space4
        spacing: Metrics.space2

        Repeater {
            model: root.rows
            delegate: Item {
                id: row
                required property var modelData
                readonly property var record: root.hidden ? null : root.recordFor(modelData.key)
                width: body.width
                height: record ? card.implicitHeight : placeholder.height
                Loader {
                    id: card
                    active: !!row.record
                    width: parent.width
                    sourceComponent: NotificationCard {
                        width: row.width
                        services: root.services
                        record: row.record
                        outputId: root.outputId
                        now: root.now
                        onActivated: {
                            if (root.notifications)
                                root.notifications.markRead(row.modelData.keys || [row.modelData.key]);
                            root.closeRequested();
                        }
                    }
                }
                // While the screen is shared: no name, no text, no colour.
                Rectangle {
                    id: placeholder
                    objectName: "center-important-hidden-row"
                    visible: !row.record
                    width: parent.width
                    height: Metrics.controlLarge
                    radius: height / 2
                    color: Theme.tokens.layerWell
                    ImportantLight {
                        x: Metrics.space3
                        anchors.verticalCenter: parent.verticalCenter
                        light: ({ count: row.modelData.count, tone: -1, critical: false })
                        hidden: true
                    }
                    PentadText {
                        x: Metrics.space3 + Metrics.space5 + Metrics.space3
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - Metrics.space3
                        text: root.text("Hidden while you share your screen")
                        color: Theme.tokens.textMuted
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }
                }
            }
        }

        Row {
            spacing: Metrics.space2
            PentadButton {
                objectName: "center-important-read"
                controlHeight: Metrics.controlMedium
                restFill: Theme.tokens.surfaceOverlay
                variant: "secondary"
                text: root.text("Mark all as read")
                onClicked: {
                    root.markAllRead();
                    root.closeRequested();
                }
            }
            PentadButton {
                objectName: "center-important-all"
                controlHeight: Metrics.controlMedium
                restFill: Theme.tokens.surfaceOverlay
                variant: "secondary"
                text: root.text("All notifications")
                onClicked: {
                    if (root.services && root.services.popups)
                        root.services.popups.open("right", root.outputId);
                }
            }
        }
    }
}
