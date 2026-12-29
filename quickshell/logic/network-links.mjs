// Display state and recovery actions for the ordinary host daemon. Never infer
// permission or expose arbitrary commands/links from the helper's output.
export function tailFailure(tail, actionError) {
    return actionError || tail?.reason || "";
}

const messages = Object.freeze({
    "not-installed": "Tailscale is not installed.",
    "daemon-stopped": "The Tailscale service is not running.",
    "daemon-unavailable": "Could not reach the Tailscale daemon.",
    "needs-operator": "Tailscale needs permission to manage the system service.",
    "login-required": "Sign in to your Tailscale network.",
    "login-link-unavailable": "Could not obtain an official Tailscale sign-in link. Sign in from the terminal.",
    "authorization-denied": "Administrator authorization was cancelled or denied.",
    "no-polkit": "Administrator authorization is unavailable.",
    "unknown-node": "That exit node is no longer available.",
    "timeout": "The Tailscale request timed out.",
    "invalid-status": "Tailscale returned an unreadable status.",
    "service-state-changed": "The service state changed. Check again.",
    "unavailable": "Tailscale is unavailable.",
    "io": "Could not read Tailscale status.",
    "failed": "Tailscale could not apply the change.",
    "invalid-request": "The Tailscale request is invalid."
});

export function tailMessage(reason) {
    return messages[reason] || "Tailscale could not apply the change.";
}

export function knownLogin(url) {
    return typeof url === "string" && /^https:\/\/login\.tailscale\.com\/a\/[A-Za-z0-9._~-]+$/.test(url);
}

export function recovery(tail, failure) {
    const reason = tailFailure(tail, failure);
    if (reason === "not-installed") return "install-guide";
    if (reason === "daemon-stopped" && tail?.canStart === true) return "start-service";
    if (reason === "needs-operator" && tail?.canGrant === true) return "grant-operator";
    if (reason === "authorization-denied") {
        if (tail?.reason === "daemon-stopped" && tail?.canStart === true) return "start-service";
        // An authorization attempt may be cancelled; offer only the explicit
        // repair still supported by the fresh daemon diagnosis.
        if (tail?.canGrant === true) return "grant-operator";
    }
    if (reason === "login-link-unavailable" && !knownLogin(tail?.authUrl)) return "login-guide";
    if (tail?.state === "NeedsLogin") return knownLogin(tail.authUrl) ? "sign-in" : "up";
    if (tail?.state === "NeedsMachineAuth") return "check";
    if (reason === "needs-operator" || reason === "daemon-stopped") return "setup-guide";
    return reason ? "check" : "";
}

export function recoveryLabel(action) {
    return ({ "install-guide": "Install guide", "start-service": "Start service",
        "grant-operator": "Allow management", "sign-in": "Sign in", "up": "Sign in",
        "check": "Check again", "setup-guide": "Setup guide", "login-guide": "Sign-in guide" })[action] || "";
}
