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
    property bool canStart: false
    property string preferredOutput: ""
    property string selectedOutput: ""
    property string saveRequest: ""
    property string message: ""
    signal startRequested(string action)
    readonly property var settings: Capture.parseRecordingSettings(services.config.documents.layout.barTools.recording)
    readonly property var devices: services.desktop.recordingDevices || null
    readonly property bool needsMicrophone: Capture.recordingUsesMicrophone(settings)
    readonly property string audioIssue: Capture.recordingAudioIssue(settings, devices)
    readonly property var outputNames: services.desktop.recordingOutputs || []
    readonly property bool outputAvailable: Capture.recordingOutput(outputNames, '', selectedOutput) !== ''
    readonly property var outputs: {
        const values = outputNames.map(name => ({ id: name, label: name }));
        if (selectedOutput && !outputAvailable)
            values.push({ id: selectedOutput, label: root.text('{screen} (disconnected)', { screen: selectedOutput }) });
        return values;
    }
    readonly property int outputIndex: outputs.findIndex(output => output.id === root.selectedOutput)
    readonly property var notifications: services.notifications ? services.notifications.state : null
    readonly property string dndStatus: !notifications || notifications.status !== 'available'
        ? 'DND unknown' : (notifications.dnd === true || notifications.focus === true ? 'DND on' : 'DND off')
    readonly property string micStatus: !needsMicrophone ? 'Mic off' : !devices ? 'Checking mic…'
        : !devices.ok ? 'Mic unknown' : Capture.recordingMicrophoneAvailable(settings, devices) ? 'Mic ready' : 'Mic missing'
    readonly property var modes: Capture.recordingAudioModes.map(function(mode) {
        return { value: mode.value, label: root.text(mode.label) };
    })
    readonly property int modeIndex: modes.findIndex(function(mode) { return mode.value === root.settings.audio; })
    readonly property var microphones: {
        const values = [{ id: '', label: text('System default') }].concat(devices && devices.microphones || []);
        if (settings.microphone && !values.some(function(mic) { return mic.id === root.settings.microphone; }))
            values.push({ id: settings.microphone, label: text('Disconnected microphone') });
        return values;
    }
    readonly property int microphoneIndex: microphones.findIndex(function(mic) { return mic.id === root.settings.microphone; })
    spacing: Metrics.space1
    enabled: !locked && !saveRequest

    function text(source, args) { return services.text(source, args); }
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
        if (active) {
            message = '';
            const focused = outputNames.includes(preferredOutput) ? preferredOutput : services.desktop.recordingDefaultOutput;
            selectedOutput = Capture.recordingOutput(outputNames, focused);
            if (typeof services.desktop.refreshRecordingDevices === 'function') services.desktop.refreshRecordingDevices(true);
        }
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
        text: root.text('Full screen output')
        role: 'caption'
        color: Theme.tokens.textMuted
    }
    PentadComboBox {
        id: screenPicker
        objectName: 'recording-output'
        width: parent.width
        enabled: root.outputs.length > 0
        model: root.outputs
        textRole: 'label'
        currentIndex: root.outputIndex
        accessibleName: root.text('Full screen output')
        onModelChanged: Qt.callLater(function() {
            if (!screenPicker) return;
            screenPicker.currentIndex = Qt.binding(function() { return root.outputIndex; });
        })
        onActivated: function(index) {
            if (root.outputs[index]) root.selectedOutput = root.outputs[index].id;
            screenPicker.currentIndex = Qt.binding(function() { return root.outputIndex; });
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
            if (!audioMode) return;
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
            // The controls can be gone by the time this runs (the menu closed in between).
            if (!microphone) return;
            microphone.currentIndex = Qt.binding(function() { return root.microphoneIndex; });
        })
        accessibleName: root.text('Recording microphone')
        onActivated: function(index) { root.save('microphone', root.microphones[index].id); }
    }
    PentadText {
        objectName: 'recording-readiness'
        width: parent.width
        role: 'caption'
        color: Theme.tokens.textMuted
        wrapMode: Text.Wrap
        text: root.text('{screen} · {mic} · {dnd}', {
            screen: root.outputAvailable ? root.selectedOutput
                : root.selectedOutput ? root.text('Screen disconnected') : root.text('No screen selected'),
            mic: root.text(root.micStatus),
            dnd: root.text(root.dndStatus)
        })
    }
    PentadText {
        objectName: 'recording-settings-message'
        width: parent.width
        role: 'caption'
        color: Theme.tokens.textMuted
        wrapMode: Text.WordWrap
        text: root.message || (root.active && root.audioIssue ? root.text(Capture.recordingProblemText(root.audioIssue)) : '')
        visible: text !== ''
    }
    Repeater {
        model: Capture.recordingMenu
        delegate: PentadButton {
            id: entry
            required property var modelData
            objectName: 'capture-menu-' + modelData.id
            width: root.width
            controlHeight: 28
            text: root.text(modelData.label)
            readonly property bool fullScreen: modelData.command === 'record-screen'
            requestedEnabled: root.active && root.canStart && !root.locked && !root.saveRequest && !root.audioIssue
                && (fullScreen ? root.outputAvailable : root.outputNames.length > 0)
            onClicked: if (requestedEnabled)
                root.startRequested(fullScreen ? 'record-screen:' + root.selectedOutput : modelData.command)
        }
    }
}
