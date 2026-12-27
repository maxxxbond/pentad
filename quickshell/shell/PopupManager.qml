import QtQml
import Quickshell
import qs.components

QtObject {
    id: manager
    property var surfaces: []
    readonly property string surface: surfaces.length ? surfaces[surfaces.length - 1].name : ''
    readonly property string outputId: surfaces.length ? surfaces[surfaces.length - 1].output : ''
    readonly property string instanceId: surfaces.length ? surfaces[surfaces.length - 1].instance : ''
    property var children: []
    readonly property var childSurface: children.length ? children[children.length - 1].child : null
    property var hosts: []
    property var visibleHosts: ({})
    property bool capturePending: false
    // A region or monitor shot keeps the menus in the picture until releaseCapture().
    property bool captureHolding: false
    readonly property var focusWindows: focusWindowList()
    readonly property bool focusActive: needsFocusGrab()

    function focusWindowList() {
        let windows = [];
        for (const host of hosts) {
            windows.push(host.barWindow);
            // A host is a window of its own or is drawn in another (the bar's: ActivityStage).
            if (host.open) windows.push(host.hostWindow || host);
        }
        for (const entry of children) {
            const child = entry.child;
            if (child.grabFocus === false) continue;
            if (child.focusWindows) windows = windows.concat(child.focusWindows);
            else if (child.window) windows.push(child.window);
        }
        return windows.filter((window, index) => window && windows.indexOf(window) === index);
    }
    function needsFocusGrab() {
        return hosts.length > 0
            && (hosts.some(host => !!visibleHosts[host.visibilityKey]) || children.some(entry => entry.child.grabFocus !== false))
            && !hosts.some(host => host.dragOutActive);
    }
    property OutsideGrab focusGrab: OutsideGrab {
        active: manager.focusActive
        windows: manager.focusWindows
        onCleared: if (manager.focusActive) {
            if (Quickshell.env("PENTAD_MENU_POINTER_DEBUG") === "1")
                console.info("PENTAD_MENU_POINTER", JSON.stringify({ event: "focus-grab-cleared",
                    windows: manager.focusWindows.length, children: manager.children.length }));
            manager.close()
        }
    }
    signal changed()
    signal capturePreparing()
    signal captureReady()
    function registerHost(host) {
        if (!hosts.includes(host)) hosts = hosts.concat([host]);
    }
    function unregisterHost(host) {
        hosts = hosts.filter(item => item !== host);
        // A replacement for the same output can already be live while its old delegate is destroyed.
        if (!host.visibilityKey || hosts.some(item => item.visibilityKey === host.visibilityKey && item.open)) return;
        hostVisibility(host.visibilityKey, false);
        closeSurface(host.surfaceName, host.outputId);
    }
    function isOpen(name, output) {
        return surfaces.some(item => item.name === name && item.output === output);
    }
    function instanceFor(name, output) {
        const entry = surfaces.find(item => item.name === name && item.output === output);
        return entry ? entry.instance : '';
    }
    // Capture visibility also tracks independent windows (Spotlight, Settings, etc.); these
    // are not menus and must never acquire the bars' outside-click grab. Hand off only once
    // the originating surface has actually finished closing, including its exit animation.
    property var desktopHandoff: null
    function afterHostHidden(key, action) {
        const job = { key: key, action: action };
        desktopHandoff = job;
        close(); // A deliberate desktop action leaves transient menus on all outputs.
        settleHandoff();
    }
    function settleHandoff() {
        const job = desktopHandoff;
        if (!job || visibleHosts[job.key] || needsFocusGrab()) return;
        Qt.callLater(function() {
            if (desktopHandoff !== job) return;
            desktopHandoff = null;
            if (!visibleHosts[job.key] && !needsFocusGrab()) job.action();
        });
    }
    function hostVisibility(key, visible) {
        const next = Object.assign({}, visibleHosts);
        if (visible) next[key] = true;
        else delete next[key];
        visibleHosts = next;
        if (visible && desktopHandoff) desktopHandoff = null; // A newer surface wins.
        else if (!visible && desktopHandoff) settleHandoff();
        finishCapturePreparation();
    }
    // capturePreparing() tells hosts to leave the screen: before the frame for a shot that must not
    // show them, after it (releaseCapture) for one that keeps the open menus in the picture.
    function prepareCapture(keepInFrame) {
        capturePending = true;
        captureHolding = !!keepInFrame;
        if (captureHolding) {
            Qt.callLater(function() {
                // Requests can change mode before this event-loop turn. Never skip a newer hide gate.
                if (!capturePending || !captureHolding) return;
                capturePending = false;
                captureReady();
            });
            return;
        }
        close();
        capturePreparing();
        finishCapturePreparation();
    }
    // The frame of a kept capture is taken: menus step aside before the selection needs the screen
    // (Hyprland draws popups above every layer, the screenshot overlay included).
    function releaseCapture() {
        if (!captureHolding) return;
        captureHolding = false;
        close();
        capturePreparing();
    }
    // Hosts that must be gone before a screenshot is taken: transient menus and overlays.
    // Windows the user opened on purpose (the settings dialogs) are part of the picture.
    function captureBlockingHosts() {
        const captured = ['settings', 'screenshot-settings'];
        return Object.keys(visibleHosts).filter(key => !captured.includes(key));
    }
    function finishCapturePreparation() {
        if (!capturePending || captureHolding || captureBlockingHosts().length) return;
        Qt.callLater(function() {
            if (!capturePending || captureHolding || captureBlockingHosts().length) return;
            capturePending = false;
            captureReady();
        });
    }
    function open(name, output, instance) {
        if (!['left', 'right', 'activity'].includes(name)) return false;
        desktopHandoff = null;
        capturePending = false;
        captureHolding = false;
        if (name === 'activity') closeOwnedChildren('bar', output, 'bar-handoff');
        const previous = surfaces.find(item => item.name === name && item.output === output);
        if (previous && previous.instance !== (instance || '')) closeOwnedChildren(name, output);
        surfaces = surfaces.filter(item => item.name !== name || item.output !== output)
            .concat([{ name: name, output: output, instance: instance || '' }]);
        changed();
        return true;
    }
    function toggle(name, output, instance) {
        if (isOpen(name, output) && instanceFor(name, output) === (instance || '')) closeSurface(name, output);
        else open(name, output, instance);
    }
    function closeSurface(name, output, reason) {
        closeOwnedChildren(name, output, reason);
        const next = surfaces.filter(item => item.name !== name || item.output !== output);
        if (next.length === surfaces.length) return;
        surfaces = next;
        changed();
    }
    function closeMatchingChildren(matches, reason) {
        const pending = children.filter(matches);
        if (!pending.length) return;
        // Detach the whole branch before a close handler can re-enter unregisterChild(). Owners
        // register first, so reverse order lets each descendant finish while its anchor still exists.
        children = children.filter(entry => !matches(entry));
        for (let i = pending.length - 1; i >= 0; --i) pending[i].child.close(reason);
    }
    function close() {
        closeMatchingChildren(() => true);
        if (!surfaces.length) return;
        surfaces = [];
        changed();
    }
    // The activity card and bar face share a Wayland window, not a menu. The anchor's visual
    // ancestry distinguishes a bar button from a control in the card (including its crown).
    function isBarAnchor(child) {
        const face = child.ownerWindow ? child.ownerWindow.barFace : null;
        if (!face) return false;
        for (let item = child.anchorItem; item; item = item.parent)
            if (item === face) return true;
        return false;
    }
    function registerChild(child) {
        if (children.some(entry => entry.child === child)) return;
        if (child.grabFocus !== false) desktopHandoff = null;
        const bar = isBarAnchor(child);
        const host = !bar && (hosts.find(item => item === child.ownerWindow)
            || hosts.find(item => item.open && !!item.hostWindow && item.hostWindow === child.ownerWindow));
        const parent = children.find(entry => entry.child.window === child.ownerWindow
            || (entry.child.focusWindows && entry.child.focusWindows.includes(child.ownerWindow)));
        const barMenu = bar && child.grabFocus !== false;
        const output = host ? host.outputId : parent ? parent.output
            : child.ownerWindow?.outputId || child.ownerWindow?.screen?.name || '';
        if (barMenu && isOpen('activity', output)) closeSurface('activity', output, 'bar-handoff');
        // One interactive menu at a time: a new one closes the others, except the menus it opened from.
        const ancestors = [];
        for (let entry = parent; entry; entry = children.find(item => item.child === entry.parent))
            ancestors.push(entry.child);
        const rivals = child.grabFocus === false ? [] : children
            .filter(entry => entry.child.grabFocus !== false && !ancestors.includes(entry.child))
            .map(entry => entry.child);
        children = children.concat([{ child: child, parent: parent ? parent.child : null,
            name: host ? host.surfaceName : parent ? parent.name : barMenu ? 'bar' : '', output: output }]);
        for (const rival of rivals) {
            if (!children.some(entry => entry.child === rival)) continue;
            unregisterChild(rival);
            rival.close();
        }
    }
    function unregisterChild(child) {
        const descendants = children.filter(entry => entry.parent === child);
        children = children.filter(entry => entry.child !== child);
        for (const entry of descendants) {
            unregisterChild(entry.child);
            entry.child.close();
        }
    }
    function closeChild() {
        const child = childSurface;
        if (!child) return false;
        unregisterChild(child);
        child.close();
        return true;
    }
    function closeOwnedChildren(name, output, reason) {
        closeMatchingChildren(entry => entry.name === name && entry.output === output, reason);
    }
    function dismissTop(name, output) {
        // A click can return focus to an older drawer without changing the order in surfaces.
        // Hosts pass their identity. Without it, keep the global stack behaviour for callers.
        if (name && !isOpen(name, output)) return;
        for (let i = children.length - 1; i >= 0; --i) {
            const entry = children[i];
            if (name && (entry.name !== name || entry.output !== output)) continue;
            const child = entry.child;
            if (child.grabFocus === false) continue;
            if (typeof child.dismissTop === 'function') child.dismissTop();
            else {
                unregisterChild(child);
                child.close();
            }
            return;
        }
        if (name) closeSurface(name, output);
        else if (surfaces.length) closeSurface(surface, outputId);
    }
    function disposeOutput(output) {
        closeMatchingChildren(entry => entry.output === output);
        const next = surfaces.filter(item => item.output !== output);
        if (next.length === surfaces.length) return;
        surfaces = next;
        changed();
    }
}
