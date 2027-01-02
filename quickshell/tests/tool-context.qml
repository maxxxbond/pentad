import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.theme
import qs.services
import "../features/bar"
import "../logic/i18n.mjs" as I18nLogic

ShellRoot {
    id: root
    property TestEvent pointer: TestEvent {}
    property var checks: []
    property var actions: []
    property bool finishing: false
    property bool translatedRecording: false
    property var recordResponses: []
    readonly property var firstScreen: ({ name: 'DP-1', x: 0, y: 0, width: 1280, height: 720 })
    readonly property var secondScreen: ({ name: 'HDMI-A-1', x: 1280, y: 0, width: 1280, height: 720 })
    property var recordScreens: [firstScreen, secondScreen]
    property Desktop recordingDesktop: Desktop {
        preview: false
        safeMode: false
        telemetryEnabled: false
        recordingScreens: root.recordScreens
    }
    Connections {
        target: root.recordingDesktop
        function onCommandFinished(requestId, result) {
            root.recordResponses = root.recordResponses.concat([{ id: requestId, result: result }]);
        }
    }
    property var desktopValue: ({ recording: false, recordPending: true, inhibited: false, inhibitPending: true })
    property Services nativeServices: Services { preview: true; safeMode: true }

    QtObject {
        id: fakeDesktop
        property bool preview: false
        property bool safeMode: false
        property var state: ({ kind: "ready", value: root.desktopValue })
        property var recordingOutputs: ['DP-1', 'HDMI-A-1']
        property string recordingDefaultOutput: 'DP-1'
        property var recordingDevices: ({ ok: true, mixing: true, defaultMicrophone: 'fixture-mic',
            microphones: [{ id: 'fixture-mic', label: 'Fixture USB microphone' }] })
        function refreshRecordingDevices() {}
        function cancelRecordingDevices() {}
        function command(action) {
            root.actions = root.actions.concat([action]);
            return "fixture-command-" + root.actions.length;
        }
    }
    QtObject {
        id: fakeNotifications
        property var state: ({ status: "available", dnd: false })
    }
    QtObject {
        id: fakeConfig
        property bool failSave: false
        property int serial: 0
        property var documents: {
            const nativeConfig = root.nativeServices.config;
            const layout = nativeConfig.documents.layout;
            const tools = Object.assign({}, layout.barTools, { show: Object.assign({}, layout.barTools.show, { record: true }) });
            return { layout: Object.assign({}, layout, { barTools: tools }) };
        }
        signal commandFinished(string requestId, var result)
        function save(name, value) {
            const request = 'fixture-save-' + (++serial);
            if (!failSave) documents = Object.assign({}, documents, { [name]: value });
            Qt.callLater(function() { fakeConfig.commandFinished(request, { ok: !fakeConfig.failSave, reason: 'io' }); });
            return request;
        }
    }
    QtObject {
        id: fakeServices
        readonly property bool preview: false
        readonly property bool safeMode: false
        // Capture is the only screen tool on a fresh config; the fixture also shows Record to test its guards.
        readonly property var config: fakeConfig
        readonly property var plugins: root.nativeServices.plugins
        readonly property var hyprland: root.nativeServices.hyprland
        readonly property var audio: root.nativeServices.audio
        readonly property var power: root.nativeServices.power
        readonly property var network: root.nativeServices.network
        readonly property var tray: root.nativeServices.tray
        readonly property var media: root.nativeServices.media
        readonly property var artwork: root.nativeServices.artwork
        readonly property var lyrics: root.nativeServices.lyrics
        readonly property var visualizer: root.nativeServices.visualizer
        readonly property var shelf: root.nativeServices.shelf
        readonly property var activity: root.nativeServices.activity
        readonly property var navigation: root.nativeServices.navigation
        readonly property var desktop: fakeDesktop
        readonly property var notifications: fakeNotifications
        readonly property var popups: null
        function brightnessFor(outputId) { return root.nativeServices.brightnessFor(outputId); }
        function releaseBrightness(outputId) { root.nativeServices.releaseBrightness(outputId); }
        function text(source, args) {
            const translated = { 'Recording audio': '[Recording audio extended]', 'System + microphone': '[System + microphone extended]',
                'Microphone': '[Microphone extended]', 'Recording microphone': '[Recording microphone extended]' };
            return root.translatedRecording && translated[source] ? translated[source] : I18nLogic.english.text(source, args);
        }
        function plural(count, one, other, args) { return I18nLogic.english.plural(count, one, other, args); }
    }

    function check(name, passed, detail) {
        checks.push({ name: name, passed: passed === true, detail: detail || "" });
    }

    function recorderReply(request) {
        for (let attempt = 0; attempt < 160; ++attempt) {
            const response = recordResponses.find(function(value) { return value.id === request; });
            if (response) return response.result;
            testCase.wait(25);
        }
        return { ok: false, message: 'No recorder reply' };
    }

    function testRecorderLifecycle() {
        const countdown = recordingDesktop.command('record-screen:HDMI-A-1');
        check('explicit-start-pins-the-second-output', recordingDesktop.recordCountdown === 3
            && recordingDesktop.recordTarget.output === 'HDMI-A-1');
        root.recordScreens = [root.firstScreen];
        const vanished = recorderReply(countdown);
        check('monitor-removal-cancels-countdown-without-starting-another-screen',
            vanished.reason === 'record-output-missing' && !recordingDesktop.recordPending
            && !recordingDesktop.recorderProcess.running && recordingDesktop.recordCountdown === 0);
        const stale = recorderReply(recordingDesktop.command('record-screen:HDMI-A-1'));
        check('starting-with-a-stale-selection-is-refused', stale.reason === 'record-output-missing'
            && !recordingDesktop.recordPending && !recordingDesktop.recorderProcess.running);
        root.recordScreens = [root.firstScreen, root.secondScreen];
        for (const mode of ['none', 'system', 'microphone', 'both']) {
            recordingDesktop.barTools = { recording: { audio: mode, microphone: 'mic ; $(literal)' } };
            const started = recorderReply(recordingDesktop.command('record-screen:HDMI-A-1'));
            check('desktop-starts-' + mode + '-recording', started.ok && recordingDesktop.recording
                && !recordingDesktop.recordPending && recordingDesktop.recordTarget.output === 'HDMI-A-1', JSON.stringify(started));
            const stopped = recorderReply(recordingDesktop.command('record'));
            check('desktop-finishes-' + mode + '-recording', stopped.ok && !recordingDesktop.recording
                && !recordingDesktop.recordPending, JSON.stringify(stopped));
        }
        recordingDesktop.barTools = { recording: { audio: 'microphone', microphone: 'removed-microphone' } };
        const missing = recorderReply(recordingDesktop.command('record-screen'));
        check('desktop-reports-a-missing-microphone-and-clears-pending', !missing.ok && missing.reason === 'record-microphone-missing'
            && !recordingDesktop.recording && !recordingDesktop.recordPending, JSON.stringify(missing));
        recordingDesktop.safeMode = true;
        const denied = recorderReply(recordingDesktop.command('record-screen'));
        check('safe-mode-never-starts-a-recorder', !denied.ok && denied.reason === 'denied'
            && !recordingDesktop.recorderProcess.running);
    }

    function findText(item, value) {
        if (!item) return null;
        if (item.text === value) return item;
        for (const child of item.children || []) {
            const found = findText(child, value);
            if (found) return found;
        }
        return null;
    }

    function findPointer(item) {
        if (!item) return null;
        if (item.acceptedButtons !== undefined && typeof item.forceActiveFocus === "function")
            return item;
        for (const child of item.children || []) {
            const found = findPointer(child);
            if (found) return found;
        }
        return null;
    }

    function findNamed(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const child of item.children || []) {
            const found = findNamed(child, name);
            if (found) return found;
        }
        return null;
    }

    function findButton(item, value) {
        if (!item) return null;
        if (item.text === value && item.requestedEnabled !== undefined)
            return item;
        for (const child of item.children || []) {
            const found = findButton(child, value);
            if (found) return found;
        }
        return null;
    }

    function finish() {
        if (finishing) return;
        finishing = true;
        const artifact = Quickshell.env("PENTAD_ARTIFACT_PATH");
        function complete() {
            const finalPassed = root.checks.length > 0 && root.checks.every(function(item) { return item.passed; });
            console.log("PENTAD_TEST " + JSON.stringify({ status: finalPassed ? "pass" : "fail", checks: root.checks }));
            Qt.quit();
        }
        function saveGallery() {
            if (!artifact) { complete(); return; }
            captureSurface.grabToImage(function(result) {
                root.check("tool-context-capture-saved", result.saveToFile(artifact));
                complete();
            });
        }
        if (artifact && toolWidget.contextPopup.opened) {
            popupCaptureDeadline.start();
            toolWidget.contextPopup.surface.grabToImage(function(result) {
                popupCaptureDeadline.stop();
                const saved = result.saveToFile(artifact + ".popover.png");
                root.check("optional-popover-surface-capture", saved,
                    saved ? "captured" : "surface grab returned no image; geometry was checked");
                saveGallery();
            });
        } else saveGallery();
    }

    Component.onCompleted: {
        Theme.resolve({
            appearance: Quickshell.env("PENTAD_GALLERY_APPEARANCE") || "dark",
            accent: Quickshell.env("PENTAD_GALLERY_ACCENT") || "#869677",
            fontFamily: "Geist",
            reducedMotion: true,
        });
        toolWidget.contextPopup.grabFocus = false;
    }

    FloatingWindow {
        id: fixtureWindow
        visible: true
        implicitWidth: 1280
        implicitHeight: 220
        color: "#101210"
        Rectangle {
            id: captureSurface
            anchors.fill: parent
            color: "#1b1e1b"
            BarFace {
                id: barFace
                x: 0; y: 0; width: 1280; height: 40
                services: nativeServices
                outputId: "tool-context-fixture"
                ToolsWidget {
                    id: toolWidget
                    x: (parent.width - width) / 2
                    y: 6
                    services: fakeServices
                    onActivated: function(action) { root.actions = root.actions.concat([action]); }
                }
            }
        }
    }

    TestCase {
        id: testCase
        name: "ToolContext"
        when: false

        function test_contextAndPendingGuards() {
            wait(40);
            const record = toolWidget.buttonRepeater.itemAt(3);
            const inhibit = toolWidget.buttonRepeater.itemAt(1);
            const screenshot = toolWidget.buttonRepeater.itemAt(2);
            const popup = toolWidget.contextPopup;

            root.check("pending-actions-block-primary-record", record.pending
                && pointer.mouseClick(record, record.width / 2, record.height / 2,
                    Qt.LeftButton, Qt.NoModifier, 0) && root.actions.length === 0);
            root.check("pending-actions-block-primary-inhibit", inhibit.pending
                && pointer.mouseClick(inhibit, inhibit.width / 2, inhibit.height / 2,
                    Qt.LeftButton, Qt.NoModifier, 0) && root.actions.length === 0);

            root.check("record-context-right-press-dispatched", pointer.mousePress(record,
                record.width / 2, record.height / 2, Qt.RightButton, Qt.NoModifier, 0));
            wait(40);
            root.check("record-context-opens-before-release", popup.opened && popup.anchorItem === record);
            root.check("record-context-right-release-dispatched", pointer.mouseRelease(record,
                record.width / 2, record.height / 2, Qt.RightButton, Qt.NoModifier, 0));
            wait(40);
            root.check("record-context-release-keeps-menu-open", popup.opened && popup.anchorItem === record);
            const recordStatus = root.findText(popup.contentItem, "In progress…");
            const recordAction = root.findButton(popup.contentItem, "Record area");
            root.check("record-context-open-and-compact", popup.opened && popup.anchorItem === record
                && popup.window.width > 0 && popup.window.surfaceWidth >= Metrics.settingsFieldWidth
                && popup.contentItem.width <= Metrics.settingsFieldWidth && popup.window.height > 0,
                JSON.stringify({ opened: popup.opened, width: popup.window.width, height: popup.window.height }));
            root.check("pending-record-context-is-readable-and-actions-disabled", !!recordStatus && !!recordAction && !recordAction.requestedEnabled
                && recordStatus.lineCount === 1, JSON.stringify({ status: !!recordStatus, action: !!recordAction }));
            root.check("inhibit-context-right-click-dispatched", pointer.mouseClick(inhibit,
                inhibit.width / 2, inhibit.height / 2, Qt.RightButton, Qt.NoModifier, 0));
            wait(40);
            const inhibitStatus = root.findText(popup.contentItem, "In progress…");
            const inhibitAction = root.findButton(popup.contentItem, "Turn on");
            root.check("open-context-retargets-in-place", popup.opened && popup.anchorItem === inhibit
                && toolWidget.contextControl === inhibit, JSON.stringify({ opened: popup.opened, anchor: popup.anchorItem === inhibit }));
            root.check("pending-inhibit-context-remains-readable", !!inhibitStatus
                && !inhibitAction && inhibitStatus.lineCount === 1
                && root.findText(popup.contentItem, "Prevent sleep").lineCount === 1);
            popup.close();
            root.desktopValue = { recording: false, recordPending: false, inhibited: false, inhibitPending: false };
            pointer.mouseClick(inhibit, inhibit.width / 2, inhibit.height / 2, Qt.RightButton, Qt.NoModifier, 0);
            wait(40);
            root.check("inactive-inhibit-context-omits-redundant-status", !root.findText(popup.contentItem, "Off")
                && !root.findButton(popup.contentItem, "Turn on"));
            popup.close();
            pointer.mouseClick(inhibit, inhibit.width / 2, inhibit.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
            root.check("inhibit-primary-click-still-dispatches", root.actions.length === 1 && root.actions[0] === "inhibit");
            root.actions = [];
            root.desktopValue = { recording: true, recordPending: false, inhibited: true, inhibitPending: false };
            pointer.mouseClick(record, record.width / 2, record.height / 2, Qt.RightButton, Qt.NoModifier, 0);
            wait(40);
            const audioMode = root.findNamed(popup.contentItem, 'recording-audio-mode');
            const fullScreen = root.findButton(popup.contentItem, 'Record full screen');
            root.check("active-record-context-locks-settings-and-start-actions", !!audioMode && !audioMode.enabled
                && !!fullScreen && !fullScreen.requestedEnabled && !root.findButton(popup.contentItem, "Stop recording"));
            popup.close();
            pointer.mouseClick(inhibit, inhibit.width / 2, inhibit.height / 2, Qt.RightButton, Qt.NoModifier, 0);
            wait(40);
            root.check("active-inhibit-context-omits-redundant-status", !root.findText(popup.contentItem, "On")
                && !root.findButton(popup.contentItem, "Turn off"));
            popup.close();
            const dnd = toolWidget.buttonRepeater.itemAt(0);
            pointer.mouseClick(dnd, dnd.width / 2, dnd.height / 2, Qt.RightButton, Qt.NoModifier, 0);
            wait(40);
            root.check("dnd-context-label-is-single-line-without-toggle", root.findText(popup.contentItem, "Do not disturb").lineCount === 1
                && !root.findButton(popup.contentItem, "Turn on"));
            popup.close();

            root.desktopValue = { recording: false, recordPending: false, inhibited: false, inhibitPending: false };
            root.check("screenshot-context-right-click-dispatched", pointer.mouseClick(screenshot,
                screenshot.width / 2, screenshot.height / 2, Qt.RightButton, Qt.NoModifier, 0));
            wait(40);
            const pickColor = root.findText(popup.contentItem, "Pick color");
            const recordScreen = root.findText(popup.contentItem, "Record full screen");
            root.check("screenshot-context-uses-real-bar-and-offers-color-picker", popup.opened
                && toolWidget.barItem === barFace && barFace.objectName === "pentad-bar-face"
                && !!pickColor && pickColor.enabled);
            root.check("screenshot-context-offers-full-screen-recording", !!recordScreen && recordScreen.enabled);
            if (pickColor) {
                const viewport = popup.contentItem.contentItem;
                viewport.contentY = Math.max(0, pickColor.mapToItem(viewport.contentItem, 0, 0).y - viewport.height / 2);
                wait(40);
            }
            if (pickColor) pointer.mouseClick(pickColor, pickColor.width / 2, pickColor.height / 2,
                Qt.LeftButton, Qt.NoModifier, 0);
            root.check("secondary-color-picker-action-forwarded", root.actions.length === 1
                && root.actions[0] === "color-picker", JSON.stringify(root.actions));

            popup.close();
            root.desktopValue = { recording: false, recordPending: false, inhibited: false, inhibitPending: false };
            pointer.mouseClick(record, record.width / 2, record.height / 2, Qt.RightButton, Qt.NoModifier, 0);
            wait(40);
            const mode = root.findNamed(popup.contentItem, 'recording-audio-mode');
            const mic = root.findNamed(popup.contentItem, 'recording-microphone');
            root.check('record-button-has-full-screen-and-four-audio-modes', !!root.findButton(popup.contentItem, 'Record full screen')
                && mode && mode.count === 4 && mode.enabled);
            if (mode) {
                pointer.mouseClick(mode, mode.width / 2, mode.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                wait(40);
                root.check('audio-mode-dropdown-opens', mode.popup.visible && mode.listOpen);
                const choice = mode.popup.contentItem.itemAtIndex(3);
                if (choice) pointer.mouseClick(choice, choice.width / 2, choice.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
            }
            wait(40);
            root.check('audio-choice-is-saved-and-microphone-picker-shown', fakeConfig.documents.layout.barTools.recording.audio === 'both'
                && mic && mic.visible && mic.count === 2);
            root.check('saving-audio-options-keeps-the-menu-on-its-original-button',
                popup.opened && popup.anchorItem === record && toolWidget.contextControl === record);
            if (mic) {
                pointer.mouseClick(mic, mic.width / 2, mic.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
                wait(40);
                const choice = mic.popup.contentItem.itemAtIndex(1);
                if (choice) pointer.mouseClick(choice, choice.width / 2, choice.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
            }
            wait(40);
            root.check('microphone-choice-is-saved', fakeConfig.documents.layout.barTools.recording.microphone === 'fixture-mic');
            fakeConfig.failSave = true;
            if (mode) { mode.currentIndex = 0; mode.activated(0); }
            wait(40);
            root.check('failed-save-keeps-the-previous-mode-and-shows-an-error', mode.currentIndex === 3
                && !!root.findText(popup.contentItem, 'Could not save recording settings. Try again.'));
            fakeConfig.failSave = false;
            fakeDesktop.recordingDevices = { ok: true, mixing: false, microphones: [] };
            wait(40);
            root.check('removed-microphone-is-kept-visible', mic.currentText === 'Disconnected microphone',
                JSON.stringify({ text: mic.currentText, index: mic.currentIndex }));
            const chosenScreen = root.findNamed(popup.contentItem, 'recording-output');
            const screenAction = root.findButton(popup.contentItem, 'Record full screen');
            const readiness = root.findNamed(popup.contentItem, 'recording-readiness');
            root.check('missing-mic-blocks-start', screenAction && !screenAction.requestedEnabled
                && readiness && readiness.text.indexOf('Mic missing') >= 0);
            root.translatedRecording = true;
            wait(40);
            root.check('translated-audio-mode-fits-the-menu', mode.currentText === '[System + microphone extended]'
                && mode.width > 0 && mode.width <= popup.contentItem.availableWidth,
                JSON.stringify({ text: mode.currentText, index: mode.currentIndex, width: mode.width, available: popup.contentItem.availableWidth }));
            root.translatedRecording = false;
            fakeDesktop.recordingDevices = { ok: true, mixing: true, defaultMicrophone: 'fixture-mic',
                microphones: [{ id: 'fixture-mic', label: 'Fixture USB microphone' }] };
            const controls = root.findNamed(popup.contentItem, 'recording-controls');
            if (chosenScreen) chosenScreen.activated(1);
            fakeNotifications.state = { status: 'available', dnd: false, focus: true };
            wait(40);
            root.check('status-shows-selected-screen-microphone-and-read-only-dnd',
                readiness && readiness.text === 'HDMI-A-1 · Mic ready · DND on' && root.actions.length === 1);
            fakeDesktop.recordingOutputs = ['DP-1'];
            wait(40);
            root.check('disconnected-selection-stays-selected-and-blocks-full-screen', screenAction
                && !screenAction.requestedEnabled && controls.selectedOutput === 'HDMI-A-1');
            fakeDesktop.recordingOutputs = ['DP-1', 'HDMI-A-1'];
            wait(40);
            controls.message = Array(60).join('Long audio device error for an overflow check. ');
            wait(40);
            const scroll = popup.contentItem.contentItem;
            root.check('long-recording-errors-scroll-within-the-output', popup.contentItem.contentHeight > popup.availableContentHeight
                && popup.window.surfaceHeight <= popup.window.sourceScreen.height);
            root.actions = [];
            if (screenAction) {
                scroll.contentY = Math.max(0, screenAction.mapToItem(scroll.contentItem, 0, 0).y - scroll.height / 2);
                wait(40);
                pointer.mouseClick(screenAction, screenAction.width / 2, screenAction.height / 2, Qt.LeftButton, Qt.NoModifier, 0);
            }
            root.check('full-screen-action-from-record-button-forwards-the-selected-output',
                root.actions.length === 1 && root.actions[0] === 'record-screen:HDMI-A-1');

            popup.close();
            wait(120);
            const recordPointer = root.findNamed(record, "tools-input-record") || root.findPointer(record);
            if (recordPointer) {
                recordPointer.focus = true;
                recordPointer.forceActiveFocus(Qt.OtherFocusReason);
            }
            wait(40);
            const activeFocusItem = fixtureWindow.contentItem.Window.window.activeFocusItem;
            root.check("record-context-input-focused-for-keyboard", !!recordPointer && recordPointer.activeFocus,
                JSON.stringify({ objectName: recordPointer ? recordPointer.objectName : "", activeFocusItem:
                    activeFocusItem ? activeFocusItem.objectName : "" }));
            const keyboardOpened = pointer.keyClick(Qt.Key_Menu, Qt.NoModifier, 0);
            wait(40);
            root.check("menu-key-opens-record-context", keyboardOpened && popup.opened
                && toolWidget.contextControl === record, JSON.stringify({ opened: popup.opened,
                    anchor: popup.anchorItem === record, context: toolWidget.contextControl === record }));
            root.check("context-popover-does-not-grab-focus", popup.grabFocus === false);
            popup.close();
            root.check("screenshot-context-reopens-for-native-capture", pointer.mouseClick(screenshot,
                screenshot.width / 2, screenshot.height / 2, Qt.RightButton, Qt.NoModifier, 0));
            wait(40);
            const screenshotAction = root.findButton(popup.contentItem, "Capture area");
            const screenshotHeader = root.findText(popup.contentItem, "Capture");
            root.check("bar-screenshot-menu-has-contract-continuous-corners", popup.opened
                && popup.anchorItem === screenshot && popup.window.geometry.bodyTop === 0
                && popup.window.geometry.radius === Metrics.attachedRadius
                && popup.window.geometry.contentLeft >= 0
                && popup.window.geometry.contentRight <= popup.window.width
                && popup.window.surfaceHeight <= popup.window.sourceScreen.height / Number(Quickshell.env('PENTAD_GALLERY_SCALE') || '1'),
                JSON.stringify({ opened: popup.opened, width: popup.window.width, height: popup.window.surfaceHeight,
                    bodyTop: popup.window.geometry.bodyTop, contentLeft: popup.window.geometry.contentLeft,
                    contentRight: popup.window.geometry.contentRight, captureButton: !!screenshotAction,
                    header: !!screenshotHeader }));
            root.check("bar-screenshot-menu-only-offers-secondary-action", !!screenshotHeader
                && screenshotHeader.lineCount === 1 && !screenshotAction
                && !!root.findButton(popup.contentItem, "Pick color"));
            root.testRecorderLifecycle();
            finish();
        }
    }

    Timer {
        id: popupCaptureDeadline
        interval: 400
        repeat: false
        onTriggered: {
            const artifact = Quickshell.env("PENTAD_ARTIFACT_PATH");
            if (!artifact) { Qt.quit(); return; }
            captureSurface.grabToImage(function(result) {
                root.check("tool-context-capture-saved", result.saveToFile(artifact));
                const passed = root.checks.length > 0 && root.checks.every(function(item) { return item.passed; });
                console.log("PENTAD_TEST " + JSON.stringify({ status: passed ? "pass" : "fail", checks: root.checks }));
                Qt.quit();
            });
        }
    }

    Timer {
        interval: 100
        running: true
        repeat: false
        onTriggered: testCase.test_contextAndPendingGuards()
    }
}
