pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme

Item {
    id: root
    required property var services
    readonly property var session: services.session
    readonly property string displayName: session.displayName || session.userName || "—"
    // Rarely used, consequential actions live behind the power button; lock stays one click away.
    readonly property var powerActions: [
        { key: "logout", icon: "logout-symbolic.svg", label: services.text("Log out") },
        { key: "reboot", icon: "restart-alt-symbolic.svg", label: services.text("Restart") },
        { key: "poweroff", icon: "power-settings-new-symbolic.svg", label: services.text("Shut down") }
    ]
    readonly property bool powerPending: ["logout", "reboot", "poweroff"].includes(session.pending)
    property bool editing: false
    property alias powerMenu: powerMenu
    signal detailsRequested(string section)
    signal editRequested()
    readonly property int controlSize: 40
    readonly property int inset: Metrics.capsulePadding
    readonly property int actionSize: controlSize - 2 * inset
    readonly property real identityRoom: width - controlSize - 2 * Metrics.space3 - 4 * actionSize - 2 * inset
    readonly property bool stacked: width > 0 && identityRoom < Math.min(Metrics.textBody * 10,
        Math.max(userText.implicitWidth, hostText.implicitWidth))
    implicitHeight: stacked ? controlSize * 2 + Metrics.space1 : 48

    // The session service re-reads what the session may do only while a header is on screen.
    property var heldSession: null
    function holdSession(on) {
        const service = on ? session : heldSession;
        if (!service || typeof service.acquire !== "function") return;
        if (on) service.acquire(root);
        else service.release(root);
        heldSession = on ? service : null;
    }
    onVisibleChanged: holdSession(visible)
    Component.onCompleted: holdSession(visible)
    Component.onDestruction: holdSession(false)

    function iconUrl(name) { return Qt.resolvedUrl("../../assets/icons/material/controls/" + name); }

    function openSettings() {
        if (root.services.popups) root.services.popups.close();
        root.services.settings.openPage();
    }

    function requestAction(key) {
        powerMenu.close();
        root.session.request(key);
        if (root.session.state.error) root.detailsRequested("session");
    }

    // Holding a power action to the end of its fill is the confirmation; there is no second step.
    function commitAction(key) {
        powerMenu.close();
        if (root.session.request(key)) root.session.confirm();
        if (root.session.state.error) root.detailsRequested("session");
    }

    Rectangle {
        id: logoMark
        objectName: "control-center-logo"
        anchors.left: parent.left
        y: root.stacked ? 0 : Math.floor((parent.height - height) / 2)
        width: root.controlSize
        height: width
        radius: height / 2
        color: Theme.tokens.surfaceRaised
        Accessible.ignored: true
        PentadLogo {
            anchors.centerIn: parent
            pixelSize: Metrics.logo - 4
            color: Theme.tokens.textStrong
            Accessible.ignored: true
        }
    }
    Column {
        anchors.left: logoMark.right
        anchors.leftMargin: Metrics.space3
        anchors.right: root.stacked ? parent.right : actionGroup.left
        anchors.rightMargin: root.stacked ? 0 : Metrics.space3
        y: Math.floor(((root.stacked ? root.controlSize : parent.height) - height) / 2)
        PentadText {
            id: userText
            objectName: "control-center-user-name"
            width: parent.width
            text: root.displayName
            role: "section"
            solid: true
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
        }
        PentadText {
            id: hostText
            objectName: "control-center-host-name"
            width: parent.width
            text: root.session.hostName || "—"
            role: "caption"
            solid: true
            color: Theme.tokens.textMuted
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
        }
    }

    component HeaderAction: Button {
        id: action
        property url iconSource: ""
        property bool selected: false
        property bool busy: false
        width: root.stacked ? Math.max(root.actionSize, (root.width - 2 * root.inset) / 4) : root.actionSize
        height: root.actionSize
        padding: 0
        hoverEnabled: true
        Accessible.name: text
        Accessible.role: Accessible.Button
        Accessible.description: busy ? root.services.text("In progress") : ""
        PentadHint {
            text: action.text
            shown: action.hovered || action.visualFocus
        }
        background: Rectangle {
            radius: height / 2
            opacity: action.enabled || action.busy ? 1 : Metrics.stateDisabled
            color: action.busy ? receipt.wash : action.selected ? Theme.tokens.accent
                : action.pressed ? Theme.tokens.outline
                : action.hovered || action.checked ? Theme.tokens.surfaceOverlay : "transparent"
            border.width: action.visualFocus ? Metrics.focusRing : 0
            border.color: action.selected ? Theme.tokens.onAccent : Theme.tokens.accent
            Behavior on color { ColorAnimation { duration: Motion.state } }
        }
        contentItem: Item {
            PentadIcon {
                visible: !action.busy
                anchors.centerIn: parent
                source: action.iconSource
                pixelSize: Metrics.statusIcon
                color: action.selected ? Theme.tokens.onAccent : Theme.tokens.text
                opacity: action.enabled ? (action.hovered || action.selected ? 1 : 0.88) : Metrics.stateDisabled
                Behavior on color { ColorAnimation { duration: Motion.state } }
                Accessible.ignored: true
            }
            PentadActionFeedback {
                id: receipt
                objectName: "session-action-feedback"
                phase: action.busy ? "pending" : "idle"
                anchors.centerIn: parent
                width: Metrics.statusIcon
                height: width
            }
        }
    }

    Rectangle {
        id: actionGroup
        anchors.right: parent.right
        y: root.stacked ? root.controlSize + Metrics.space1 : Math.floor((parent.height - height) / 2)
        width: actionRow.width + root.inset * 2
        height: root.controlSize
        radius: height / 2
        color: Theme.tokens.surfaceRaised
        Row {
            id: actionRow
            x: root.inset
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0
            HeaderAction {
                objectName: "control-center-session-edit"
                text: root.editing ? root.services.text("Done") : root.services.text("Edit grid")
                iconSource: root.iconUrl(root.editing ? "check-symbolic.svg" : "edit-symbolic.svg")
                selected: root.editing
                Accessible.checked: root.editing
                onClicked: root.editRequested()
            }
            HeaderAction {
                objectName: "control-center-session-settings"
                text: root.services.text("System settings")
                iconSource: root.iconUrl("settings-symbolic.svg")
                onClicked: root.openSettings()
            }
            HeaderAction {
                objectName: "control-center-session-lock"
                text: root.services.text("Lock")
                iconSource: root.iconUrl("lock-symbolic.svg")
                enabled: root.session.canRequest("lock")
                busy: root.session.pending === "lock"
                onPressed: root.requestAction("lock")
            }
            HeaderAction {
                id: powerButton
                objectName: "control-center-session-menu"
                text: root.services.text("Power")
                iconSource: root.iconUrl("power-settings-new-symbolic.svg")
                checked: powerMenu.opened
                busy: root.powerPending
                Accessible.role: Accessible.ButtonMenu
                onPressed: powerMenu.toggle()
            }
        }
    }

    AttachedPopover {
        id: powerMenu
        objectName: "control-center-power-menu"
        anchorItem: powerButton
        manager: root.services.popups || null
        contentItem: Column {
            width: 208
            spacing: Metrics.space1
            Repeater {
                model: root.powerActions
                delegate: PentadHoldButton {
                    id: menuAction
                    required property var modelData
                    objectName: "control-center-session-" + modelData.key
                    width: parent.width
                    destructive: modelData.key === "poweroff"
                    enabled: root.session.canRequest(modelData.key)
                    text: modelData.label
                    hintText: root.services.text("Press and hold")
                    iconSource: root.iconUrl(modelData.icon)
                    Accessible.name: modelData.label
                    Accessible.description: enabled ? root.services.text("Hold to confirm")
                        : root.services.text("Action unavailable")
                    onConfirmed: root.commitAction(modelData.key)
                }
            }
        }
    }

    Connections {
        target: root.session
        ignoreUnknownSignals: true
        function onActionFinished(action, ok) {
            if (!ok) root.detailsRequested("session");
            else if (action === "lock" && root.services.popups) root.services.popups.close();
        }
    }
}
