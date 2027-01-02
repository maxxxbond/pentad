// Compatibility entry point for the Shell. The implementation is the offline
// Pentad Core snapshot pinned in core/worker-v1.json; update the owner first.
export {
  WORKER_PROTOCOL, WORKER_REQUEST_LIMIT, WORKER_HELLO_TIMEOUT_MS, WORKER_BACKOFF_MS,
  WORKER_CRASH_LIMIT, WORKER_CRASH_WINDOW_MS, WORKER_RECOVERY_MS,
  WORKER_DEFAULT_TIMEOUT_MS, WORKER_LLM_TIMEOUT_MS, WORKER_OPS,
  canFallbackFileRun, defaultTimeoutMs, encodeRequest, utf8Length, encodeCancel,
  encodeShutdown, decodeLine, backoffMs, WorkerClient,
} from './core/worker-v1.mjs';
