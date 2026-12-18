pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/assistant-conversation.mjs' as Talk
import '../../logic/assistant-threads.mjs' as Threads
import '../../logic/assistant-response.mjs' as Response
import '../../logic/models-settings.mjs' as ModelRules

// One assistant thread: the person's messages, the answers, and the cards the shell draws for what
// the assistant did or wants to do. A change card has its own Undo (a display change counts down
// and goes back unless kept), a confirm card waits for a click, a verdict card asks whether it
// helped. Text dropped in from the Stash or elsewhere marks the thread as holding outside text:
// from then on every change waits for a click.
Item {
    id: root
    required property var services
    property string threadId: ''
    readonly property var modelSettings: services.modelSettings || null
    readonly property var modelDocument: modelSettings && modelSettings.document ? modelSettings.document : null
    readonly property var modelLists: modelSettings && modelSettings.lists ? modelSettings.lists : ({})
    readonly property var response: Response.cleanResponse(conversation ? conversation.response : null)
    readonly property var defaultChoice: ModelRules.currentChoice(modelDocument, 'chat', modelLists)
    readonly property var responseRoute: Response.resolveResponse(modelDocument, 'chat', response)
    readonly property var currentChoice: response.model
        ? ModelRules.currentChoice({ providers: modelDocument ? modelDocument.providers : [], roles: { chat: response.model } }, 'chat', modelLists)
        : defaultChoice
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
        model: modelRows(),
        thinking: [{ key: 'off', label: t('Off'), selected: !thinking },
            { key: 'on', label: t('On'), selected: thinking }],
        history: Response.responseHistoryModes.map(mode => ({ key: mode, label: historyLabel(mode),
            detail: t('Up to {count} messages', { count: Response.responseHistoryLimits[mode] }),
            selected: mode === (response.history || 'full') }))
    })
    property var leasedModels: null
    property string visibilitySaveThread: ''
    Connections {
        target: root.modelSettings
        ignoreUnknownSignals: true
        function onFinished(action, result) {
            if (action !== 'chat-model-visibility' || root.visibilitySaveThread !== root.threadId
                || responsePanel.page !== 'model' || !responsePanel.editingModels)
                return;
            responsePanel.notice = result.ok ? '' : root.t('Could not save model visibility. Try again.');
        }
    }

    function historyLabel(mode) {
        return t(mode === 'recent' ? 'Recent' : mode === 'standard' ? 'Balanced' : 'Full available history');
    }
    function modelRows() {
        const editing = responsePanel.editingModels;
        const rows = ModelRules.chatPickerChoices(modelDocument, modelLists, currentChoice, defaultChoice, editing)
            .map(item => ({ key: item.value, label: item.model, detail: item.providerName + ' · ' + t(item.cloud ? 'Cloud' : 'Local'),
                selected: response.model === item.value, locked: item.locked, hidden: item.hidden }));
        const localOnly = modelDocument && modelDocument.privacy && modelDocument.privacy.localOnly === true;
        if (!editing && defaultChoice && !defaultChoice.missing && (!localOnly || !defaultChoice.cloud))
            rows.unshift({ key: '', label: t('Default model'), detail: defaultChoice.model, selected: !response.model });
        return rows;
    }
    function openResponse(page) {
        if (responsePanel.page === '' && modelSettings) {
            leasedModels = modelSettings;
            leasedModels.acquire();
        }
        responsePanel.open(page);
    }
    function releaseModels() {
        if (!leasedModels) return;
        const lease = leasedModels;
        leasedModels = null;
        lease.release();
    }
    Component.onDestruction: releaseModels()
    onVisibleChanged: if (!visible && responsePanel.opened) responsePanel.close()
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
    readonly property bool busy: !!(assistant && threadId && assistant.busy[threadId])
    readonly property int undoable: items.filter(item => item.kind === 'change' && (item.state === 'applied' || item.state === 'held')).length
    readonly property bool counting: items.some(item => item.kind === 'change' && item.state === 'held')
    // Words dropped in from outside; sent with the next message, which then taints the thread.
    property bool outsideDraft: false
    readonly property alias field: composer
    signal back
    signal removed

    function t(source, args) {
        if (services && typeof services.text === 'function')
            return services.text(source, args);
        return String(source).replace(/\{(\w+)\}/g, (match, key) => args && args[key] !== undefined ? String(args[key]) : match);
    }
    function icon(symbol) {
        return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg');
    }
    function send() {
        const words = composer.text.trim();
        if (!words || !assistant || busy || responsePanel.opened)
            return;
        if (assistant.send(threadId, words, outsideDraft)) {
            composer.text = '';
            outsideDraft = false;
        }
    }
    function secondsLeft(until) {
        return Math.max(0, Math.ceil((until - root.now) / 1000));
    }
    onItemsChanged: Qt.callLater(function () {
        messages.positionViewAtEnd();
    })
    onThreadIdChanged: {
        if (responsePanel.opened) responsePanel.close();
        composer.text = '';
        outsideDraft = false;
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
            visible: parent.hovered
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
            accessibleName: root.t('Back to Activity')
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
            text: root.conversation ? Threads.threadTitle(root.conversation) : root.t('New chat')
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
                anchors.verticalCenter: parent.verticalCenter
                text: root.t('Undo all · {count}', {
                    count: root.undoable
                })
                accessibleName: root.t('Undo every change of this chat')
                onClicked: root.assistant.undoAll(root.threadId)
            }
            RoundButton {
                objectName: 'thread-remove'
                visible: !!root.conversation
                symbol: 'tools/delete'
                accessibleName: root.t('Delete this chat')
                onClicked: {
                    root.assistant.forget(root.threadId);
                    root.removed();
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
            bottom: composer.top
            bottomMargin: Metrics.space3
        }
        clip: true
        spacing: Metrics.space3
        boundsBehavior: Flickable.StopAtBounds
        model: root.items
        header: Item {
            width: messages.width
            height: root.conversation && root.conversation.tainted ? taint.height + Metrics.space3 : 0
            visible: height > 0
            // Outside text is in this thread: every change waits for a click from now on.
            Rectangle {
                id: taint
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
        }
        footer: Item {
            width: messages.width
            height: root.busy ? Metrics.controlSmall + Metrics.space3 : 0
            visible: root.busy
            Row {
                anchors.bottom: parent.bottom
                x: Metrics.space1
                spacing: Metrics.space2
                BusyIndicator {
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
            required property var modelData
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
                    detail: waiting ? item.detail : item.state === 'done' ? root.t('Done') : item.state === 'declined' ? root.t('Skipped') : item.state === 'expired' ? root.t('No longer possible: Pentad restarted since.') : root.t('Did not work')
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
                        onClicked: root.assistant.confirm(root.threadId, confirmCard.item.id)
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

    PentadTextField {
        id: composer
        objectName: 'thread-reply'
        anchors {
            left: parent.left
            right: parent.right
            bottom: responseButtons.top
        }
        placeholderText: root.outsideDraft ? root.t('Say what to do with it…') : root.t('Reply…')
        accessibleName: root.t('Reply in this chat')
        rightPadding: Metrics.space6 + Metrics.space4
        enabled: !!root.assistant
        // The same field as the panel's search: it rests in the tiles' wash and lifts while typing.
        background: ContinuousSurface {
            fill: composer.activeFocus ? Theme.tokens.surfaceOverlay : Theme.tokens.layerWash
            extent: Metrics.radiusSmall
            Behavior on fill {
                enabled: !Theme.tokens.reducedMotion
                ColorAnimation {
                    duration: Motion.short
                }
            }
        }
        Keys.onReturnPressed: function (event) {
            if (event.modifiers & Qt.ShiftModifier) {
                event.accepted = false;
                return;
            }
            root.send();
        }
        Keys.onEnterPressed: root.send()
        Keys.onEscapePressed: {
            if (responsePanel.opened) responsePanel.back();
            else root.back();
        }
        PentadButton {
            id: sendButton
            objectName: 'thread-send'
            // Equal room right and above, so the circle sits concentric in the field's end.
            anchors {
                right: parent.right
                rightMargin: (composer.height - height) / 2
                verticalCenter: parent.verticalCenter
            }
            width: Metrics.controlSmall
            controlHeight: Metrics.controlSmall
            variant: 'primary'
            iconSource: root.icon('notifications/send')
            iconSize: Metrics.panelIcon
            accessibleName: root.t('Send')
            requestedEnabled: composer.text.trim().length > 0 && !root.busy && !responsePanel.opened
            onClicked: root.send()
        }
    }

    Row {
        id: responseButtons
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: visible ? Metrics.controlSmall : 0
        visible: !!root.modelSettings && !!root.assistant
        spacing: Metrics.space1
        PentadButton {
            objectName: 'thread-model-picker'
            width: Math.min(implicitWidth, responseButtons.width * 0.6)
            controlHeight: Metrics.controlSmall
            variant: 'quiet'
            text: root.currentChoice ? root.currentChoice.model : root.t('Choose a model')
            accessibleName: root.currentChoice ? root.t('Model: {model}. Choose another', { model: root.currentChoice.model }) : text
            onClicked: root.openResponse('model')
            Keys.onReturnPressed: function(event) { if (!event.isAutoRepeat) root.openResponse('model'); }
            Keys.onEnterPressed: function(event) { if (!event.isAutoRepeat) root.openResponse('model'); }
        }
        PentadButton {
            objectName: 'thread-response-settings'
            width: Math.min(implicitWidth, Math.max(Metrics.controlSmall, responseButtons.width * 0.4 - Metrics.space1))
            controlHeight: Metrics.controlSmall
            variant: 'quiet'
            text: root.thinkingAvailable ? root.t(root.thinking ? 'Thinking on' : 'Thinking off') : root.t('Response settings')
            accessibleName: root.t('Response settings')
            onClicked: root.openResponse('settings')
            Keys.onReturnPressed: function(event) { if (!event.isAutoRepeat) root.openResponse('settings'); }
            Keys.onEnterPressed: function(event) { if (!event.isAutoRepeat) root.openResponse('settings'); }
        }
    }
    ThreadResponsePanel {
        id: responsePanel
        z: 10
        anchors { left: parent.left; right: parent.right; bottom: composer.top; bottomMargin: Metrics.space2 }
        height: Math.max(0, Math.min(implicitHeight, composer.y - topBar.height - Metrics.space2))
        services: root.services
        sections: root.responseSections
        choices: root.responseChoices
        emptyModelsText: Object.keys(root.modelLists).some(id => root.modelLists[id].state === "loading")
            ? root.t("Asking the providers…") : root.t("No models available.")
        modelVisibilityBusy: !!root.modelSettings && !!root.modelSettings.busy
        canEditModels: !!root.modelSettings && typeof root.modelSettings.setChatModelHidden === 'function'
        onModelVisibilityRequested: (value, hidden) => {
            if (!canEditModels || modelVisibilityBusy)
                return;
            root.visibilitySaveThread = root.threadId;
            root.modelSettings.setChatModelHidden(value, hidden);
        }
        onApplied: (key, value) => root.applyResponse(key, value)
        onDismissed: {
            root.releaseModels();
            if (root.visible) composer.forceActiveFocus(Qt.TabFocusReason);
        }
        onManageRequested: if (root.services.settings) root.services.settings.openPage('models')
    }

    // Text, links or files dropped on the thread go into the reply as outside text.
    DropArea {
        anchors.fill: parent
        keys: ['text/plain', 'text/uri-list']
        onDropped: function (drop) {
            const words = drop.hasUrls ? drop.urls.map(url => decodeURIComponent(String(url).replace(/^file:\/\//, ''))).join('\n') : drop.hasText ? drop.text : '';
            if (!words)
                return;
            composer.text = (composer.text ? composer.text + '\n' : '') + words.slice(0, 4000);
            root.outsideDraft = true;
            composer.forceActiveFocus();
            drop.acceptProposedAction();
        }
    }
}
