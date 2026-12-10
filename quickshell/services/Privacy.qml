pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../logic/privacy.mjs" as PrivacyLogic

// Who uses the camera and who receives the screen, for the bar's privacy dots (logic/privacy.mjs).
// The microphone stays with the audio service. Three sources, each optional:
// - the PipeWire graph: video sources (cameras, portal screencasts) and the streams reading them;
// - tools/pentad_camera.py, which reports processes holding /dev/video* directly (V4L2 apps);
// - Hyprland's screencast state, which says a share runs even when PipeWire cannot tell who reads it.
QtObject {
    id: root
    property bool preview: false
    property bool safeMode: false
    property var config: null
    property var hyprland: null
    property var backendOverride: null

    readonly property var backend: backendOverride || (!preview ? Pipewire : null)
    readonly property bool graphReady: !!backend && backend.ready === true
    readonly property string helperPath: config && config.helperPath ? String(config.helperPath).replace(/pentad-files\.py$/, 'pentad_camera.py') : ''
    readonly property bool helperWanted: !preview && !safeMode && helperPath !== ''
    // Processes holding a camera device, from the helper: [{ pid, binary, name }].
    property var holders: []

    // Nodes that carry no audio: cameras, screencasts and the streams reading them. They are few,
    // and their properties are valid only while bound.
    readonly property var videoNodes: graphReady && backend.nodes ? backend.nodes.values.filter(function(node) {
        return node && !node.audio;
    }) : []

    readonly property var graph: {
        if (!graphReady) return { camera: [], screen: [], screenSources: [] };
        const nodes = videoNodes.map(function(node) { return { id: String(node.id), props: node.properties || ({}) }; });
        const groups = backend.linkGroups ? backend.linkGroups.values : [];
        const links = [];
        for (let i = 0; i < groups.length; ++i) {
            const group = groups[i];
            if (!group || !group.source || !group.target || group.source.audio || group.target.audio) continue;
            links.push({ sourceId: String(group.source.id), targetId: String(group.target.id) });
        }
        return PrivacyLogic.videoUsers(nodes, links);
    }
    readonly property bool screencasting: !!hyprland && hyprland.screencasting === true
    readonly property var state: preview
        ? ({ kind: "unavailable", reason: "preview" })
        : ({ kind: "ready", value: {
            camera: { active: false, apps: labelled(PrivacyLogic.cameraUsers(graph.camera, holders)) },
            screen: { active: screencasting, apps: labelled(graph.screen) },
            screenSources: graph.screenSources
        } })

    function labelled(users) {
        return users.map(function(user) {
            const entry = DesktopEntries.heuristicLookup(user.key);
            return {
                key: user.key, pid: user.pid,
                label: entry && entry.name ? String(entry.name) : user.key.charAt(0).toUpperCase() + user.key.slice(1)
            };
        });
    }

    // Ends every screencast the portal publishes: destroying its PipeWire node closes the stream on
    // both ends, which is what the app's own Stop button does. Returns false when nothing could be done.
    function stopSharing() {
        if (preview || safeMode) return false;
        const ids = graph.screenSources.filter(function(id) { return /^\d+$/.test(id); });
        ids.forEach(function(id) { Quickshell.execDetached(["pw-cli", "destroy", id]); });
        return ids.length > 0;
    }

    function readReport(line) {
        let report = null;
        try { report = JSON.parse(line); } catch (error) { return; }
        if (report && Array.isArray(report.holders)) holders = report.holders.filter(function(item) {
            return item && typeof item === "object";
        });
    }

    property Process cameraWatch: Process {
        command: ["python3", root.helperPath, "watch"]
        // The helper ends when its stdin closes, so it never outlives the shell.
        stdinEnabled: true
        running: root.helperWanted
        stdout: SplitParser { onRead: function(line) { root.readReport(line); } }
        stderr: SplitParser { splitMarker: "" }
        onRunningChanged: {
            if (running) return;
            root.holders = [];
            // A helper that died on its own comes back after a pause; one that was stopped stays down.
            if (root.helperWanted) restart.start();
        }
    }
    property Timer restart: Timer {
        interval: 30000
        onTriggered: if (root.helperWanted && !root.cameraWatch.running) root.cameraWatch.running = true
    }
    onHelperWantedChanged: cameraWatch.running = helperWanted
    property PwObjectTracker tracker: PwObjectTracker {
        objects: root.backendOverride ? [] : root.videoNodes
    }
}
