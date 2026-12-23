pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/zram.mjs" as Rules

// Settings → System → Memory (services/Zram.qml): the compressed memory switch, its size and what it
// holds now. Turning it on, resizing and turning it off ask for the administrator password in
// Pentad's own dialog. The panel holds the service while it exists, so zram is read only with the
// page open.
Item {
    id: root
    required property var services
    readonly property var zram: services.zram || null
    readonly property var status: zram ? zram.state : ({
            kind: "unavailable",
            reason: "unavailable"
        })
    readonly property bool ready: status.kind === "ready"
    readonly property bool active: ready && status.active === true
    readonly property bool canWrite: !!zram && !services.safeMode && pendingRequest === "" && Rules.canChange(status)
    property string pendingRequest: ""
    property string pendingKey: ""
    property string failure: ""
    property string failureKey: ""
    objectName: "settings-panel-zram"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function run(key, requestId) {
        failure = "";
        failureKey = key;
        pendingKey = key;
        pendingRequest = requestId || "";
    }

    property var held: null
    Component.onCompleted: {
        held = zram;
        if (held)
            held.acquire("settings-zram");
    }
    Component.onDestruction: if (held)
        held.release("settings-zram")
    Connections {
        target: root.zram
        function onCommandFinished(requestId, result) {
            if (requestId !== root.pendingRequest)
                return;
            root.pendingRequest = "";
            root.pendingKey = "";
            root.failure = result.ok ? "" : root.t(Rules.errorText(result.reason));
        }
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
            label: root.t("Compressed memory")
            helpText: !root.ready ? root.t(Rules.errorText(root.status.reason)) : Rules.note(root.status) !== "" ? root.t(Rules.note(root.status)) : ""
            infoAccessibleName: root.t("About this setting")
            pending: root.pendingKey === "switch"
            error: root.failure !== "" && root.failureKey === "switch"
            errorText: error ? root.failure : ""
            PentadToggle {
                objectName: "settings-zram-switch"
                anchors.right: parent ? parent.right : undefined
                implicitHeight: Metrics.controlSmall
                accessibleName: root.t("Compressed memory")
                checked: root.active
                pending: root.pendingKey === "switch"
                pendingDescription: root.t("In progress")
                requestedEnabled: root.canWrite
                onToggled: {
                    root.run("switch", checked ? root.zram.setSize(root.status.size || Rules.DEFAULT_SIZE) : root.zram.turnOff());
                    checked = Qt.binding(function () {
                        return root.active;
                    });
                }
            }
        }
        SettingsRow {
            width: rows.width
            visible: root.active
            label: root.t("Size")
            helpText: root.t("The most memory zram may hold, before compression: a quarter, half or all of RAM.")
            infoAccessibleName: root.t("About this setting")
            pending: root.pendingKey === "size"
            error: root.failure !== "" && root.failureKey === "size"
            errorText: error ? root.failure : ""
            PentadSegmented {
                objectName: "settings-zram-size"
                implicitHeight: Metrics.controlSmall
                segmentMinimumWidth: Metrics.space6 * 2
                options: Rules.sizeOptions(root.status, root.t)
                value: Rules.sizeChoice(root.status)
                accessibleName: root.t("Size")
                enabled: root.canWrite
                onActivated: function (value) {
                    if (value !== root.status.size)
                        root.run("size", root.zram.setSize(value));
                }
            }
        }
        SettingsRow {
            width: rows.width
            visible: root.active
            label: root.t("Holds now")
            PentadText {
                objectName: "settings-zram-usage"
                text: [Rules.usageText(root.status, root.t), Rules.ratioText(root.status, root.t)].filter(function (part) {
                    return part !== "";
                }).join(" · ")
                color: root.status.stored > 0 ? Theme.tokens.text : Theme.tokens.textMuted
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
        }
    }
}
