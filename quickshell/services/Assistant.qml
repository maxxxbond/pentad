import QtQuick
import Quickshell
import "../logic/assistant-tools.mjs" as Tools
import "../logic/assistant-conversation.mjs" as Talk
import "../logic/assistant-cases.mjs" as Cases
import "../logic/assistant-threads.mjs" as Threads
import "../logic/chat.mjs" as ChatLogic
import "../logic/assistant-response.mjs" as Response

// The assistant broker. The model only answers with actions from the registry in
// logic/assistant-tools.mjs; this service decides what each may do: reads run at once, settings
// changes go through the config store (and so into the change journal, undoable), and anything
// that waits for a click becomes a card built from the action itself. Process names and other
// outside text taint the conversation, after which every change waits for a click. Nothing here
// runs a shell, reads files or reaches the network; the model call goes through
// services.capabilities like every other model call.
QtObject {
    id: root
    required property bool preview
    required property bool safeMode
    property var capabilities: null
    property var config: null
    property var journal: null
    property var settingsController: null
    property var toolRunner: null
    property var localize: null
    property var settingsCatalog: null
    readonly property var settingsSearchCache: Tools.createSettingsSearchCache()
    readonly property string instanceId: 'pentad.assistant'
    readonly property var manifest: ({
            id: 'pentad.assistant',
            capabilities: ['llm.chat']
        })
    readonly property var settingsList: Tools.assistantSettings()
    readonly property string helperPath: decodeURIComponent(Qt.resolvedUrl('../helpers/pentad_processes.py').toString().replace(/^file:\/\//, ''))
    // interface.assistantChat: off, there is no chat anywhere and the left panel is only tools.
    readonly property bool wanted: !config || !config.documents || !config.documents.interface || config.documents.interface.assistantChat !== false
    readonly property bool active: !preview && !safeMode && !!capabilities && !!config && wanted
    onActiveChanged: if (!active && settingsSearchCache) settingsSearchCache.clear()
    // id -> conversation (logic/assistant-conversation.mjs)
    property var conversations: ({})
    // Reply text is draft data, like attached files, not part of the persisted conversation.
    property var replyDrafts: ({})
    property var recentDeletion: null
    // conversation id -> model request id while it waits for the model
    property var busy: ({})
    // model request id -> { id, round, text }
    property var streams: ({})
    // config request id -> handler(result)
    property var saves: ({})
    // journal undo token -> handler(result)
    property var undos: ({})
    // conversation id -> { pid: process } from its last processes.top
    property var listed: ({})
    property int serial: 0
    // Threads are read from the `threads` state document once it is ready, and written back a moment
    // after they change.
    property bool loaded: false
    property var dirty: ({})
    readonly property bool storeReady: !!config && !!config.documentStates && !!config.documentStates.threads && config.documentStates.threads.kind === 'ready'
    // Rows for the Activity feed and the thread list (logic/assistant-threads.mjs), newest first.
    readonly property var threads: Threads.threadRows(conversations, busy, root.text)
    signal conversationChanged(string conversationId)

    function text(source, args) {
        return typeof localize === 'function' ? localize(source, args) : String(source).replace(/\{(\w+)\}/g, (_, key) => args && key in args ? args[key] : '');
    }
    function now() {
        return Date.now();
    }
    // { available, reason, disclosure }: whether a model is set up for the assistant.
    function availability(response) {
        if (!capabilities)
            return {
                available: false,
                reason: 'service-missing'
            };
        return capabilities.available('llm.chat', instanceId, {
            role: 'chat', assistantResponse: Response.cleanResponse(response)
        });
    }

    // Whether a question can go to a model now. Reads the models document so a binding follows it.
    function modelReady(response) {
        const models = config && config.documents ? config.documents.models : null;
        return active && !!models && availability(response).available === true;
    }

    function load() {
        if (loaded || !storeReady)
            return;
        const stored = Threads.parseThreads(config.documents.threads).threads;
        const all = Object.assign({}, conversations);
        for (const thread of stored)
            if (!Object.prototype.hasOwnProperty.call(all, thread.id))
                all[thread.id] = thread;
        conversations = all;
        loaded = true;
    }
    onStoreReadyChanged: load()
    function markDirty(id) {
        const next = Object.assign({}, dirty);
        next[id] = true;
        dirty = next;
        if (active)
            saveTimer.restart();
    }
    property Timer saveTimer: Timer {
        interval: 800
        onTriggered: root.flush()
    }
    function flush() {
        if (!active || !loaded || !storeReady) {
            if (active)
                saveTimer.restart();
            return;
        }
        let store = config.documents.threads;
        for (const id of Object.keys(dirty))
            store = Object.prototype.hasOwnProperty.call(conversations, id) ? Threads.storeThread(store, conversations[id], conversations[id].updated) : Threads.removeThread(store, id);
        dirty = ({});
        config.save('threads', store);
    }

    function start(response) {
        const id = 'a' + now().toString(36) + '-' + (++serial).toString(36);
        put(Object.assign(Talk.newConversation(id, now()), { response: Response.cleanResponse(response) }));
        return id;
    }
    function canBranch(id) {
        return active && loaded && storeReady && Threads.canBranch(conversation(id), !!busy[id])
            && !(journal && journal.undoPending);
    }
    function branch(id) {
        if (!canBranch(id)) return '';
        const parent = conversation(id);
        const route = Response.resolveResponse(config.documents.models, 'chat', parent.response);
        const response = Object.assign({}, Response.cleanResponse(parent.response));
        if (route.ok) response.model = route.provider.id + '/' + route.model;
        // A fork must not switch an explicitly chosen but now missing provider to the default.
        const childId = 'a' + now().toString(36) + '-' + (++serial).toString(36);
        const child = Threads.branchConversation(parent, childId, now(), response);
        if (!child || conversation(childId)) return '';
        put(child);
        return childId;
    }
    function setResponse(id, response) {
        const current = conversation(id);
        if (!current || busy[id]) return false;
        put(Object.assign({}, current, { response: Response.cleanResponse(response) }));
        return true;
    }
    function conversation(id) {
        return Object.prototype.hasOwnProperty.call(conversations, id) ? conversations[id] : null;
    }
    function put(next) {
        const all = Object.assign({}, conversations);
        all[next.id] = Object.assign({}, next, {
            updated: now()
        });
        conversations = all;
        markDirty(next.id);
        conversationChanged(next.id);
    }
    function rememberReply(id, words, outside) {
        if (!id || !conversation(id)) return;
        const previous = replyDrafts[id];
        if (words && previous?.text === words && previous.outside === outside) return;
        if (!words && !previous) return;
        const next = Object.assign({}, replyDrafts);
        if (words) next[id] = { text: words, outside: outside === true };
        else delete next[id];
        replyDrafts = next;
    }

    function canForget(id) {
        const current = conversation(id);
        return !!current && !busy[id] && !current.items.some(item =>
            item.kind === 'change' && (item.state === 'saving' || item.state === 'held')
            || item.kind === 'confirm' && item.state === 'running');
    }
    // Internal cleanup on a failed new chat and explicit removal share the same guard.
    // A thread's changes stay in place and in the change journal.
    function forget(id) {
        if (!canForget(id)) return false;
        rememberReply(id, '', false);
        if (toolRunner) toolRunner.discardDraft(id);
        const all = Object.assign({}, conversations);
        delete all[id];
        conversations = all;
        markDirty(id);
        return true;
    }
    function removeThread(id) {
        if (!canForget(id)) return false;
        const current = conversation(id);
        const draft = replyDrafts[id];
        const attached = toolRunner ? toolRunner.snapshotDraft(id) : null;
        if (!forget(id)) return false;
        recentDeletion = { id: id, title: Threads.threadTitle(current), thread: current, draft: draft, attached: attached };
        deleteUndoTimer.restart();
        return true;
    }
    function restoreThread(id) {
        const undo = recentDeletion;
        if (!undo || undo.id !== id || conversation(id)) return false;
        deleteUndoTimer.stop();
        recentDeletion = null;
        conversations = Object.assign({}, conversations, { [id]: undo.thread });
        if (undo.draft) rememberReply(id, undo.draft.text, undo.draft.outside);
        if (toolRunner && undo.attached) toolRunner.restoreDraft(id, undo.attached);
        markDirty(id);
        conversationChanged(id);
        return true;
    }
    property Timer deleteUndoTimer: Timer {
        interval: 12000
        onTriggered: root.recentDeletion = null
    }
    function setBusy(id, requestId) {
        const next = Object.assign({}, busy);
        if (requestId)
            next[id] = requestId;
        else
            delete next[id];
        busy = next;
    }

    // The person's message. `outside` is true for text that came from a file, a notification or
    // the Stash: the conversation is tainted from then on.
    function send(id, message, outside) {
        const current = conversation(id);
        const words = String(message || '').trim();
        if (!current || !words || busy[id])
            return false;
        put(Talk.addUser(current, words, outside === true));
        if (!active) {
            put(Talk.addNote(conversation(id), text(preview ? 'Chat does not run in preview.' : 'Chat is off in safe mode.')));
            return true;
        }
        const ready = availability(current.response);
        if (!ready.available) {
            put(Talk.addNote(conversation(id), ChatLogic.chatFailureMessage(ready, root.text)));
            return true;
        }
        ask(id, 0);
        return true;
    }
    function ask(id, round) {
        const current = conversation(id);
        if (!current)
            return;
        const requestId = capabilities.call('llm.chat', {
            messages: Talk.modelMessages(current, { localFileCount: toolRunner && toolRunner.attachments[id] ? toolRunner.attachments[id].length : 0 })
        }, {
            instanceId: instanceId,
            role: 'chat', assistantResponse: Response.cleanResponse(current.response)
        });
        const next = Object.assign({}, streams);
        next[requestId] = {
            id: id,
            round: round,
            text: ''
        };
        streams = next;
        setBusy(id, requestId);
    }
    function cancel(id) {
        const requestId = busy[id];
        if (!requestId)
            return;
        const next = Object.assign({}, streams);
        delete next[requestId];
        streams = next;
        setBusy(id, '');
        if (capabilities)
            capabilities.cancel(requestId);
    }

    property Connections modelEvents: Connections {
        target: root.capabilities
        ignoreUnknownSignals: true
        function onPartial(requestId, chunk) {
            const entry = root.streams[requestId];
            if (entry && chunk && typeof chunk.text === 'string')
                entry.text += chunk.text;
        }
        function onCommandFinished(requestId, result) {
            const entry = root.streams[requestId];
            if (!entry)
                return;
            const next = Object.assign({}, root.streams);
            delete next[requestId];
            root.streams = next;
            root.setBusy(entry.id, '');
            const current = root.conversation(entry.id);
            if (!current)
                return;
            if (!result || result.ok !== true) {
                root.put(Talk.addNote(current, ChatLogic.chatFailureMessage(result, root.text)));
                return;
            }
            const answer = result.value && typeof result.value.text === 'string' && result.value.text ? result.value.text : entry.text;
            root.handleReply(entry.id, answer, entry.round);
        }
    }

    function handleReply(id, answer, round) {
        const reply = Tools.parseReply(answer);
        if (reply.invalidEnvelope) {
            put(Talk.addNote(conversation(id), text('The model sent an unreadable action. Nothing ran. Try again.')));
            return;
        }
        let current = Talk.addAssistant(conversation(id), reply.canonical || answer, reply.say);
        put(current);
        const results = reply.rejected.map(entry => ({
                    action: entry.name,
                    ok: false,
                    error: entry.message
                }));
        let needsAnswer = results.length > 0;
        let tainting = false;
        const waits = [];
        for (const action of reply.actions) {
            const outcome = run(id, action);
            if (outcome.wait)
                waits.push(outcome.wait);
            else
                results.push(Object.assign({
                    action: action.name
                }, outcome.result));
            if (Tools.actions[action.name].tier === 'read')
                needsAnswer = true;
            if (Tools.actions[action.name].tainting)
                tainting = true;
        }
        Promise.all(waits).then(function (asyncResults) {
            const all = results.concat(asyncResults);
            const latest = root.conversation(id);
            if (!latest || !all.length)
                return;
            root.put(Talk.addResults(latest, Tools.resultsMessage(all), tainting));
            if (needsAnswer && round + 1 < Tools.MAX_ROUNDS)
                root.ask(id, round + 1);
        });
    }

    // Runs one action: { result } at once, or { wait: Promise<result> }.
    function run(id, action) {
        const args = action.args;
        if (action.name === 'tools.find')
            return { result: { ok: !!toolRunner && toolRunner.available, tools: toolRunner ? toolRunner.find(args.query, args.id) : [] } };
        if (action.name === 'tools.open' || action.name === 'tools.run') {
            if (!toolRunner || !toolRunner.available) return { result: { ok: false, error: 'Tools unavailable' } };
            const current = conversation(id);
            if (!current) return { result: { ok: false } };
            const entry = toolRunner.entry(args.id);
            const plan = action.name === 'tools.run' ? toolRunner.plan(args) : null;
            if (!entry || (action.name === 'tools.run' && !plan)) return { result: { ok: false, error: 'This action is not available from chat' } };
            if (!current.items.some(item => item.kind === 'confirm' && item.state === 'waiting'
                && item.action && item.action.name === action.name && JSON.stringify(item.action.args) === JSON.stringify(args)))
                addConfirm(id, action, { tool: entry.manifest.name, label: plan ? plan.action.label : '', format: plan ? plan.options.format : '' });
            return { result: { ok: true, waitingForClick: true } };
        }
        if (action.name === 'settings.search')
            return {
                result: {
                    ok: true,
                    settings: settingsSearchCache.search(settingsList, args.query, config.documents, 8, settingsCatalog)
                }
            };
        if (action.name === 'settings.open') {
            const setting = settingsList.find(entry => entry.key === args.key);
            if (!setting || !settingsController)
                return {
                    result: {
                        ok: false,
                        error: 'unknown setting'
                    }
                };
            settingsController.openPage(setting.page);
            return {
                result: {
                    ok: true,
                    opened: setting.page
                }
            };
        }
        if (action.name === 'settings.set')
            return {
                result: proposeChange(id, args.key, args.value)
            };
        if (action.name === 'system.status')
            return {
                wait: helper({
                    op: 'status'
                })
            };
        if (action.name === 'processes.top')
            return {
                wait: helper({
                    op: 'top',
                    limit: 8
                }).then(function (result) {
                    if (result.ok === true && Array.isArray(result.processes)) {
                        const byPid = {};
                        for (const row of result.processes)
                            byPid[row.pid] = row;
                        const next = Object.assign({}, root.listed);
                        next[id] = byPid;
                        root.listed = next;
                    }
                    return Object.assign({
                        action: 'processes.top'
                    }, result);
                })
            };
        if (action.name === 'process.stop') {
            const known = listed[id] ? listed[id][args.pid] : null;
            if (!known || known.name !== args.name)
                return {
                    result: {
                        ok: false,
                        error: 'run processes.top first and use a pid it listed'
                    }
                };
            if (known.protected)
                return {
                    result: {
                        ok: false,
                        error: 'the desktop needs this process'
                    }
                };
            addConfirm(id, action, {});
            return {
                result: {
                    ok: true,
                    waitingForClick: true
                }
            };
        }
        if (action.name === 'session.reboot') {
            addConfirm(id, action, {});
            return {
                result: {
                    ok: true,
                    waitingForClick: true
                }
            };
        }
        if (action.name === 'case.open')
            return {
                result: openCase(id, args.symptom)
            };
        return {
            result: {
                ok: false,
                error: 'no such action'
            }
        };
    }

    function proposeChange(id, key, value) {
        const check = Tools.checkSettingChange(settingsList, config.documents, key, value);
        if (!check.ok)
            return {
                ok: false,
                error: check.message
            };
        if (!check.changed)
            return {
                ok: true,
                unchanged: true
            };
        const current = conversation(id);
        const tier = Tools.effectiveTier(check.tier, {
            tainted: current.tainted,
            changes: current.changes,
            now: now()
        });
        if (tier === 'confirm') {
            addConfirm(id, {
                name: 'settings.set',
                args: {
                    key: key,
                    value: value
                }
            }, {
                label: check.setting.label,
                before: check.before
            });
            return {
                ok: true,
                waitingForClick: true
            };
        }
        apply(id, check);
        return {
            ok: true,
            applied: true
        };
    }

    function apply(id, check) {
        let current = conversation(id);
        const card = {
            kind: 'change',
            key: check.setting.key,
            label: check.setting.label,
            document: check.name,
            field: String(check.setting.path).split('.')[0],
            before: check.before,
            after: check.after,
            state: 'saving',
            hold: check.hold || 0,
            entries: []
        };
        current = Talk.addCard(current, card);
        const cardId = current.items[current.items.length - 1].id;
        put(Talk.noteChange(current, now()));
        const requestId = config.save(check.name, check.document, undefined, {
            source: 'assistant',
            conversation: id,
            card: cardId,
            label: check.setting.label
        });
        expectSave(requestId, function (result) {
            const latest = root.conversation(id);
            if (!latest)
                return;
            const ok = result && result.ok === true;
            root.put(Talk.updateCard(latest, cardId, {
                state: ok ? 'applied' : 'failed'
            }));
        });
    }

    function addConfirm(id, action, context) {
        const words = Talk.confirmText(action, context, root.text);
        put(Talk.addCard(conversation(id), {
            kind: 'confirm',
            action: action,
            title: words.title,
            detail: words.detail,
            state: 'waiting'
        }));
    }

    // The person clicked the card's button. The action is checked again: values may have moved.
    function confirm(id, cardId, outputId) {
        const current = conversation(id);
        const card = current ? Talk.findCard(current, cardId) : null;
        if (!card || card.kind !== 'confirm' || card.state !== 'waiting' || !active)
            return false;
        const action = card.action;
        put(Talk.updateCard(current, cardId, {
            state: 'running'
        }));
        const finish = function (result) {
            const latest = root.conversation(id);
            if (!latest)
                return;
            const ok = result && result.ok === true;
            let next = Talk.updateCard(latest, cardId, {
                state: ok ? 'done' : 'failed',
                message: ok ? String(result.message || '') : root.failureText(result)
            });
            next = Talk.addResults(next, Tools.resultsMessage([Object.assign({
                    action: action.name,
                    clicked: true
                }, action.name === 'tools.run' ? { ok: ok } : result || {
                    ok: false
                })]), false);
            root.put(next);
        };
        if (action.name === 'tools.open') {
            finish(toolRunner && toolRunner.open(action.args.id) ? { ok: true } : { ok: false, error: root.text('Tool unavailable') });
            return true;
        }
        if (action.name === 'tools.run') {
            const stillWaiting = function() {
                const live = root.conversation(id);
                const currentCard = live ? Talk.findCard(live, cardId) : null;
                return root.active && currentCard && currentCard.state === 'running';
            };
            const onFileJob = function(result) {
                if (!stillWaiting()) return;
                if (result && result.cancelled) {
                    root.put(Talk.updateCard(root.conversation(id), cardId, { state: 'waiting' }));
                    return;
                }
                finish(result);
            };
            if (!toolRunner || !toolRunner.run(id, action.args, outputId || '', stillWaiting, onFileJob))
                finish({ ok: false, error: root.text('Could not start this tool.') });
            return true;
        }
        if (action.name === 'settings.set') {
            const check = Tools.checkSettingChange(settingsList, config.documents, action.args.key, action.args.value);
            if (!check.ok) {
                finish({
                    ok: false,
                    error: check.message
                });
                return true;
            }
            if (!check.changed) {
                finish({
                    ok: true,
                    unchanged: true
                });
                return true;
            }
            apply(id, check);
            finish({
                ok: true,
                applied: true
            });
            return true;
        }
        if (action.name === 'process.stop') {
            const known = listed[id] ? listed[id][action.args.pid] : null;
            if (!known) {
                finish({
                    ok: false,
                    error: 'not listed'
                });
                return true;
            }
            helper({
                op: 'stop',
                pid: known.pid,
                start: known.start,
                name: known.name,
                force: action.args.force === true
            }).then(function (result) {
                finish(result);
                if (result.ok === true)
                    root.recordAttempt(id, root.text('Closed {name}', {
                        name: known.name
                    }), [], {
                        name: known.name
                    });
            });
            return true;
        }
        if (action.name === 'session.reboot') {
            Quickshell.execDetached(['systemctl', 'reboot']);
            finish({
                ok: true
            });
            return true;
        }
        finish({
            ok: false,
            error: 'unknown action'
        });
        return true;
    }
    function decline(id, cardId) {
        const current = conversation(id);
        const card = current ? Talk.findCard(current, cardId) : null;
        if (!card || card.kind !== 'confirm' || card.state !== 'waiting')
            return false;
        let next = Talk.updateCard(current, cardId, {
            state: 'declined'
        });
        next = Talk.addResults(next, Tools.resultsMessage([
            {
                action: card.action.name,
                ok: false,
                declinedByPerson: true
            }
        ]), false);
        put(next);
        return true;
    }
    function failureText(result) {
        if (!result)
            return text('Could not do it.');
        if (result.reason === 'denied')
            return text('Not allowed for this process.');
        if (result.reason === 'changed')
            return text('The process is no longer the one shown.');
        return typeof result.error === 'string' && result.error ? result.error : text('Could not do it.');
    }

    // Journal entries arrive after the save: they are tied to the change cards of their conversation.
    property Connections journalEvents: Connections {
        target: root.journal
        ignoreUnknownSignals: true
        function onRecorded(entries) {
            for (let index = 0; index < entries.length; index++) {
                const entry = entries[index];
                if (entry.source !== 'assistant' || !entry.conversation)
                    continue;
                const current = root.conversation(entry.conversation);
                if (!current)
                    continue;
                const card = entry.card ? Talk.findCard(current, entry.card) : null;
                if (!card || card.kind !== 'change' || card.state === 'undone' || card.entries.includes(entry.id))
                    continue;
                const patch = {
                    entries: card.entries.concat([entry.id])
                };
                // A display change goes back by itself unless the person keeps it.
                if (card.hold > 0 && root.journal) {
                    root.journal.hold([entry.id], card.hold);
                    patch.state = 'held';
                    patch.until = root.now() + card.hold * 1000;
                }
                root.put(Talk.updateCard(current, card.id, patch));
                root.recordAttempt(entry.conversation, card.label, [entry.id], null);
            }
        }
        function onRecordingFailed(records) {
            for (const record of records) {
                const meta = record.meta;
                if (!meta || meta.source !== 'assistant' || !meta.card)
                    continue;
                const current = root.conversation(meta.conversation);
                if (current)
                    root.put(Talk.updateCard(current, meta.card, { message: root.text('Saved, but Undo is unavailable.') }));
            }
        }
        function onUndoFinished(token, result) {
            root.markUndone(result, token === 'timeout' ? root.text('Went back by itself.') : '');
            const handler = root.undos[token];
            if (!handler)
                return;
            const next = Object.assign({}, root.undos);
            delete next[token];
            root.undos = next;
            handler(result);
        }
    }

    // Undo from either view updates all affected cards, but only after its settings save succeeds.
    function markUndone(result, message) {
        if (!result || !Array.isArray(result.undone) || !result.undone.length)
            return;
        for (const id of Object.keys(conversations)) {
            let latest = conversations[id];
            let touched = false;
            for (const item of latest.items) {
                if (item.kind !== 'change' || !item.entries.some(entryId => result.undone.includes(entryId)))
                    continue;
                const partial = item.entries.some(entryId => !result.undone.includes(entryId) || (result.partial || []).includes(entryId));
                latest = Talk.updateCard(latest, item.id, {
                    state: 'undone',
                    message: partial ? root.text('Only some values were restored.') : message
                });
                touched = true;
            }
            if (touched)
                put(latest);
        }
    }
    // A held change stays: the countdown stops.
    function keepCard(id, cardId) {
        const current = conversation(id);
        const card = current ? Talk.findCard(current, cardId) : null;
        if (!card || card.kind !== 'change' || card.state !== 'held' || !journal)
            return false;
        journal.keep(card.entries);
        put(Talk.updateCard(current, cardId, {
            state: 'applied',
            until: 0
        }));
        return true;
    }
    function undoFailureText(result) {
        const reason = result ? result.reason : '';
        if (reason === 'conflict')
            return text('Changed again since, so it was left as it is.');
        if (reason === 'nothing')
            return text('There is no saved change to undo.');
        return text('Could not undo the change. Try again.');
    }

    // The change card's own Undo.
    function undoCard(id, cardId) {
        const current = conversation(id);
        const card = current ? Talk.findCard(current, cardId) : null;
        if (!card || card.kind !== 'change' || (card.state !== 'applied' && card.state !== 'held') || !card.entries.length || !journal || journal.undoPending)
            return false;
        const token = 'card:' + cardId;
        expectUndo(token, function (result) {
            const latest = root.conversation(id);
            if (!latest || (result && (result.undone || []).some(entryId => card.entries.includes(entryId))))
                return;
            root.put(Talk.updateCard(latest, cardId, { message: root.undoFailureText(result) }));
        });
        return journal.undo(card.entries, token);
    }
    // Rolls back every change this conversation made.
    function undoAll(id) {
        if (!conversation(id) || !journal || journal.undoPending)
            return false;
        const token = 'conversation:' + id;
        expectUndo(token, function (result) {
            const latest = root.conversation(id);
            if (latest && (!result || !result.ok || !(result.undone || []).length))
                root.put(Talk.addNote(latest, root.undoFailureText(result)));
        });
        return journal.undoConversation(id);
    }
    function expectUndo(token, handler) {
        const next = Object.assign({}, undos);
        next[token] = handler;
        undos = next;
    }

    // Troubleshooting cases (logic/assistant-cases.mjs).
    function openCase(id, symptom) {
        const store = config.documents.cases;
        const similar = Cases.similarCases(store, symptom, 3);
        const opened = Cases.openCase(store, symptom, now());
        if (!opened.ok)
            return {
                ok: false,
                error: 'describe the problem'
            };
        saveCases(opened.store);
        put(Object.assign({}, conversation(id), {
            caseId: opened.case.id
        }));
        return {
            ok: true,
            caseId: opened.case.id,
            similarEarlier: similar
        };
    }
    function recordAttempt(id, label, entries, stopped) {
        const current = conversation(id);
        if (!current || !current.caseId)
            return;
        const added = Cases.addAttempt(config.documents.cases, current.caseId, {
            label: label,
            entries: entries,
            stopped: stopped
        }, now());
        if (!added.ok)
            return;
        saveCases(added.store);
        put(Talk.addCard(conversation(id), {
            kind: 'verdict',
            caseId: current.caseId,
            attemptId: added.attempt.id,
            label: added.attempt.label,
            state: 'pending'
        }));
    }
    // The person's verdict on an attempt; anything but "helped" rolls it back.
    function verdict(id, cardId, value) {
        const current = conversation(id);
        const card = current ? Talk.findCard(current, cardId) : null;
        if (!card || card.kind !== 'verdict' || card.state !== 'pending')
            return false;
        const judged = Cases.setVerdict(config.documents.cases, card.caseId, card.attemptId, value, now());
        if (!judged.ok)
            return false;
        saveCases(judged.store);
        if (judged.revert.length && journal)
            journal.undo(judged.revert, 'verdict:' + cardId);
        let next = Talk.updateCard(current, cardId, {
            state: value
        });
        if (value === 'helped')
            next = Object.assign({}, next, {
                caseId: ''
            });
        next = Talk.addResults(next, Tools.resultsMessage([
            {
                attempt: card.label,
                verdict: value,
                rolledBack: judged.revert.length > 0
            }
        ]), false);
        put(next);
        return true;
    }
    function saveCases(store) {
        if (!active)
            return;
        const state = config.documentStates ? config.documentStates.cases : null;
        if (state && state.kind !== 'ready')
            return;
        config.save('cases', store);
    }

    function expectSave(requestId, handler) {
        const next = Object.assign({}, saves);
        next[requestId] = handler;
        saves = next;
    }
    property Connections configEvents: Connections {
        target: root.config
        ignoreUnknownSignals: true
        function onCommandFinished(requestId, result) {
            const handler = root.saves[requestId];
            if (!handler)
                return;
            const next = Object.assign({}, root.saves);
            delete next[requestId];
            root.saves = next;
            handler(result);
        }
    }

    // One run of tools/pentad_processes.py; resolves with its reply, never rejects.
    function helper(payload) {
        return new Promise(function (resolve) {
            if (!root.active) {
                resolve({
                    ok: false,
                    reason: 'unavailable'
                });
                return;
            }
            const component = Qt.createComponent('SystemRequest.qml');
            const worker = component.status === Component.Ready ? component.createObject(root, {
                helperPath: root.helperPath,
                payload: payload,
                timeout: 10000
            }) : null;
            if (!worker) {
                resolve({
                    ok: false,
                    reason: 'unavailable'
                });
                return;
            }
            worker.finished.connect(function (reply) {
                let result = null;
                try {
                    result = JSON.parse(reply);
                } catch (error) {
                    result = null;
                }
                resolve(result && typeof result === 'object' ? result : {
                    ok: false,
                    reason: 'io'
                });
            });
            worker.running = true;
        });
    }

    // The model call needs a built-in binding in services.capabilities, like a placed widget.
    property var attachedTo: null
    function bind() {
        if (attachedTo === capabilities)
            return;
        if (attachedTo)
            attachedTo.detach(instanceId);
        attachedTo = capabilities && !preview ? capabilities : null;
        if (attachedTo)
            attachedTo.attach(instanceId, manifest, true);
    }
    onCapabilitiesChanged: bind()
    Component.onCompleted: {
        bind();
        load();
    }
    Component.onDestruction: {
        if (Object.keys(dirty).length)
            flush();
        for (const id of Object.keys(busy))
            cancel(id);
        if (attachedTo)
            attachedTo.detach(instanceId);
    }
}
