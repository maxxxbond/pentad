pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.components
import "../../logic/capture.mjs" as Capture

Column {
    id: root
    required property var services
    property bool active: false
    property bool locked: false
    property string saveRequest: ""
    property string message: ""
    readonly property var settings: Capture.parseRecordingSettings(services.config.documents.layout.barTools.recording)
    readonly property var devices: services.desktop.recordingDevices || ({ ok: false, microphones: [], mixing: false })
    readonly property bool needsMicrophone: settings.audio === 'microphone' || settings.audio === 'both'
    readonly property var modes: Capture.recordingAudioModes.map(function(mode) {
        return { value: mode.value, label: root.text(mode.label) };
    })
    readonly property int modeIndex: modes.findIndex(function(mode) { return mode.value === root.settings.audio; })
    readonly property var microphones: {
        const values = [{ id: '', label: text('System default') }].concat(devices.microphones || []);
        if (settings.microphone && !values.some(function(mic) { return mic.id === root.settings.microphone; }))
            values.push({ id: settings.microphone, label: text('Disconnected microphone') });
        return values;
    }
    readonly property int microphoneIndex: microphones.findIndex(function(mic) { return mic.id === root.settings.microphone; })
    spacing: Metrics.space1
    enabled: !locked && !saveRequest

    function text(source) { return services.text(source); }
    function save(key, value) {
        if (saveRequest || locked) return;
        const layout = services.config.documents.layout;
        const recording = Object.assign({}, settings);
        recording[key] = value;
        message = '';
        saveRequest = services.config.save('layout', Object.assign({}, layout, {
            barTools: Object.assign({}, layout.barTools, { recording: recording })
        }));
    }
    onActiveChanged: {
        if (active) message = '';
        if (active && typeof services.desktop.refreshRecordingDevices === 'function') services.desktop.refreshRecordingDevices();
        else if (!active && typeof services.desktop.cancelRecordingDevices === 'function') services.desktop.cancelRecordingDevices();
    }
    Timer {
        interval: 3000
        running: root.active && !root.locked
        repeat: true
        onTriggered: if (typeof root.services.desktop.refreshRecordingDevices === 'function') root.services.desktop.refreshRecordingDevices()
    }
    Connections {
        target: root.services.config
        function onCommandFinished(requestId, result) {
            if (requestId !== root.saveRequest) return;
            root.saveRequest = '';
            if (!result.ok) {
                root.message = root.text('Could not save recording settings. Try again.');
                if (result.reason === 'conflict') root.services.config.reload('layout');
            }
            audioMode.currentIndex = Qt.binding(function() { return root.modeIndex; });
            microphone.currentIndex = Qt.binding(function() { return root.microphoneIndex; });
        }
    }
    PentadText {
        text: root.text('Recording audio')
        role: 'caption'
        color: Theme.tokens.textMuted
    }
    PentadComboBox {
        id: audioMode
        objectName: 'recording-audio-mode'
        width: parent.width
        model: root.modes
        textRole: 'label'
        currentIndex: root.modeIndex
        onModelChanged: Qt.callLater(function() {
            audioMode.currentIndex = Qt.binding(function() { return root.modeIndex; });
        })
        accessibleName: root.text('Recording audio')
        onActivated: function(index) { root.save('audio', root.modes[index].value); }
    }
    PentadText {
        visible: root.needsMicrophone
        text: root.text('Microphone')
        role: 'caption'
        color: Theme.tokens.textMuted
    }
    PentadComboBox {
        id: microphone
        objectName: 'recording-microphone'
        visible: root.needsMicrophone
        width: parent.width
        model: root.microphones
        textRole: 'label'
        currentIndex: root.microphoneIndex
        onModelChanged: Qt.callLater(function() {
            microphone.currentIndex = Qt.binding(function() { return root.microphoneIndex; });
        })
        accessibleName: root.text('Recording microphone')
        onActivated: function(index) { root.save('microphone', root.microphones[index].id); }
    }
    PentadText {
        objectName: 'recording-settings-message'
        width: parent.width
        role: 'caption'
        color: Theme.tokens.textMuted
        wrapMode: Text.WordWrap
        text: root.message || (!root.active || root.settings.audio === 'none' ? ''
            : !root.devices.ok ? root.text(root.devices.message || 'Audio devices are unavailable')
            : root.needsMicrophone && (!root.devices.microphones.length
                || root.settings.microphone && !root.devices.microphones.some(function(mic) { return mic.id === root.settings.microphone; }))
                ? root.text('The selected microphone is unavailable. Choose a microphone and try again.')
            : root.settings.audio === 'both' && !root.devices.mixing
                ? root.text('Recording system audio and a microphone together needs FFmpeg') : '')
        visible: text !== ''
    }
}
