pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/models-settings.mjs" as Rules

// The background worker's rows: its state, the jobs it finished, the size of its result cache with
// "Clear cache", and after how many idle minutes it stops (worker.idleExitSeconds in minutes).
Item {
    id: root
    required property var services
    readonly property var ms: services ? services.modelSettings : null
    readonly property var document: ms ? ms.document : null
    readonly property var tr: services.i18n
    readonly property var stats: ms ? ms.stats : null
    readonly property var cache: stats && stats.cache ? stats.cache : null
    readonly property string workerState: {
        const capabilities = services ? services.capabilities : null;
        const state = capabilities ? capabilities.state : null;
        if (!state || state.kind !== "ready") return state && state.reason === "preview" ? "off" : "down";
        return state.value.worker;
    }
    readonly property bool writable: !!ms && ms.writableState.ok
    objectName: "settings-model-worker"
    implicitHeight: rows.height

    function t(source, args) { return services.text(source, args); }
    function stateText() {
        switch (workerState) {
        case "ready": return t("running");
        case "starting": return t("starting…");
        case "idle": return t("stopped");
        case "crash-loop": return t("failing");
        case "off": return t("off");
        default: return t("unavailable");
        }
    }
    function stateInk() {
        if (workerState === "ready") return Theme.tokens.success;
        if (workerState === "crash-loop" || workerState === "down") return Theme.tokens.error;
        return Theme.tokens.textMuted;
    }
    function summary() {
        const parts = [];
        if (stats) {
            const done = (stats.completed || 0);
            parts.push(services.plural(done, "{count} job", "{count} jobs"));
        }
        const cap = cache ? cache.maxBytes : document && document.worker ? document.worker.cacheMiB * 1024 * 1024 : 0;
        if (cache) parts.push(t("cache ") + Rules.binaryText(cache.bytes, tr) + t(" of ") + Rules.binaryText(cap, tr));
        else if (cap > 0) parts.push(t("cache up to ") + Rules.binaryText(cap, tr));
        return parts.join(" · ");
    }

    Column {
        id: rows
        width: root.width

        Item {
            objectName: "settings-model-worker-status"
            width: rows.width
            height: Metrics.settingsRowMinHeight + Metrics.space1
            SettingsModelTag {
                id: stateTag
                objectName: "settings-model-worker-state"
                x: Metrics.settingsRowInset
                anchors.verticalCenter: parent.verticalCenter
                text: root.stateText()
                ink: root.stateInk()
                dot: true
            }
            PentadText {
                objectName: "settings-model-worker-summary"
                anchors.left: stateTag.right
                anchors.leftMargin: Metrics.space3
                anchors.right: clear.left
                anchors.rightMargin: Metrics.space3
                anchors.verticalCenter: parent.verticalCenter
                text: root.summary()
                textFormat: Text.PlainText
                font.features: ({ tnum: 1 })
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            PentadButton {
                id: clear
                objectName: "settings-model-clear-cache"
                anchors.right: parent.right
                anchors.rightMargin: Metrics.settingsRowInset
                anchors.verticalCenter: parent.verticalCenter
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                text: root.t("Clear cache")
                pending: !!root.ms && root.ms.busy === "clear-cache"
                requestedEnabled: !!root.ms && root.ms.blocked !== "preview" && !!root.cache && root.cache.entries > 0
                onClicked: root.ms.clearCache()
            }
        }
        Item {
            objectName: "settings-model-worker-idle"
            width: rows.width
            height: Metrics.settingsRowMinHeight + Metrics.space1
            Rectangle {
                x: Metrics.settingsRowInset
                width: parent.width - 2 * Metrics.settingsRowInset
                height: 1
                color: Theme.tokens.outline
            }
            PentadText {
                x: Metrics.settingsRowInset
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - idle.width - unit.width - 3 * Metrics.space3
                text: root.t("Stop when idle for")
                textFormat: Text.PlainText
                font.weight: Font.Medium
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            PentadSpinBox {
                id: idle
                objectName: "settings-model-idle-minutes"
                capsule: Metrics.settingsFieldCapsule
                anchors.right: unit.left
                anchors.rightMargin: Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                accessibleName: root.t("Idle minutes before stopping")
                from: Rules.idleMinutesRange.min
                to: Rules.idleMinutesRange.max
                value: Rules.idleMinutes(root.document)
                enabled: root.writable && !(root.ms && root.ms.busy === "idle")
                onValueModified: {
                    root.ms.setIdleMinutes(value);
                    value = Qt.binding(function() { return Rules.idleMinutes(root.document); });
                }
            }
            PentadText {
                id: unit
                anchors.right: parent.right
                anchors.rightMargin: Metrics.settingsRowInset
                anchors.verticalCenter: parent.verticalCenter
                text: root.t("min")
                textFormat: Text.PlainText
                color: Theme.tokens.textMuted
                wrapMode: Text.NoWrap
            }
        }
    }
}
