pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import "../services"
import qs.theme
import '../logic/bar-edge.mjs' as BarEdge
import '../logic/menu-prebuild.mjs' as MenuPrebuild

QtObject {
    id: host
    required property Services services
    property var outputs: Quickshell.screens
    // The "speed" bar menu mode builds every bar's menus ahead of time once it has settled, one
    // surface per step so no single frame builds them all; "memory" leaves them to hover and open.
    // Switching to "memory" only stops further builds: built menus may hold a running tool job, a
    // selected tab or widget state, so they stay until the shell restarts.
    property int prebuildDelay: 2000
    property int prebuildGap: 450
    readonly property bool prebuildMenus: MenuPrebuild.prebuildEnabled(services.config.documents.interface)
    onPrebuildMenusChanged: {
        if (prebuildMenus) prebuildNext();
        else prebuildStagger.stop();
    }
    property Component surfaceComponent: Component {
        BarWindow {
            required property var modelData
            screen: modelData
            services: host.services
            menuPrebuildDelay: host.prebuildDelay
            // Deferred, so bars that settle together are built in output order.
            onMenuPrebuildDueChanged: if (menuPrebuildDue) Qt.callLater(host.prebuildNext)
        }
    }
    // The bar on any other edge than the top.
    property Component edgeComponent: Component {
        EdgeBarWindow {
            required property var modelData
            screen: modelData
            services: host.services
            menuPrebuildDelay: host.prebuildDelay
            onMenuPrebuildDueChanged: if (menuPrebuildDue) Qt.callLater(host.prebuildNext)
        }
    }
    // The layout editor draws over a bar at the top, so the bar stands there while it is open.
    property Binding edge: Binding {
        target: BarPlace
        property: "edge"
        value: host.services.settings && host.services.settings.layoutEditOpen === true ? "top"
            : BarEdge.barEdge(host.services.config.documents.layout.barEdge)
    }
    property Binding barHeight: Binding {
        target: BarPlace
        property: "barHeight"
        value: host.services.config.documents.layout.barHeight || 40
    }
    property Instantiator outputWindows: Instantiator {
        model: host.outputs
        asynchronous: false
        delegate: BarPlace.top ? host.surfaceComponent : host.edgeComponent
    }
    property Timer prebuildStagger: Timer {
        interval: host.prebuildGap
        repeat: true
        onTriggered: if (!host.prebuildOne()) stop()
    }
    // Builds the next menu that is due, if any; true when it built one.
    function prebuildOne() {
        if (!prebuildMenus) return false;
        const bars = [];
        for (let index = 0; index < outputWindows.count; index++) bars.push(outputWindows.objectAt(index));
        const next = MenuPrebuild.nextPrebuild(bars.map(bar => bar && typeof bar.prebuildMenu === 'function'
            ? { due: bar.menuPrebuildDue, prepared: bar.menusPrepared } : null));
        if (!next) return false;
        bars[next.index].prebuildMenu(next.side);
        return true;
    }
    // A running stagger picks up newly due bars on its next step.
    function prebuildNext() {
        if (!prebuildStagger.running && prebuildOne()) prebuildStagger.start();
    }
}
