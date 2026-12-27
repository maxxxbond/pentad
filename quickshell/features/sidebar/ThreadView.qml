pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import qs.components
import qs.theme
import '../../logic/assistant-conversation.mjs' as Talk
import '../../logic/assistant-threads.mjs' as Threads
import '../../logic/assistant-response.mjs' as Response

// One assistant thread: the person's messages, the answers, and the cards the shell draws for what
// the assistant did or wants to do. A change card has its own Undo (a display change counts down
// and goes back unless kept), a confirm card waits for a click, a verdict card asks whether it
// helped. Text dropped in from the Stash or elsewhere marks the thread as holding outside text:
// from then on every change waits for a click.
Item {
    id: root
    required property var services
    property string threadId: ''
    property string outputId: ''
    readonly property var fileActions: assistant && assistant.toolRunner ? assistant.toolRunner : null
    readonly property var modelSettings: responsePanel.modelSettings
    readonly property var response: Response.cleanResponse(conversation ? conversation.response : null)
    readonly property var responseRoute: Response.resolveResponse(responsePanel.modelDocument, 'chat', response)
    readonly property var currentChoice: responsePanel.currentChoice
    readonly property bool thinkingAvailable: !!currentChoice && responseRoute.ok && responseRoute.provider.kind === 'ollama'
        && currentChoice.chips.includes('thinking')
    readonly property bool thinking: responseRoute.ok && responseRoute.roleOptions.think === true
    readonly property var responseSections: [{
        key: 'model', label: t('Model'), detail: currentChoice ? currentChoice.model : t('Choose a model')
    }].concat(thinkingAvailable ? [{
        key: 'thinking', label: t('Thinking effort'), detail: t(thinking ? 'On' : 'Off')
    }] : [], [{
        key: 'history', label: t('Conversation context'), detail: historyLabel(response.history || 'full')
    }, {
        key: 'manage', label: t('Manage providers'), detail: ''
    }])
    readonly property var responseChoices: ({
        thinking: [{ key: 'off', label: t('Off'), selected: !thinking },
            { key: 'on', label: t('On'), selected: thinking }],
        history: Response.responseHistoryModes.map(mode => ({ key: mode, label: historyLabel(mode),
            detail: t('Up to {count} messages', { count: Response.responseHistoryLimits[mode] }),
            selected: mode === (response.history || 'full') }))
    })
    function historyLabel(mode) {
        return t(mode === 'recent' ? 'Recent' : mode === 'standard' ? 'Balanced' : 'Full available history');
    }
    function openResponse(page) {
        attachmentRow.close();
        responsePanel.open(page);
    }
    onVisibleChanged: {
        if (visible) Qt.callLater(root.syncMessages);
        else if (responsePanel.opened) responsePanel.close();
    }
    function applyResponse(key, value) {
        if (busy) {
            responsePanel.notice = t('Wait for the current response to finish.');
            return;
        }
        const next = Object.assign({}, response);
        if (key === 'model') {
            if (next.model !== value) {
                delete next.think;
                delete next.thinkModel;
            }
            next.model = value;
        } else if (key === 'thinking' && thinkingAvailable) {
            next.thinkModel = currentChoice.value;
            next.think = value === 'on';
        } else if (key === 'history') next.history = value;
        else return;
        if (assistant && assistant.setResponse(threadId, next))
            responsePanel.notice = t('Saved for this thread.');
    }
    property real now: Date.now()
    readonly property var assistant: services.assistant || null
    readonly property var conversation: assistant && threadId ? assistant.conversations[threadId] || null : null
    readonly property var items: conversation ? conversation.items : []
    readonly property var messagesById: {
        const index = {};
        for (const item of items) index[item.id] = item;
        return index;
    }
    property string messagesThread: ''
    property bool jumpAfterSend: false
    property bool hasNewMessages: false
    property bool syncingMessages: false
    readonly property bool busy: !!(assistant && threadId && assistant.busy[threadId])
    readonly property bool undoPending: !!(assistant && assistant.journal && assistant.journal.undoPending)
    readonly property int undoable: items.filter(item => item.kind === 'change' && item.entries.length > 0 && (item.state === 'applied' || item.state === 'held')).length
    readonly property bool counting: items.some(item => item.kind === 'change' && item.state === 'held')
    // Words dropped in from outside; sent with the next message, which then taints the thread.
    property bool outsideDraft: false
    property string draftOwner: ''
    property bool loadingDraft: false
    readonly property alias field: replyField
    readonly property alias responseMenuOpen: responsePanel.opened
    signal back
    signal browseThreads
    signal removed
    signal branched(string id)

    readonly property var previousMessages: conversation && conversation.parentId && assistant
        ? Threads.branchContext(conversation, assistant.conversations[conversation.parentId]) : []
    function reviewParentMessages() {
        if (previousMessages.length === 0 || !conversation || busy) return;
        const lines = previousMessages.map(item => t(item.role === 'user' ? 'You: {text}' : 'Assistant: {text}', {text: item.content}));
        contextDialog.threadId = threadId;
        // Flatten the reviewed excerpt to plain text so the single-line composer accepts it.
        contextDialog.excerpt = lines.join(' | ' ).replace(/[\r\n]+/g, ' ');
        contextDialog.open();
    }

    function t(source, args) {
        if (services && typeof services.text === 'function')
            return services.text(source, args);
        return String(source).replace(/\{(\w+)\}/g, (match, key) => args && args[key] !== undefined ? String(args[key]) : match);
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    function send() {
        if (!assistant || busy || responsePanel.opened || attachmentRow.menuOpened)
            return;
        const links = attachmentRow.links.length > 0;
        const words = attachmentRow.outgoing(replyField.text);
        if (!words)
            return;
        if (links && !assistant.modelReady(response)) {
            attachmentRow.notice = t('Choose an available chat model to send the link.');
            return;
        }
        jumpAfterSend = true;
        if (assistant.send(threadId, words, outsideDraft || links)) {
            attachmentRow.sent();
            replyField.text = '';
            outsideDraft = false;
            Qt.callLater(root.syncMessages);
        } else jumpAfterSend = false;
    }
    function secondsLeft(until) {
        return Math.max(0, Math.ceil((until - root.now) / 1000));
    }
    onItemsChanged: if (visible) Qt.callLater(root.syncMessages)
    onThreadIdChanged: {
        if (responsePanel.opened) responsePanel.close();
        if (contextDialog.opened) contextDialog.close();
        restoreReplyDraft();
        Qt.callLater(root.syncMessages);
    }
    Component.onCompleted: {
        restoreReplyDraft();
        syncMessages();
    }
    onOutsideDraftChanged: rememberReplyDraft()
    function restoreReplyDraft() {
        if (!replyField) return;
        const saved = assistant?.replyDrafts?.[threadId];
        loadingDraft = true;
        draftOwner = threadId;
        replyField.text = saved?.text || '';
        outsideDraft = saved?.outside === true;
        loadingDraft = false;
    }
    function rememberReplyDraft() {
        if (loadingDraft || !draftOwner || draftOwner !== threadId || !assistant) return;
        const words = replyField.text;
        if (!words && outsideDraft) outsideDraft = false;
        assistant.rememberReply(draftOwner, words, outsideDraft);
    }

    // Keep delegates by message id, so new replies do not reset Qt's virtual list and scroll.
    ListModel { id: messageModel }
    function latestInView() {
        return messages.atYEnd || messages.contentY + 2 >=
            messages.originY + Math.max(0, messages.contentHeight - messages.height);
    }
    function showLatest() {
        messages.forceLayout();
        messages.positionViewAtEnd();
        hasNewMessages = false;
    }
    function syncMessages() {
        if (!visible) return;
        const changedThread = messagesThread !== threadId;
        const follow = changedThread || jumpAfterSend || latestInView() && !messages.moving;
        let anchorId = '', anchorOffset = 0;
        if (!follow && !messages.moving) {
            for (let d = 0; d <= Metrics.space3; ++d) {
                const index = messages.indexAt(1, messages.contentY + d);
                const anchor = index >= 0 ? messages.itemAtIndex(index) : null;
                if (!anchor) continue;
                anchorId = messageModel.get(index).itemId;
                anchorOffset = messages.contentY - anchor.y;
                break;
            }
        }
        syncingMessages = true;
        const keys = Array.from(new Set(items.map(item => item.id)));
        const wanted = new Set(keys);
        const prior = new Set();
        if (changedThread) messageModel.clear();
        for (let i = messageModel.count - 1; i >= 0; --i) {
            const id = messageModel.get(i).itemId;
            prior.add(id);
            if (!wanted.has(id)) messageModel.remove(i);
        }
        for (let at = 0; at < keys.length; ++at) {
            if (at < messageModel.count && messageModel.get(at).itemId === keys[at]) continue;
            let from = at + 1;
            while (from < messageModel.count && messageModel.get(from).itemId !== keys[at]) ++from;
            if (from < messageModel.count) messageModel.move(from, at, 1);
            else messageModel.insert(at, { itemId: keys[at] });
        }
        if (follow) {
            showLatest();
        } else {
            if (keys.some(id => !prior.has(id))) hasNewMessages = true;
            const at = anchorId ? keys.indexOf(anchorId) : -1;
            if (at >= 0) {
                messages.forceLayout();
                if (!messages.itemAtIndex(at)) messages.positionViewAtIndex(at, ListView.Beginning);
                const item = messages.itemAtIndex(at);
                if (item) messages.contentY = Math.max(messages.originY,
                    Math.min(item.y + anchorOffset, messages.originY + Math.max(0, messages.contentHeight - messages.height)));
            }
        }
        jumpAfterSend = false;
        messagesThread = threadId;
        syncingMessages = false;
    }

    Timer {
        interval: 500
        repeat: true
        running: root.visible && root.counting
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }

    component Glyph: PentadIcon {
        property string symbol: ''
        source: symbol ? root.icon(symbol) : ''
        pixelSize: Metrics.statusIcon
        color: Theme.tokens.textStrong
        Accessible.ignored: true
    }
    component RoundButton: PentadButton {
        property string symbol: ''
        width: Metrics.controlMedium
        controlHeight: Metrics.controlMedium
        restFill: 'transparent'
        iconSource: root.icon(symbol)
        iconSize: Metrics.statusIcon
        PentadToolTip {
            visible: parent.hovered || parent.visualFocus
            text: parent.accessibleName
        }
    }
    component SmallButton: PentadButton {
        controlHeight: Metrics.controlSmall
        restFill: Theme.tokens.surfaceOverlay
    }
    Item {
        id: topBar
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
        }
        height: Math.max(Metrics.controlMedium, threadTitle.implicitHeight)
        // The icon buttons sit on the rows' well line, 24 px in from each side; the title on the text line.
        RoundButton {
            id: backButton
            objectName: 'thread-back'
            x: Metrics.space5 - width / 2
            anchors.verticalCenter: parent.verticalCenter
            symbol: 'media/arrow-back'
            accessibleName: root.t('Back to Chat')
            onClicked: root.back()
        }
        PentadText {
            id: threadTitle
            anchors {
                left: parent.left
                leftMargin: Metrics.space6 + Metrics.space4
                right: actions.left
                rightMargin: Metrics.space2
                verticalCenter: parent.verticalCenter
            }
            text: root.conversation ? Threads.threadTitle(root.conversation) || root.t(root.conversation.parentId ? 'New branch' : 'New chat') : root.t('New chat')
            role: 'section'
            font.weight: Font.Medium
            textFormat: Text.PlainText
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        }
        Row {
            id: actions
            anchors {
                right: parent.right
                rightMargin: Metrics.space5 - Metrics.controlMedium / 2
                verticalCenter: parent.verticalCenter
            }
            spacing: Metrics.space1
            SmallButton {
                objectName: 'thread-undo-all'
                visible: root.undoable > 1
                enabled: !root.undoPending
                anchors.verticalCenter: parent.verticalCenter
                text: root.t('Undo all · {count}', {
                    count: root.undoable
                })
                accessibleName: root.t('Undo every change of this chat')
                onClicked: root.assistant.undoAll(root.threadId)
            }
            RoundButton {
                objectName: 'thread-branch-create'
                visible: !!root.conversation && typeof root.assistant?.canBranch === 'function'
                    && root.assistant.canBranch(root.threadId)
                symbol: 'tools/call-split'
                accessibleName: root.t('Branch this chat')
                onClicked: {
                    const child = root.assistant.branch(root.threadId);
                    if (child) root.branched(child);
                }
                Keys.onReturnPressed: event => { if (!event.isAutoRepeat) clicked(); }
                Keys.onEnterPressed: event => { if (!event.isAutoRepeat) clicked(); }
            }
            RoundButton {
                objectName: 'thread-remove'
                visible: !!root.conversation && root.assistant.canForget(root.threadId)
                symbol: 'tools/delete'
                accessibleName: root.t('Delete this chat')
                onClicked: {
                    if (root.assistant.removeThread(root.threadId)) root.removed();
                }
            }
        }
    }

    ListView {
        id: messages
        objectName: 'thread-messages'
        anchors {
            left: parent.left
            right: parent.right
            top: topBar.bottom
            topMargin: Metrics.space3
            bottom: attachmentRow.visible ? attachmentRow.top : responseButtons.visible ? responseButtons.top : replyField.top
            bottomMargin: Metrics.space3
        }
        clip: true
        spacing: Metrics.space3
        boundsBehavior: Flickable.StopAtBounds
        model: messageModel
        onContentYChanged: if (!root.syncingMessages && root.latestInView()) root.hasNewMessages = false
        header: Item {
            width: messages.width
            height: (taint.visible ? taint.height + Metrics.space3 : 0) + (review.visible ? review.height + Metrics.space3 : 0)
            visible: height > 0
            // Outside text is in this thread: every change waits for a click from now on.
            Rectangle {
                id: taint
                visible: !!root.conversation && root.conversation.tainted
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width, taintText.implicitWidth + 2 * Metrics.space3 + Metrics.panelIcon + Metrics.space1)
                height: Math.max(Metrics.controlSmall, taintText.height + Metrics.space2)
                radius: Math.min(height / 2, Metrics.radiusCard)
                color: Qt.alpha(Theme.tokens.warning, 0.12)
                Row {
                    anchors.centerIn: parent
                    spacing: Metrics.space1
                    Glyph {
                        anchors.verticalCenter: parent.verticalCenter
                        symbol: 'shield'
                        color: Theme.tokens.warning
                        pixelSize: Metrics.panelIcon
                    }
                    PentadText {
                        id: taintText
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.t('Outside text here · every change asks first')
                        width: Math.min(implicitWidth, messages.width - 2 * Metrics.space3 - Metrics.panelIcon - Metrics.space1)
                        role: 'caption'
                        color: Theme.tokens.warning
                        wrapMode: Text.Wrap
                    }
                }
            }
            SmallButton {
                id: review
                objectName: 'thread-review-parent-context'
                anchors.horizontalCenter: parent.horizontalCenter
                y: taint.visible ? taint.height + Metrics.space3 : 0
                visible: root.previousMessages.length > 0 && !root.busy
                    && !root.items.some(item => item.kind === 'user')
                width: Math.min(implicitWidth, parent.width)
                text: root.t('Review parent messages')
                onClicked: root.reviewParentMessages()
                Keys.onReturnPressed: root.reviewParentMessages()
                Keys.onEnterPressed: root.reviewParentMessages()
            }
        }
        footer: Item {
            width: messages.width
            height: root.busy ? Metrics.controlSmall + Metrics.space3 : 0
            visible: root.busy
            Row {
                anchors.bottom: parent.bottom
                x: Metrics.space1
                spacing: Metrics.space2
                PentadLoadingIndicator {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 18
                    height: 18
                    running: root.busy
                    Accessible.name: root.t('Thinking…')
                }
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.t('Thinking…')
                    role: 'caption'
                    color: Theme.tokens.textMuted
                }
                SmallButton {
                    objectName: 'thread-stop'
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.t('Stop')
                    onClicked: root.assistant.cancel(root.threadId)
                }
            }
        }
        ScrollBar.vertical: ScrollBar {
            id: messagesBar
            policy: ScrollBar.AsNeeded
            implicitWidth: 8
            contentItem: Rectangle {
                implicitWidth: 4
                implicitHeight: 36
                radius: Metrics.radiusPill
                color: messagesBar.pressed ? Theme.tokens.accent : messagesBar.hovered ? Theme.tokens.textFaint : Theme.tokens.layerHandle
                opacity: messagesBar.active ? 1 : 0
            }
        }
        delegate: Loader {
            id: slot
            required property string itemId
            readonly property var modelData: root.messagesById[itemId] || ({ kind: 'note', text: '' })
            width: messages.width
            sourceComponent: modelData.kind === 'user' ? userItem : modelData.kind === 'assistant' || modelData.kind === 'note' ? textItem : modelData.kind === 'change' ? changeItem : modelData.kind === 'confirm' ? confirmItem : verdictItem
            Component {
                id: userItem
                Item {
                    height: bubble.height
                    Accessible.role: Accessible.StaticText
                    Accessible.name: root.t('You: {text}', {
                        text: slot.modelData.text
                    })
                    Rectangle {
                        id: bubble
                        anchors.right: parent.right
                        width: Math.min(parent.width * 0.85, said.implicitWidth + 2 * Metrics.space3)
                        height: said.implicitHeight + 2 * Metrics.space2
                        radius: Metrics.radiusCard
                        color: Theme.tokens.surfaceOverlay
                        PentadText {
                            id: said
                            x: Metrics.space3
                            y: Metrics.space2
                            width: Math.min(implicitWidth, parent.parent.width * 0.85 - 2 * Metrics.space3)
                            text: slot.modelData.text
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                        }
                    }
                }
            }
            Component {
                id: textItem
                PentadText {
                    leftPadding: Metrics.space2
                    rightPadding: Metrics.space4
                    text: slot.modelData.text
                    role: slot.modelData.kind === 'note' ? 'caption' : 'body'
                    color: slot.modelData.kind === 'note' ? Theme.tokens.textMuted : Theme.tokens.text
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                }
            }
            Component {
                id: changeItem
                ActionCard {
                    id: changeCard
                    readonly property var item: slot.modelData
                    readonly property bool held: item.state === 'held'
                    symbol: item.state === 'undone' ? 'screenshot/undo' : held ? 'activity/timer' : item.state === 'failed' ? 'error' : 'screenshot/check'
                    wellFill: item.state === 'applied' ? Theme.tokens.accent : held ? Qt.alpha(Theme.tokens.warning, 0.18) : Theme.tokens.layerWell
                    ink: item.state === 'applied' ? Theme.tokens.onAccent : held ? Theme.tokens.warning : Theme.tokens.textMuted
                    title: root.t(item.label)
                    detail: item.state === 'undone' ? root.t('Undone') : item.state === 'failed' ? root.t('Not saved') : item.state === 'saving' ? root.t('Saving…') : Talk.shown(item.before, root.t) + ' → ' + Talk.shown(item.after, root.t) + (held ? ' · ' + root.t('back in {seconds} s', {
                        seconds: root.secondsLeft(item.until)
                    }) : '')
                    note: item.message || ''
                    dim: item.state === 'undone' || item.state === 'failed'
                    SmallButton {
                        objectName: 'thread-change-undo'
                        visible: changeCard.item.state === 'applied' || changeCard.held
                        enabled: changeCard.item.entries.length > 0 && !root.undoPending
                        text: root.t('Undo')
                        onClicked: root.assistant.undoCard(root.threadId, changeCard.item.id)
                    }
                    PentadButton {
                        objectName: 'thread-change-keep'
                        visible: changeCard.held
                        controlHeight: Metrics.controlSmall
                        variant: 'primary'
                        text: root.t('Keep')
                        onClicked: root.assistant.keepCard(root.threadId, changeCard.item.id)
                    }
                }
            }
            Component {
                id: confirmItem
                ActionCard {
                    id: confirmCard
                    readonly property var item: slot.modelData
                    readonly property bool waiting: item.state === 'waiting'
                    symbol: waiting ? 'shield' : item.state === 'done' ? 'screenshot/check' : 'close'
                    wellFill: waiting ? Qt.alpha(Theme.tokens.warning, 0.18) : Theme.tokens.layerWell
                    ink: waiting ? Theme.tokens.warning : Theme.tokens.textMuted
                    title: item.title
                    detail: waiting ? item.detail : item.state === 'running' ? root.t('Working…') : item.state === 'done' ? root.t('Done') : item.state === 'declined' ? root.t('Skipped') : item.state === 'expired' ? root.t('No longer possible: Pentad restarted since.') : root.t('Did not work')
                    note: item.message || ''
                    dim: !waiting
                    SmallButton {
                        objectName: 'thread-confirm-decline'
                        visible: confirmCard.waiting
                        text: root.t('Not now')
                        onClicked: root.assistant.decline(root.threadId, confirmCard.item.id)
                    }
                    PentadButton {
                        objectName: 'thread-confirm-accept'
                        visible: confirmCard.waiting
                        controlHeight: Metrics.controlSmall
                        variant: 'primary'
                        text: Talk.confirmVerb(confirmCard.item.action, root.t)
                        accessibleName: confirmCard.item.title
                        onClicked: root.assistant.confirm(root.threadId, confirmCard.item.id, root.outputId)
                    }
                }
            }
            Component {
                id: verdictItem
                ActionCard {
                    id: verdictCard
                    readonly property var item: slot.modelData
                    readonly property bool asking: item.state === 'pending'
                    symbol: 'activity/check-circle'
                    title: asking ? root.t('Did it help?') : item.state === 'helped' ? root.t('It helped') : item.state === 'worse' ? root.t('It made it worse: rolled back') : root.t('No change: rolled back')
                    detail: asking ? root.t('Saved to the log of this problem') : item.label || ''
                    dim: !asking
                    SmallButton {
                        visible: verdictCard.asking
                        text: root.t('Worse')
                        onClicked: root.assistant.verdict(root.threadId, verdictCard.item.id, 'worse')
                    }
                    SmallButton {
                        visible: verdictCard.asking
                        text: root.t('No change')
                        onClicked: root.assistant.verdict(root.threadId, verdictCard.item.id, 'no-change')
                    }
                    PentadButton {
                        visible: verdictCard.asking
                        controlHeight: Metrics.controlSmall
                        variant: 'primary'
                        text: root.t('Helped')
                        onClicked: root.assistant.verdict(root.threadId, verdictCard.item.id, 'helped')
                    }
                }
            }
        }
    }

    Dialog {
        id: contextDialog
        objectName: 'thread-context-preview'
        parent: root
        anchors.centerIn: parent
        width: Math.max(0, Math.min(root.width - 2 * Metrics.space2, 400))
        height: Math.max(0, Math.min(root.height - 2 * Metrics.space2, 360))
        modal: true
        focus: true
        padding: Metrics.space3
        property string threadId: ''
        property string excerpt: ''
        onClosed: { excerpt = ''; threadId = ''; }
        background: ContinuousSurface { fill: Theme.tokens.surfaceOverlay; extent: Metrics.radiusCard }
        contentItem: ColumnLayout {
            spacing: Metrics.space2
            PentadText {
                Layout.fillWidth: true
                text: root.t('Review parent messages')
                role: 'section'
                font.weight: Font.Medium
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            }
            PentadText {
                Layout.fillWidth: true
                text: root.t('Only these visible messages will be added to your editable reply. Nothing is sent now.')
                role: 'caption'
                color: Theme.tokens.textMuted
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            }
            ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                TextArea {
                    objectName: 'thread-context-excerpt'
                    readOnly: true
                    text: contextDialog.excerpt
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.Wrap
                    color: Theme.tokens.text
                    font.family: Theme.tokens.fontFamily
                    font.pixelSize: Metrics.textBody
                    selectByMouse: true
                    Accessible.name: root.t('Previous messages')
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                SmallButton { text: root.t('Cancel'); onClicked: contextDialog.close() }
                PentadButton {
                    objectName: 'thread-context-use'
                    variant: 'primary'
                    controlHeight: Metrics.controlSmall
                    text: root.t('Add to reply')
                    requestedEnabled: contextDialog.threadId === root.threadId && !root.busy && !!contextDialog.excerpt
                    onClicked: {
                        if (contextDialog.threadId !== root.threadId || root.busy) return;
                        const prior = contextDialog.excerpt;
                        contextDialog.close();
                        replyField.text = prior + (replyField.text ? ' | ' + replyField.text : ' | ');
                        root.outsideDraft = true;
                        replyField.forceActiveFocus(Qt.OtherFocusReason);
                        replyField.cursorPosition = replyField.text.length;
                    }
                }
            }
        }
    }

    SmallButton {
        objectName: 'thread-new-messages'
        anchors { right: messages.right; bottom: messages.bottom; rightMargin: Metrics.space2 }
        visible: root.hasNewMessages
        text: root.t('New messages')
        chevron: 'down'
        onClicked: {
            root.showLatest();
            messages.forceActiveFocus(Qt.TabFocusReason);
        }
    }

    AssistantComposerField {
        id: replyField
        objectName: 'thread-reply'
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        placeholderText: root.outsideDraft || attachmentRow.files.length > 0 ? root.t('Say what to do with it…') : root.t('Reply…')
        attachments: attachmentRow
        attachObjectName: 'thread-attach'
        leftPadding: attachInset || Metrics.space3
        accessibleName: root.t('Reply in this chat')
        rightPadding: actionInset + Metrics.space2
        actionMode: 'send'
        actionName: root.t('Send')
        actionObjectName: 'thread-send'
        actionEnabled: (text.trim().length > 0 || attachmentRow.links.length > 0)
            && !root.busy && !responsePanel.opened && !attachmentRow.menuOpened
        onPrimaryAction: root.send()
        onTextChanged: root.rememberReplyDraft()
        enabled: !!root.assistant
        Keys.onReturnPressed: function (event) {
            if (event.modifiers & Qt.ShiftModifier) {
                event.accepted = false;
                return;
            }
            root.send();
        }
        Keys.onEnterPressed: root.send()
        Keys.onEscapePressed: {
            if (attachmentRow.menuOpened) attachmentRow.close();
            else if (responsePanel.opened) responsePanel.back();
            else root.back();
        }
    }

    AssistantComposerRail {
        id: responseButtons
        anchors { left: parent.left; right: parent.right; bottom: replyField.top; bottomMargin: visible ? Metrics.space1 : 0 }
        visible: !!root.assistant
        services: root.services
        modelName: root.currentChoice ? root.currentChoice.model : ''
        modelObjectName: 'thread-model-picker'
        threadsObjectName: 'thread-show-chats'
        showModel: !!root.modelSettings
        showResponseSettings: !!root.modelSettings
        modelMenuOpen: responsePanel.page === 'model'
        onPickModel: root.openResponse('model')
        onShowSettings: root.openResponse('settings')
        onBrowseThreads: root.browseThreads()
    }
    AssistantAttachments {
        id: attachmentRow
        objectName: 'thread-attachments'
        anchors { left: parent.left; right: parent.right; bottom: responseButtons.top; bottomMargin: Metrics.space1 }
        services: root.services
        composer: replyField
        outputId: root.outputId
        threadId: root.threadId
        allowed: root.visible && !!root.conversation
        editable: root.enabled && !root.busy
        onOpening: responsePanel.close()
    }
    ThreadResponsePanel {
        id: responsePanel
        z: 10
        anchors { left: parent.left; right: parent.right; bottom: attachmentRow.visible ? attachmentRow.top : responseButtons.visible ? responseButtons.top : replyField.top; bottomMargin: Metrics.space2 }
        height: Math.max(0, Math.min(implicitHeight, (attachmentRow.visible ? attachmentRow.y : responseButtons.visible ? responseButtons.y : replyField.y) - topBar.height - Metrics.space2))
        services: root.services
        sections: root.responseSections
        choices: root.responseChoices
        selectedModel: root.response.model || ""
        onApplied: (key, value) => root.applyResponse(key, value)
        onDismissed: {
            if (root.visible) replyField.forceActiveFocus(Qt.TabFocusReason);
        }
        onManageRequested: if (root.services.settings) root.services.settings.openPage('models')
    }

    // Text, links or files dropped on the thread go into the reply as outside text.
    DropArea {
        anchors.fill: parent
        keys: ['text/plain', 'text/uri-list']
        onDropped: function (drop) {
            const uris = drop.hasUrls ? drop.urls.map(url => String(url)) : [];
            if (uris.length && root.fileActions && root.fileActions.attach(root.threadId, uris)) {
                drop.accept(Qt.CopyAction);
                replyField.forceActiveFocus();
                return;
            }
            // Never send a dropped local pathname as a chat message.
            if (uris.some(uri => uri.startsWith('file:'))) return;
            const words = uris.length ? uris.join('\n') : drop.hasText ? drop.text : '';
            if (!words)
                return;
            replyField.text = (replyField.text ? replyField.text + '\n' : '') + words.slice(0, 4000);
            root.outsideDraft = true;
            replyField.forceActiveFocus();
            drop.acceptProposedAction();
        }
    }
}
