pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import '../../logic/weather.mjs' as WeatherLogic

Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    required property var controller
    readonly property var config: WeatherLogic.weatherConfig(settings)
    property var handle: null
    property string handleConfigKey: ''
    property var weatherState: ({ status: config ? 'loading' : 'setup', value: null, message: '' })
    property bool locationSearchOpen: false
    property string locationSaveRequestId: ''
    property string locationMessage: ''
    property bool locationSaveError: false
    // On the bar the section asks for a capsule; a press opens the forecast under it.
    readonly property bool onBar: context && ['left', 'center', 'right'].indexOf(context.placementZone) >= 0
    // A preview (the live stand in Settings) can ask for a state; the widget draws it with sample text.
    readonly property bool previewStates: true
    readonly property string previewState: context && context.preview && typeof context.previewState === 'string' ? context.previewState : ''
    readonly property var shownState: previewState === 'unavailable'
        ? { status: 'unavailable', value: null, message: 'Weather is currently unavailable.' }
        : previewState === 'error'
            ? { status: 'error', value: null, message: 'Could not read the forecast.' }
            : weatherState
    // Only the implicit size: the host's loader sizes the view, and a `width` set here was replaced
    // by the host's (0 while nothing had loaded), which left the bar capsule without room.
    implicitWidth: onBar ? face.implicitWidth : 350
    implicitHeight: onBar ? face.implicitHeight : content.implicitHeight
    function tr(source, args) {
        return services && typeof services.text === 'function' ? services.text(source, args) : source;
    }

    function detach() {
        if (!handle) return;
        if (root.services && root.services.weather) root.services.weather.release(handle);
        handle = null;
        handleConfigKey = '';
    }
    function attach() {
        if (!config) {
            detach();
            weatherState = { status: 'setup', value: null, message: '' };
            return;
        }
        if (!root.services || !root.services.weather) {
            detach();
            weatherState = { status: 'unavailable', value: null, message: 'Weather service is unavailable.' };
            return;
        }
        const nextKey = WeatherLogic.weatherKey(config);
        if (handle && handleConfigKey === nextKey) return;
        detach();
        handle = root.services.weather.acquire(config);
        handleConfigKey = handle ? nextKey : '';
        weatherState = handle ? root.services.weather.read(handle)
            : { status: 'unavailable', value: null, message: 'Weather service is unavailable.' };
    }
    function temperature(value) {
        return Math.round(value) + (settings.units === 'fahrenheit' ? '°F' : '°C');
    }
    function dateLabel(value) {
        const date = new Date(value + 'T12:00:00');
        return date.toLocaleDateString(Qt.locale().name, { weekday: 'short' });
    }
    function saveLocation(location) {
        if (locationSaveRequestId) return;
        if (!services || !services.config) {
            locationMessage = 'Settings service is unavailable.';
            locationSaveError = true;
            return;
        }
        if (services.preview || services.safeMode) {
            locationMessage = services.preview ? 'Preview is read only.' : 'Read only in safe mode.';
            locationSaveError = true;
            return;
        }
        const layout = services.config.documents.layout;
        if (!layout || !Array.isArray(layout.widgets)) {
            locationMessage = 'Weather settings are unavailable.';
            locationSaveError = true;
            return;
        }
        let found = false;
        const widgets = layout.widgets.map(function(widget) {
            if (widget.instanceId !== root.instanceId) return widget;
            found = true;
            const settings = Object.assign({}, widget.settings || {}, {
                city: location.name,
                country: location.country,
                region: location.region,
                latitude: location.latitude,
                longitude: location.longitude,
                timezone: location.timezone,
            });
            return Object.assign({}, widget, { settings: settings });
        });
        if (!found) {
            locationMessage = 'Weather settings could not be found.';
            locationSaveError = true;
            return;
        }
        locationSaveError = false;
        locationMessage = 'Saving…';
        locationSaveRequestId = services.config.save('layout', Object.assign({}, layout, { widgets: widgets }));
    }
    // `config` follows `settings` after its handler has run: attach once the new city is in it.
    onConfigChanged: attach()
    onSettingsChanged: {
        if (locationSearchLoader.item) locationSearchLoader.item.settings = settings;
    }
    onServicesChanged: {
        attach();
        if (locationSearchLoader.item) locationSearchLoader.item.weather = services ? services.weather : null;
    }
    Component.onCompleted: attach()
    Component.onDestruction: detach()

    Connections {
        target: root.services ? root.services.weather : null
        function onStateChanged(key, state) {
            if (root.handle && key === root.handle.key) root.weatherState = state;
        }
    }
    Connections {
        target: root.services ? root.services.config : null
        function onCommandFinished(requestId, result) {
            if (requestId !== root.locationSaveRequestId) return;
            root.locationSaveRequestId = '';
            if (result.ok) {
                root.locationSearchOpen = false;
                root.locationMessage = 'Weather location saved.';
                root.locationSaveError = false;
            } else {
                root.locationMessage = result.message || result.reason || 'Could not save weather location.';
                root.locationSaveError = true;
            }
        }
    }

    PentadWidgetFace {
        id: face
        visible: root.onBar
        size: root.context && root.context.placementSize ? root.context.placementSize : 'label'
        iconSource: Qt.resolvedUrl('../../assets/icons/' + WeatherLogic.weatherIcon(root.shownState.value ? root.shownState.value.code : -1))
        title: root.tr('Weather')
        status: root.shownState.status === 'unavailable' || root.shownState.status === 'error' ? root.shownState.status : 'ready'
        message: root.shownState.message ? root.tr(root.shownState.message) : ''
        value: root.shownState.value ? root.temperature(root.shownState.value.temperature) : root.config ? '—°' : ''
        detail: root.shownState.value
            ? [root.tr(WeatherLogic.describeWeather(root.shownState.value.code)), root.config ? root.config.location.name : ''].filter(function(part) { return !!part; }).join(' · ')
            : root.config ? '' : root.tr('Choose a city')
        interactive: true
        active: !!forecast.item && forecast.item.opened
        onActivated: if (forecast.item) forecast.item.toggle()
    }
    // Built only on the bar: a menu shows the forecast itself.
    Loader {
        id: forecast
        active: root.onBar
        sourceComponent: Component {
            AttachedPopover {
                id: popover
                anchorItem: face.capsuleItem
                manager: root.services && root.services.popups ? root.services.popups : null
                contentItem: Item {
                    implicitWidth: 350 + 2 * Metrics.space4
                    implicitHeight: forecastLoader.item ? forecastLoader.item.implicitHeight + 2 * Metrics.space4 : 0
                    width: implicitWidth
                    // The forecast is this same view in its menu shape, built only while the popover is open.
                    Loader {
                        id: forecastLoader
                        x: Metrics.space4
                        y: Metrics.space4
                        width: 350
                        active: popover.opened
                        onActiveChanged: {
                            if (active)
                                setSource(Qt.resolvedUrl('View.qml'), {
                                    instanceId: root.instanceId, settings: root.settings, services: root.services, controller: root.controller,
                                    context: ({ slot: 'sidebar-left', outputId: root.context.outputId, compact: false, preview: root.context.preview })
                                });
                            else
                                source = '';
                        }
                    }
                }
            }
        }
    }

    Column {
        id: content
        visible: !root.onBar
        width: root.width
        spacing: Metrics.space3
        Row {
            width: parent.width
            spacing: Metrics.space2
            Column {
                // The temperature stands at the right edge, or left of the refresh button when there is one.
                width: parent.width - (temperatureLabel.visible ? temperatureLabel.implicitWidth + parent.spacing : 0)
                    - (refreshButton.visible ? refreshButton.width + parent.spacing : 0)
                spacing: Metrics.space1
                PentadText {
                    width: parent.width
                    text: root.config
                        ? [root.config.location.name, root.config.location.region, root.config.location.country]
                            .filter(function(value) { return !!value; }).join(' · ')
                        : 'Weather'
                    role: 'section'
                    solid: true
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
                PentadText {
                    width: parent.width
                    text: root.shownState.value ? WeatherLogic.describeWeather(root.shownState.value.code)
                        : root.shownState.status === 'setup'
                            ? ''
                            : root.tr(root.shownState.message || (root.shownState.status === 'loading' ? 'Loading weather…' : ''))
                    role: 'caption'
                    solid: true
                    color: root.shownState.status === 'error' ? Theme.tokens.error : Theme.tokens.textMuted
                    wrapMode: Text.Wrap
                    visible: text !== ''
                }
            }
            PentadText {
                id: temperatureLabel
                // Without a city there is no reading to stand in for: the search below is the card.
                visible: root.shownState.status !== 'setup'
                text: root.shownState.value ? root.temperature(root.shownState.value.temperature) : '—°'
                role: 'title'
                verticalAlignment: Text.AlignVCenter
            }
            PentadButton {
                id: refreshButton
                text: '↻'
                accessibleName: 'Refresh weather'
                visible: root.config !== null
                requestedEnabled: root.handle !== null && root.shownState.status !== 'loading'
                onPressed: if (root.handle) root.services.weather.refresh(root.handle)
            }
        }

        Row {
            width: parent.width
            spacing: Metrics.space2
            visible: !!root.config || root.locationMessage !== ''
            PentadButton {
                id: changeCityButton
                visible: !!root.config
                objectName: 'weather-change-city'
                text: root.locationSearchOpen ? 'Close search' : root.config ? 'Change city' : 'Choose city'
                accessibleName: text
                requestedEnabled: !root.locationSaveRequestId
                onPressed: {
                    root.locationMessage = '';
                    root.locationSaveError = false;
                    root.locationSearchOpen = !root.locationSearchOpen;
                }
            }
            PentadText {
                width: parent.width - parent.spacing - changeCityButton.width
                text: root.locationMessage
                role: 'caption'
                color: root.locationSaveError ? Theme.tokens.error : Theme.tokens.textMuted
                wrapMode: Text.Wrap
                visible: text !== ''
            }
        }
        Loader {
            id: locationSearchLoader
            objectName: 'weather-location-search-loader'
            width: parent.width
            // Without a city the search is open from the start: the card asks for what it needs.
            active: root.locationSearchOpen || !root.config
            enabled: !root.locationSaveRequestId
            source: active ? Qt.resolvedUrl('LocationSearch.qml') : ''
            onLoaded: {
                item.settings = root.settings;
                item.weather = root.services ? root.services.weather : null;
            }
        }
        Connections {
            target: locationSearchLoader.item
            function onLocationSelected(location) { root.saveLocation(location); }
        }

        Row {
            width: parent.width
            visible: !!root.shownState.value
            PentadText {
                width: parent.width / 2
                text: root.shownState.value
                    ? 'Feels like ' + root.temperature(root.shownState.value.apparent) : ''
                role: 'caption'
            }
            PentadText {
                width: parent.width / 2
                text: root.shownState.value
                    ? 'Wind ' + Math.round(root.shownState.value.windKmh) + ' km/h' : ''
                role: 'caption'
                horizontalAlignment: Text.AlignRight
            }
        }

        Row {
            width: parent.width
            spacing: Metrics.space2
            visible: !!root.shownState.value
            Repeater {
                model: root.shownState.value ? root.shownState.value.days : []
                delegate: Column {
                    required property var modelData
                    width: (content.width - 16) / 3
                    PentadText { text: root.dateLabel(modelData.date); role: 'caption'; solid: true; font.weight: Font.Medium }
                    PentadText { text: WeatherLogic.describeWeather(modelData.code); role: 'caption'; solid: true; elide: Text.ElideRight }
                    PentadText {
                        text: Math.round(modelData.min) + '° / ' + Math.round(modelData.max) + '°'
                        role: 'caption'
                        solid: true
                        color: Theme.tokens.textMuted
                    }
                }
            }
        }

        Row {
            width: parent.width
            visible: !!root.shownState.value
            PentadText {
                width: parent.width - sourceLabel.implicitWidth - 8
                text: WeatherLogic.cachedAfterFailure(root.shownState)
                    ? root.tr("Cached forecast. Last updated {time}.", {
                        time: Qt.locale().toString(new Date(root.shownState.value.updatedAt), Locale.ShortFormat) })
                    : ''
                role: 'caption'
                color: Theme.tokens.textMuted
                wrapMode: Text.Wrap
            }
            PentadText { id: sourceLabel; text: 'Open-Meteo'; role: 'caption'; horizontalAlignment: Text.AlignRight }
        }
    }
}
