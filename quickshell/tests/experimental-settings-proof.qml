import QtQuick
import qs.components
import qs.features.settings
import qs.theme

Rectangle {
    id: root
    color: Theme.tokens.surface
    property int actions: 0
    property int refreshes: 0
    property int routeOpens: 0
    property bool safeMode: false
    property bool resolving: false
    property string phase: "failed"
    property string reason: "no-cmake"
    property var plan: ({packages: ["cmake"], canInstall: true, reason: "missing-tools"})
    property bool hasProfiles: false
    property bool active: true
    property string appearance: "dark"
    onAppearanceChanged: Theme.config = ({appearance: appearance, accent: "#6684a1", fontFamily: "Geist", reducedMotion: true})
    Component.onCompleted: Theme.config = ({appearance: appearance, accent: "#6684a1", fontFamily: "Geist", reducedMotion: true})

    QtObject {
        id: links
        property bool writable: true
        property bool saving: false
        property bool saveFailed: false
        property var saved: ({})
        readonly property var routes: ({
            ok: true, experimental: root.active, revision: 1,
            profiles: root.hasProfiles ? {
                proxy: {name: "Private network", kind: "proxy", target: "http://localhost:8080"},
                vm: {name: "Windows virtual machine", kind: "vm", target: "Windows"}
            } : saved,
            profileStatus: {proxy: {ready: true}, vm: {ready: true}}
        })
        function load() { ++root.refreshes; }
        function save(data) {
            saving = true;
            if (data.experimental !== undefined) root.active = data.experimental;
            else { const profiles = Object.assign({}, saved); profiles[data.profileId] = data.profile; saved = profiles; }
            Qt.callLater(() => saving = false);
        }
        function launchVm(id, done) { ++root.actions; done({ok: true}); }
    }
    QtObject {
        id: plugin
        readonly property var dependencyPlan: root.plan
        readonly property var status: ({phase: root.phase, reason: root.reason})
        readonly property bool resolving: root.resolving
        readonly property bool busy: resolving || root.phase === "working"
        function retry() { ++root.actions; root.phase = "working"; }
        function resolveDependencies() { ++root.actions; root.resolving = true; }
    }
    readonly property var services: ({
        networkSettings: {links: links},
        dragMotion: plugin,
        safeMode: root.safeMode,
        settings: {openField: function(section, key) { if (section === "network" && key === "appRoutes") ++root.routeOpens; }},
        text: function(text, args) {
            for (const key in (args || {})) text = text.replace("{" + key + "}", args[key]);
            return text;
        }
    })
    Flickable {
        anchors.fill: parent
        clip: true
        contentHeight: section.implicitHeight + 16
        SettingsSection {
            id: section
            x: 8; y: 8; width: parent.width - 16
            title: "Experimental"
            prominent: true
            helpText: "Experimental settings"
            SettingsLaunchProfiles {
                width: section.width
                services: root.services
            }
            SettingsRow {
                width: section.width
                label: "Drag motion in every app"
                helpText: "Experimental motion improvements"
                PentadToggle { checked: true }
            }
            SettingsDragMotion {
                width: section.width
                services: root.services
            }
        }
    }
}
