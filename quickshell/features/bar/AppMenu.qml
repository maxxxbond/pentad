pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import '../../logic/app-menu.mjs' as AppMenuLogic
import '../../logic/workspaces.mjs' as Workspaces
import '../../logic/cheatsheets.mjs' as Cheatsheets

// The menu behind the focused window's name on the bar (logic/app-menu.mjs): the app's own actions,
// what Hyprland can do with the window, and closing it. It is the tray's menu with rows of its own,
// built when it opens, so a window that changes meanwhile does not reshuffle the rows under the pointer.
Item {
    id: root

    property var services: null
    // The compositor's windows (services/Compositor.qml); empty while no services are set.
    readonly property var compositor: services && services.compositor ? services.compositor
        : ({ activeToplevel: null, toplevels: { values: [] }, workspaces: { values: [] } })
    property Item anchorItem: null
    readonly property bool opened: menu.opened
    property var entries: []

    readonly property string iconRoot: Qt.resolvedUrl('../../assets/icons/material/window/')
    readonly property var icons: ({
        add: 'add', 'desktop-action': 'bolt', float: 'picture-in-picture', pip: 'pip', tile: 'grid-view',
        pin: 'push-pin', move: 'arrow-forward', keyboard: 'keyboard', close: 'close', power: 'power-settings-new',
        'share-hide': 'visibility-off', 'share-show': 'visibility'
    })

    function tr(source, args) {
        return root.services && typeof root.services.text === 'function' ? root.services.text(source, args) : source;
    }

    function blocked() {
        const hyprland = root.services ? root.services.hyprland : null;
        return !hyprland || hyprland.preview || hyprland.safeMode;
    }

    // Everything the menu needs to know, read once as it opens.
    function facts() {
        const active = root.compositor.activeToplevel;
        if (!active) return null;
        const ipc = active.lastIpcObject || ({});
        const appClass = String(ipc.class || ipc.initialClass || '');
        const entry = Workspaces.matchWorkspaceDesktopEntries({ appId: String(ipc.appId || ''), appClass: appClass },
            Array.from(DesktopEntries.applications.values))[0] || null;
        const appWindows = Array.from(root.compositor.toplevels.values).filter(function(item) {
            const details = item && item.lastIpcObject ? item.lastIpcObject : null;
            return details && appClass && String(details.class || '') === appClass
                && !(details.workspace && Number(details.workspace.id) <= 0);
        }).map(function(item) { return root.address(item.address); });
        const keybinds = root.services ? root.services.keybinds : null;
        const groups = keybinds && keybinds.state && keybinds.state.value ? keybinds.state.value.groups : [];
        return {
            entryName: entry ? String(entry.name || '') : '',
            appClass: appClass,
            hasEntry: !!entry,
            desktopEntry: entry,
            desktopActions: entry ? Array.from(entry.actions || []).map(function(action) { return { name: String(action.name || '') }; }) : [],
            canPip: !!root.services && !!root.services.pip && root.services.pip.available,
            pip: !!root.services && !!root.services.pip && root.services.pip.isOpen(active.address),
            shareHiding: !!root.services && !!root.services.hyprland && root.services.hyprland.canHideFromSharing === true,
            window: { address: root.address(active.address), floating: ipc.floating === true, pinned: ipc.pinned === true,
                shareHidden: !!root.services && !!root.services.hyprland && typeof root.services.hyprland.isShareHidden === 'function'
                    && root.services.hyprland.isShareHidden(active.address),
                workspaceId: active.workspace ? active.workspace.id : (ipc.workspace ? ipc.workspace.id : null) },
            appWindows: appWindows,
            workspaceIds: Array.from(root.compositor.workspaces.values).map(function(workspace) { return workspace.id; }),
            hasSheet: Cheatsheets.sheetForWindow(appClass, String(active.title || '')) !== '',
            hints: {
                close: AppMenuLogic.shortcutHint(groups, ['killactive', 'closewindow']),
                float: AppMenuLogic.shortcutHint(groups, ['togglefloating', 'setfloating'])
            }
        };
    }

    function address(value) {
        const text = String(value || '');
        return text.indexOf('0x') === 0 ? text : '0x' + text;
    }

    function run(action, facts) {
        if (!action || root.blocked()) return;
        const hyprland = root.services.hyprland;
        const target = facts.window.address;
        if (action.kind === 'launch' && facts.desktopEntry) facts.desktopEntry.execute();
        else if (action.kind === 'desktop-action' && facts.desktopEntry) {
            const item = Array.from(facts.desktopEntry.actions || [])[action.index];
            if (item) item.execute();
        } else if (action.kind === 'shortcuts' && root.services.cheatsheet) root.services.cheatsheet.show();
        else if (action.kind === 'pip') {
            if (action.on) root.services.pip.open(target);
            else root.services.pip.close(target);
        } else if (action.kind === 'quit') {
            const all = facts.appWindows.indexOf(target) < 0 ? facts.appWindows.concat([target]) : facts.appWindows;
            all.forEach(function(item) { hyprland.windowAction({ kind: 'close' }, item); });
        } else hyprland.windowAction(action, target);
    }

    function rows(list, facts) {
        return list.map(function(item) {
            return {
                text: item.isSeparator ? '' : item.translate === false ? item.text : root.tr(item.text, item.args),
                iconSource: item.icon && root.icons[item.icon] ? root.iconRoot + root.icons[item.icon] + '-symbolic.svg' : '',
                hint: item.hint || '',
                danger: item.danger === true,
                isSection: item.isSection === true,
                isSeparator: item.isSeparator === true,
                enabled: item.enabled !== false,
                hasChildren: item.hasChildren === true,
                children: item.children ? root.rows(item.children, facts) : [],
                triggered: function() { root.run(item.action, facts); }
            };
        });
    }

    function open(viaKeyboard) {
        if (menu.opened) { menu.close('app-menu-toggle'); return; }
        const current = root.facts();
        if (!current) return;
        // Shortcut hints come from Hyprland's bind list, which is read only on demand.
        const keybinds = root.services ? root.services.keybinds : null;
        if (keybinds && keybinds.state && keybinds.state.kind !== 'ready' && typeof keybinds.refresh === 'function') keybinds.refresh();
        root.entries = root.rows(AppMenuLogic.menuEntries(current), current);
        if (root.entries.length) menu.open(viaKeyboard === true);
    }

    function close() { menu.close('app-menu-close'); }

    TrayContextMenu {
        id: menu
        objectName: 'app-menu'
        anchorItem: root.anchorItem
        manager: root.services ? root.services.popups || null : null
        services: root.services
        entriesOverride: root.entries
    }
}
