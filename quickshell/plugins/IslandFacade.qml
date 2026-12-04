import QtQuick
import "../logic/island-extensions.mjs" as Rules

// services.island as one widget sees it (widget API v1). show() puts an activity in the Live Island
// and replaces the widget's earlier one, clear() takes it away, and `activated(button)` reports a click
// on it ("left" or "right", only for the buttons the activity listed). The host binds the facade to
// its service, the widget's instance and folder; the activity leaves the island when the view or
// controller that showed it is destroyed. Preview and safe mode show nothing. `service` is bound by
// WidgetServices.adopt and is host-internal: the documented members are show, clear, shown, available
// and activated.
QtObject {
    id: facade
    property var service: null
    property string instanceId: ''
    property string baseUrl: ''
    property bool quiet: false
    // Handed out by the service on the first show(), so a view and a controller of one placement never
    // replace each other's activity.
    property string token: ''
    readonly property string key: instanceId === '' || token === '' ? '' : instanceId + '#' + token
    readonly property bool available: !!service && instanceId !== '' && !quiet
    property bool shown: false
    signal activated(string button)

    function show(activity) {
        if (!available) return false;
        const clean = Rules.sanitizeActivity(activity, baseUrl);
        if (!clean) return false;
        if (token === '') token = service.nextToken();
        shown = service.publish(key, facade, clean);
        return shown;
    }
    function clear() {
        if (service && key !== '') service.withdraw(key);
        shown = false;
    }
    // Host only.
    function bind(nextInstanceId, nextBaseUrl) {
        clear();
        instanceId = nextInstanceId || '';
        baseUrl = nextBaseUrl || '';
    }
    onQuietChanged: if (quiet) clear()
    Component.onDestruction: clear()
}
