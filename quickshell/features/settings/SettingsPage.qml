pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Window
import qs.components
import qs.theme
import "../../logic/settings-catalog.mjs" as Catalog
import "../../logic/settings-bindings.mjs" as Bindings
import "../../logic/settings-schema.mjs" as Schema
import "../../logic/settings-state.mjs" as State
import "../../logic/settings-groups.mjs" as Groups
import "../../logic/settings-layout.mjs" as Frames

Item {
    id: root
    required property var services
    property string pageId: services.settings.pageId
    property string tabId: ""
    readonly property var documents: services.config.documents
    // A page built elsewhere (for example a widget's settings page); replaces the catalog lookup.
    property var pageOverride: null
    // Non-empty label shows a back button and breadcrumb before the title.
    property string backLabel: {
        if (pageOverride !== null || !page?.sidebarParent) return "";
        const parentId = services.settings.parentPage || page.sidebarParent;
        const entry = Catalog.pages.find(candidate => candidate.id === parentId);
        return entry ? root.t(entry.label) : "";
    }
    signal back()
    readonly property var page: pageOverride !== null ? pageOverride
        : Catalog.pages.find(function(entry) { return entry.id === root.pageId; }) || null
    readonly property var tabList: page && page.tabs ? page.tabs : []
    readonly property bool hasTabs: tabList.length > 0
    // Header, tabs, cards and the desktop preview share one centered frame.
    readonly property var pageFrame: Groups.settingsFrame(width, Metrics)
    readonly property real gutter: pageFrame.x
    // Where the first card starts, for what stands beside the page (the live stand).
    readonly property real bodyTop: header.height + Metrics.space4
    // Header API, driven by the settings controller.
    property int modifiedCount: root.page ? State.modifiedItems(root.documents, root.page).length : 0
    // "" | "saving" | "saved" | "undo"
    property string status: services.settings.status
    readonly property bool saving: typeof services.settings.pendingId === "string" ? services.settings.pendingId !== "" : status === "saving"
    readonly property string saveError: saving ? "" : String(services.settings.error || "")
    readonly property bool canUndoSave: !saving && status === "undo"
    property bool confirmingReset: false
    signal resetRequested()
    signal undoRequested()
    onResetRequested: services.settings.resetPage(root.pageOverride !== null ? root.pageOverride : root.pageId)
    onUndoRequested: services.settings.undo()

    function t(source, args) { return services.text(source, args); }
    function resolveTab() {
        const tabList = page && page.tabs ? page.tabs : [];
        if (tabList.length === 0) { tabId = ""; return; }
        const wanted = pageOverride !== null ? tabId : services.settings.tabId;
        const known = tabList.some(function(tab) { return tab.id === wanted; });
        tabId = known ? wanted : tabList[0].id;
    }
    onPageChanged: {
        openTool = "";
        resolveTab();
        if (ready) scroll.contentItem.contentY = 0;
    }
    Component.onCompleted: {
        resolveTab();
        ready = true;
        if (services.settings.fieldRequest) Qt.callLater(revealRequestedField);
    }
    // A page or tab change, or coming back from search, fades the content in. Opacity only, so the
    // layout is final from the first frame; nothing fades while the page is first built.
    property bool ready: false
    function revealBody() {
        if (ready && !Motion.reducedMotion) bodyReveal.restart();
    }
    onTabIdChanged: {
        if (ready) scroll.contentItem.contentY = 0;
        openTool = "";
        revealBody();
    }
    onVisibleChanged: if (visible) {
        revealBody();
        if (ready && services.settings.fieldRequest) Qt.callLater(revealRequestedField);
    }
    NumberAnimation {
        id: bodyReveal
        target: body
        property: "opacity"
        from: 0
        to: 1
        duration: Motion.reveal
        easing.type: Motion.easeEnter
    }
    // A tab request for the page already shown (search hit, IPC alias) must switch tabs too.
    Connections {
        target: root.services.settings
        function onTabIdChanged() { if (root.pageOverride === null) root.resolveTab(); }
        ignoreUnknownSignals: true
        function onFieldRequestChanged() { if (root.services.settings.fieldRequest) Qt.callLater(root.revealRequestedField); }
    }

    // Scrolls the page so `item` (a control on it) is in view: keyboard focus follows it, and the game
    // hub's settings sheet moves the focus with the d-pad.
    function reveal(item) {
        const flick = scroll.contentItem;
        if (!flick || !item || flick.contentY === undefined) return;
        const point = item.mapToItem(body, 0, 0);
        const top = point.y - Metrics.space4;
        const bottom = point.y + item.height + Metrics.space4;
        if (top < flick.contentY) flick.contentY = Math.max(0, top);
        else if (bottom > flick.contentY + flick.height) flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, bottom - flick.height));
    }
    function revealRequestedField() {
        const settings = root.services.settings;
        const key = settings.fieldRequest;
        if (!key || root.pageOverride !== null || !root.visible) return;
        const requested = root.findItem(key);
        if (!requested) return;
        // A disabled prerequisite is the useful destination. Never change its value on search.
        let target = requested;
        const visited = new Set();
        while (target && !root.itemVisible(target) && !visited.has(target.key)) {
            visited.add(target.key);
            const conditions = Bindings.conditionKeys(target.visibleWhen);
            const next = conditions.find(candidate => !visited.has(candidate));
            target = next ? root.findItem(next) : null;
        }
        if (!target) { settings.fieldRequest = ""; return; }
        const section = page.sections.find(part => part.items.some(entry => entry.key === target.key));
        if (section?.tool && openTool !== section.tool) {
            openTool = section.tool;
            Qt.callLater(revealRequestedField);
            return;
        }
        if (section && target.rare && !unfolded[section.id]) {
            toggleFold(section.id);
            Qt.callLater(revealRequestedField);
            return;
        }
        function find(node) {
            if (!node.visible) return null;
            if (node.objectName === "settings-field-" + target.key
                    || node.objectName === "settings-tile-" + target.key
                    || node.objectName === "settings-chip-" + target.key) return node;
            for (const child of node.children || []) {
                const match = find(child);
                if (match) return match;
            }
            // A band or a chip row is rendered as one field for several catalog entries.
            if (node.objectName.indexOf("settings-field-") === 0 && node.item?.items?.some(part => part.key === target.key))
                return node;
            return null;
        }
        function focusable(node) {
            if (!node.visible || !node.enabled) return null;
            if (node.activeFocusOnTab) return node;
            for (const child of node.children || []) {
                const match = focusable(child);
                if (match) return match;
            }
            return null;
        }
        const item = target.corner ? cornerChoice : find(body);
        settings.fieldRequest = "";
        if (!item) return;
        const control = focusable(item) || item;
        control.forceActiveFocus(Qt.TabFocusReason);
        if (!target.corner) reveal(control);
    }
    function findItem(key) {
        if (!page) return null;
        for (const section of page.sections)
            for (const item of section.items) if (item.key === key) return item;
        return null;
    }
    function itemVisible(item) {
        if (!item.visibleWhen) return true;
        return Bindings.conditionHolds(item.visibleWhen, function(key) {
            const other = root.findItem(key);
            return other ? Bindings.readValue(root.documents, other) : undefined;
        });
    }
    readonly property var visibleSections: {
        if (!page) return [];
        // A page that lives elsewhere (the game hub) and has a hero shows only the hero here.
        if (page.opens !== undefined && page.hero !== undefined && pageOverride === null) return [];
        const result = [];
        for (const section of page.sections) {
            if (hasTabs && section.tab !== undefined && section.tab !== tabId) continue;
            // A tool's options open under its tile (toolSection), not as a card of their own.
            if (section.tool !== undefined) continue;
            // A corner item sits in the header (cornerItem), not on its card.
            const items = section.items.filter(function(item) { return item.corner !== true && root.itemVisible(item); });
            if (items.length > 0) result.push({ id: section.id, source: section, items: items });
        }
        return result;
    }
    // The page's one setting shown in the header's corner (`corner: true`, a segmented choice of icons),
    // so it stays in reach while the page scrolls. Appearance puts the theme there.
    readonly property var cornerItem: {
        if (!page || pageOverride !== null) return null;
        for (const section of page.sections)
            for (const item of section.items) if (item.corner === true) return item;
        return null;
    }
    readonly property int columns: Math.max(1, Math.floor((body.width + Metrics.settingsCardGap)
        / (Metrics.settingsColumnMin + Metrics.settingsCardGap)))
    readonly property var grid: Groups.sectionGrid(visibleSections, columns)
    readonly property string summary: page && page.summary !== undefined ? root.t(page.summary) : ""
    // Sound also identifies the device being edited on each effects tab.
    readonly property string heroKind: page && page.hero !== undefined
        && (!hasTabs || tabId === tabList[0].id || (page.hero === "sound" && (tabId === "output" || tabId === "microphone")))
        ? String(page.hero) : ""
    // Live panels lie on the section card like rows; only editors with cards of their own
    // (widget catalog, wallpaper gallery, the Models page) leave the section without one.
    function framedSection(items) {
        return !items.every(function(item) {
            return item.control !== "panel" && Schema.framelessControls.indexOf(item.control) >= 0;
        });
    }
    // Sections whose rare rows (`rare: true`) are unfolded under "More options", by section id.
    property var unfolded: ({})
    // A section's rows split into the ones always shown and the rare ones folded under "More
    // options". A section of rare rows only shows them all (a fold with nothing above it hides the
    // card), and so does one with a single rare row (folding one row saves nothing).
    function splitRare(items) {
        const common = items.filter(function(item) { return item.rare !== true; });
        const rare = items.filter(function(item) { return item.rare === true; });
        return common.length === 0 || rare.length < 2 ? { common: items, rare: [] } : { common: common, rare: rare };
    }
    function toggleFold(id) {
        const next = Object.assign({}, unfolded);
        next[id] = !next[id];
        unfolded = next;
    }
    // The tool whose options are open under its tile ("" for none); a page or tab change closes them.
    property string openTool: ""
    // A search hit inside a tool's panel opens that panel once its page and tab are shown.
    Connections {
        target: root.pageOverride === null && root.services ? root.services.settings : null
        ignoreUnknownSignals: true
        function onToolRequestChanged() {
            const settings = root.services.settings;
            if (!settings.toolRequest) return;
            Qt.callLater(function() {
                root.openTool = settings.toolRequest;
                settings.toolRequest = "";
            });
        }
    }
    // The visible rows of the section holding a tool's options, or null.
    function toolSection(tool) {
        if (!page || tool === undefined || tool === "") return null;
        const section = page.sections.find(function(entry) { return entry.tool === tool; });
        if (!section) return null;
        const items = section.items.filter(function(item) { return root.itemVisible(item); });
        return items.length > 0 ? { id: section.id, source: section, items: items } : null;
    }
    // The outline of an open tile and its panel as one shape (an SVG path): the tile, `tileX` across
    // the row and `tileWidth` × `tileHeight`, grows down into a panel `panelWidth` × `panelHeight`
    // that starts `gap` below the row. Every corner is concentric (docs/development/design-tokens.md):
    // radius `r` outside, and where the tile meets the panel a hollow join of r + gap around the
    // neighbouring tile's corner, so the gap stays the same all the way round.
    function joinPath(tileX, tileWidth, tileHeight, panelWidth, panelHeight, gap, r) {
        const j = r + gap, top = tileHeight + gap, bottom = top + panelHeight;
        const right = tileX + tileWidth;
        let d = "M " + (tileX + r) + " 0 H " + (right - r) + " A " + r + " " + r + " 0 0 1 " + right + " " + r;
        if (right >= panelWidth - 0.5) d += " V " + (bottom - r);
        else d += " V " + (tileHeight - r) + " A " + j + " " + j + " 0 0 0 " + (right + j) + " " + top
            + " H " + (panelWidth - r) + " A " + r + " " + r + " 0 0 1 " + panelWidth + " " + (top + r) + " V " + (bottom - r);
        d += " A " + r + " " + r + " 0 0 1 " + (panelWidth - r) + " " + bottom + " H " + r + " A " + r + " " + r + " 0 0 1 0 " + (bottom - r);
        if (tileX <= 0.5) d += " V " + r + " A " + r + " " + r + " 0 0 1 " + r + " 0 Z";
        else d += " V " + (top + r) + " A " + r + " " + r + " 0 0 1 " + r + " " + top + " H " + (tileX - j)
            + " A " + j + " " + j + " 0 0 0 " + tileX + " " + (tileHeight - r) + " V " + r + " A " + r + " " + r + " 0 0 1 " + (tileX + r) + " 0 Z";
        return d;
    }
    function tileItems(section) {
        if (section.source.tiles !== true) return [];
        return section.items.filter(function(item) { return item.control === "toggle" && item.icon !== undefined; });
    }

    onModifiedCountChanged: if (modifiedCount === 0) confirmingReset = false
    onPageIdChanged: {
        unfolded = ({});
        confirmingReset = false;
        revealBody();
    }
    Timer {
        id: confirmTimeout
        interval: 4000
        running: root.confirmingReset
        onTriggered: root.confirmingReset = false
    }

    Item {
        id: header
        objectName: "settings-page-header"
        x: 0
        y: 0
        width: parent.width
        // Base-4: 24 above the 32 px title, the one-line summary, then 12 (or 12, the tab strip and 4).
        height: summaryLabel.y + summaryLabel.height
            + (root.hasTabs ? Metrics.space3 + tabs.height + Metrics.space1 : Metrics.space3)
        Item {
            id: top
            readonly property bool mirrored: LayoutMirroring.enabled
            readonly property real cornerSpace: corner.visible ? corner.width + Metrics.space4 : 0
            readonly property real titleLimit: Math.max(0, width - actions.width - Metrics.space4 - cornerSpace)
            readonly property real titleStart: backButton.visible ? backButton.width + crumbLabel.width + 2 * Metrics.space2 : 0
            x: root.gutter
            y: Metrics.space5
            width: root.pageFrame.width
            height: Math.ceil(titleLabel.implicitHeight)
            PentadButton {
                id: backButton
                objectName: "settings-page-back"
                visible: root.backLabel !== ""
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                chevron: "left"
                controlHeight: Metrics.controlSmall
                accessibleName: root.backLabel
                onClicked: {
                    if (root.pageOverride === null && root.page?.sidebarParent)
                        root.services.settings.openPage(root.services.settings.parentPage || root.page.sidebarParent);
                    else root.back();
                }
            }
            PentadText {
                id: crumbLabel
                objectName: "settings-page-crumb"
                visible: root.backLabel !== ""
                anchors.left: backButton.right
                anchors.leftMargin: Metrics.space2
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Math.max(0, top.titleLimit - backButton.width - 2 * Metrics.space2 - 3 * Metrics.space5))
                text: root.backLabel + " ›"
                textFormat: Text.PlainText
                role: "caption"
                color: Theme.tokens.textMuted
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
            PentadText {
                id: titleLabel
                objectName: "settings-page-title"
                anchors.verticalCenter: parent.verticalCenter
                x: top.mirrored ? top.width - top.titleStart - width : top.titleStart
                width: Math.max(0, top.titleLimit - top.titleStart)
                text: root.page ? root.t(root.page.label) : ""
                textFormat: Text.PlainText
                role: "display"
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                Accessible.role: Accessible.Heading
                Accessible.name: text
                HoverHandler { id: titleHover }
                PentadHint { shown: titleHover.hovered && titleLabel.truncated; text: titleLabel.text }
            }
            // The corner: the page's corner setting as icons with its "?", and on a page with the desktop
            // hero the eye, which shows the desktop while it is held (services.settings.peeking).
            Row {
                id: corner
                objectName: "settings-page-corner"
                readonly property var item: root.cornerItem
                readonly property bool peekable: root.heroKind === "desktop"
                visible: item !== null || peekable
                anchors.verticalCenter: parent.verticalCenter
                x: top.mirrored ? 0 : top.width - width
                spacing: Metrics.space2
                LayoutMirroring.enabled: top.mirrored
                PentadSegmented {
                    id: cornerChoice
                    objectName: "settings-page-corner-choice"
                    visible: corner.item !== null
                    anchors.verticalCenter: parent.verticalCenter
                    implicitHeight: Metrics.controlSmall
                    segmentMinimumWidth: Metrics.controlSmall + Metrics.space2
                    options: corner.item ? corner.item.options.map(function(option) {
                        return { value: option.value, label: root.t(option.label), iconOnly: option.iconOnly === true,
                            icon: option.icon !== undefined ? Qt.resolvedUrl("../../assets/icons/" + option.icon) : "" };
                    }) : []
                    value: corner.item ? Bindings.readValue(root.documents, corner.item) : undefined
                    accessibleName: corner.item ? root.t(corner.item.label) : ""
                    enabled: !root.saving
                    onActivated: function(value) { if (corner.item) root.services.settings.commit(corner.item, value); }
                }
                PentadInfoButton {
                    visible: corner.item !== null && corner.item.help !== undefined
                    anchors.verticalCenter: parent.verticalCenter
                    helpText: corner.item && corner.item.help !== undefined ? root.t(corner.item.help) : ""
                }
                SettingsWallpaperPeek {
                    visible: corner.peekable
                    anchors.verticalCenter: parent.verticalCenter
                    controller: root.services.settings
                    accessibleName: root.t("Hold to preview wallpaper")
                }
            }
            FocusScope {
                id: actions
                objectName: "settings-page-actions"
                property bool undoHadFocus: false
                readonly property string phase: root.saving ? "pending" : root.saveError !== "" ? "error"
                    : root.status === "saved" || root.canUndoSave ? "success" : "idle"
                // Reserve the largest translated state and the Undo target, even while idle.
                readonly property real labelRoom: Math.ceil(Math.max(saveMetrics.advanceWidth(root.t("Saving…")),
                    saveMetrics.advanceWidth(root.t("Saved")), saveMetrics.advanceWidth(root.t("Not saved"))))
                readonly property real preferred: Metrics.panelIcon + 2 * Metrics.space2 + labelRoom + Metrics.controlSmall
                anchors.verticalCenter: parent.verticalCenter
                x: top.mirrored ? top.cornerSpace : top.width - top.cornerSpace - width
                width: Math.min(preferred, Math.max(0, top.width - top.cornerSpace) / 2)
                height: Metrics.controlSmall
                LayoutMirroring.enabled: false
                LayoutMirroring.childrenInherit: true
                FontMetrics {
                    id: saveMetrics
                    font: statusLabel.font
                }
                PentadActionFeedback {
                    id: saveGlyph
                    objectName: "settings-page-receipt-icon"
                    width: Math.min(Metrics.panelIcon, actions.width)
                    height: width
                    anchors.verticalCenter: parent.verticalCenter
                    phase: actions.phase
                }
                PentadText {
                    id: statusLabel
                    objectName: "settings-page-status"
                    visible: actions.phase !== "idle"
                    x: saveGlyph.width + Metrics.space2
                    width: Math.max(0, undoButton.x - x - Metrics.space2)
                    anchors.verticalCenter: parent.verticalCenter
                    text: actions.phase === "pending" ? root.t("Saving…") : actions.phase === "error" ? root.t("Not saved") : root.t("Saved")
                    textFormat: Text.PlainText
                    role: "caption"
                    color: saveGlyph.tone
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    Accessible.role: Accessible.StaticText
                    Accessible.name: text
                    Accessible.description: actions.phase === "error" ? root.saveError : ""
                    HoverHandler { id: saveStatusHover }
                    PentadHint {
                        shown: saveStatusHover.hovered && (actions.phase === "error" || statusLabel.truncated)
                        text: actions.phase === "error" ? root.saveError : statusLabel.text
                    }
                }
                PentadButton {
                    id: undoButton
                    objectName: "settings-page-undo"
                    variant: "quiet"
                    visible: root.canUndoSave && actions.width >= Metrics.controlSmall
                    requestedEnabled: visible
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Metrics.controlSmall
                    controlHeight: Metrics.controlSmall
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/screenshot/undo-symbolic.svg")
                    iconSize: Metrics.panelIcon
                    accessibleName: root.t("Undo the last saved change")
                    PentadHint { shown: undoButton.hovered || undoButton.visualFocus; text: undoButton.accessibleName }
                    onActiveFocusChanged: {
                        if (activeFocus) actions.undoHadFocus = true;
                        else if (root.canUndoSave) actions.undoHadFocus = false;
                    }
                    onVisibleChanged: {
                        if (visible || !actions.undoHadFocus) return;
                        actions.undoHadFocus = false;
                        const window = root.Window.window;
                        const focus = window ? window.activeFocusItem : null;
                        // The receipt can expire while on its Undo button. Return to this heading
                        // without stealing focus if the user already moved to another control.
                        if (root.visible && (!focus || focus === actions || focus === undoButton || !focus.visible))
                            titleLabel.forceActiveFocus(Qt.OtherFocusReason);
                    }
                    onClicked: root.undoRequested()
                }
            }
        }
        PentadText {
            id: summaryLabel
            objectName: "settings-page-summary"
            x: root.gutter
            y: top.y + top.height
            width: top.width
            // One line, so the font gives its height; binding it to the laid-out text's height looped.
            height: visible ? Math.ceil(summaryMetrics.height) : 0
            visible: root.summary !== ""
            text: root.summary
            textFormat: Text.PlainText
            color: Theme.tokens.textMuted
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            FontMetrics {
                id: summaryMetrics
                font: summaryLabel.font
            }
        }
        PentadSmoothTabs {
            id: tabs
            objectName: "settings-page-tabs"
            x: root.gutter
            y: summaryLabel.y + summaryLabel.height + Metrics.space3
            width: Math.min(implicitWidth, root.pageFrame.width)
            visible: root.hasTabs
            panelHeight: 0
            fill: Theme.tokens.surfaceRaised
            navigationFeedback: true
            activateOnPress: true
            segmentObjectName: "settings-page-tab-"
            accessibleName: root.page ? root.t(root.page.label) : root.t("Tabs")
            options: root.tabList.map(function(tab) { return { value: tab.id, label: root.t(tab.label) }; })
            onActivated: function(index) {
                root.tabId = String(root.tabList[index].id);
                if (root.pageOverride === null) root.services.settings.tabId = root.tabId;
            }
        }
        // A Binding, not a plain binding: the tabs assign currentIndex themselves on a tap, which would drop a plain one.
        Binding {
            target: tabs
            property: "currentIndex"
            value: Math.max(0, root.tabList.findIndex(function(tab) { return tab.id === root.tabId; }))
        }
    }

    // The header stays put while the page scrolls: a hairline closes it off only while content is
    // scrolled underneath, so a page at rest keeps a clean top.
    Rectangle {
        objectName: "settings-page-header-rule"
        x: root.gutter
        y: header.height - height
        width: root.pageFrame.width
        height: 1
        color: Theme.tokens.outline
        opacity: scroll.ScrollBar.vertical.position > 0 ? 1 : 0
        Behavior on opacity {
            enabled: !Theme.tokens.reducedMotion
            NumberAnimation {
                duration: Motion.short
                easing.type: Motion.easeStandard
            }
        }
    }

    // Keep the sample in view while the controls scroll. Short windows leave the monitor
    // chooser in the scrolling column so there is always room to edit a setting.
    readonly property bool desktop: heroKind === "desktop"
    readonly property bool beside: desktop && pageFrame.width >= 2 * Metrics.settingsColumnMin + Metrics.settingsCardGap
    readonly property bool pinScreens: beside && height - bodyTop >= 560
    Column {
        id: preview
        x: root.gutter + root.pageFrame.width - width
        y: root.bodyTop
        width: root.beside ? Metrics.settingsColumnMin : root.pageFrame.width
        spacing: Metrics.settingsCardGap
        visible: root.desktop
        Loader {
            id: monitors
            active: root.pinScreens
            visible: active
            width: parent.width
            sourceComponent: SettingsHero {
                kind: "desktop"
                services: root.services
                documents: root.documents
            }
        }
        Loader {
            id: sample
            active: root.desktop && root.visible
            width: parent.width
            readonly property real room: root.height - root.bodyTop - Metrics.space4
                - (monitors.active ? monitors.height + preview.spacing : 0)
            height: root.beside ? Math.max(116, Math.min(Math.max(208, width * 0.62), room))
                : Math.max(116, Math.min(196, Math.round((root.height - root.bodyTop) * 0.35)))
            sourceComponent: SettingsLookDemo { services: root.services }
        }
    }

    PentadScrollView {
        id: scroll
        x: 0
        y: root.desktop && !root.beside ? preview.y + preview.height : header.height
        // Keep the scrollbar in the gap. It must never cover the preview.
        width: root.beside ? preview.x : parent.width
        height: Math.max(0, parent.height - y)
        contentWidth: availableWidth
        clip: true
        Column {
            id: body
            x: root.gutter
            width: root.pageFrame.width - (root.beside ? preview.width + Metrics.settingsCardGap : 0)
            topPadding: Metrics.space4
            bottomPadding: Metrics.space6
            // The same gap between cards across and down: the bento grid.
            spacing: Metrics.settingsCardGap

            SettingsHero {
                width: body.width
                visible: kind !== "" && implicitHeight > 0
                height: visible ? implicitHeight : 0
                kind: root.pinScreens ? "" : root.heroKind
                tabId: root.tabId
                services: root.services
                documents: root.documents
            }
            GridLayout {
                width: body.width
                columns: root.grid.tracks
                columnSpacing: Metrics.settingsCardGap
                rowSpacing: Metrics.settingsCardGap
                uniformCellWidths: true
                Repeater {
                    // Width changes only move the existing cards. Keep focus and drafts intact.
                    model: root.visibleSections
                    delegate: SettingsSection {
                        id: section
                        required property int index
                        required property var modelData
                        objectName: "settings-page-section"
                        Layout.columnSpan: root.grid.spans[index] || 1
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: 1
                        prominent: true
                        readonly property var bodyRoom: Frames.bodyRoom(modelData.items)
                        bodyMin: bodyRoom.min
                        bodyMax: bodyRoom.max
                        // An untitled section (the Models page's poster strip and provider cards) shows no caption.
                        title: modelData.source.untitled === true ? "" : root.t(modelData.source.label)
                        // A section made only of editors that bring their own cards (widget catalog, wallpaper gallery,
                        // device panels, the Models page's cards) draws no card.
                        framed: root.framedSection(modelData.items)
                        summary: modelData.source.summary !== undefined ? root.t(modelData.source.summary) : ""
                        readonly property var tiles: root.tileItems(modelData)
                        helpText: modelData.source.help !== undefined
                            ? root.t(modelData.source.help) : ""
                        infoAccessibleName: root.t("About this section")
                        // Switches with icons, as a grid of tiles balanced over as few rows as fit.
                        Item {
                            visible: section.tiles.length > 0
                            width: section.width
                            // 8 above the tiles and 12 below: with the card's own 4 the last tile keeps 16 to the
                            // card's edge, the air the heading has above it, and 12 to a row that follows.
                            height: visible ? Metrics.space2 + tileGrid.height + Metrics.space3 : 0
                            Column {
                                id: tileGrid
                                readonly property int fit: Math.max(1, Math.floor((width + spacing) / (Metrics.settingsTileMin + spacing)))
                                readonly property int rowCount: Math.max(1, Math.ceil(section.tiles.length / fit))
                                readonly property int columns: Math.max(1, Math.ceil(section.tiles.length / rowCount))
                                readonly property real tileWidth: (width - (columns - 1) * spacing) / columns
                                x: Metrics.settingsRowInset
                                y: Metrics.space2
                                width: section.width - 2 * Metrics.settingsRowInset
                                spacing: Metrics.space3
                                Repeater {
                                    model: Math.ceil(section.tiles.length / tileGrid.columns)
                                    // One row of tiles; the row whose tile has its options open grows a panel under it.
                                    delegate: Item {
                                        id: tileRow
                                        required property int index
                                        readonly property var rowTiles: section.tiles.slice(index * tileGrid.columns, (index + 1) * tileGrid.columns)
                                        readonly property int openAt: root.openTool === "" ? -1
                                            : rowTiles.findIndex(function(item) { return item.tool === root.openTool; })
                                        readonly property var panelSection: openAt >= 0 ? root.toolSection(root.openTool) : null
                                        readonly property bool openOn: openAt >= 0 && !!Bindings.readValue(root.documents, rowTiles[openAt])
                                        width: tileGrid.width
                                        height: Metrics.settingsTileHeight + (panelSection ? tileGrid.spacing + panel.height + 2 * Metrics.space2 : 0)
                                        Shape {
                                            objectName: "settings-tile-panel-shape"
                                            visible: tileRow.panelSection !== null
                                            preferredRendererType: Shape.CurveRenderer
                                            ShapePath {
                                                strokeWidth: 0
                                                strokeColor: "transparent"
                                                fillColor: tileRow.openOn ? Qt.tint(Theme.tokens.surfaceRaised, Qt.alpha(Theme.tokens.accent, 2 * Metrics.stateSelected))
                                                    : Theme.tokens.surface
                                                PathSvg {
                                                    path: tileRow.panelSection === null ? "" : root.joinPath(
                                                        tileRow.openAt * (tileGrid.tileWidth + tileGrid.spacing), tileGrid.tileWidth,
                                                        Metrics.settingsTileHeight, tileRow.width, panel.height + 2 * Metrics.space2, tileGrid.spacing,
                                                        Metrics.controlSmall / 2 + Metrics.space1 / 2 + Metrics.space3)
                                                }
                                            }
                                        }
                                        Row {
                                            spacing: tileGrid.spacing
                                            Repeater {
                                                model: tileRow.rowTiles
                                                delegate: SettingsToggleTile {
                                                    required property var modelData
                                                    width: tileGrid.tileWidth
                                                    item: modelData
                                                    controller: root.services.settings
                                                    documents: root.documents
                                                    services: root.services
                                                    hasMore: root.toolSection(modelData.tool) !== null
                                                    moreOpen: hasMore && root.openTool === modelData.tool
                                                    onMoreClicked: root.openTool = moreOpen ? "" : modelData.tool
                                                }
                                            }
                                        }
                                        // The tool's options, as rows on the panel.
                                        Column {
                                            id: panel
                                            // Named like a section's field column, so the rows lie flat on the panel with hairlines between them.
                                            objectName: "settings-section-fields"
                                            visible: tileRow.panelSection !== null
                                            y: Metrics.settingsTileHeight + tileGrid.spacing + Metrics.space2
                                            width: tileRow.width
                                            Repeater {
                                                model: tileRow.panelSection ? Groups.groupedItems(tileRow.panelSection.items) : []
                                                delegate: SettingsField {
                                                    required property var modelData
                                                    width: panel.width
                                                    item: modelData
                                                    controller: root.services.settings
                                                    documents: root.documents
                                                    services: root.services
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        readonly property var split: root.splitRare(section.modelData.items.filter(function(item) { return section.tiles.indexOf(item) < 0; }))
                        readonly property bool unfolded: root.unfolded[section.modelData.id] === true
                        Repeater {
                            model: Groups.groupedItems(section.split.common)
                            delegate: SettingsField {
                                required property var modelData
                                width: section.width
                                item: modelData
                                controller: root.services.settings
                                documents: root.documents
                                services: root.services
                                headerSlot: section.accessorySlot
                            }
                        }
                        // Rare rows wait under one quiet row that names what it holds.
                        SettingsRow {
                            id: foldRow
                            objectName: "settings-more-" + section.modelData.id
                            visible: section.split.rare.length > 0
                            width: section.width
                            label: root.t("More options")
                            activeFocusOnTab: visible
                            Accessible.role: Accessible.Button
                            Accessible.name: label
                            Accessible.onPressAction: root.toggleFold(section.modelData.id)
                            Keys.onPressed: function(event) {
                                if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    root.toggleFold(section.modelData.id);
                                    event.accepted = true;
                                }
                            }
                            function click() { root.toggleFold(section.modelData.id); }
                            Row {
                                spacing: Metrics.space2
                                PentadText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !section.unfolded
                                    width: Math.min(implicitWidth, section.width / 2)
                                    role: "caption"
                                    color: Theme.tokens.textMuted
                                    elide: Text.ElideRight
                                    wrapMode: Text.NoWrap
                                    text: {
                                        const names = section.split.rare.slice(0, 2).map(function(item) { return root.t(item.label, item.labelArgs); });
                                        const more = section.split.rare.length - names.length;
                                        return names.join(", ") + (more > 0 ? " +" + more : "");
                                    }
                                }
                                PentadChevron {
                                    anchors.verticalCenter: parent.verticalCenter
                                    direction: section.unfolded ? "up" : "down"
                                    engaged: foldHover.hovered || foldRow.activeFocus
                                    pixelSize: Metrics.panelIcon
                                }
                            }
                            HoverHandler { id: foldHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: { foldRow.forceActiveFocus(); root.toggleFold(section.modelData.id); } }
                        }
                        Repeater {
                            model: section.unfolded ? Groups.groupedItems(section.split.rare) : []
                            delegate: SettingsField {
                                required property var modelData
                                width: section.width
                                item: modelData
                                controller: root.services.settings
                                documents: root.documents
                                services: root.services
                            }
                        }
                    }
                }
            }
            Loader {
                width: body.width
                asynchronous: true
                active: root.visible && root.heroKind === "desktop" && root.services.greeterAppearance !== undefined
                sourceComponent: SettingsGreeterSync { services: root.services }
                visible: active && item !== null && root.services.greeterAppearance.installed
                height: visible ? item.implicitHeight : 0
                onActiveChanged: if(!active && root.services.greeterAppearance) root.services.greeterAppearance.cancel()
            }
            Loader {
                width: body.width
                asynchronous: true
                active: root.visible && root.heroKind === "desktop" && root.services.cloudSync !== undefined
                sourceComponent: SettingsCloudSync { services: root.services }
                visible: active && item !== null
                height: visible ? item.implicitHeight : 0
            }
            Loader {
                width: body.width
                asynchronous: true
                active: root.visible && root.heroKind === "desktop" && root.services.desktopSetup !== undefined
                sourceComponent: SettingsDesktopShare { services: root.services }
                visible: active && item !== null
                height: visible ? item.implicitHeight : 0
            }
            PentadButton {
                id: resetButton
                objectName: "settings-page-reset"
                // Its label starts on the rows' leading line: the capsule keeps 12 px around the text.
                x: Metrics.settingsRowInset - Metrics.space3
                visible: root.modifiedCount > 0
                controlHeight: Metrics.controlSmall
                checked: root.confirmingReset
                // Quiet until armed: no resting fill and muted ink, so it does not compete with the page title.
                restFill: "transparent"
                ink: Theme.tokens.textMuted
                text: root.confirmingReset
                    ? root.t("Confirm reset ({count})", { count: root.modifiedCount })
                    : root.t("Reset changes ({count})", { count: root.modifiedCount })
                accessibleName: text
                onClicked: {
                    if (root.confirmingReset) {
                        root.confirmingReset = false;
                        root.resetRequested();
                    } else {
                        root.confirmingReset = true;
                    }
                }
                onActiveFocusChanged: if (!activeFocus) root.confirmingReset = false
            }
        }
    }
}
