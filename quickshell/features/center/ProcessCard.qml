pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.features.bar
import qs.theme
import "../../logic/center-panel.mjs" as CenterLogic
import "../../logic/device-batteries.mjs" as Batteries
import "../../logic/island-activities.mjs" as IslandLogic
import "../../logic/weather.mjs" as WeatherLogic

// What runs now, under the player: one row per process the island knows (a recording, a match, the
// timer, a download, a tool at work), drawn with the island's own toned disc, most urgent first
// (logic/center-panel.mjs centerProcesses). Below the rows a quiet line holds the phone's charge, each
// connected accessory's and the weather. With nothing running the line stands alone, and with nothing
// known either the card takes no room.
Item {
    id: root
    // { x, y, width, height } from the panel's card layout, or null while the card is not placed.
    property var box: null
    property var activities: []
    property var phone: null
    property var devices: []
    property var weather: null
    property var weatherSettings: null
    property bool presented: false
    property var text: function (source) {
        return source;
    }
    property var plural: function (count, one, other) {
        return (count === 1 ? one : other).replace("{count}", count);
    }

    readonly property var processes: CenterLogic.centerProcesses(activities)
    readonly property var parts: CenterLogic.statusParts({
        phone: phone,
        devices: devices,
        weather: weatherValue
    })
    readonly property int rowCount: processes.length
    readonly property bool lineShown: parts.length > 0

    objectName: "center-card-now"
    visible: !!box
    x: box ? box.x : 0
    y: box ? box.y : 0
    width: box ? box.width : 0
    height: box ? box.height : 0
    clip: true

    // The weather is read the way the weather widget reads it: one handle while the panel is open.
    readonly property var weatherConfig: weatherSettings ? WeatherLogic.weatherConfig(weatherSettings) : null
    property var weatherHandle: null
    property string weatherKey: ""
    property var weatherState: null
    readonly property var weatherValue: weatherState && weatherState.value ? weatherState.value : null
    function detachWeather() {
        if (weatherHandle && weather)
            weather.release(weatherHandle);
        weatherHandle = null;
        weatherKey = "";
    }
    function attachWeather() {
        if (!presented || !weatherConfig || !weather) {
            detachWeather();
            return;
        }
        const key = WeatherLogic.weatherKey(weatherConfig);
        if (weatherHandle && weatherKey === key)
            return;
        detachWeather();
        weatherHandle = weather.acquire(weatherConfig);
        weatherKey = weatherHandle ? key : "";
        if (weatherHandle)
            weatherState = weather.read(weatherHandle);
    }
    onPresentedChanged: attachWeather()
    onWeatherConfigChanged: attachWeather()
    Component.onCompleted: attachWeather()
    Component.onDestruction: detachWeather()
    Connections {
        target: root.weather
        function onStateChanged(key, state) {
            if (root.weatherHandle && key === root.weatherHandle.key)
                root.weatherState = state;
        }
    }

    Column {
        id: rows
        x: CenterLogic.PROCESS_INSET
        y: CenterLogic.PROCESS_INSET
        width: root.width - 2 * x
        Repeater {
            model: root.processes
            delegate: Item {
                id: row
                required property var modelData
                readonly property var view: IslandLogic.activityPresentation(modelData, root.text, root.plural)
                objectName: "center-process-row"
                width: rows.width
                height: CenterLogic.PROCESS_ROW
                Accessible.role: Accessible.StaticText
                Accessible.name: view ? [view.title, view.detail, view.value].filter(Boolean).join(", ") : ""
                IslandBadge {
                    id: badge
                    anchors.verticalCenter: parent.verticalCenter
                    size: Metrics.space6
                    presentation: row.view
                }
                Column {
                    anchors.left: badge.right
                    anchors.leftMargin: Metrics.space3
                    anchors.right: value.left
                    anchors.rightMargin: Metrics.space3
                    anchors.verticalCenter: parent.verticalCenter
                    PentadText {
                        width: parent.width
                        text: row.view ? row.view.title || "" : ""
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        renderType: Text.NativeRendering
                    }
                    PentadText {
                        width: parent.width
                        // The detail only when it says more than the value at the right.
                        visible: text !== "" && text !== value.text
                        text: row.view ? row.view.detail || "" : ""
                        role: "caption"
                        color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        renderType: Text.NativeRendering
                    }
                }
                PentadText {
                    id: value
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.view ? row.view.value || "" : ""
                    font.features: ({
                            "tnum": 1
                        })
                    color: Theme.tokens.textMuted
                    renderType: Text.NativeRendering
                }
            }
        }
        // The quiet line: small icons and numbers, no card of their own.
        Item {
            objectName: "center-status-line"
            visible: root.lineShown
            width: rows.width
            height: CenterLogic.STATUS_LINE
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Metrics.space4
                Repeater {
                    model: root.parts
                    delegate: Row {
                        id: part
                        required property var modelData
                        spacing: Metrics.space1
                        Accessible.role: Accessible.StaticText
                        Accessible.name: (modelData.label || modelData.id) + " " + modelData.text
                        PentadIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Metrics.space4
                            height: Metrics.space4
                            pixelSize: Metrics.space4
                            color: part.modelData.low ? Theme.tokens.error : Theme.tokens.textMuted
                            source: part.modelData.id === "weather" ? Qt.resolvedUrl("../../assets/icons/" + WeatherLogic.weatherIcon(part.modelData.weatherCode)) : part.modelData.icon ? Qt.resolvedUrl("../../assets/icons/material/" + part.modelData.icon + "-symbolic.svg") : Qt.resolvedUrl("../../assets/icons/material/devices/" + Batteries.kindIcon(part.modelData.kind, part.modelData.label))
                        }
                        PentadText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: part.modelData.text
                            role: "caption"
                            color: part.modelData.low ? Theme.tokens.error : Theme.tokens.textMuted
                            font.features: ({
                                    "tnum": 1
                                })
                            renderType: Text.NativeRendering
                        }
                    }
                }
            }
        }
    }
}
