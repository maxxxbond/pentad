pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell.Io
import "../logic/discord-voice.mjs" as Rules

// The Discord voice call (tools/pentad_discord.py over Discord's local RPC socket).
//
// The helper runs only while voice in the island is on and a client id of the user's own Discord
// application is entered; it waits quietly while Discord is closed. Without a client id the island still
// shows a call from the microphone (services.audio), which needs nothing here. Preview mode shows a
// sample call and never starts a process. The client secret is a function argument on its way to the
// helper's stdin, never a property.
QtObject {
    id: root
    property var config
    property bool preview: false
    property bool safeMode: false
    // False while the shell is still starting; see Config.settled.
    property bool settled: true

    readonly property var documentValue: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property bool enabled: documentValue.discordVoice === true
    readonly property string clientId: /^\d{5,30}$/.test(String(documentValue.discordClientId || '').trim())
        ? String(documentValue.discordClientId).trim() : ''
    readonly property string helperPath: config && config.helperPath ? config.helperPath.replace(/pentad-files\.py$/, 'pentad_discord.py') : ''
    readonly property bool active: !preview && !safeMode && settled && enabled && clientId !== '' && helperPath !== ''

    property var state: preview ? root.sample() : Rules.initialState

    function sample() {
        let next = Rules.initialState;
        const events = [
            { event: 'status', status: 'ready' }, { event: 'user', id: '1' },
            { event: 'channel', channel: { id: '10', name: 'Squad', members: [
                { id: '1', name: 'You' }, { id: '2', name: 'Ada' }, { id: '3', name: 'Bo' }, { id: '4', name: 'Cy' }] } },
            { event: 'speaking', id: '2', speaking: true }];
        for (let i = 0; i < events.length; ++i) next = Rules.reduce(next, events[i]);
        return next;
    }

    function send(message) {
        if (helper.running) helper.write(JSON.stringify(message) + '\n');
    }
    // Island and Settings actions; each does nothing without a live helper.
    function toggleMute() { send({ cmd: 'toggle-mute' }); }
    function toggleDeaf() { send({ cmd: 'toggle-deaf' }); }
    function command(name) {
        if (name === 'toggle-mute' || name === 'toggle-deaf') send({ cmd: name });
    }
    // Stores the client secret (when one is given) and asks Discord for permission.
    function authorize(clientSecret) {
        if (typeof clientSecret === 'string' && clientSecret.trim() !== '') send({ cmd: 'store-secret', value: clientSecret.trim() });
        send({ cmd: 'authorize' });
    }
    function forget() {
        send({ cmd: 'forget' });
        state = Rules.initialState;
    }

    property Process helper: Process {
        command: ['python3', '-I', root.helperPath, '--client-id', root.clientId]
        running: root.active
        stdinEnabled: true
        stdout: SplitParser {
            splitMarker: '\n'
            onRead: function(line) {
                let event = null;
                try { event = JSON.parse(String(line)); } catch (error) { return; }
                root.state = Rules.reduce(root.state, event);
            }
        }
        onRunningChanged: if (!running && !root.preview) root.state = Rules.initialState
    }
    // A helper that stopped on its own comes back after a pause, while it is still wanted.
    property Timer revive: Timer {
        interval: 10000
        running: root.active && !root.helper.running
        onTriggered: root.helper.running = Qt.binding(() => root.active)
    }
    // A new client id means a new helper.
    onClientIdChanged: if (helper.running) {
        helper.running = false;
        helper.running = Qt.binding(() => root.active);
    }
}
