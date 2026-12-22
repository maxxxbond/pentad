pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import qs.components
import qs.theme
import "../../logic/assistant-attachments.mjs" as Draft
import "../../logic/file-tools.mjs" as Files

// One draft attachment surface for the first message and replies. The service owns the
// unsent references so parking the panel for the desktop picker doesn't lose either draft.
Item {
    id: root
    required property var services
    required property Item composer
    required property string outputId
    property string threadId: ""
    property bool allowed: true
    property bool editable: true
    readonly property var runner: services.assistant?.toolRunner || null
    readonly property bool available: allowed && editable && !!runner?.available
    readonly property string draftKey: runner ? runner.draftKey(threadId) : ""
    readonly property var files: runner && runner.attachments[draftKey] || []
    readonly property var links: runner && runner.draftLinks[draftKey] || []
    readonly property bool menuOpened: attachMenu.opened || linkForm.opened || localFilesMenu.opened
    property string notice: ""
    signal opening()

    visible: allowed && (files.length > 0 || links.length > 0 || !!notice)
    implicitHeight: (chips.visible ? Metrics.controlSmall : 0)
                    + (hint.visible ? hint.implicitHeight + (chips.visible ? Metrics.space1 : 0) : 0)
    height: visible ? implicitHeight : 0

    function t(source, args) {
        if (typeof services.text === "function")
            return services.text(source, args);
        return String(source).replace(/\{(\w+)\}/g, (match, key) =>
            args && args[key] !== undefined ? String(args[key]) : match);
    }
    function icon(name) {
        return Qt.resolvedUrl("../../assets/icons/material/" + name + "-symbolic.svg");
    }
    function close() {
        attachMenu?.close();
        linkForm?.close();
        localFilesMenu?.close();
    }
    onAllowedChanged: if (!allowed) close()
    onEditableChanged: if (!editable) close()
    onThreadIdChanged: {
        notice = "";
        close();
    }
    function open(anchor) {
        if (!available)
            return;
        if (menuOpened) {
            close();
            return;
        }
        opening();
        attachMenu.parent = composer;
        const point = anchor.mapToItem(composer, 0, 0);
        attachMenu.x = point.x;
        attachMenu.y = point.y - attachMenu.implicitHeight - Metrics.space1;
        attachMenu.currentIndex = -1;
        attachMenu.open();
    }
    function chooseFiles() {
        notice = "";
        const id = threadId;
        if (!runner.pickDraftFiles(id, outputId, status => {
            if (root.threadId !== id)
                return;
            if (status === "failed")
                root.notice = root.t("Could not attach the chosen files.");
            else if (status === "full")
                root.notice = root.t("Attach no more than 100 files.");
            root.focusComposer();
        })) {
            notice = t("Could not open the file chooser.");
            focusComposer();
        }
    }
    function showFiles() {
        if (!editable || !files.length) return;
        if (localFilesMenu.opened) { localFilesMenu.close(); return; }
        close();
        opening();
        localFilesMenu.parent = composer;
        localFilesMenu.currentIndex = -1;
        localFilesMenu.open();
    }
    function openLinkForm() {
        notice = "";
        linkField.text = "";
        linkForm.errorText = "";
        linkForm.parent = composer;
        linkForm.x = 0;
        linkForm.y = -linkForm.implicitHeight - Metrics.space1;
        linkForm.open();
    }
    function addLink() {
        const outcome = runner ? runner.addDraftLink(threadId, linkField.text) : "invalid";
        if (outcome === "added") {
            linkForm.close();
            return;
        }
        linkForm.errorText = outcome === "duplicate" ? t("This link is already attached.")
            : outcome === "full" ? t("Attach no more than {count} links.", { count: Draft.MAX_DRAFT_LINKS })
            : t("Enter a public HTTP or HTTPS website link.");
        linkField.forceActiveFocus(Qt.TabFocusReason);
    }
    function focusComposer() {
        if (allowed && composer.visible && composer.enabled)
            composer.forceActiveFocus(Qt.OtherFocusReason);
    }
    function outgoing(words) {
        const message = Draft.draftMessage(words, links);
        notice = message === null ? t("The message and its links are too long.") : "";
        return message;
    }
    function sent() {
        if (runner)
            runner.clearDraftLinks(threadId);
        notice = "";
    }

    Flickable {
        id: chips
        visible: root.files.length > 0 || root.links.length > 0
        width: parent.width
        height: visible ? Metrics.controlSmall : 0
        contentWidth: chipRow.width
        contentHeight: height
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick
        clip: true
        function reveal(item) {
            if (item.x < contentX)
                contentX = item.x;
            else if (item.x + item.width > contentX + width)
                contentX = Math.max(0, item.x + item.width - width);
        }
        Row {
            id: chipRow
            spacing: Metrics.space1
            PentadButton {
                id: localFiles
                objectName: "composer-local-files"
                visible: root.files.length > 0
                controlHeight: Metrics.controlSmall
                restFill: Theme.tokens.surfaceOverlay
                leadingIcon: root.icon("tools/folder-open")
                text: root.t("Files attached locally: {count}", { count: root.files.length })
                accessibleName: root.t("Manage attached files")
                Accessible.expandable: true
                Accessible.expanded: localFilesMenu.opened
                requestedEnabled: root.editable
                onClicked: root.showFiles()
                onActiveFocusChanged: if (activeFocus) chips.reveal(localFiles)
                Keys.onReturnPressed: event => { if (!event.isAutoRepeat) clicked(); }
                Keys.onEnterPressed: event => { if (!event.isAutoRepeat) clicked(); }
                PentadToolTip {
                    visible: localFiles.hovered
                    text: localFiles.accessibleName
                }
            }
            Repeater {
                model: root.links
                delegate: PentadButton {
                    id: link
                    required property string modelData
                    objectName: "composer-link-chip"
                    controlHeight: Metrics.controlSmall
                    width: Math.min(implicitWidth, chips.width)
                    restFill: Theme.tokens.surfaceOverlay
                    leadingIcon: root.icon("media/close")
                    text: Draft.linkHost(modelData)
                    accessibleName: root.t("Remove link: {link}", { link: modelData })
                    requestedEnabled: root.editable
                    onClicked: {
                        root.runner.removeDraftLink(root.threadId, modelData);
                        root.focusComposer();
                    }
                    onActiveFocusChanged: if (activeFocus) chips.reveal(link)
                    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) clicked(); }
                    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) clicked(); }
                    PentadToolTip {
                        visible: link.hovered
                        text: link.accessibleName
                    }
                }
            }
        }
    }
    PentadText {
        id: hint
        objectName: "composer-attachment-notice"
        anchors.top: chips.bottom
        anchors.topMargin: chips.visible ? Metrics.space1 : 0
        visible: root.notice !== ""
        width: parent.width
        text: root.notice
        role: "caption"
        wrapMode: Text.Wrap
        color: Theme.tokens.error
    }
    PentadMenu {
        id: localFilesMenu
        objectName: root.objectName + "-local-files-menu"
        pointerDismiss: false
        popupType: Popup.Item
        x: 0
        y: -height - Metrics.space1
        width: Math.min(root.composer.width, 7 * Metrics.controlLarge)
        height: Math.min(implicitHeight, 6 * Metrics.controlMedium)
        entries: root.files.map(uri => ({
            file: uri, text: root.t("Remove {file}", { file: Files.fileName(uri) })
        })).concat(root.files.length > 1 ? [
            { separator: true }, { all: true, text: root.t("Remove all files") }
        ] : [])
        onActivated: entry => {
            if (entry.all) root.runner.clear(root.draftKey);
            else root.runner.removeDraftFile(root.threadId, entry.file);
            if (root.files.length) localFiles.forceActiveFocus(Qt.TabFocusReason);
            else root.focusComposer();
        }
    }
    PentadMenu {
        id: attachMenu
        objectName: root.objectName + "-menu"
        pointerDismiss: false
        popupType: Popup.Item
        width: Math.min(root.composer.width, 5 * Metrics.controlLarge)
        entries: root.available ? [
            { action: "files", text: root.t("Attach files"), enabled: !!root.runner.filePicker && !root.runner.filePicker.busy && !!root.outputId },
            { action: "link", text: root.t("Attach link") }
        ] : []
        onActivated: entry => {
            if (entry.action === "files")
                root.chooseFiles();
            else
                root.openLinkForm();
        }
    }
    PentadPopup {
        id: linkForm
        objectName: root.objectName + "-link-form"
        popupType: Popup.Item
        padding: Metrics.space2
        width: Math.min(root.composer.width, 7 * Metrics.controlLarge)
        property string errorText: ""
        onOpened: linkField.forceActiveFocus(Qt.TabFocusReason)
        onClosed: root.focusComposer()
        contentItem: ColumnLayout {
            spacing: Metrics.space2
            PentadTextField {
                id: linkField
                objectName: "composer-link-input"
                Layout.fillWidth: true
                placeholderText: "https://…"
                accessibleName: root.t("Public website link")
                // URL is checked on submit, never fetched, and never shared by the picker.
                onTextChanged: linkForm.errorText = ""
                onAccepted: root.addLink()
                error: linkForm.errorText !== ""
            }
            PentadText {
                Layout.fillWidth: true
                text: linkForm.errorText || root.t("The link is sent as text. No file is downloaded.")
                role: "caption"
                wrapMode: Text.Wrap
                color: linkForm.errorText ? Theme.tokens.error : Theme.tokens.textMuted
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: Metrics.space1
                PentadButton {
                    text: root.t("Cancel")
                    onClicked: linkForm.close()
                }
                PentadButton {
                    objectName: "composer-link-add"
                    text: root.t("Attach link")
                    variant: "primary"
                    requestedEnabled: !!linkField.text.trim()
                    onClicked: root.addLink()
                }
            }
        }
    }
}
