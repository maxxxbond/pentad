"""Original, bounded greetd IPC implementation. No Qt or PAM dependency."""
from __future__ import annotations

import json
import struct
from dataclasses import dataclass

MAX_FRAME = 65536
MAX_ANSWER = 4096


class ProtocolError(ValueError):
    pass


def encode(message: dict) -> bytes:
    try:
        body = json.dumps(message, ensure_ascii=False, separators=(",", ":"), allow_nan=False).encode("utf-8")
    except (ValueError, UnicodeError, TypeError) as exc:
        raise ProtocolError("Invalid IPC request") from exc
    if not 0 < len(body) <= MAX_FRAME:
        raise ProtocolError("IPC request too large")
    return struct.pack("=I", len(body)) + body


def unique_object(pairs):
    out = {}
    for key, value in pairs:
        if key in out:
            raise ProtocolError("Duplicate response field")
        out[key] = value
    return out


class Frames:
    def __init__(self):
        self.buffer = bytearray()

    def feed(self, chunk: bytes) -> list[dict]:
        self.buffer.extend(chunk)
        frames = []
        while len(self.buffer) >= 4:
            size = struct.unpack_from("=I", self.buffer)[0]
            if not 0 < size <= MAX_FRAME:
                self.buffer.clear()
                raise ProtocolError("Invalid IPC frame size")
            if len(self.buffer) < 4 + size:
                break
            payload = bytes(self.buffer[4:4 + size])
            del self.buffer[:4 + size]
            try:
                message = json.loads(payload.decode("utf-8"), object_pairs_hook=unique_object)
            except (UnicodeError, ValueError, RecursionError) as exc:
                self.buffer.clear()
                raise ProtocolError("Invalid IPC response") from exc
            if not isinstance(message, dict):
                raise ProtocolError("IPC response must be an object")
            frames.append(message)
        if len(self.buffer) > MAX_FRAME + 4:
            raise ProtocolError("IPC buffer overflow")
        return frames


@dataclass(frozen=True)
class Session:
    id: str
    label: str
    command: tuple[str, ...]
    environment: tuple[str, ...] = ()


def prompt_text(value) -> str:
    if not isinstance(value, str) or len(value) > 4000:
        raise ProtocolError("Invalid PAM message")
    # Render plaintext only. Strip terminal/control and bidi override characters;
    # normal spaces/newlines and all languages are retained.
    return "".join(c for c in value if c in ("\n", "\t") or (c.isprintable() and c not in "\u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069"))


class Login:
    """One configuring session at a time; only greetd success can schedule a launch."""
    def __init__(self, send, changed, revalidate, started, allow_empty=False):
        self.send, self.changed, self.revalidate, self.started = send, changed, revalidate, started
        self.allow_empty = allow_empty
        self.state = "disconnected"
        self.question = ""
        self.notice = ""
        self.inflight = ""
        self.user = ""
        self.session = None
        self.cancel_requested = False
        self.cleanup_after_auth_error = False
        self.prompt_serial = 0

    def change(self, state, question="", notice=None):
        self.state, self.question = state, question
        if notice is not None:
            self.notice = notice
        self.prompt_serial += 1
        self.changed()

    def connected(self):
        if self.state == "disconnected":
            self.change("idle", notice="")

    def request(self, kind, **fields):
        if self.inflight:
            raise ProtocolError("Overlapping greetd request")
        self.inflight = kind
        self.send({"type": kind, **fields})

    def begin(self, username: str, selected: Session):
        if self.state != "idle" or self.inflight or not selected:
            return False
        self.user, self.session = username, selected
        self.cancel_requested = False
        self.cleanup_after_auth_error = False
        self.change("waiting", notice="")
        self.request("create_session", username=username)
        return True

    def answer(self, answer: str | None, serial: int):
        # UI callbacks from a removed field cannot answer a later prompt.
        if self.inflight or serial != self.prompt_serial:
            return False
        if self.state in ("secret", "visible"):
            if not isinstance(answer, str) or "\0" in answer:
                return False
            if len(answer.encode("utf-8", errors="replace")) > MAX_ANSWER:
                return False
            if not answer and not self.allow_empty:
                return False
            self.change("waiting")
            try:
                self.request("post_auth_message_response", response=answer)
            finally:
                # The UI clears its buffer before submission; Python/Qt strings are not
                # guaranteed zeroisable. Do not retain, log, or persist the answer here.
                answer = None
            return True
        if self.state in ("info", "error_message") and answer is None:
            self.change("waiting")
            self.request("post_auth_message_response")
            return True
        return False

    def cancel(self):
        if self.state in ("idle", "disconnected", "fatal", "started", "starting", "cancelling"):
            return False
        self.cancel_requested = True
        if not self.inflight:
            self.begin_cancel("Cancelled")
        else:
            # greetd has no request IDs. Consume the outstanding reply first.
            self.change("waiting", notice="Cancelling after the login service responds…")
        return True

    def begin_cancel(self, notice, auth_error=False):
        self.cleanup_after_auth_error = auth_error
        self.cancel_requested = False
        self.change("cancelling", notice=notice)
        self.request("cancel_session")

    def receive(self, message):
        if not self.inflight or self.state in ("fatal", "started", "disconnected"):
            raise ProtocolError("Unexpected greetd reply")
        request = self.inflight
        self.inflight = ""
        kind = message.get("type")
        if kind not in ("success", "error", "auth_message"):
            raise ProtocolError("Unknown greetd reply")
        if kind == "error" and message.get("error_type") not in ("error", "auth_error"):
            raise ProtocolError("Unknown greetd error")
        if request == "cancel_session":
            if kind not in ("success", "error"):
                raise ProtocolError("Unexpected cancellation reply")
            # A normal error after cancellation can mean the PAM worker already exited.
            # Do not silently retry after an explicit failed cleanup except the ordinary
            # no-session/worker-gone cases (new attempt still requires user action).
            self.user, self.session = "", None
            if kind == "error" and not self.cleanup_after_auth_error:
                self.change("fatal", notice="Login cleanup could not be confirmed. Use a recovery console.")
            else:
                self.change("idle")
            return
        if request == "start_session":
            if kind == "success":
                self.change("started", notice="")
                self.started(self.user, self.session)
                return
            if kind == "error":
                self.begin_cancel("The selected session could not be started.")
                return
            raise ProtocolError("Unexpected session launch reply")
        if self.cancel_requested:
            self.begin_cancel("Cancelled")
            return
        if kind == "error":
            notice = "Sign-in failed. Try again." if message["error_type"] == "auth_error" else "Login service could not continue."
            # Server descriptions can contain PAM/account data; never log or display them.
            self.begin_cancel(notice, auth_error=message["error_type"] == "auth_error")
            return
        if kind == "auth_message":
            style = message.get("auth_message_type")
            if style not in ("secret", "visible", "info", "error"):
                raise ProtocolError("Unknown PAM prompt")
            state = "error_message" if style == "error" else style
            self.change(state, prompt_text(message.get("auth_message")), "")
            return
        # The authenticated user selected a trusted installed session. Recheck that exact
        # identity before scheduling; no command or environment comes from a UI string.
        if not self.session or not self.revalidate(self.user, self.session):
            self.begin_cancel("The selected user or session changed. Choose again.")
            return
        self.change("starting", notice="")
        self.request("start_session", cmd=list(self.session.command), env=list(self.session.environment))

    def fail(self):
        self.inflight, self.user, self.session = "", "", None
        self.cancel_requested = False
        self.change("fatal", notice="Login service unavailable. Switch to a recovery console.")
