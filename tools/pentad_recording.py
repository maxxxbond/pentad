#!/usr/bin/env python3
"""Own a screen recording and its optional microphone, without changing audio routing."""

import argparse
import ctypes
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import tempfile
import time


class RecordingError(ValueError):
    def __init__(self, reason, message):
        super().__init__(message)
        self.reason = reason


def emit(event, **values):
    print(json.dumps({"event": event, **values}), flush=True)


def pactl(*arguments):
    result = subprocess.run(["pactl", *arguments], capture_output=True, timeout=2, check=True,
                            preexec_fn=parent_lifetime)
    if len(result.stdout) > 1024 * 1024:
        raise ValueError("The audio device list is too large")
    return result.stdout.decode("utf-8")


def sources():
    values = json.loads(pactl("--format=json", "list", "sources"))
    if not isinstance(values, list):
        raise ValueError("Invalid audio device list")
    return [value for value in values if isinstance(value, dict)
            and isinstance(value.get("name"), str) and value["name"]
            and len(value["name"]) <= 1024 and not any(ord(c) < 32 for c in value["name"])]


def microphones(values):
    return [{"id": value["name"], "label": str(value.get("description") or value["name"])[:256]}
            for value in values if value.get("monitor_of_sink") in (None, "n/a", 4294967295)
            and not value["name"].endswith(".monitor")]


def devices():
    capabilities = {"mixing": shutil.which("ffmpeg") is not None, "recorder": shutil.which("wf-recorder") is not None}
    try:
        inputs = microphones(sources())
    except (OSError, ValueError, subprocess.SubprocessError):
        return {**capabilities, "ok": False, "microphones": [], "defaultMicrophone": ""}
    try:
        default = pactl("get-default-source").strip() if inputs else ""
    except (OSError, ValueError, subprocess.SubprocessError):
        default = ""
    return {**capabilities, "ok": True, "microphones": inputs,
            "defaultMicrophone": default if any(value["id"] == default for value in inputs) else ""}


def audio_sources(mode, microphone):
    if mode == "none":
        return "", ""
    values = sources()
    names = {value["name"] for value in values}
    system = ""
    if mode in ("system", "both"):
        system = pactl("get-default-sink").strip() + ".monitor"
        if system not in names:
            raise RecordingError("record-audio-unavailable", "The system audio source is unavailable")
    mic = ""
    if mode in ("microphone", "both"):
        mic = microphone or pactl("get-default-source").strip()
        if mic not in {value["id"] for value in microphones(values)}:
            raise RecordingError("record-microphone-missing", "The selected microphone is unavailable. Choose a microphone and try again.")
    return system, mic


def recorder_command(path, geometry, output, source):
    command = ["wf-recorder"]
    if source:
        command.append("--audio=" + source)
    command.extend(["-o", output])
    if geometry:
        command.extend(["-g", geometry])
    return command + ["-f", str(path)]


def microphone_command(path, source):
    return ["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-f", "pulse",
            "-i", source, "-c:a", "pcm_s16le", str(path)]


def mix_command(video, microphone, destination, offset):
    filters = (f"[1:a]atrim=start={max(0, offset):.6f},asetpts=PTS-STARTPTS[mic];"
               "[0:a][mic]amix=inputs=2:duration=first:dropout_transition=0[audio]")
    return ["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-i", str(video),
            "-i", str(microphone), "-filter_complex", filters, "-map", "0:v:0", "-map", "[audio]",
            "-c:v", "copy", "-c:a", "aac", "-movflags", "+faststart", str(destination)]


def parent_lifetime():
    # Hyprland is Linux-only. Children also stop if the shell force-kills their supervisor.
    if ctypes.CDLL(None).prctl(1, signal.SIGTERM, 0, 0, 0) != 0 or os.getppid() == 1:
        os._exit(127)


def stop_all(processes):
    # Signal both recorders together so neither records extra audio while the other drains.
    for process in processes:
        if process.poll() is None:
            try:
                os.killpg(process.pid, signal.SIGINT)
            except ProcessLookupError:
                pass
    for process in processes:
        try:
            process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait(timeout=2)


