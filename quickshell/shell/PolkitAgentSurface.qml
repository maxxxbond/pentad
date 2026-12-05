pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Polkit
import qs.theme
import qs.features.polkit
import "../logic/polkit-agent.mjs" as Rules
import "../logic/workspaces.mjs" as Workspaces

// The agent and its window (see PolkitAgentHost.qml). While polkit has a request, a modal card on
// the focused output shows what the app asks for, an account chooser when several accounts may
// confirm, and the field for the answer PAM wants (usually the password). Enter confirms, Escape
// and Cancel decline. A wrong password shakes the card, and polkit starts a new attempt by itself.
// The typed text is cleared as soon as it is sent and whenever the request ends.
Item {
    id: root
    property var services: null
    readonly property bool registered: agent.isRegistered
    readonly property var flow: agent.isActive ? agent.flow : null
    // True from a submit until PAM asks again or the request ends.
    property bool submitted: false
    // Changes whenever the flow does; reading it re-evaluates the view.
    property int revision: 0
    readonly property var view: revision >= 0 ? Rules.dialogView(snapshot(), submitted) : ({})

    function t(source, args) {
        return root.services && typeof root.services.text === "function" ? root.services.text(source, args) : source;
    }

    // A plain copy of the flow for the rules; Quickshell lists are sequences, not arrays.
    function snapshot() {
        const flow = root.flow;
        if (!flow)
            return null;
        const identities = [];
        const list = flow.identities || [];
        for (let i = 0; i < list.length; ++i) {
            const identity = list[i];
            identities.push({
                id: identity.id,
                string: identity.string,
                displayName: identity.displayName,
                isGroup: identity.isGroup
            });
        }
        const selected = flow.selectedIdentity;
        return {
            message: flow.message,
            iconName: flow.iconName,
            actionId: flow.actionId,
            identities: identities,
            selectedIdentity: selected ? {
                id: selected.id,
                isGroup: selected.isGroup
            } : null,
            isResponseRequired: flow.isResponseRequired,
            inputPrompt: flow.inputPrompt,
            responseVisible: flow.responseVisible,
            supplementaryMessage: flow.supplementaryMessage,
            supplementaryIsError: flow.supplementaryIsError,
            isCompleted: flow.isCompleted,
            failed: flow.failed
        };
    }

    function submit(answer: string): void {
        const flow = root.flow;
        if (!flow || !root.view.canSubmit || answer.length === 0)
            return;
        root.submitted = true;
        root.revision++;
        flow.submit(answer);
    }
    function cancel(): void {
        if (root.flow)
            root.flow.cancelAuthenticationRequest();
    }
    function chooseIdentity(index: int): void {
        const flow = root.flow;
        if (!flow || index < 0 || index >= flow.identities.length)
            return;
        root.submitted = false;
        flow.selectedIdentity = flow.identities[index];
    }

    PolkitAgent {
        id: agent
        onAuthenticationRequestStarted: {
            root.submitted = false;
            root.revision++;
        }
        onIsRegisteredChanged: root.writeState()
    }

    Connections {
        target: root.flow
        ignoreUnknownSignals: true
        function onIsResponseRequiredChanged() {
            if (root.flow.isResponseRequired)
                root.submitted = false;
            root.revision++;
        }
        function onInputPromptChanged() {
            root.revision++;
        }
        function onResponseVisibleChanged() {
            root.revision++;
        }
        function onSupplementaryMessageChanged() {
            root.revision++;
        }
        function onSupplementaryIsErrorChanged() {
            root.revision++;
        }
        function onSelectedIdentityChanged() {
            root.revision++;
        }
        function onFailedChanged() {
            root.revision++;
        }
        function onIsCompletedChanged() {
            root.revision++;
        }
        function onAuthenticationFailed() {
            root.submitted = false;
            root.revision++;
            if (window.item)
                window.item.rejected();
        }
    }

    // `pentad doctor` reads this to know that the session's agent is Pentad.
    FileView {
        id: stateFile
        readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR") || ""
        path: runtime !== "" ? runtime + "/" + Rules.stateFileName : ""
        blockWrites: true
        printErrors: false
    }
    function writeState(): void {
        if (stateFile.path !== "")
            stateFile.setText(Rules.stateText(agent.isRegistered, Quickshell.processId));
    }
    Component.onCompleted: writeState()
    Component.onDestruction: if (stateFile.path !== "" && agent.isRegistered)
        stateFile.setText("")

    Loader {
        id: window
        active: root.flow !== null && !!root.view.active
        sourceComponent: Component {
            PanelWindow {
                id: panel
                function rejected(): void {
                    dialog.rejected();
                }

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }
                exclusiveZone: 0
                exclusionMode: ExclusionMode.Ignore
                color: "transparent"
                WlrLayershell.namespace: "pentad-polkit"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
                // The compositor closed the surface (its output went away): decline rather than
                // leave the app waiting for a dialog nobody can see.
                onClosed: root.cancel()
                // A password dialog never ends up in a saved clip: the whole output is blurred
                // while it is open (services/GameHub.qml).
                function reportPrivacy(open: bool): void {
                    const hub = root.services ? root.services.gameHub : null;
                    if (!hub || typeof hub.report !== "function")
                        return;
                    const screen = panel.screen;
                    const scale = screen ? (screen.devicePixelRatio || 1) : 1;
                    hub.report("polkit", open && screen ? {
                        output: screen.name,
                        x: 0,
                        y: 0,
                        width: screen.width * scale,
                        height: screen.height * scale
                    } : null);
                }
                Component.onDestruction: panel.reportPrivacy(false)
                Component.onCompleted: {
                    panel.screen = panel.focusedScreen();
                    panel.reportPrivacy(true);
                    const popups = root.services ? root.services.popups : null;
                    if (popups && typeof popups.close === "function")
                        popups.close();
                }

                function focusedScreen() {
                    const hyprland = root.services ? root.services.hyprland : null;
                    const focused = Workspaces.focusedOutput(hyprland ? hyprland.state : null);
                    return Quickshell.screens.find(screen => !!focused && screen.name === focused.name) || null;
                }

                // A modal dialog: the dimmed screen takes presses, and only the buttons decide.
                Rectangle {
                    anchors.fill: parent
                    color: Qt.alpha(Theme.tokens.surface, 0.56)
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.AllButtons
                        onPressed: dialog.answer.forceActiveFocus()
                    }
                }

                PolkitDialog {
                    id: dialog
                    anchors.centerIn: parent
                    width: Math.max(1, Math.min(implicitWidth, panel.width - 2 * Metrics.space6))
                    height: implicitHeight
                    view: root.view
                    t: (source, args) => root.t(source, args)
                    iconSource: root.view.iconName ? Quickshell.iconPath(root.view.iconName, true) : ""
                    onSubmitted: answer => root.submit(answer)
                    onCancelled: root.cancel()
                    onIdentityChosen: index => root.chooseIdentity(index)
                }
            }
        }
    }
}
