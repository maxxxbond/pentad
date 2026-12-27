pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell
import Quickshell.Io
import "../logic/hotkeys.mjs" as Model
import "../logic/shortcut-override.mjs" as Override
import "../logic/tool-catalog.mjs" as Tools
import "../logic/compositor-binds.mjs" as Binds

// The hotkey registry at runtime (logic/hotkeys.mjs). It reads Hyprland's binds, works out what
// must change so each action has the key the user chose (or its default, when that key is free)
// and applies it with `hyprctl eval` (Lua config) or `hyprctl --batch` (hyprland.conf). Hyprland
// forgets runtime binds when it reloads its config, so a reload applies them again. Nothing is
// written to the user's Hyprland files.
//
//
// On Niri, Sway and MangoWC the compositor owns the keys, so each action becomes a bind there that
// runs `pentad hotkey <id>` (logic/compositor-binds.mjs). A running Sway takes the binds directly.
// Niri and MangoWC read them from a file in Pentad's config folder that the user's compositor
// config includes once; Pentad rewrites that file when a key changes.
//
// Preview and safe mode never run hyprctl; the page still shows the keys.
QtObject {
    id: root
    // The compositor this session runs on; Services.qml passes the shared one.
    property var compositor: Compositor {
        preview: root.preview
    }
    required property var config
    property var plugins: null
    property var settings: null
    property bool preview: false
    property bool safeMode: false
    readonly property bool enabled: !preview && !safeMode
    // Hyprland takes binds while it runs; elsewhere the keys live in the compositor's own config
    // (logic/compositor-binds.mjs) and nothing is read or written here.
    readonly property bool runtime: enabled && root.compositor.capabilities.runtimeConfig
    // Optional features this shell has; an action that needs a missing one is left out.
    readonly property var available: ({
            layoutEdit: !!settings && typeof settings.toggleLayoutEdit === 'function',
            pip: root.compositor.capabilities.windowCapture === true
        })
    readonly property var actions: Model.allActions(Tools.toolEntries(plugins ? plugins.catalog : ({})), available)
    readonly property var groups: Model.GROUPS
    readonly property var document: config.documents.hotkeys || Model.defaults
    readonly property var effective: Model.effectiveKeys(actions, document, config.documents)
    // Hyprland's binds as `hyprctl binds -j` lists them; [] until read.
    property var binds: []
    property bool bindsRead: false
    readonly property var current: Model.plan(actions, effective, binds, !!root.compositor.usingLua,
        actions.filter(item=>{const value=recoveryFor(item.id);return !!value && !value.ownedStamp;}).map(item=>item.id))
    // { id: { state, combo, label? } }, see Model.plan.
    readonly property var status: current.status
    property string lastError: ''
    property bool applying: false
    // Applies in a row without a change from outside; stops a command that keeps failing from looping.
    property int attempts: 0
    property string pendingSave: ''
    property var safeChoice: null
    signal safeChoiceFailed(string id, var conflict)
    // One deliberate takeover at a time; the automatic planner is paused until
    // both the mutation and its independent compositor readback finish.
    property var overrideJob: null
    property var overrideMessages: ({})
    property var volatileRecovery: ({})
    property int bindEpoch: 0
    readonly property string compositorInstance: String(Quickshell.env('HYPRLAND_INSTANCE_SIGNATURE') || ('process:' + Quickshell.processId))
    function recoveryFor(id) {
        return Override.readReceipt(volatileRecovery[id] || (document.takeoverRecovery || {})[id], id, actions, compositorInstance);
    }
    function describeTakeover(id) {
        return bindsRead ? Override.candidate(id, keyFor(id), actions, binds, !!compositor.usingLua)
            : {ok:false,combo:keyFor(id),details:[],reason:'unavailable'};
    }
    function takeoverMessage(id, message) {
        overrideMessages=Object.assign({},overrideMessages,{[id]:message});
    }
    function priorChoice(id) {
        const existing=recoveryFor(id);
        if(existing && Override.exactPrevious(existing,binds)) return existing.prior;
        return {explicit:Object.prototype.hasOwnProperty.call(document.keys||{},id),value:(document.keys||{})[id]||'',protected:isProtected(id)};
    }
    function overrideIdle() {
        return runtime && bindsRead && config.settled && (!config.documentStates?.hotkeys || config.documentStates.hotkeys.kind==='ready')
            && !reader.running && !applying && !pendingSave && !safeChoice && !overrideJob && !overrideProcess.running;
    }
    function confirmTakeover(id, stamp) {
        if(!overrideIdle()) return false;
        const candidate=describeTakeover(id);
        if(!candidate.ok || candidate.stamp!==stamp) { takeoverMessage(id,'changed');return false; }
        applyTimer.stop();
        takeoverMessage(id,'checking');
        overrideJob={kind:'take',value:candidate,prior:priorChoice(id),epoch:bindEpoch,mutated:false,step:''};
        overrideRead('before');
        return true;
    }
    function confirmRecovery(id) {
        if(!overrideIdle()) return false;
        const value=recoveryFor(id);
        if(!value) return false;
        applyTimer.stop();takeoverMessage(id,'checking');
        overrideJob={kind:'undo',value:value,prior:value.prior,epoch:bindEpoch,mutated:false,step:''};
        overrideRead('before');
        return true;
    }
    function overrideRun(step, argv, mutates) {
        if(!overrideJob) return;
        if(!argv.length){finishOverride('unsupported');return;}
        overrideJob=Object.assign({},overrideJob,{step:step,mutated:overrideJob.mutated||mutates===true});
        const job=overrideJob;
        Qt.callLater(()=>{
            if(root.overrideJob!==job)return;
            overrideProcess.command=argv;overrideDeadline.restart();overrideProcess.running=true;
        });
    }
    function overrideRead(step) { overrideRun(step,['hyprctl','binds','-j'],false); }
    function rememberOverride(owned) {
        const job=overrideJob, value=Override.receipt(job.value,owned,job.prior,compositorInstance);
        volatileRecovery=Object.assign({},volatileRecovery,{[job.value.id]:value});
        // The exact choice is saved as protected. A later config reload never
        // silently retakes another binding; the person can confirm it again.
        save(Model.withRecovery(Model.withSafeKey(document,job.value.id,job.value.combo),job.value.id,value));
    }
    function forgetOverride() {
        const job=overrideJob,id=job.value.id, prior=job.prior;
        const combo=prior.explicit?prior.value:null;
        const updated=prior.protected?Model.withSafeKey(document,id,combo):Model.withKey(document,id,combo);
        const next=Object.assign({},volatileRecovery);delete next[id];volatileRecovery=next;
        save(Model.withRecovery(updated,id,null));
    }
    function finishOverride(message) {
        const job=overrideJob;if(!job)return;
        overrideDeadline.stop();overrideJob=null;
        takeoverMessage(job.value.id,message);
        read();schedule();
    }
    function uncertainOverride(message) {
        if(overrideJob && overrideJob.kind==='take' && overrideJob.mutated) rememberOverride(null);
        finishOverride(message);
    }
    function overrideResponse(code,text) {
        const job=overrideJob;if(!job)return;
        overrideDeadline.stop();
        // Mutation replies are not authoritative. Read the actual bindings even
        // when the write reported a failure or a Lua error.
        if(job.step==='remove') {overrideRead('after-remove');return;}
        if(job.step==='bind') {overrideRead('after-bind');return;}
        if(job.step==='restore') {overrideRead('after-restore');return;}
        if(job.step==='reload') {overrideRead('after-reload');return;}
        let fresh;
        try { if(code!==0 || text.length>1024*1024)throw new Error('read');fresh=JSON.parse(text);if(!Array.isArray(fresh)||fresh.length>2000)throw new Error('read'); }
        catch(_){bindsRead=false;uncertainOverride('uncertain');return;}
        binds=fresh;bindsRead=true;
        const value=job.value, id=value.id, list=Override.matches(value.combo,fresh), own=Override.owned(id,value.combo,actions,fresh);
        if (job.epoch!==bindEpoch && job.step!=='after-reload') {uncertainOverride('changed');return;}
        if(job.step==='before') {
            if(job.kind==='take') {
                const candidate=Override.candidate(id,value.combo,actions,fresh,value.usingLua);
                if(!candidate.ok || candidate.stamp!==value.stamp || keyFor(id)!==value.combo) {finishOverride('changed');return;}
                overrideRun('remove',Override.unbindCommand(value.combo,candidate.raw,value.usingLua),true);
            } else {
                if(Override.exactPrevious(value,fresh)){forgetOverride();finishOverride(value.recoverable?'restored':'reloaded');return;}
                if(value.ownedStamp ? (!own || Override.fingerprint(own)!==value.ownedStamp) : (list.length!==0 && !own)) {finishOverride('changed');return;}
                if(!value.recoverable) {overrideRun('reload',['hyprctl','reload'],true);return;}
                if(own)overrideRun('remove',Override.unbindCommand(value.combo,own,value.usingLua),true);
                else overrideRun('restore',Override.restoreCommand(value),true);
            }
            return;
        }
        if(job.step==='after-remove') {
            if(list.length) {
                // No removal / a changed registration: never write a replacement
                // over anything now present, including an opaque Lua key.
                if(job.kind==='take' && !Override.exactPrevious(value,fresh)) {uncertainOverride('changed');return;}
                finishOverride('not-removed');return;
            }
            if(job.kind==='take') overrideRun('bind',Override.bindCommand(id,value.combo,actions,value.usingLua),true);
            else overrideRun('restore',Override.restoreCommand(value),true);
            return;
        }
        if(job.step==='after-bind') {
            if(own){rememberOverride(own);finishOverride('owned');return;}
            if(!list.length && value.recoverable){overrideRun('restore',Override.restoreCommand(value),true);return;}
            uncertainOverride('uncertain');return;
        }
        if(job.step==='after-restore') {
            if(Override.exactPrevious(value,fresh)) {
                if(job.kind==='undo'){forgetOverride();finishOverride('restored');}
                else finishOverride('failed-restored');
            } else uncertainOverride('uncertain');
            return;
        }
        if(job.step==='after-reload') {
            if(Override.exactPrevious(value,fresh)){forgetOverride();finishOverride('reloaded');}
            else finishOverride('reload-unverified');
        }
    }

    // An action fired: shell/FeatureShortcuts.qml runs it.
    signal triggered(string id)

    onCurrentChanged: schedule()
    Component.onCompleted: if (enabled && config.settled)
        read()
    onEnabledChanged: if (enabled)
        read()

    property Connections settledWatch: Connections {
        target: root.config
        function onSettledChanged() {
            if (root.enabled && root.config.settled)
                root.read();
            if (root.foreign && root.config.settled)
                root.foreignTimer.restart();
        }
        function onCommandFinished(id, result) {
            if (id !== root.pendingSave)
                return;
            root.pendingSave = '';
            root.lastError = result && result.ok ? '' : (result && (result.message || result.reason)) || 'failed';
            if(result && result.ok) {
                const next=Object.assign({},root.volatileRecovery);
                for(const key of Object.keys(next)) if((root.document.takeoverRecovery||{})[key]===JSON.stringify(next[key])) delete next[key];
                root.volatileRecovery=next;
            }
        }
    }

    function keyFor(id) {
        const entry = effective[id];
        return entry ? entry.combo : '';
    }
    function isExplicit(id) {
        return !!effective[id] && effective[id].explicit;
    }
    function conflictFor(id, combo) {
        return Model.conflictFor(id, combo, actions, effective, binds);
    }
    function isProtected(id) {
        return !!effective[id] && effective[id].protected === true;
    }
    function safeConflict(id, combo) {
        if (!runtime || !bindsRead || reader.running || applying || pendingSave || safeChoice || overrideJob || recoveryFor(id))
            return { kind: 'unknown' };
        return Model.safeConflictFor(id, combo, actions, effective, binds);
    }
    function setSafe(id, combo) {
        if (safeConflict(id, combo)) return false;
        // Refresh at the actual commit, not just when Settings opened. The
        // compositor may have acquired another shortcut while recording.
        safeChoice = {id:id, combo:combo};
        safeDeadline.restart();
        read();
        return true;
    }
    function finishSafeChoice(ok) {
        if (!safeChoice) return;
        const choice = safeChoice;
        safeChoice = null;
        safeDeadline.stop();
        const clash = ok ? Model.safeConflictFor(choice.id, choice.combo, actions, effective, binds) : {kind:'unknown'};
        if (clash) { safeChoiceFailed(choice.id, clash); return; }
        save(Model.withSafeKey(document, choice.id, choice.combo));
        if (!pendingSave) safeChoiceFailed(choice.id, {kind:'unknown'});
    }
    function save(doc) {
        if (!enabled && !preview)
            return;
        attempts = 0;
        pendingSave = config.save('hotkeys', doc);
    }
    // `combo` '' turns the action off. Another Pentad action on the same key gives it up, so two
    // actions never share one; returns that action's label ('' when there was none).
    function set(id, combo) {
        if (overrideJob || recoveryFor(id)) return '';
        let doc = Model.withKey(document, id, combo);
        const clash = combo ? conflictFor(id, combo) : null;
        if (clash && clash.kind === 'pentad')
            doc = Model.withKey(doc, clash.id, '');
        save(doc);
        return clash && clash.kind === 'pentad' ? clash.label : '';
    }
    function reset(id) {
        if (overrideJob || recoveryFor(id)) return;
        save(isProtected(id) ? Model.withSafeKey(document, id, null) : Model.withKey(document, id, null));
    }
    function resetAll() {
        if (overrideJob || actions.some(item=>recoveryFor(item.id))) return;
        save(Model.defaults);
    }
    function trigger(id) {
        triggered(id);
    }

    function read() {
        if (!runtime || reader.running || overrideJob)
            return;
        reader.running = true;
    }
    function schedule() {
        if (!runtime || !bindsRead || applying || overrideJob)
            return;
        if (current.lines.length === 0) {
            attempts = 0;
            return;
        }
        if (attempts >= 2)
            return;
        applyTimer.restart();
    }
    function apply() {
        if (!runtime || applying || overrideJob || current.lines.length === 0)
            return;
        const argv = Model.commands(current.lines, !!root.compositor.usingLua);
        if (!argv.length)
            return;
        attempts++;
        applying = true;
        writer.command = argv[0];
        writer.running = true;
    }

    property Timer overrideDeadline: Timer {
        interval: 3000
        onTriggered: {
            if(root.overrideProcess.running)root.overrideProcess.signal(9);
            root.uncertainOverride('uncertain');
        }
    }
    property Process overrideProcess: Process {
        stdout: StdioCollector { id: overrideOut }
        stderr: StdioCollector {}
        onExited: function(code) { root.overrideResponse(code,String(overrideOut.text||'')); }
    }
    property Timer safeDeadline: Timer {
        interval: 3000
        onTriggered: {
            if (root.safeChoice && root.reader.running) root.reader.signal(9);
            root.finishSafeChoice(false);
        }
    }
    property Timer applyTimer: Timer {
        interval: 150
        onTriggered: root.apply()
    }

    // ---- compositors that own the keys ----

    readonly property bool foreign: enabled && root.compositor.capabilities.desktop && !root.compositor.capabilities.globalShortcuts
    // The pentad command a bind runs, with the options this shell was started with.
    readonly property var launcher: {
        const cli = Quickshell.env('PENTAD_CLI');
        const options = Quickshell.env('PENTAD_CLI_ARGS');
        return cli ? [String(cli)].concat(options ? String(options).split('\n').filter(part => part !== '') : []) : ['pentad'];
    }
    readonly property var foreignEntries: foreign ? Binds.bindEntries(actions, effective) : []
    readonly property string foreignFile: foreign ? root.config.configRoot + '/' + Binds.configFileName(root.compositor.kind) : ''
    readonly property string foreignText: foreign ? Binds.configText(root.compositor.kind, foreignEntries, launcher) : ''
    // The binds a running Sway has from this session, to take back the ones that changed.
    property var swayApplied: []
    onForeignTextChanged: foreignTimer.restart()
    property Timer foreignTimer: Timer {
        interval: 200
        onTriggered: root.applyForeign()
    }
    function applyForeign() {
        if (!root.foreign || !root.config.settled || !root.foreignText)
            return;
        if (root.compositor.kind === 'sway') {
            const lines = Binds.swayUnbindLines(root.swayApplied).concat(Binds.swayLines(root.foreignEntries, root.launcher));
            root.swayApplied = root.foreignEntries;
            root.compositor.run(lines.map(line => ['swaymsg', '--', line]));
        }
        if (foreignWriter.text !== root.foreignText) {
            foreignWriter.text = root.foreignText;
            foreignFolder.running = true;
        }
    }
    property Process foreignFolder: Process {
        command: ['mkdir', '-p', root.config.configRoot]
        onExited: foreignWriter.write()
    }
    property FileView foreignWriter: FileView {
        property string text: ''
        path: root.foreignFile
        watchChanges: false
        printErrors: false
        blockLoading: false
        function write() {
            if (path && text)
                setText(text);
        }
    }

    property Process reader: Process {
        command: ['hyprctl', 'binds', '-j']
        onRunningChanged: if (!running && root.safeChoice) Qt.callLater(function() {
            if (!root.reader.running) root.finishSafeChoice(false);
        })
        stdout: StdioCollector {
            id: readOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            if (code !== 0) {
                root.bindsRead = false;
                root.lastError = 'Could not read Hyprland\'s key bindings.';
                root.finishSafeChoice(false);
                return;
            }
            const text = String(readOut.text || '');
            if (text.length > 1024 * 1024) {
                root.bindsRead = false;
                root.lastError = 'Could not read Hyprland\'s key bindings.';
                root.finishSafeChoice(false);
                return;
            }
            try {
                const list = JSON.parse(text);
                if (!Array.isArray(list) || list.length > 2000) throw new Error('Invalid bindings');
                root.binds = list;
                root.bindsRead = true;
                if (root.lastError === 'Could not read Hyprland\'s key bindings.') root.lastError = '';
                root.finishSafeChoice(true);
                root.schedule();
            } catch (error) {
                root.bindsRead = false;
                root.lastError = 'Could not read Hyprland\'s key bindings.';
                root.finishSafeChoice(false);
            }
        }
    }

    property Process writer: Process {
        stdout: StdioCollector {
            id: writeOut
        }
        stderr: StdioCollector {}
        onExited: function (code) {
            root.applying = false;
            const text = String(writeOut.text || '').trim();
            // hyprctl answers "ok" (once per batch command); eval reports a Lua error as text.
            const ok = code === 0 && text.split(/\s+/).every(word => word === '' || word.toLowerCase() === 'ok');
            root.lastError = ok ? '' : (text.slice(0, 200) || 'Hyprland did not take the keys.');
            root.read();
        }
    }

    // A config reload drops runtime binds and may change the user's own.
    property Connections hyprEvents: Connections {
        target: root.compositor
        enabled: root.enabled
        function onRawEvent(event) {
            if (event && event.name === 'configreloaded') {
                root.bindEpoch++;
                root.attempts = 0;
                root.read();
            }
        }
    }

    Component.onDestruction: {
        root.applyTimer.stop();
        if (root.reader.running)
            root.reader.signal(9);
        if (root.writer.running)
            root.writer.signal(9);
        if (root.overrideProcess.running)
            root.overrideProcess.signal(9);
    }
}
