pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import '../logic/jobs.mjs' as Model
import '../logic/result-text.mjs' as ResultText

// Tool jobs, apart from the tool views that start them: what is working, what waits for a free
// slot and what has finished. FileTools runs each job; this service decides when it starts, keeps
// the outcome and saves the list in $XDG_STATE_HOME/pentad/jobs.json so finished results can be
// collected later. The list never leaves the machine and holds no passwords.
QtObject {
    id: root
    required property var fileTools
    property bool preview: false
    property bool safeMode: false
    // Translation, from the services container; English when missing.
    property var text: null
    property var plural: null
    // The host clipboard writer owns the bounded stdin transport.
    property var writeText: null
    // Oldest first; see logic/jobs.mjs for the shape of a job.
    property var jobs: []
    property bool loaded: false
    property int serial: 0
    // Running jobs by FileTools request id, and back.
    property var requestJobs: ({})
    // How far each running job is, 0..1 by job id; a job that cannot tell has no entry. Kept out of
    // `jobs` so a percent tick neither rebuilds the lists nor rewrites the saved file.
    property var progress: ({})
    readonly property bool enabled: !preview && !safeMode
    readonly property string stateRoot: (Quickshell.env('XDG_STATE_HOME') || Quickshell.env('HOME') + '/.local/state') + '/pentad'
    readonly property var groups: Model.activityGroups(jobs)
    readonly property int activeCount: groups.working.length + groups.waiting.length
    // When the Activity feed was last in view; jobs that ended later are unseen (Model.unseenResults).
    // Starts at load time, so history from an earlier session is not news.
    property double seenAt: Date.now()
    readonly property var unseen: Model.unseenResults(root.jobs, root.seenAt)
    function markSeen() { root.seenAt = Date.now(); }
    // A job ended: `result` has the file helper's shape (see FileTools.jobFinished).
    signal jobFinished(string jobId, var result)

    function find(jobId) { return jobs.find(job => job.id === jobId) || null; }

    // spec: { toolId, actionId, label, options, inputs, timeoutMs, source }. Returns the job id.
    function start(spec) {
        const jobId = 'job-' + Date.now().toString(36) + '-' + (++serial);
        jobs = Model.prune(jobs.concat([Model.createJob(spec, jobId, Date.now())]), Date.now());
        pump();
        save();
        return jobId;
    }

    function pump() {
        if (!fileTools) return;
        for (const jobId of Model.startable(jobs)) {
            const job = find(jobId);
            jobs = Model.markRunning(jobs, jobId, Date.now());
            const requestId = fileTools.run(job.actionId, job.inputs.map(item => item.uri), job.options, undefined, job.timeoutMs);
            requestJobs = Object.assign({}, requestJobs, { [requestId]: jobId });
        }
    }

    function finish(jobId, result) {
        const job = find(jobId);
        if (!job || !Model.isActive(job)) return;
        jobs = Model.prune(Model.finishJob(jobs, jobId, result, Date.now()), Date.now());
        if (progress[jobId] !== undefined) {
            const left = Object.assign({}, progress);
            delete left[jobId];
            progress = left;
        }
        if (result && result.ok === true && result.text && ResultText.completeResultText(result)) copyText(result.text);
        notify(find(jobId));
        pump();
        save();
        jobFinished(jobId, result);
    }

    function cancel(jobId) {
        const job = find(jobId);
        if (!job) return;
        if (job.state === 'queued') {
            finish(jobId, { ok: false, cancelled: true, reason: 'Canceled' });
            return;
        }
        const requestId = Object.keys(requestJobs).find(key => requestJobs[key] === jobId);
        if (requestId && fileTools) fileTools.cancel(requestId);
    }
    function cancelAll() { for (const job of jobs.filter(Model.isActive)) cancel(job.id); }

    // Starts the same action over the same files again and drops the old row. Returns the new id.
    function retry(jobId) {
        const job = find(jobId);
        if (!job || Model.isActive(job)) return '';
        const spec = Model.rerunSpec(job);
        jobs = Model.removeJob(jobs, jobId);
        return start(spec);
    }
    function remove(jobId) { jobs = Model.removeJob(jobs, jobId); save(); }
    function clearFinished() { jobs = Model.clearFinished(jobs); save(); }

    // A job long enough that people turned to something else also ends in a notification.
    function notify(job) {
        if (!root.enabled || !Model.shouldNotify(job)) return;
        const notice = Model.finishedNotice(job, root.text || undefined, root.plural || undefined);
        if (!notice) return;
        Quickshell.execDetached(['notify-send', '--app-name=Pentad', '--icon=' + (notice.tone === 'error' ? 'dialog-error' : 'emblem-ok-symbolic'),
            '--', notice.title, notice.body]);
    }
    // A text result goes straight to the clipboard; its row copies it again on request.
    function copyText(value) {
        if (!enabled || typeof value !== 'string' || !value) return false;
        // Report only a fixed failure message, never the clipboard payload.
        let settled = false;
        const done = reply => {
            if (settled) return;
            settled = true;
            if (root.enabled && (!reply || reply.ok !== true)) {
                const message = 'Could not copy. Try again.';
                Quickshell.execDetached(['notify-send', '--app-name=Pentad', '--icon=dialog-error',
                    '--', root.text ? root.text(message) : message]);
            }
        };
        let started = false;
        try { started = typeof writeText === 'function' && writeText(value, done); }
        catch (error) { }
        if (!started) done({ ok: false });
        return started;
    }

    function save() {
        if (!enabled || !loaded) return;
        file.setText(JSON.stringify(Model.serializeJobs(jobs)));
    }

    property Connections results: Connections {
        target: root.fileTools
        function onJobProgress(requestId, fraction) {
            const jobId = root.requestJobs[requestId];
            if (jobId) root.progress = Object.assign({}, root.progress, { [jobId]: Model.progressFraction(fraction, root.progress[jobId]) });
        }
        function onJobFinished(requestId, result) {
            const jobId = root.requestJobs[requestId];
            if (!jobId) return;
            const next = Object.assign({}, root.requestJobs);
            delete next[requestId];
            root.requestJobs = next;
            root.finish(jobId, result);
        }
    }

    property FileView file: FileView {
        path: root.enabled ? root.stateRoot + '/jobs.json' : ''
        atomicWrites: true
        watchChanges: false
        printErrors: false
        onLoaded: {
            let parsed = null;
            try { parsed = JSON.parse(root.file.text()); } catch (error) { parsed = null; }
            // Jobs started before the file was read stay; they are newer than everything in it.
            const saved = Model.parseJobs(parsed, Date.now());
            const known = root.jobs.map(job => job.id);
            root.jobs = Model.prune(saved.filter(job => known.indexOf(job.id) < 0).concat(root.jobs), Date.now());
            root.loaded = true;
            root.save();
        }
        // No file yet: start empty.
        onLoadFailed: { root.loaded = true; root.save(); }
    }
}
