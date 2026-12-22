import QtQuick
import qs.components
import qs.theme
import "../../logic/weather.mjs" as WeatherLogic

// The weather widget: the sky icon in its header, the temperature as its value and the condition.
// It follows the city of the first weather widget the user placed (logic/center-panel.mjs
// weatherSettings) and holds a forecast handle only while the panel is open.
CenterCard {
    id: root
    // services.weather, or null.
    required property var weather
    required property var settings
    required property var text
    property bool presented: false
    property date now: new Date()
    readonly property var config: settings ? WeatherLogic.weatherConfig(settings) : null
    property var handle: null
    property string handleKey: ""
    property var weatherState: ({
            status: "loading",
            value: null
        })
    readonly property var value: weatherState && weatherState.value ? weatherState.value : null
    readonly property bool cached: WeatherLogic.cachedAfterFailure(weatherState)
    readonly property int ageMinutes: cached && presented && Number.isFinite(value.updatedAt)
        ? Math.max(0, Math.floor((now.getTime() - value.updatedAt) / 60000)) : 0
    readonly property string cachedAge: !cached ? "" : ageMinutes >= 60
        ? text("{count} h ago", { count: Math.floor(ageMinutes / 60) })
        : ageMinutes > 0 ? text("{count} min ago", { count: ageMinutes }) : text("Just now")
    readonly property string updateTime: cached && Number.isFinite(value.updatedAt)
        ? Qt.locale().toString(new Date(value.updatedAt), Locale.ShortFormat) : ""
    Accessible.description: cached ? text("Cached forecast. Last updated {time}.", { time: updateTime }) : ""
    accessibleName: value ? text(WeatherLogic.describeWeather(value.code), {
        context: "weather"
    }) + ", " + temperature(value.temperature) : text("Weather")

    function temperature(degrees) {
        return Math.round(degrees) + (settings && settings.units === "fahrenheit" ? "°F" : "°C");
    }
    // A bare number of degrees with a true minus: the widget's value and its high and low.
    function degrees(value) {
        const rounded = Math.round(value);
        return (rounded < 0 ? "−" : "") + Math.abs(rounded) + "°";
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

    icon: Qt.resolvedUrl("../../assets/icons/" + (value ? WeatherLogic.weatherIcon(value.code) : "material/weather/cloud-symbolic.svg"))
    title: settings && settings.city ? settings.city : text("Weather")
    // Today's highest and lowest, after the condition.
    readonly property string range: value && value.days && value.days.length ? degrees(value.days[0].max) + " / " + degrees(value.days[0].min) : ""
    lineValue: value ? degrees(value.temperature) + (cached ? " · " + cachedAge : "") : ""

    Column {
        visible: !root.line
        x: root.padding
        y: root.contentY
        width: root.width - 2 * root.padding
        Row {
            id: reading
            height: root.valueLine
            width: parent.width
            spacing: Metrics.space2
            PentadText {
                id: degreesLabel
                objectName: "center-weather-temperature"
                height: root.valueLine
                verticalAlignment: Text.AlignVCenter
                text: root.value ? root.degrees(root.value.temperature) : "–"
                role: "title"
                font.weight: Font.DemiBold
                color: root.value ? Theme.tokens.text : Theme.tokens.textMuted
                font.features: { "tnum": 1 }
                wrapMode: Text.NoWrap
                renderType: Text.NativeRendering
            }
            Row {
                id: ageGroup
                objectName: "center-weather-cache"
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, reading.width - degreesLabel.implicitWidth - reading.spacing)
                visible: root.cached && width >= Metrics.textCaption
                spacing: Metrics.space1
                PentadIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    source: Qt.resolvedUrl("../../assets/icons/material/screenshot/history-symbolic.svg")
                    pixelSize: Metrics.textCaption
                    color: Theme.tokens.textMuted
                    Accessible.ignored: true
                }
                PentadText {
                    width: Math.max(0, ageGroup.width - Metrics.textCaption - ageGroup.spacing)
                    text: root.cachedAge
                    elide: Text.ElideRight
                    role: "caption"
                    color: Theme.tokens.textMuted
                    wrapMode: Text.NoWrap
                }
            }
        }
        PentadText {
            width: parent.width
            text: root.value ? root.text(WeatherLogic.describeWeather(root.value.code), {
                context: "weather"
            }) + (root.range ? " · " + root.range : "") : root.weatherState && root.weatherState.status === "unavailable" ? root.text("No forecast") : root.text("Weather")
            role: "caption"
            height: root.captionLine
            verticalAlignment: Text.AlignVCenter
            color: Theme.tokens.textMuted
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            renderType: Text.NativeRendering
        }
    }
}
