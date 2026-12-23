pragma ComponentBehavior: Bound
import QtQuick
import '../../logic/privacy.mjs' as PrivacyLogic

// The menu behind the bar's privacy dots: who uses the camera, the microphone and the screen, with
// muting the microphone, stopping the share and the windows kept out of it. The tray's menu with rows of its own, built when it
// opens, so an app that stops meanwhile does not reshuffle the rows under the pointer.
Item {
    id: root

    property var services: null
    // The compositor's windows (services/Compositor.qml); empty while no services are set.
    readonly property var compositor: services && services.compositor ? services.compositor
        : ({ activeToplevel: null, toplevels: { values: [] }, workspaces: { values: [] } })
    property Item anchorItem: null
    readonly property bool opened: menu.opened
    property var entries: []

    readonly property string iconRoot: Qt.resolvedUrl('../../assets/icons/material/')
    readonly property var icons: ({
        camera: 'videocam', microphone: 'media/mic', mic: 'media/mic', 'mic-off': 'media/mic-off',
        screen: 'activity/screen-share', stop: 'activity/stop-circle', hidden: 'visibility-off'
    })

    function tr(source, args) {
        return root.services && typeof root.services.text === 'function' ? root.services.text(source, args) : source;
    }

    // The app's window: by process id when the source knows it, else by window class.
    function focusApp(key, pid) {
        const hyprland = root.services ? root.services.hyprland : null;
        if (!hyprland || hyprland.preview || hyprland.safeMode) return;
        const windows = Array.from(root.compositor.toplevels.values).filter(function(item) { return item && item.lastIpcObject; });
        const match = windows.find(function(item) { return pid > 0 && Number(item.lastIpcObject.pid) === pid; })
            || windows.find(function(item) {
                const details = item.lastIpcObject;
                return [details.class, details.initialClass].some(function(value) { return String(value || '').toLowerCase() === key; });
            });
        if (!match) return;
        const address = String(match.address || '');
        const selector = 'address:' + (address.indexOf('0x') === 0 ? address : '0x' + address);
        hyprland.dispatch('hl.dsp.focus({ window = ' + JSON.stringify(selector) + ' })', 'focuswindow ' + selector);
    }

    function run(action) {
        if (!action || !root.services) return;
        if (action.kind === 'focus') root.focusApp(String(action.app || ''), Number(action.pid) || 0);
        else if (action.kind === 'mute' && root.services.audio) root.services.audio.setMuted('input', action.muted === true);
        else if (action.kind === 'stop-sharing' && root.services.privacy) root.services.privacy.stopSharing();
        else if (action.kind === 'share-show' && root.services.hyprland) root.services.hyprland.windowAction({ kind: 'share-hidden', on: false }, action.address);
    }

    function rows(list) {
        return list.map(function(item) {
            return {
                text: item.isSeparator ? '' : item.translate === false ? item.text : root.tr(item.text, item.args),
                iconSource: item.icon && root.icons[item.icon] ? root.iconRoot + root.icons[item.icon] + '-symbolic.svg' : '',
                danger: item.danger === true,
                isSection: item.isSection === true,
                isSeparator: item.isSeparator === true,
                enabled: item.enabled !== false,
                triggered: function() { root.run(item.action); }
            };
        });
    }

    function open(viaKeyboard) {
        if (menu.opened) { menu.close('privacy-menu-toggle'); return; }
        const services = root.services;
        if (!services) return;
        const usage = PrivacyLogic.privacyUsage(services.privacy ? services.privacy.state : null, services.audio ? services.audio.state : null);
        root.entries = root.rows(PrivacyLogic.privacyMenu(usage, services.hyprland ? services.hyprland.shareHiddenWindows || [] : []));
        if (root.entries.length) menu.open(viaKeyboard === true);
    }

    function close() { menu.close('privacy-menu-close'); }

    TrayContextMenu {
        id: menu
        objectName: 'privacy-menu'
        anchorItem: root.anchorItem
        manager: root.services ? root.services.popups || null : null
        services: root.services
        entriesOverride: root.entries
    }
}
