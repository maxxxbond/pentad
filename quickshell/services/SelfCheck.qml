pragma ComponentBehavior: Bound
import QtQuick
import QtQml
import Quickshell.Io
import "../logic/self-check.mjs" as Rules
import "../logic/widget-requires.mjs" as Requires
import "../logic/i18n.mjs" as Words
import "../logic/welcome.mjs" as Welcome

// Pentad checks itself (logic/self-check.mjs): keys another shortcut took, programs that are not
// installed, folders it cannot save to, and a keyboard layout that differs from the one in Settings.
//
// tools/pentad_selfcheck.py runs once, a while after start-up, and again when the list opens or a
// fix was made; nothing polls. The keys come from services/Hotkeys.qml, which reads Hyprland's binds
// anyway. One notification names what is new and offers the fix; it waits for the welcome tour and
// for a game to end, and each problem is told once (interface.setupSeen). interface.setupNotices
// turns the notifications off; the list in Settings → Setup check stays. Nothing is changed or
// installed without a press. Preview and safe mode check nothing.
QtObject {
    id: root
    required property var services
    readonly property var config: services.config
    readonly property var hotkeys: services.hotkeys
    readonly property var interfaceDocument: config && config.documents && config.documents.interface ? config.documents.interface : ({})
    readonly property bool active: !services.preview && !services.safeMode
    readonly property bool runtime: !!services.compositor && services.compositor.capabilities.runtimeConfig === true
    readonly property string helperPath: config && config.helperPath ? String(config.helperPath).replace(/pentad-files\.py$/, 'pentad_selfcheck.py') : ''
    // The helper's last answer (Rules.parseReply), null before the first one.
    property var reply: null
    property bool checking: false
    property bool failed: false
    // The issue a fix is running for, and what came of the last one.
    property string fixing: ''
    property string lastError: ''

    readonly property var issues: Rules.findIssues({
        status: runtime && hotkeys && hotkeys.bindsRead ? hotkeys.status : null,
        binds: hotkeys ? hotkeys.binds : [],
        actions: hotkeys ? hotkeys.actions : [],
        keysError: hotkeys ? hotkeys.lastError : '',
        reply: reply,
        overrides: services.inputSettings ? services.inputSettings.overrides : ({}),
        // Instant replay that saves elsewhere for now has said so itself; the list still names the cause.
        replayOn: interfaceDocument.replayBuffer === true && !(services.instantReplay && services.instantReplay.standInFolder === true)
    })
    readonly property bool ready: reply !== null && (!runtime || (!!hotkeys && (hotkeys.bindsRead || hotkeys.lastError !== '')))
    readonly property bool waiting: !config || !config.settled || Welcome.shouldWelcome(config) || (!!services.settings && services.settings.welcomeOpen) || (!!services.gameMode && services.gameMode.holdBackground)

    function t(source, args) {
        return services.i18n ? services.i18n.text(source, args) : Words.translate(null, source, args);
    }

    // done() runs when the answer is in, also when there is none.
    function check(done) {
        const finish = typeof done === 'function' ? done : function () {};
        if (!root.active || root.helperPath === '' || root.checking) {
            Qt.callLater(finish);
            return;
        }
        const component = Qt.createComponent('SystemRequest.qml');
        const worker = component.status === Component.Ready ? component.createObject(root, {
            helperPath: root.helperPath,
            payload: {
                operation: 'check',
                features: Rules.doctorFeatures(),
                keyboard: root.runtime,
                folders: {
                    screenshots: root.config.documents.screenshots ? root.config.documents.screenshots.directory || '' : '',
                    recordings: '',
                    clips: ''
                }
            },
            timeout: 30000
        }) : null;
        if (!worker) {
            root.failed = true;
            Qt.callLater(finish);
            return;
        }
        root.checking = true;
        worker.finished.connect(function (text) {
            let parsed = null;
            try {
                parsed = Rules.parseReply(JSON.parse(text));
            } catch (error) {}
            root.checking = false;
            root.failed = parsed === null;
            if (parsed !== null)
                root.reply = parsed;
            finish();
        });
        worker.running = true;
    }

    // ---- the notification ----

    onIssuesChanged: if (ready)
        tell.restart()
    onWaitingChanged: if (!waiting)
        tell.restart()
    // The binds are read again and applied within a second of a config reload; wait for that to end.
    property Timer tell: Timer {
        interval: 3000
        onTriggered: root.announce()
    }
    property Timer first: Timer {
        interval: 20000
        running: root.active && !root.waiting && root.reply === null
        onTriggered: root.check()
    }
    // What the list has shown: the person has seen it, so no notification repeats it.
    property var shown: []
    function markShown() {
        root.shown = root.issues.map(issue => issue.id);
        tell.restart();
    }

    function announce() {
        if (!root.active || !root.ready || root.waiting || root.fixing !== '')
            return;
        if (root.offerProcess.running) {
            tell.restart();
            return;
        }
        const seen = root.interfaceDocument.setupSeen || [];
        const next = Rules.decide(root.issues, seen.concat(root.shown));
        root.shown = [];
        if (!Rules.sameSeen(next.seen, seen))
            root.config.save('interface', Object.assign({}, root.interfaceDocument, {
                setupSeen: next.seen
            }));
        if (next.notify.length === 0 || root.interfaceDocument.setupNotices === false)
            return;
        const message = Rules.notice(next.notify, root.t);
        root.offered = next.notify[0].id;
        root.offerProcess.command = ['notify-send', '--app-name=Pentad', '--icon=dialog-information', '--wait'].concat(message.actions.map(action => '--action=' + action.id + '=' + action.label)).concat(['--', message.title, message.body]);
        root.offerProcess.running = true;
    }
    property string offered: ''
    property Process offerProcess: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                const choice = text.trim();
                if (choice === 'show')
                    root.services.settings.openPage('setup');
                else if (choice === 'fix' || choice === 'keep')
                    root.fix(root.offered, choice, true);
            }
        }
    }
    property Process resultProcess: Process {}
    function say(title, body) {
        root.resultProcess.command = ['notify-send', '--app-name=Pentad', '--icon=dialog-information', '--', title].concat(body ? [body] : []);
        root.resultProcess.running = true;
    }

    // ---- fixing ----

    property bool fromNotice: false
    property var fixed: null
    // `choice` is one of Rules.fixes(issue). `notice` answers with a notification, for a fix that was
    // pressed there; the list shows the outcome itself.
    function fix(id, choice, notice) {
        const issue = root.issues.find(entry => entry.id === id);
        if (!root.active || root.fixing !== '' || !issue)
            return;
        root.begin(issue, notice === true);
        if (issue.kind === 'key') {
            root.hotkeys.set(issue.action, issue.combo);
            root.settle.restart();
        } else if (issue.kind === 'keys') {
            root.hotkeys.attempts = 0;
            root.hotkeys.read();
            root.settle.restart();
        } else if (issue.kind === 'layout') {
            if (choice === 'keep')
                root.services.inputSettings.set(issue.values);
            else
                root.services.inputSettings.applyAll();
            root.settle.restart();
        } else if (issue.kind === 'folder') {
            root.check(() => root.finish(''));
        } else {
            root.install(issue.packages);
        }
    }
    // Everything missing at once, with one password.
    function installAll() {
        const packages = Rules.allPackages(root.issues);
        if (!root.active || root.fixing !== '' || packages.length === 0)
            return;
        root.begin({
            id: 'all',
            kind: 'programs'
        }, false);
        root.install(packages);
    }
    function begin(issue, notice) {
        root.fixing = issue.id;
        root.fixed = issue;
        root.fromNotice = notice;
        root.lastError = '';
    }
    function install(packages) {
        root.services.plugins.installPackages(packages, function (result) {
            root.check(() => root.finish(result && result.ok === true ? '' : Requires.installReasonText(result ? result.reason : '')));
        });
    }
    // Saving the document, the bind or the layout and reading it back take a moment.
    property Timer settle: Timer {
        interval: 2000
        onTriggered: root.check(() => root.finish(''))
    }
    function finish(problem) {
        const issue = root.fixed;
        const left = !!issue && root.issues.some(entry => entry.id === issue.id);
        root.lastError = problem !== '' ? root.t(problem) : !left ? '' : issue.kind === 'folder' ? Rules.detail(issue, root.t) : root.t('Could not fix it. Try again in a moment.');
        root.fixing = '';
        root.fixed = null;
        if (root.fromNotice)
            root.say(root.lastError === '' ? Rules.done(issue, root.t) : Rules.title(issue, root.t), root.lastError);
        root.fromNotice = false;
        tell.restart();
    }
}
