pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/discord-voice.mjs" as Voice

// Settings → Games → Voice chat, under the client ID: the connection to the user's own Discord
// application (services/DiscordVoice.qml). The client secret goes from this field to the helper and the
// keyring on Connect and is cleared at once; it is never shown again or kept in a property.
Item {
    id: root
    required property var services
    readonly property var voice: services.discordVoice || null
    readonly property var document: services.config && services.config.documents ? services.config.documents.interface || ({}) : ({})
    readonly property bool wanted: document.discordVoice === true
    readonly property bool configured: !!voice && voice.clientId !== ""
    readonly property var summary: Voice.connectionSummary(voice ? voice.state : null, configured, (source, args) => root.t(source, args))
    readonly property bool asksSecret: configured && summary.action === "authorize"
    objectName: "settings-panel-discord-voice"
    implicitHeight: rows.implicitHeight
    visible: wanted && !!voice

    function t(source, args) {
        return services.text(source, args);
    }
    function connect() {
        if (!root.voice) return;
        root.voice.authorize(secretInput.text);
        secretInput.text = "";
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width
        SettingsRow {
            width: rows.width
            visible: root.asksSecret
            label: root.t("Client secret")
            helpText: root.t("Only for a confidential application. Kept in the keyring.")
            PentadTextField {
                id: secretInput
                objectName: "settings-discord-secret"
                width: 220
                implicitHeight: Metrics.controlSmall
                fill: Theme.tokens.surfaceOverlay
                echoMode: TextInput.Password
                passwordCharacter: "•"
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                placeholderText: root.t("Optional")
                accessibleName: root.t("Client secret")
                Keys.onReturnPressed: root.connect()
            }
        }
        SettingsRow {
            width: rows.width
            label: root.t("Status")
            helpText: root.summary.tone === "error" ? "" : root.summary.text
            error: root.summary.tone === "error"
            errorText: root.summary.tone === "error" ? root.summary.text : ""
            PentadButton {
                objectName: "settings-discord-connect"
                visible: root.summary.action === "authorize"
                controlHeight: Metrics.controlSmall
                variant: "primary"
                text: root.t("Connect")
                requestedEnabled: !root.services.safeMode
                onClicked: root.connect()
            }
            PentadButton {
                objectName: "settings-discord-forget"
                visible: root.summary.action === "forget"
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                text: root.t("Disconnect")
                onClicked: root.voice.forget()
            }
        }
    }
}
