import QtQuick
import qs.components
import qs.theme
import "../../logic/weather.mjs" as WeatherLogic

// The weather card (S, one cell): the sky icon, the temperature as the big number and the condition.
// It follows the city of the first weather widget the user placed (logic/center-panel.mjs
// weatherSettings) and holds a forecast handle only while the panel is open.
CenterCard {
    id: root
    // services.weather, or null.
    required property var weather
    required property var settings
    required property var text
    property bool presented: false
    readonly property var config: settings ? WeatherLogic.weatherConfig(settings) : null
    property var handle: null
    property string handleKey: ""
    property var weatherState: ({
            status: "loading",
            value: null
        })
    readonly property var value: weatherState && weatherState.value ? weatherState.value : null
    accessibleName: value ? text(WeatherLogic.describeWeather(value.code), {
        context: "weather"
    }) + ", " + temperature(value.temperature) : text("Weather")

    function temperature(degrees) {
        return Math.round(degrees) + (settings && settings.units === "fahrenheit" ? "°F" : "°C");
    }
    function detach() {
        if (handle && weather)
            weather.release(handle);
        handle = null;
        handleKey = "";
    }
    function attach() {
        if (!presented || !config || !weather) {
            detach();
            return;
        }
        const key = WeatherLogic.weatherKey(config);
        if (handle && handleKey === key)
            return;
        detach();
        handle = weather.acquire(config);
        handleKey = handle ? key : "";
        if (handle)
            weatherState = weather.read(handle);
    }
    onPresentedChanged: attach()
    onConfigChanged: attach()
    Component.onCompleted: attach()
    Component.onDestruction: detach()
    Connections {
        target: root.weather
        function onStateChanged(key, state) {
            if (root.handle && key === root.handle.key)
                root.weatherState = state;
        }
    }

    PentadIcon {
        x: root.padding
        y: root.padding
        source: Qt.resolvedUrl("../../assets/icons/" + (root.value ? WeatherLogic.weatherIcon(root.value.code) : "material/weather/cloud-symbolic.svg"))
        pixelSize: Metrics.statusIcon
        color: root.value ? Theme.tokens.textStrong : Theme.tokens.textMuted
    }
    Column {
        x: root.padding
        width: root.width - 2 * root.padding
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.padding
        spacing: Metrics.space1
        PentadText {
            objectName: "center-weather-temperature"
            width: parent.width
            text: root.value ? root.temperature(root.value.temperature) : "–"
            role: "display"
            color: root.value ? Theme.tokens.textStrong : Theme.tokens.textMuted
            font.features: {
                "tnum": 1
            }
            wrapMode: Text.NoWrap
            solid: true
            renderType: Text.NativeRendering
        }
        PentadText {
            width: parent.width
            text: root.value ? root.text(WeatherLogic.describeWeather(root.value.code), {
                context: "weather"
            }) : root.weatherState && root.weatherState.status === "unavailable" ? root.text("No forecast") : root.text("Weather")
            role: "caption"
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            solid: true
            renderType: Text.NativeRendering
        }
    }
}
