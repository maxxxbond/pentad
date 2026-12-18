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
        const rows = ModelRules.chatPickerChoices(modelDocument, modelLists, currentChoice, defaultChoice, editingModels)
            .map(item => ({ key: item.value, label: item.model, detail: item.providerName + " · " + t(item.cloud ? "Cloud" : "Local"),
                selected: selectedModel === item.value, locked: item.locked, hidden: item.hidden }));
        const localOnly = modelDocument && modelDocument.privacy && modelDocument.privacy.localOnly === true;
        if (!editingModels && defaultChoice && !defaultChoice.missing && (!localOnly || !defaultChoice.cloud))
            rows.unshift({ key: "", label: t("Default model"), detail: defaultChoice.model, selected: !selectedModel });
        return rows;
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
        currentIndex = sameRow >= 0 ? sameRow : Math.max(0, rows.findIndex(item => item.selected));
        notice = "";
        Qt.callLater(focusRow);
    }
    onPageChanged: if (page !== "model") editingModels = false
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
    implicitHeight: panelHeader.height + Math.min(Math.max(1, rows.length) * Metrics.controlMedium, 7 * Metrics.controlMedium) + panelFooter.height + 2 * Metrics.space2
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
        page = target;
        notice = "";
        const selected = rows.findIndex(item => item.selected === true);
        currentIndex = Math.max(0, selected);
        animate(false);
        Qt.callLater(focusRow);
    }
    function close() {
        if (!opened) return;
        releaseModels();
        savingVisibility = false;
        page = "";
        notice = "";
        dismissed();
    }
    function back() {
        if (standalone || page === "settings") { close(); return; }
        page = "settings";
        currentIndex = Math.max(0, rows.findIndex(row => row.key === parentKey));
        notice = "";
        animate(true);
        Qt.callLater(focusRow);
    }
    function focusRow() {
        if (!opened) return;
        currentIndex = Math.max(0, Math.min(currentIndex, rows.length - 1));
        list.positionViewAtIndex(currentIndex, ListView.Contain);
        const row = list.itemAtIndex(currentIndex);
        if (row) row.forceActiveFocus(Qt.TabFocusReason);
        else if (editModels.visible) editModels.forceActiveFocus(Qt.TabFocusReason);
        else backButton.forceActiveFocus(Qt.TabFocusReason);
    }
    function accept(index) {
        if (!opened || !rows[index]) return;
        currentIndex = index;
        const row = rows[index];
        if (page === "settings") {
            if (row.key === "manage") { close(); manageRequested(); return; }
            parentKey = row.key;
            page = row.key;
            notice = "";
            currentIndex = Math.max(0, rows.findIndex(item => item.selected === true));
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
        Qt.callLater(focusRow);
    }
    function handle(event, index) {
        if (!opened) return;
        const key = event.key;
        if (key === Qt.Key_Escape || key === Qt.Key_Left) {
            event.accepted = true;
            if (!event.isAutoRepeat) {
                if (editingModels) toggleModelEditing();
                else back();
            }
        } else if (key === Qt.Key_Up || key === Qt.Key_Down) {
            event.accepted = true;
            currentIndex = Math.max(0, Math.min(rows.length - 1, index + (key === Qt.Key_Up ? -1 : 1)));
            focusRow();
        } else if (index >= 0 && (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space || key === Qt.Key_Right)) {
            event.accepted = true;
            if (!event.isAutoRepeat && (key !== Qt.Key_Right || page === "settings")) accept(index);
        }
    }
    onRowsChanged: if (opened) Qt.callLater(function() {
        // Model enumeration may finish asynchronously. Do not steal focus from the back button.
        if (!backButton.activeFocus && !editModels.activeFocus && (root.activeFocus || root.editingModels))
            root.focusRow();
    })
    Keys.onPressed: function(event) { root.handle(event, -1); }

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
                anchors { left: backButton.right; leftMargin: Metrics.space2; right: editModels.visible ? editModels.left : parent.right; verticalCenter: parent.verticalCenter }
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                text: root.sectionName
                role: "section"
                font.weight: Font.DemiBold
            }
            PentadButton {
                id: editModels
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                visible: root.page === "model" && root.canEditModels
                variant: "quiet"
                controlHeight: Metrics.controlSmall
                text: root.t(root.editingModels ? "Done" : "Edit list")
                objectName: "thread-model-visibility"
                onClicked: root.toggleModelEditing()
                Keys.onReturnPressed: function(event) { if (!event.isAutoRepeat) root.toggleModelEditing(); }
                Keys.onEnterPressed: function(event) { if (!event.isAutoRepeat) root.toggleModelEditing(); }
            }
        }
        ListView {
            id: list
            anchors { top: panelHeader.bottom; bottom: panelFooter.top; left: parent.left; right: parent.right }
            model: root.rows
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: root.currentIndex
            transform: Translate { x: root.slide }
            delegate: AbstractButton {
                id: row
                required property var modelData
                required property int index
                width: list.width
                height: Metrics.controlMedium
                objectName: "thread-response-row-" + index
                hoverEnabled: true
                PentadButtonCursor {
                    actionable: row.enabled && (!root.editingModels || (!row.modelData.locked && !root.modelVisibilityBusy))
                }
                activeFocusOnTab: index === root.currentIndex
                readonly property bool chosen: modelData.selected === true
                readonly property string rowDetail: !root.editingModels ? (modelData.detail || "")
                    : root.t(modelData.locked ? "In use" : modelData.hidden ? "Show" : "Hide")
                Accessible.checkable: root.page !== "settings" && !root.editingModels
                Accessible.checked: Accessible.checkable && chosen
                Accessible.name: modelData.label + (rowDetail ? ", " + rowDetail : "")
                Accessible.role: root.page !== "settings" && !root.editingModels ? Accessible.RadioButton : Accessible.Button
                Keys.priority: Keys.BeforeItem
                Keys.onPressed: function(event) { root.handle(event, row.index); }
                onClicked: root.accept(index)
                background: Rectangle {
                    radius: Metrics.radiusSmall
                    color: row.chosen ? Qt.tint(Theme.tokens.surfaceOverlay, Qt.alpha(Theme.tokens.accent, 0.17))
                        : row.hovered || row.down || row.activeFocus ? Theme.tokens.surfaceOverlay : "transparent"
                    border.width: row.visualFocus ? Metrics.focusRing : 0
                    border.color: Theme.tokens.accent
                }
                contentItem: Item {
                    PentadText {
                        anchors { left: parent.left; leftMargin: Metrics.space2; right: detail.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                        text: row.modelData.label
                        textFormat: Text.PlainText
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                    PentadText {
                        id: detail
                        width: Math.min(implicitWidth, parent.width * 0.48)
                        anchors { right: mark.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                        text: row.rowDetail
                        textFormat: Text.PlainText
                        color: Theme.tokens.textMuted
                        role: "caption"
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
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
            anchors { left: parent.left; top: panelHeader.bottom; margins: Metrics.space2 }
            visible: root.page === "model" && !root.rows.length
            text: root.emptyModelsText
            role: "caption"
            color: Theme.tokens.textMuted
        }
        PentadText {
            id: panelFooter
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            leftPadding: Metrics.space2
            rightPadding: Metrics.space2
            topPadding: Metrics.space1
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
