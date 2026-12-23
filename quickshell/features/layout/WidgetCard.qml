pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.plugins
import qs.theme
import "../../logic/layout-ops.mjs" as LayoutOps
import "../../logic/pentads.mjs" as Pentads
import "../../logic/plugin-manifest.mjs" as Rules

// One placed widget's card: its own settings beside its frame. Every edit is a layout operation
// (logic/layout-ops.mjs) written through the layout session, so the live editor and the Settings
// studio change a widget the same way and one Undo walks back both.
Item {
    id: card
    required property var services
    required property var session
    required property var catalog
    property string instanceId: ""
    property bool readOnly: false
    // "All settings": the host opens the widget's page in Settings.
    signal openAll

    readonly property var placement: {
        const list = session && session.layout ? session.layout.widgets : [];
        for (let i = 0; i < list.length; i++)
            if (list[i].instanceId === instanceId)
                return list[i];
        return null;
    }
    readonly property var manifest: placement && catalog[placement.moduleId] ? catalog[placement.moduleId].manifest : null
    readonly property var settings: placement && placement.settings ? placement.settings : ({})
    // The settings as the widget reads them, defaults filled in, to tell an edit from a default.
    readonly property var current: {
        const checked = manifest ? Rules.validateSettings(manifest, settings) : null;
        return checked && checked.ok ? checked.settings : settings;
    }
    readonly property bool hasFields: !!manifest && Array.isArray(manifest.settingsFields) && manifest.settingsFields.length > 0
    readonly property real columnWidth: hasFields ? Math.floor((width - Metrics.space5) / 2) : width
    property string error: ""

    function tr(source, args) {
        return services.text(source, args);
    }
    function run(operations) {
        if (readOnly || !session || !session.layout)
            return false;
        const result = LayoutOps.applyOperations(session.layout.widgets, catalog, operations);
        if (!result.ok) {
            error = result.reason;
            return false;
        }
        error = "";
        return result.widgets === session.layout.widgets || session.apply(result.widgets);
    }
    // The form hands back every setting; only the ones that changed become operations.
    function edited(next) {
        const operations = [];
        const keys = Object.keys(next);
        for (let i = 0; i < keys.length; i++) {
            const key = keys[i];
            if (key.charAt(0) === "_" || next[key] === current[key])
                continue;
            operations.push({
                op: "set",
                widget: instanceId,
                key: key,
                value: next[key]
            });
        }
        if (operations.length)
            run(operations);
    }
    function frame(key, value) {
        const operation = {
            op: "frame",
            widget: instanceId
        };
        operation[key] = value;
        run([operation]);
    }
    function steps(limit) {
        const result = [];
        for (let value = limit.min; value <= limit.max; value += limit.step)
            result.push({
                value: value,
                label: String(value)
            });
        return result;
    }
    function frameValue(key, fallback) {
        return settings[key] === undefined ? fallback : settings[key];
    }

    implicitHeight: Math.max(fields.visible ? fields.implicitHeight : 0, frameColumn.implicitHeight)

    SettingsForm {
        id: fields
        objectName: "widget-card-fields"
        visible: card.hasFields
        width: card.columnWidth
        services: card.services
        manifest: card.manifest || ({})
        settings: card.settings
        enabled: !card.readOnly
        onSettingsEdited: function (validated) {
            card.edited(validated);
        }
    }

    Column {
        id: frameColumn
        x: card.hasFields ? card.columnWidth + Metrics.space5 : 0
        width: card.columnWidth
        spacing: Metrics.space2
        Repeater {
            model: [
                {
                    key: "margin",
                    stored: "_margin",
                    label: "Outer margin",
                    options: card.steps(Pentads.frameLimits.margin),
                    fallback: Pentads.frameLimits.margin.default
                },
                {
                    key: "padding",
                    stored: "_padding",
                    label: "Inner padding",
                    options: card.steps(Pentads.frameLimits.padding),
                    fallback: Pentads.frameLimits.padding.default
                },
                {
                    key: "background",
                    stored: "_bg",
                    label: "Background",
                    options: [
                        {
                            value: "none",
                            label: card.tr("None")
                        },
                        {
                            value: "subtle",
                            label: card.tr("Subtle")
                        },
                        {
                            value: "solid",
                            label: card.tr("Solid")
                        }
                    ],
                    fallback: Pentads.defaultBackground
                }
            ]
            delegate: Item {
                id: frameRow
                required property var modelData
                width: frameColumn.width
                height: Math.max(frameLabel.implicitHeight, choice.height)
                PentadText {
                    id: frameLabel
                    anchors.left: parent.left
                    anchors.right: choice.left
                    anchors.rightMargin: Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.tr(frameRow.modelData.label)
                    role: "caption"
                    color: Theme.tokens.textMuted
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
                PentadSegmented {
                    id: choice
                    objectName: "widget-card-" + frameRow.modelData.key
                    anchors.right: parent.right
                    // Each segment fits its longest label (Subtle was cut short at a fixed 52 px).
                    width: Math.min(frameRow.width * 0.72, frameRow.modelData.options.length * Math.max(48, Math.ceil(widestLabel) + 2 * Metrics.space3))
                    accessibleName: card.tr(frameRow.modelData.label)
                    fill: Theme.tokens.surfaceRaised
                    enabled: !card.readOnly
                    options: frameRow.modelData.options
                    value: card.frameValue(frameRow.modelData.stored, frameRow.modelData.fallback)
                    onActivated: function (value) {
                        card.frame(frameRow.modelData.key, value);
                    }
                }
            }
        }
        PentadButton {
            objectName: "widget-card-all"
            text: card.tr("All settings")
            variant: "quiet"
            controlHeight: Metrics.controlSmall
            onClicked: card.openAll()
        }
        PentadText {
            visible: card.error !== ""
            width: parent.width
            text: card.tr("That change was not saved.")
            role: "caption"
            color: Theme.tokens.error
        }
    }
}
