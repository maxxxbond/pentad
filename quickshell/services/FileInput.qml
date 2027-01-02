import QtQuick
import '../logic/worker-protocol.mjs' as Protocol

QtObject {
    id: root
    required property string helperPath
    property var worker: null
    property int serial: 0
    property var requests: ({})
    signal commandFinished(string requestId, var result)
    property Component requestFactory: Component { FileInputRequest {} }
    readonly property int deadlineMs: 8000

    function readUris(uris, maxBytes) {
        const requestId = 'file-input-' + (++serial);
        const payload = { uris: uris, maxBytes: maxBytes };
        const job = { payload, started: Date.now(), workerId: null, helper: null };
        requests = Object.assign({}, requests, { [requestId]: job });
        // Do not pay a worker cold start or queue behind a long job. Legacy
        // workers and selections larger than the bounded frame use the same helper.
        const eligible = Number.isInteger(maxBytes) && maxBytes > 0 && maxBytes <= 524288
            && Protocol.utf8Length(JSON.stringify(payload)) <= 524288;
        if (eligible && worker && typeof worker.acceptsInteractive === 'function' && worker.acceptsInteractive('file.input')) {
            job.workerId = worker.request('file.input', payload, {timeoutMs: deadlineMs,
                onResult: result => root.workerFinished(requestId, result)});
        } else runHelper(requestId, job);
        return requestId;
    }

    function runHelper(requestId, job) {
        if (requests[requestId] !== job) return;
        const remaining = deadlineMs - Math.max(0, Date.now() - job.started);
        job.workerId = null;
        if (remaining <= 0) {
            finish(requestId, {ok:false, reason:'Local file read timed out.'});
            return;
        }
        const request = requestFactory.createObject(root, {
            helperPath: helperPath, payload: job.payload, timeoutMs: remaining
        });
        if (!request) {
            Qt.callLater(() => root.finish(requestId, {ok:false, reason:'Could not create local file reader.'}));
            return;
        }
        job.helper = request;
        request.completed.connect(function(result) {
            root.finish(requestId, result);
            if (!request.running) request.destroy();
        });
        request.running = true;
    }

    function workerFinished(requestId, result) {
        const job = requests[requestId];
        if (!job || job.workerId === null) return;
        const value = result?.ok === true ? result.value : null;
        // Only a client-proven unsent request or the reader's explicit frame
        // refusal may use the original read-only helper. No retry on cancel,
        // timeout, sent-worker loss or arbitrary/malformed result.
        if (Protocol.canFallbackFileRun(result) || (value && Object.keys(value).length === 1
                && ['reader-size', 'reader-unavailable'].includes(value.fallback))) {
            runHelper(requestId, job);
            return;
        }
        if (result?.ok === true && value?.ok === true && Array.isArray(value.items)) {
            finish(requestId, value);
        } else if (result?.ok === true && value?.ok === false && typeof value.reason === 'string') {
            finish(requestId, value);
        } else {
            const reason = result?.reason === 'cancelled' ? 'File read cancelled.'
                : result?.reason === 'timeout' ? 'Local file read timed out.'
                : 'Could not read selected file.';
            finish(requestId, {ok:false, reason});
        }
    }

    function finish(requestId, result) {
        if (!requests[requestId]) return;
        const next = Object.assign({}, requests);
        delete next[requestId];
        requests = next;
        commandFinished(requestId, result);
    }

    function cancel(requestId) {
        const job = requests[requestId];
        if (!job) return;
        if (job.helper) job.helper.cancel();
        else {
            const workerId = job.workerId;
            finish(requestId, {ok:false, reason:'File read cancelled.'});
            if (workerId !== null && worker) worker.cancel(workerId);
        }
    }
}