def record(args):
    path = Path(args.path)
    if not path.is_absolute() or path.exists():
        raise ValueError("The recording path is invalid or already exists")
    if args.geometry is not None:
        area = re.fullmatch(r"(-?[0-9]{1,10}),(-?[0-9]{1,10}) ([1-9][0-9]{0,9})x([1-9][0-9]{0,9})", args.geometry)
        if not area:
            raise ValueError("The recording area is invalid")
        x, y, width, height = map(int, area.groups())
        if not all(-2**31 <= value < 2**31 for value in (x, y, width, height, x + width, y + height)):
            raise ValueError("The recording area is invalid")
    # wf-recorder reserves "interactive" as its unspecified output. Never pass it or omit -o,
    # even with a region: a different monitor may occupy those same coordinates now.
    if (not args.output or args.output.strip() != args.output or args.output == "interactive"
            or len(args.output) > 1024 or any(ord(c) < 32 or ord(c) == 127 for c in args.output)):
        raise ValueError("The recording output is invalid")
    if not shutil.which("wf-recorder"):
        raise RecordingError("record-recorder-missing", "Screen recording needs wf-recorder")
    if args.audio == "both" and not shutil.which("ffmpeg"):
        raise RecordingError("record-mixer-missing", "Recording system audio and a microphone together needs FFmpeg")
    stopped = False

    def request_stop(_signum, _frame):
        nonlocal stopped
        stopped = True

    for signum in (signal.SIGINT, signal.SIGTERM):
        signal.signal(signum, request_stop)
    system, microphone = audio_sources(args.audio, args.microphone)
    if stopped:
        raise ValueError("Recording cancelled")
    children = []
    mixed = args.audio == "both"
    # The video remains at its final path even if mixing fails. Preserve the microphone too.
    with tempfile.TemporaryDirectory(prefix=".pentad-recording-", dir=path.parent) as scratch:
        scratch = Path(scratch)
        mic_path = scratch / "microphone.wav"
        started = False
        complete = False
        with tempfile.TemporaryFile() as errors:
            def start(command):
                process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                           stderr=errors, start_new_session=True, preexec_fn=parent_lifetime)
                children.append(process)
                return process

            try:
                microphone_started = time.monotonic()
                if mixed:
                    start(microphone_command(mic_path, microphone))
                video_started = time.monotonic()
                video = start(recorder_command(path, args.geometry, args.output, system or microphone))
                deadline = time.monotonic() + 0.25
                next_device_check = time.monotonic() + 3
                while not stopped:
                    if any(child.poll() is not None for child in children):
                        raise ValueError("A recorder stopped unexpectedly. Check the recording devices and try again.")
                    now = time.monotonic()
                    if not started and now >= deadline:
                        emit("started", path=str(path))
                        started = True
                    if args.audio != "none" and now >= next_device_check:
                        current = {value["name"] for value in sources()}
                        if any(source and source not in current for source in (system, microphone)):
                            raise ValueError("A recording audio device was disconnected")
                        next_device_check = time.monotonic() + 3
                    time.sleep(0.05)
                stop_all(children)
                if not started:
                    raise ValueError("Recording cancelled")
                if video.returncode != 0 or not path.is_file() or path.stat().st_size == 0:
                    raise ValueError("The screen recorder could not save the recording")
                if mixed:
                    if children[0].returncode not in (0, 255) or not mic_path.is_file() or mic_path.stat().st_size == 0:
                        raise ValueError("The microphone recorder could not save its audio")
                    emit("finalizing")
                    merged = scratch / "mixed.mp4"
                    muxer = start(mix_command(path, mic_path, merged, video_started - microphone_started))
                    try:
                        code = muxer.wait(timeout=90)
                    except subprocess.TimeoutExpired as error:
                        raise ValueError("Combining the recording audio timed out") from error
                    if code != 0 or not merged.is_file() or merged.stat().st_size == 0:
                        raise ValueError("The recording audio could not be combined")
                    os.replace(merged, path)
                complete = True
                emit("finished", path=str(path))
            finally:
                stop_all(children)
                if not complete and mic_path.is_file() and mic_path.stat().st_size:
                    recovered = path.with_name(path.stem + "-" + scratch.name + ".microphone.wav")
                    shutil.move(mic_path, recovered)
                    emit("recovered", path=str(recovered))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("devices")
    capture = commands.add_parser("record")
    capture.add_argument("--path", required=True)
    capture.add_argument("--audio", choices=("none", "system", "microphone", "both"), default="system")
    capture.add_argument("--microphone", default="")
    capture.add_argument("--geometry")
    capture.add_argument("--output", required=True)
    args = parser.parse_args(argv)
    try:
        if args.command == "devices":
            print(json.dumps(devices()), flush=True)
        else:
            record(args)
        return 0
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        message = str(error) if isinstance(error, ValueError) else "Recording failed. Check the audio service and required programs."
        emit("error", reason=getattr(error, "reason", "unavailable"), message=message)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
