pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import qs.features.settings
import "../../logic/settings-catalog.mjs" as Catalog
import "../../logic/hub-settings.mjs" as HubSettings

// The settings of one hub tab, in a sheet over the hub's right side (logic/hub-settings.mjs): the
// Games rows of the catalog, drawn by the same page as Settings, so a change here is the same change.
// Menu on the pad, the ≡ button or a click opens it; B, Esc or a click beside it closes it. The d-pad
// moves the focus from control to control, A presses, left and right step a slider or a choice.
Item {
    id: root
    required property var services
    property string tab: 'now'
    property string tabLabel: ''
    property bool open: false
    // The row (its objectName) the sheet opens at, '' for the top.
    property string startRow: ''
    // The hub's zoom (GameHubView.qml stage), for sharp text in the sheet.
    property real zoom: 1
    signal closeRequested

    readonly property var page: HubSettings.sheetPage(Catalog.pages.find(entry => entry.id === 'games'), tab,
        services.text('{tab} settings', { tab: tabLabel }))
    visible: opacity > 0
    opacity: open ? 1 : 0
    Behavior on opacity {
        enabled: !Theme.tokens.reducedMotion
        NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard }
    }
    onOpenChanged: if (open) Qt.callLater(focusFirst)

    // The focus moves through the sheet's controls only.
    function inSheet(item) {
        for (let node = item; node; node = node.parent)
            if (node === sheet) return true;
        return false;
    }
    function step(forward) {
        stepFrom(Window.activeFocusItem && inSheet(Window.activeFocusItem) ? Window.activeFocusItem : sheetPage, forward);
    }
    function stepFrom(start, forward) {
        let item = start;
        for (let guard = 0; guard < 400; guard++) {
            item = item.nextItemInFocusChain(forward);
            if (!item) return;
            // The help marks are skipped: their text would pop up over the rows on every step.
            const help = item.helpText !== undefined && typeof item.click === 'function';
            if (inSheet(item) && item.visible && item.enabled && item.activeFocusOnTab && !help) {
                item.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason);
                sheetPage.reveal(item);
                return;
            }
        }
    }
    function findRow(item, name) {
        for (const child of item.children) {
            const found = child.objectName === name ? child : findRow(child, name);
            if (found) return found;
        }
        return null;
    }
    // A page shown for the first time lays its rows out over the next frames; then the whole row comes into view.
    Timer {
        id: settle
        interval: Motion.short
        onTriggered: sheetPage.reveal(root.findRow(sheetPage, root.startRow))
    }
    function focusFirst() {
        const row = startRow !== '' ? findRow(sheetPage, startRow) : null;
        sheetPage.forceActiveFocus();
        stepFrom(row && row.visible ? row : sheetPage, true);
        if (row) settle.restart();
    }
    // One pad command; true when the sheet used it.
    function command(name) {
        const item = Window.activeFocusItem && inSheet(Window.activeFocusItem) ? Window.activeFocusItem : null;
        if (name === 'back' || name === 'settings') { closeRequested(); return true; }
        if (name === 'down') { step(true); return true; }
        if (name === 'up') { step(false); return true; }
        if (!item) return name === 'accept' || name === 'left' || name === 'right';
        if (name === 'accept') {
            if (typeof item.click === 'function') item.click();
            else if (typeof item.toggle === 'function') item.toggle();
            return true;
        }
        if (name === 'left' || name === 'right') {
            const up = name === 'right';
            if (typeof item.increase === 'function' && typeof item.decrease === 'function') {
                if (up) item.increase(); else item.decrease();
                if (typeof item.moved === 'function') item.moved();
            } else if (item.currentIndex !== undefined && item.count !== undefined && item.count > 0) {
                const next = Math.max(0, Math.min(item.count - 1, item.currentIndex + (up ? 1 : -1)));
                if (next !== item.currentIndex) {
                    item.currentIndex = next;
                    if (typeof item.activated === 'function') item.activated(next);
                }
            }
            return true;
        }
        return false;
    }

    // The hub dims behind the sheet; a click on it closes the sheet.
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Theme.tokens.surface, 0.6)
        TapHandler { onTapped: root.closeRequested() }
    }
    ContinuousSurface {
        id: sheet
        objectName: 'game-hub-settings-sheet'
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: Metrics.space6
        width: Math.min(parent.width - 2 * Metrics.space6, 880)
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusPopover
        castsShadow: true
        // Clicks on the sheet stay on it.
        TapHandler {}
        // Read from the couch: the Settings page a size up, as the hub's tabs are.
        SettingsPage {
            id: sheetPage
            objectName: 'game-hub-settings-page'
            readonly property real couch: 1.25
            y: Metrics.space2
            width: sheet.width / couch
            height: (sheet.height - y) / couch
            scale: couch
            transformOrigin: Item.TopLeft
            services: root.services
            pageOverride: root.page
            focus: true
        }
    }
}
