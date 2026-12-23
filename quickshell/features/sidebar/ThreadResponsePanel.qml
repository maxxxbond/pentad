pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/models-settings.mjs" as ModelRules

FocusScope {
    id: root
    required property var services
    required property var sections
    required property var choices
    property string page: ""
    property string parentKey: "model"
    property int currentIndex: 0
    property string notice: ""
    property string modelQuery: ""
    property var focusedKey: undefined
    property int focusEpoch: 0
    property bool editingModels: false
    property bool standalone: false
    property string selectedModel: ""
    readonly property var modelSettings: services.modelSettings || null
    readonly property var modelDocument: modelSettings && modelSettings.document ? modelSettings.document : null
    readonly property var modelLists: modelSettings && modelSettings.lists ? modelSettings.lists : ({})
    readonly property var defaultChoice: ModelRules.currentChoice(modelDocument, "chat", modelLists)
    readonly property var currentChoice: selectedModel
        ? ModelRules.currentChoice({ providers: modelDocument ? modelDocument.providers : [], roles: { chat: selectedModel } }, "chat", modelLists)
        : defaultChoice
    readonly property bool canEditModels: !!modelSettings && typeof modelSettings.setChatModelHidden === "function"
    readonly property bool modelVisibilityBusy: !!modelSettings && !!modelSettings.busy
    property var leasedModels: null
    property bool savingVisibility: false

    function modelRows() {
        const groups = new Map();
        const words = modelQuery.trim().toLocaleLowerCase().split(/\s+/).filter(Boolean);
        function matches(label, detail, group) {
            const haystack = (label + " " + detail + " " + group).toLocaleLowerCase();
            return words.every(word => haystack.includes(word));
        }
        const rows = [];
        const localOnly = modelDocument && modelDocument.privacy && modelDocument.privacy.localOnly === true;
        if (!editingModels && defaultChoice && !defaultChoice.missing && (!localOnly || !defaultChoice.cloud)
                && matches(t("Default model"), defaultChoice.model, defaultChoice.providerName))
            rows.push({ key: "", label: t("Default model"), detail: defaultChoice.model, group: "", selected: !selectedModel });
        for (const item of ModelRules.chatPickerChoices(modelDocument, modelLists, currentChoice, defaultChoice, editingModels)) {
            const group = item.providerName + " · " + t(item.cloud ? "Cloud" : "Local");
            if (!matches(item.model, "", group)) continue;
            if (!groups.has(group)) groups.set(group, []);
            groups.get(group).push({ key: item.value, label: item.model, group, detail: "",
                selected: selectedModel === item.value, locked: item.locked, hidden: item.hidden });
        }
        for (const group of groups.values()) rows.push(...group);
        return rows;
    }
    function resetFilter() {
        modelQuery = "";
        modelSearch.text = "";
    }
    function selectIndex(index) {
        currentIndex = rows.length ? Math.max(0, Math.min(index, rows.length - 1)) : -1;
        focusedKey = currentIndex < 0 ? undefined : rows[currentIndex].key;
    }
    function focusAfterLayout() {
        const epoch = ++focusEpoch;
        Qt.callLater(function() {
            if (root.opened && epoch === root.focusEpoch) root.focusRow();
        });
    }
    function releaseModels() {
        const lease = leasedModels;
        leasedModels = null;
        if (lease) lease.release();
    }
    Component.onDestruction: releaseModels()
    Connections {
        target: root.modelSettings
        ignoreUnknownSignals: true
        function onFinished(action, result) {
            if (action !== "chat-model-visibility" || !root.savingVisibility) return;
            root.savingVisibility = false;
            if (root.opened && root.editingModels)
                root.notice = result.ok ? "" : root.t("Could not save model visibility. Try again.");
        }
    }

    function toggleModelEditing() {
        if (page !== "model" || !canEditModels || modelVisibilityBusy)
            return;
        const focusedKey = rows[currentIndex] ? rows[currentIndex].key : "";
        editingModels = !editingModels;
        const sameRow = rows.findIndex(item => item.key === focusedKey);
        selectIndex(sameRow >= 0 ? sameRow : rows.findIndex(item => item.selected));
        notice = "";
        focusAfterLayout();
    }
    onPageChanged: {
        if (page !== "model") {
            editingModels = false;
            resetFilter();
        }
    }
    readonly property string emptyModelsText: Object.keys(modelLists).some(id => modelLists[id].state === "loading")
        ? t("Asking the providers…") : t("No models available.")
    property bool backward: false
    property real slide: 0
    readonly property var rows: page === "settings" ? sections : page === "model" ? modelRows() : choices[page] || []
    readonly property bool opened: page !== ""
    readonly property string sectionName: {
        const section = sections.find(item => item.key === page);
        return section ? section.label : t("Response settings");
    }
    signal applied(string key, string value)
    signal dismissed
    signal manageRequested

    objectName: "thread-response-panel"
    visible: opened
    // Enumeration and filtering do not resize the model picker or move its search/scroll controls.
    readonly property int listHeight: (page === "model" ? 7 : Math.min(Math.max(1, rows.length), 7)) * Metrics.controlMedium
    implicitHeight: panelHeader.height + (modelSearch.visible ? modelSearch.height + Metrics.space2 : 0)
        + listHeight + panelFooter.height + 2 * Metrics.space2
    Accessible.role: Accessible.Pane
    Accessible.name: sectionName

    function t(source, args) { return services.text(source, args); }
    function animate(isBack) {
        transition.stop();
        backward = isBack;
        slide = Theme.tokens.reducedMotion ? 0 : (backward ? -Metrics.space4 : Metrics.space4);
        if (slide !== 0) transition.restart();
    }
    function open(target) {
        if (page === target) { close(); return; }
        if (!opened && modelSettings) {
            leasedModels = modelSettings;
            leasedModels.acquire();
        }
        parentKey = target === "settings" ? "model" : target;
        resetFilter();
        page = target;
        notice = "";
        selectIndex(rows.findIndex(item => item.selected === true));
        animate(false);
        focusAfterLayout();
    }
    function close() {
        if (!opened) return;
        releaseModels();
        savingVisibility = false;
        ++focusEpoch;
        page = "";
        notice = "";
        dismissed();
    }
    function back() {
        if (standalone || page === "settings") { close(); return; }
        page = "settings";
        selectIndex(rows.findIndex(row => row.key === parentKey));
        notice = "";
        animate(true);
        focusAfterLayout();
    }
    function focusRow() {
        if (!opened) return;
        selectIndex(currentIndex);
        if (currentIndex >= 0) list.positionViewAtIndex(currentIndex, ListView.Contain);
        if (page === "model") {
            // Search keeps the caret and keyboard events. The list still shows the cursor row.
            if (!modelSearch.activeFocus) modelSearch.forceActiveFocus(Qt.TabFocusReason);
        } else {
            const row = list.itemAtIndex(currentIndex);
            if (row) row.forceActiveFocus(Qt.TabFocusReason);
            else backButton.forceActiveFocus(Qt.TabFocusReason);
        }
    }
    function accept(index) {
        if (!opened || !rows[index]) return;
        selectIndex(index);
        const row = rows[index];
        if (page === "settings") {
            if (row.key === "manage") { close(); manageRequested(); return; }
            parentKey = row.key;
            page = row.key;
            notice = "";
            selectIndex(rows.findIndex(item => item.selected === true));
            animate(false);
        } else if (page === "model" && editingModels) {
            if (row.locked) notice = t("The current and default models stay visible.");
            else if (canEditModels && !modelVisibilityBusy) {
                savingVisibility = true;
                modelSettings.setChatModelHidden(row.key, !row.hidden);
            }
        } else {
            applied(page, row.key);
        }
        focusAfterLayout();
    }
    function handle(event, index, inSearch) {
        if (!opened) return;
        const key = event.key;
        if (key === Qt.Key_Escape) {
            event.accepted = true;
            if (!event.isAutoRepeat) close();
        } else if (key === Qt.Key_Left && (!inSearch || (modelSearch.cursorPosition === 0
                && modelSearch.selectionStart === modelSearch.selectionEnd && event.modifiers === Qt.NoModifier))) {
            event.accepted = true;
            if (!event.isAutoRepeat) {
                if (editingModels) toggleModelEditing();
                else back();
            }
        } else if (key === Qt.Key_Up || key === Qt.Key_Down || key === Qt.Key_PageUp || key === Qt.Key_PageDown) {
            event.accepted = true;
            const step = key === Qt.Key_PageUp ? -5 : key === Qt.Key_PageDown ? 5 : key === Qt.Key_Up ? -1 : 1;
            selectIndex(index + step);
            focusRow();
        } else if (key === Qt.Key_Return || key === Qt.Key_Enter
                || (!inSearch && index >= 0 && (key === Qt.Key_Space || key === Qt.Key_Right))) {
            event.accepted = true; // No Enter, even for an empty result, reaches the composer.
            if (!event.isAutoRepeat && (key !== Qt.Key_Right || page === "settings")) accept(index);
        }
    }
    onRowsChanged: if (opened) Qt.callLater(function() {
        if (!root.opened) return;
        const keep = root.rows.findIndex(row => row.key === root.focusedKey);
        root.selectIndex(keep >= 0 ? keep : root.currentIndex);
        // Model enumeration does not take focus from buttons or typing.
        if (root.activeFocus && !backButton.activeFocus && !editModels.activeFocus && !manageModels.activeFocus) {
            if (root.page === "model" && root.currentIndex >= 0)
                list.positionViewAtIndex(root.currentIndex, ListView.Contain);
            else if (root.page !== "model")
                root.focusRow();
        }
    })
    Keys.onPressed: function(event) {
        // Search owns editing arrows; ignored editor events must not become panel navigation.
        if (!modelSearch.activeFocus)
            root.handle(event, -1, false);
    }

    NumberAnimation {
        id: transition
        target: root
        property: "slide"
        to: 0
        duration: Motion.short
        easing.type: Motion.easeStandard
    }
    ContinuousSurface { anchors.fill: parent; fill: Theme.tokens.surfaceRaised; extent: Metrics.radiusCard }
    Item {
        anchors { fill: parent; margins: Metrics.space2 }
        clip: true
        Item {
            id: panelHeader
            width: parent.width
            height: Metrics.controlMedium
            PentadButton {
                id: backButton
                variant: "quiet"
                width: Metrics.controlSmall
                controlHeight: Metrics.controlSmall
                iconSource: Qt.resolvedUrl("../../assets/icons/material/media/arrow-back-symbolic.svg")
                accessibleName: root.editingModels ? root.t("Done") : (root.standalone || root.page === "settings") ? root.t("Close") : root.t("Back")
                objectName: "thread-response-back"
                onClicked: root.editingModels ? root.toggleModelEditing() : root.back()
            }
            PentadText {
                anchors { left: backButton.right; leftMargin: Metrics.space2; right: panelActions.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                text: root.sectionName
                role: "section"
                font.weight: Font.DemiBold
            }
            Row {
                id: panelActions
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Metrics.space1
                PentadButton {
                    id: editModels
                    visible: root.page === "model" && root.canEditModels
                    variant: "quiet"
                    controlHeight: Metrics.controlSmall
                    text: root.t(root.editingModels ? "Done" : "Edit list")
                    objectName: "thread-model-visibility"
                    onClicked: root.toggleModelEditing()
                    Keys.onReturnPressed: function(event) { if (!event.isAutoRepeat) root.toggleModelEditing(); }
                    Keys.onEnterPressed: function(event) { if (!event.isAutoRepeat) root.toggleModelEditing(); }
                }
                PentadButton {
                    id: manageModels
                    visible: root.page === "model" && !root.editingModels
                    variant: "quiet"
                    controlHeight: Metrics.controlSmall
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/tools/tune-symbolic.svg")
                    accessibleName: root.t("Manage providers")
                    objectName: "thread-model-manage"
                    onClicked: { root.close(); root.manageRequested(); }
                    Keys.onReturnPressed: function(event) { if (!event.isAutoRepeat) clicked(); }
                    Keys.onEnterPressed: function(event) { if (!event.isAutoRepeat) clicked(); }
                    PentadToolTip { visible: manageModels.hovered; text: manageModels.accessibleName }
                }
            }
        }
        PentadTextField {
            id: modelSearch
            objectName: "thread-model-search"
            anchors { left: parent.left; right: parent.right; top: panelHeader.bottom; topMargin: Metrics.space1 }
            height: Metrics.controlMedium
            visible: root.page === "model"
            placeholderText: root.t("Search models")
            fill: Theme.tokens.surfaceOverlay
            background: ContinuousSurface {
                extent: Metrics.radiusSmall
                fill: modelSearch.activeFocus ? Qt.tint(modelSearch.fill, Qt.alpha(Theme.tokens.accent, Metrics.statePressed))
                    : modelSearch.hovered ? Qt.tint(modelSearch.fill, Theme.tokens.layerHover) : modelSearch.fill
            }
            Keys.priority: Keys.BeforeItem
            Keys.onPressed: function(event) { root.handle(event, root.currentIndex, true); }
            onTextEdited: {
                root.modelQuery = text;
                root.selectIndex(0);
                if (root.currentIndex >= 0) list.positionViewAtIndex(root.currentIndex, ListView.Beginning);
            }
        }
        ListView {
            id: list
            anchors {
                top: modelSearch.visible ? modelSearch.bottom : panelHeader.bottom
                topMargin: modelSearch.visible ? Metrics.space1 : 0
                bottom: panelFooter.top; left: parent.left; right: parent.right
            }
            model: root.rows
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: root.currentIndex
            keyNavigationEnabled: false
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            section.property: root.page === "model" ? "group" : ""
            section.delegate: Item {
                required property string section
                width: list.width
                height: section ? Metrics.controlSmall : 0
                PentadText {
                    anchors { left: parent.left; leftMargin: Metrics.space2; right: parent.right; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                    text: parent.section
                    textFormat: Text.PlainText
                    role: "caption"
                    color: Theme.tokens.textMuted
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
            }
            transform: Translate { x: root.slide }
            delegate: AbstractButton {
                id: row
                required property var modelData
                required property int index
                width: Math.max(0, list.width - Metrics.space1)
                height: row.modelIdentity ? Math.max(Metrics.controlMedium, row.nameBlockHeight + 2 * Metrics.space1) : Metrics.controlMedium
                objectName: "thread-response-row-" + index
                hoverEnabled: true
                PentadButtonCursor {
                    actionable: row.enabled && (!root.editingModels || (!row.modelData.locked && !root.modelVisibilityBusy))
                }
                activeFocusOnTab: index === root.currentIndex
                readonly property bool modelIdentity: root.page === "model" && !root.editingModels
                readonly property real nameBlockHeight: rowTitle.implicitHeight + (rowDetail ? detail.implicitHeight : 0)
                readonly property bool chosen: modelData.selected === true
                readonly property bool cursorRow: root.page === "model" && modelSearch.activeFocus && root.currentIndex === index
                readonly property string rowDetail: !root.editingModels ? (modelData.detail || "")
                    : root.t(modelData.locked ? "In use" : modelData.hidden ? "Show" : "Hide")
                Accessible.checkable: root.page !== "settings" && !root.editingModels
                Accessible.checked: Accessible.checkable && chosen
                Accessible.name: modelData.label + (modelData.group ? ", " + modelData.group : "") + (rowDetail ? ", " + rowDetail : "")
                Accessible.role: root.page !== "settings" && !root.editingModels ? Accessible.RadioButton : Accessible.Button
                Keys.priority: Keys.BeforeItem
                Keys.onPressed: function(event) { root.handle(event, row.index, false); }
                onClicked: root.accept(index)
                background: Rectangle {
                    radius: Metrics.radiusSmall
                    color: row.cursorRow || row.activeFocus || row.down ? Theme.tokens.surfaceOverlay
                        : row.hovered ? Theme.tokens.layerHover : "transparent"
                    border.width: row.visualFocus && !row.modelIdentity ? Metrics.focusRing : 0
                    border.color: Theme.tokens.accent
                }
                contentItem: Item {
                    PentadText {
                        id: rowTitle
                        anchors { left: parent.left; leftMargin: Metrics.space2; right: row.modelIdentity ? mark.left : detail.left; rightMargin: Metrics.space2 }
                        y: (parent.height - (row.modelIdentity ? row.nameBlockHeight : height)) / 2
                        text: row.modelData.label
                        textFormat: Text.PlainText
                        wrapMode: row.modelIdentity ? Text.Wrap : Text.NoWrap
                        elide: row.modelIdentity ? Text.ElideNone : Text.ElideRight
                    }
                    PentadText {
                        id: detail
                        width: row.modelIdentity ? rowTitle.width : Math.min(implicitWidth, parent.width * 0.48)
                        anchors { right: mark.left; rightMargin: Metrics.space2 }
                        y: row.modelIdentity ? rowTitle.y + rowTitle.height : (parent.height - height) / 2
                        visible: row.rowDetail !== ""
                        text: row.rowDetail
                        textFormat: Text.PlainText
                        color: Theme.tokens.textMuted
                        role: "caption"
                        wrapMode: row.modelIdentity ? Text.Wrap : Text.NoWrap
                        elide: row.modelIdentity ? Text.ElideNone : Text.ElideRight
                    }
                    Item {
                        id: mark
                        width: Metrics.space4
                        height: width
                        anchors { right: parent.right; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                        Accessible.ignored: true
                        PentadChevron {
                            anchors.centerIn: parent
                            visible: root.page === "settings"
                            direction: "right"
                            pixelSize: mark.width
                            color: Theme.tokens.textMuted
                        }
                        PentadIcon {
                            anchors.centerIn: parent
                            visible: root.page !== "settings" && row.chosen && !root.editingModels
                            source: Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
                            pixelSize: mark.width
                            color: Theme.tokens.accent
                        }
                    }
                }
            }
        }
        PentadText {
            anchors { left: parent.left; top: list.top; margins: Metrics.space2 }
            visible: root.page === "model" && !root.rows.length
            text: root.modelQuery.trim() ? root.t("No matching models.") : root.emptyModelsText
            role: "caption"
            color: Theme.tokens.textMuted
        }
        PentadText {
            id: panelFooter
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            leftPadding: Metrics.space2
            rightPadding: Metrics.space2
            topPadding: Metrics.space1
            height: root.page === "model" ? 2 * Metrics.textCaption + Metrics.space2 : implicitHeight
            maximumLineCount: root.page === "model" ? 2 : 10
            elide: Text.ElideRight
            text: root.notice || (root.editingModels ? root.t(root.modelVisibilityBusy ? "Saving…" : "Enter hides or restores. Left arrow finishes.")
                : root.page === "settings" ? root.t("These settings apply to this thread.")
                : root.page === "history" ? root.t("Limits older messages sent with new requests, not the model’s token window.")
                : root.t("Enter selects. Left arrow goes back."))
            role: "caption"
            color: Theme.tokens.textMuted
            wrapMode: Text.Wrap
        }
    }
}
