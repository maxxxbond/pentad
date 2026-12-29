pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/hypr-plugin.mjs" as Plugin

// Inline state beneath the switch. No second card or error frame inside Experimental.
Item {
    id: root
    required property var services
    readonly property var plugin: services.dragMotion || null
    readonly property var status: plugin ? plugin.status : Plugin.idle()
    readonly property var plan: plugin?.dependencyPlan || ({})
    readonly property var packages: plan.packages ? Array.from(plan.packages) : []
    readonly property bool resolving: plugin?.resolving === true
    readonly property bool installing: resolving || (status.phase === "failed" && plan.canInstall === true && packages.length > 0)
    readonly property bool missingDependency: status.phase === "failed"
        && ["no-cmake", "no-compiler", "no-make", "no-pkg-config", "no-headers", "headers-mismatch", "dependency-check-failed"].includes(status.reason)
    readonly property string unavailableReason: Plugin.dependencyText(plan)
    readonly property string line: resolving ? "Installing dependencies…" : Plugin.statusText(status)
    objectName: "settings-panel-drag-motion"
    implicitHeight: body.implicitHeight + Metrics.space2
    visible: line !== ""

    function t(source, args) {
        return services.text(source, args);
    }

    Column {
        id: body
        x: Metrics.settingsRowInset
        width: Math.max(0, parent.width - 2 * x)
        spacing: Metrics.space2
        Item {
            id: statusRow
            width: body.width
            readonly property bool stacked: action.visible && width - action.implicitWidth - Metrics.space3 < 164
            height: stacked ? message.implicitHeight + Metrics.space2 + action.implicitHeight
                : Math.max(message.implicitHeight, action.visible ? action.implicitHeight : progress.visible ? progress.height : 0)
            PentadText {
                id: message
                objectName: "settings-drag-motion-message"
                y: statusRow.stacked ? 0 : Math.max(0, (statusRow.height - height) / 2)
                width: statusRow.stacked ? parent.width : Math.max(0, parent.width
                    - (action.visible ? action.width + Metrics.space3 : progress.visible ? progress.width + Metrics.space2 : 0))
                role: "caption"
                color: Plugin.isError(root.status) && !root.resolving ? Theme.tokens.error : Theme.tokens.textMuted
                text: root.t(root.line)
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
            }
            PentadButton {
                id: action
                objectName: "settings-drag-motion-retry"
                visible: root.resolving || root.installing || Plugin.canRetry(root.status)
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                x: statusRow.stacked ? 0 : parent.width - width
                y: statusRow.stacked ? message.height + Metrics.space2 : Math.max(0, (statusRow.height - height) / 2)
                width: Math.min(implicitWidth, parent.width)
                text: root.installing ? root.t("Install & retry") : root.t("Try again")
                pending: root.resolving
                keepPendingLabel: true
                actionFeedback: root.installing
                leadingIcon: root.installing ? Qt.resolvedUrl("../../assets/icons/material/activity/download-symbolic.svg") : ""
                requestedEnabled: !!root.plugin && !root.plugin.busy && !root.resolving && !root.services.safeMode
                    && (root.installing ? typeof root.plugin.resolveDependencies === "function" : typeof root.plugin.retry === "function")
                onClicked: {
                    if (root.installing) root.plugin.resolveDependencies();
                    else root.plugin.retry();
                }
            }
            PentadProgressRing {
                id: progress
                objectName: "settings-drag-motion-progress"
                accessibleName: root.t("In progress")
                visible: root.status.phase === "working" && !root.resolving
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                running: visible
            }
        }
        PentadText {
            width: parent.width
            visible: root.installing && root.packages.length > 0
            role: "caption"
            color: Theme.tokens.textMuted
            text: root.t("Required packages: {packages}", {packages: root.packages.join(", ")})
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
        }
        PentadText {
            width: parent.width
            visible: root.missingDependency && !root.installing && !!root.unavailableReason && root.unavailableReason !== root.line && !root.resolving
            role: "caption"
            color: Theme.tokens.textMuted
            text: root.t(root.unavailableReason)
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
        }
    }
}
