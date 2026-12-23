pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/notification-focus.mjs" as Focus
import "../../logic/important.mjs" as Important

// Settings → Notifications → Apps: the four levels as tiles on top, each with how many apps sit there
// (a press shows only those apps), and one face per app that has sent a notification (or has a rule),
// each at Important (in the corner, also during games and Do not disturb), Normal (drops out of the
// island when the screen allows), Quiet (center only, no popup) or Off (dropped). A choice is stored in
// interface.notificationRules through the settings controller, so it is validated and can be undone
// like any other setting. The same menu puts the app on the important list
// (interface.importantNotifications), so its notifications light the notch until seen.
Item {
    id: root
    required property var services
    readonly property var documents: services.config ? services.config.documents : ({})
    readonly property var rules: documents.interface && documents.interface.notificationRules ? documents.interface.notificationRules : ({})
    readonly property var history: services.notifications && services.notifications.state ? services.notifications.state.history || [] : []
    readonly property var allApps: Focus.knownApps(history, rules)
    readonly property var counts: Focus.levelCounts(allApps)
    // The level whose tile is pressed, or '' for every app.
    property string levelFilter: ""
    readonly property var apps: levelFilter === "" ? allApps : allApps.filter(function (app) {
        return Focus.levelOfRule(app.rule) === root.levelFilter;
    })
    readonly property var levelTiles: [
        { level: "important", label: t("Important", { context: "notification level" }), hint: t("In the corner, also during games and Do not disturb") },
        { level: "normal", label: t("Normal", { context: "notification level" }), hint: t("Drop out of the island when nothing keeps them quiet") },
        { level: "quiet", label: t("Quiet", { context: "notification level" }), hint: t("Only in the notification center") },
        { level: "off", label: t("Off", { context: "notification level" }), hint: t("Never arrive") }
    ]
    readonly property var importantStored: documents.interface ? documents.interface.importantNotifications : undefined
    readonly property var important: Important.importantSettings(documents.interface || ({}))
    readonly property var choices: [
        {
            value: "through",
            label: t("Important", { context: "notification level" })
        },
        {
            value: "show",
            label: t("Normal", { context: "notification level" })
        },
        {
            value: "quiet",
            label: t("Quiet", { context: "notification level" })
        },
        {
            value: "off",
            label: t("Off", { context: "notification level" })
        }
    ]
    readonly property var item: ({
            key: "notificationRules",
            kind: "select",
            document: "interface",
            path: "notificationRules"
        })
    readonly property var importantItem: ({
            key: "importantNotifications",
            kind: "select",
            document: "interface",
            path: "importantNotifications"
        })
    // The open tile's surface: the hovered tile's tone, made solid so it can cover what is under it.
    readonly property color menuFill: Qt.tint(Theme.tokens.surfaceRaised, Theme.tokens.layerHover)
    objectName: "settings-panel-notification-apps"
    implicitHeight: rows.implicitHeight

    function t(source, args) {
        return services.text(source, args);
    }
    function choose(key, rule) {
        if (!services.settings)
            return;
        services.settings.commit(root.item, Focus.withRule(root.rules, key, rule));
    }
    function toggleImportant(key) {
        if (!services.settings)
            return;
        services.settings.commit(root.importantItem, Important.withImportantApp(root.importantStored, key, !Important.isImportantApp(root.important, key)));
    }

    // What each rule does, in a few words under the app's name.
    function statusText(rule) {
        return rule === "through" ? t("In the corner, always") : rule === "quiet" ? t("Center only") : rule === "off" ? t("Off") : t("From the island");
    }
    function statusIcon(rule) {
        const path = rule === "through" ? "material/activity/notifications-active" : rule === "quiet" ? "material/visibility-off"
            : rule === "off" ? "material/notifications-off" : "material/notifications/notifications";
        return Qt.resolvedUrl("../../assets/icons/" + path + "-symbolic.svg");
    }

    ContinuousSurface {
        anchors.fill: parent
        fill: Theme.tokens.surfaceRaised
        extent: Metrics.radiusCard
    }

    // An app tile's face: its icon in a round well, its name (with an accent star while it is
    // important), what its notifications do, and a chevron that turns up while its menu is open.
    component FaceBody: Item {
        id: body
        property var app: ({})
        property string rule: "show"
        property bool important: false
        property real disc: Metrics.space6
        property bool open: false
        Rectangle {
            id: well
            x: LayoutMirroring.enabled ? parent.width - width - Metrics.space2 : Metrics.space2
            y: Metrics.space2
            width: body.disc
            height: width
            radius: width / 2
            color: Theme.tokens.surfaceOverlay
            opacity: body.rule === "off" ? 0.5 : 1
            PentadText {
                anchors.centerIn: parent
                visible: !appIcon.visible
                text: String(body.app.name || "?").charAt(0).toUpperCase()
                textFormat: Text.PlainText
                role: "section"
                font.weight: Font.Medium
                color: Theme.tokens.textMuted
            }
            SettingsAppIcon {
                id: appIcon
                anchors.centerIn: parent
                width: Math.round(parent.width * 0.62)
                height: width
                icon: body.app.icon || ""
            }
        }
        Column {
            x: LayoutMirroring.enabled ? 0 : well.x + well.width + Metrics.space2
            width: parent.width - well.width - 3 * Metrics.space2 - chevron.width
            y: well.y + (well.height - height) / 2
            spacing: 0
            Item {
                width: parent.width
                height: appName.height
                PentadText {
                    id: appName
                    width: Math.min(implicitWidth, parent.width - (importantMark.visible ? importantMark.width + Metrics.space1 : 0))
                    text: body.app.name || ""
                    textFormat: Text.PlainText
                    color: body.rule === "off" ? Theme.tokens.textMuted : Theme.tokens.text
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignLeft
                }
                PentadIcon {
                    id: importantMark
                    objectName: "settings-notification-important-" + (body.app.key || "")
                    visible: body.important
                    x: appName.width + Metrics.space1
                    anchors.verticalCenter: appName.verticalCenter
                    source: Qt.resolvedUrl("../../assets/icons/material/notifications/star-symbolic.svg")
                    pixelSize: Metrics.panelIcon - Metrics.space1
                    color: Theme.tokens.accent
                    Accessible.ignored: true
                }
            }
            Row {
                spacing: Metrics.space1
                PentadIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    source: root.statusIcon(body.rule)
                    pixelSize: Metrics.panelIcon - Metrics.space1
                    color: body.rule === "through" ? Theme.tokens.accent : Theme.tokens.textMuted
                    Accessible.ignored: true
                }
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.statusText(body.rule)
                    textFormat: Text.PlainText
                    role: "caption"
                    color: Theme.tokens.textMuted
                }
            }
        }
        PentadChevron {
            id: chevron
            anchors.right: parent.right
            anchors.rightMargin: Metrics.space3
            y: well.y + (well.height - height) / 2
            direction: body.open ? "down" : "right"
        }
    }

    // One choice in an open tile: its label on the text column, an accent disc at the end when chosen.
    component MenuChoice: AbstractButton {
        id: choice
        property string hint: ""
        property url glyph: ""
        // Lined up with the tile above: the label on its name, the glyph under its icon, the disc
        // under its chevron.
        property real textX: Metrics.space6 * 2
        property real glyphCentre: Metrics.space5
        width: parent ? parent.width : 200
        height: Metrics.controlMedium
        checkable: false
        Accessible.role: Accessible.MenuItem
        Accessible.name: text
        Accessible.description: hint
        Accessible.checkable: true
        Accessible.checked: checked
        Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus()
        Keys.onDownPressed: nextItemInFocusChain(true).forceActiveFocus()
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        Keys.onSpacePressed: clicked()
        background: ContinuousSurface {
            x: Metrics.space2
            width: parent.width - 2 * Metrics.space2
            height: parent.height
            extent: height / 2
            fill: choice.hovered || choice.visualFocus ? Theme.tokens.layerHover : "transparent"
        }
        contentItem: Item {
            PentadIcon {
                id: choiceGlyph
                visible: choice.glyph.toString() !== ""
                x: choice.glyphCentre - width / 2
                anchors.verticalCenter: parent.verticalCenter
                source: choice.glyph
                pixelSize: Metrics.panelIcon - Metrics.space1
                color: choice.checked ? Theme.tokens.accent : Theme.tokens.textMuted
                Accessible.ignored: true
            }
            PentadText {
                x: choice.textX
                width: parent.width - x - Metrics.space6
                anchors.verticalCenter: parent.verticalCenter
                text: choice.text
                textFormat: Text.PlainText
                color: choice.checked ? Theme.tokens.text : Theme.tokens.textMuted
                font.weight: choice.checked ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
            }
            Rectangle {
                visible: choice.checked
                x: parent.width - Metrics.space3 - Metrics.chevronIcon / 2 - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: Metrics.space2
                height: width
                radius: width / 2
                color: Theme.tokens.accent
            }
        }
    }

    Column {
        id: rows
        objectName: "settings-section-fields"
        width: parent.width
        // The four levels: how many apps sit at each, and what the level does. A press shows only its
        // apps; a second press shows them all again.
        Item {
            objectName: "settings-notification-levels"
            visible: root.allApps.length > 0
            width: rows.width
            height: levelGrid.implicitHeight + Metrics.space3
            Grid {
                id: levelGrid
                readonly property real tileWidth: (width - spacing * (columns - 1)) / columns
                // Every tile is as tall as the tallest, so a short hint doesn't leave one tile hanging.
                property real tileHeight: 0
                x: Metrics.space5
                y: Metrics.space3
                width: parent.width - 2 * Metrics.space5
                columns: width >= Metrics.space6 * 16 ? 4 : 2
                spacing: Metrics.space2
                layoutDirection: LayoutMirroring.enabled ? Qt.RightToLeft : Qt.LeftToRight
                function fitTiles() {
                    let tallest = 0;
                    for (let i = 0; i < tiles.count; i++) {
                        const tile = tiles.itemAt(i);
                        if (tile) tallest = Math.max(tallest, tile.naturalHeight);
                    }
                    tileHeight = tallest;
                }
                Repeater {
                    id: tiles
                    model: root.levelTiles
                    delegate: AbstractButton {
                        id: tile
                        required property var modelData
                        readonly property bool chosen: root.levelFilter === modelData.level
                        objectName: "settings-notification-level-" + modelData.level
                        readonly property real naturalHeight: tileColumn.implicitHeight + 2 * Metrics.space3
                        width: levelGrid.tileWidth
                        height: Math.max(naturalHeight, levelGrid.tileHeight)
                        onNaturalHeightChanged: levelGrid.fitTiles()
                        Component.onCompleted: levelGrid.fitTiles()
                        checkable: false
                        Accessible.role: Accessible.Button
                        Accessible.name: root.t("{level}: {count}", { level: modelData.label, count: root.counts[modelData.level] })
                        Accessible.description: modelData.hint
                        Accessible.checkable: true
                        Accessible.checked: chosen
                        onClicked: root.levelFilter = chosen ? "" : modelData.level
                        background: ContinuousSurface {
                            extent: Metrics.radiusCard
                            fill: tile.chosen ? Theme.tokens.layerSelected : tile.hovered ? Theme.tokens.layerHover : Theme.tokens.layerWash
                            edge: tile.visualFocus ? Theme.tokens.accent : "transparent"
                            edgeWidth: Metrics.focusRing
                        }
                        contentItem: Item {
                            Column {
                                id: tileColumn
                                x: Metrics.space3
                                y: Metrics.space3
                                width: tile.width - 2 * Metrics.space3
                                spacing: Metrics.space1
                                PentadText {
                                    text: String(root.counts[tile.modelData.level])
                                    textFormat: Text.PlainText
                                    role: "title"
                                    font.weight: Font.DemiBold
                                    font.features: { "tnum": 1 }
                                    color: tile.modelData.level === "important" ? Theme.tokens.accent : Theme.tokens.text
                                }
                                PentadText {
                                    width: parent.width
                                    text: tile.modelData.label
                                    textFormat: Text.PlainText
                                    font.weight: Font.Medium
                                    color: Theme.tokens.text
                                    elide: Text.ElideRight
                                }
                                PentadText {
                                    width: parent.width
                                    text: tile.modelData.hint
                                    textFormat: Text.PlainText
                                    role: "caption"
                                    color: Theme.tokens.textMuted
                                    wrapMode: Text.Wrap
                                }
                            }
                        }
                    }
                }
            }
        }
        SettingsRow {
            visible: root.apps.length === 0
            width: rows.width
            label: root.levelFilter === "" ? root.t("No apps yet") : root.t("No apps at this level")
            helpText: root.levelFilter === "" ? root.t("Apps appear here after they send a notification.") : root.t("Press the tile again to see every app.")
        }
        // One face per app: its icon, its name and what its notifications do. Press a face to change it.
        Item {
            visible: root.apps.length > 0
            width: rows.width
            height: faces.implicitHeight + 2 * Metrics.space3
            Flow {
                id: faces
                readonly property int columns: Math.max(1, Math.floor((width + spacing) / (Metrics.space6 * 6 + spacing)))
                readonly property real faceWidth: (width - spacing * (columns - 1)) / columns
                x: Metrics.space5
                y: Metrics.space3
                width: parent.width - 2 * Metrics.space5
                spacing: Metrics.space2
                layoutDirection: LayoutMirroring.enabled ? Qt.RightToLeft : Qt.LeftToRight
                Repeater {
                    model: root.apps
                    delegate: Control {
                        id: face
                        required property var modelData
                        readonly property string rule: modelData.rule
                        readonly property bool important: Important.isImportantApp(root.important, modelData.key)
                        readonly property real disc: Metrics.space6 + Metrics.space2
                        objectName: "settings-notification-rule-" + modelData.key
                        width: faces.faceWidth
                        height: disc + 2 * Metrics.space2
                        activeFocusOnTab: true
                        enabled: !!root.services.settings && !root.services.safeMode
                        Accessible.role: Accessible.ButtonMenu
                        Accessible.name: root.t("Notifications from {app}", { app: modelData.name })
                        Accessible.description: important ? root.t("{status}, important", { status: root.statusText(rule) }) : root.statusText(rule)
                        Accessible.onPressAction: openMenu()
                        function openMenu() { menu.open(); }
                        function click() { openMenu(); }
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                face.openMenu();
                                event.accepted = true;
                            }
                        }
                        ContinuousSurface {
                            anchors.fill: parent
                            // Concentric with the icon disc: its radius plus the padding round it.
                            extent: face.disc / 2 + Metrics.space2
                            fill: faceHover.hovered ? Theme.tokens.layerHover : Theme.tokens.layerWash
                            edge: face.visualFocus ? Theme.tokens.accent : "transparent"
                            edgeWidth: Metrics.focusRing
                        }
                        FaceBody {
                            anchors.fill: parent
                            app: face.modelData
                            rule: face.rule
                            important: face.important
                            disc: face.disc
                        }
                        HoverHandler { id: faceHover; enabled: face.enabled; cursorShape: Qt.PointingHandCursor }
                        TapHandler { enabled: face.enabled; onTapped: { face.forceActiveFocus(); face.openMenu(); } }
                        // The tile grows down into its menu: one surface, the tile's own face on top and the
                        // choices under it, the width of the tile, so it never half-covers a neighbour.
                        Popup {
                            id: menu
                            x: 0
                            y: 0
                            width: face.width
                            padding: 0
                            modal: false
                            focus: true
                            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                            onOpened: choicesColumn.forceActiveFocus()
                            background: ContinuousSurface {
                                extent: face.disc / 2 + Metrics.space2
                                fill: root.menuFill
                            }
                            contentItem: Column {
                                id: choicesColumn
                                width: menu.width
                                FaceBody {
                                    width: parent.width
                                    height: face.height
                                    app: face.modelData
                                    rule: face.rule
                                    important: face.important
                                    disc: face.disc
                                    open: true
                                    TapHandler { onTapped: menu.close() }
                                }
                                Item {
                                    width: parent.width
                                    height: Metrics.space2
                                }
                                Repeater {
                                    model: root.choices
                                    delegate: MenuChoice {
                                        required property var modelData
                                        required property int index
                                        objectName: "settings-notification-choice-" + modelData.value
                                        focus: index === 0
                                        text: modelData.label
                                        textX: face.disc + 2 * Metrics.space2
                                        glyphCentre: Metrics.space2 + face.disc / 2
                                        checked: modelData.value === face.rule
                                        onClicked: {
                                            menu.close();
                                            root.choose(face.modelData.key, modelData.value);
                                        }
                                    }
                                }
                                Item {
                                    width: parent.width
                                    height: 2 * Metrics.space2 + 1
                                    PentadSeparator {
                                        x: Metrics.space3
                                        width: parent.width - 2 * Metrics.space3
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                                MenuChoice {
                                    objectName: "settings-notification-choice-important"
                                    text: root.t("Light the notch")
                                    textX: face.disc + 2 * Metrics.space2
                                    glyphCentre: Metrics.space2 + face.disc / 2
                                    hint: root.t("Lights the notch until seen")
                                    glyph: Qt.resolvedUrl("../../assets/icons/material/notifications/star-symbolic.svg")
                                    checked: face.important
                                    onClicked: {
                                        menu.close();
                                        root.toggleImportant(face.modelData.key);
                                    }
                                }
                                Item {
                                    width: parent.width
                                    height: Metrics.space2
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
