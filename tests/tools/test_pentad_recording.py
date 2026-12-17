import importlib.util
import json
import math
import os
from pathlib import Path
import select
import shutil
import signal
import struct
import subprocess
import tempfile
import time
import unittest
import wave


HELPER = Path(__file__).resolve().parents[2] / "tools/pentad_recording.py"
SPEC = importlib.util.spec_from_file_location("pentad_recording", HELPER)
recording = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(recording)

FAKE = (HELPER.parents[1] / "tests/fixtures/recording-program.py").read_text()


class RecordingSessionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="pentad-recording-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for name in ("pactl", "wf-recorder", "ffmpeg"):
            file = self.bin / name
            file.write_text(FAKE)
            file.chmod(0o700)
        self.env = {"PATH": str(self.bin), "HOME": str(self.root), "FAKE_RECORDING_ROOT": str(self.root),
                    "LANG": "C.UTF-8"}
        self.processes = []
        self.addCleanup(self.cleanup_processes)

    def cleanup_processes(self):
        for process in self.processes:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=7)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=3)
            process.stdout.close()
            process.stderr.close()

    def start(self, mode, geometry="0,0 320x200", **options):
        path = self.root / (mode + ".mp4")
        output = options.pop("output", "DP-2")
        command = ["/usr/bin/python3", "-I", str(HELPER), "record", "--path", str(path),
                   "--audio", mode, "--output=" + output, "--geometry=" + geometry]
        for key, value in options.items():
            command.extend(["--" + key, value])
        process = subprocess.Popen(command, env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   text=True, bufsize=1)
        self.processes.append(process)
        return process, path

    def event(self, process):
        self.assertTrue(select.select([process.stdout], [], [], 7)[0], "recording helper did not answer")
        line = process.stdout.readline()
        self.assertTrue(line, process.stderr.read() if process.poll() is not None else "no event")
        return json.loads(line)

    def finish(self, process):
        process.send_signal(signal.SIGINT)
        output, error = process.communicate(timeout=10)
        events = [json.loads(line) for line in output.splitlines()]
        self.assertEqual(process.returncode, 0, error + output)
        self.assertEqual(events[-1]["event"], "finished")
        for file in self.root.glob("*.pid"):
            with self.assertRaises(ProcessLookupError):
                os.kill(int(file.read_text()), 0)
        self.assertFalse(list(self.root.glob(".pentad-recording-*")))
        return events

    def calls(self, program):
        return [args[1:] for args in map(json.loads, (self.root / "calls").read_text().splitlines()) if args[0] == program]

    def test_all_audio_modes_start_stop_and_leave_no_children(self):
        for mode, source in (("none", None), ("system", "speakers.monitor"), ("microphone", "mic ; $(literal)"), ("both", "speakers.monitor")):
            with self.subTest(mode=mode):
                process, path = self.start(mode)
                self.assertEqual(self.event(process)["event"], "started")
                self.finish(process)
                self.assertTrue(path.is_file())
                args = self.calls("wf-recorder")[-1]
                if source:
                    self.assertIn("--audio=" + source, args)
                else:
                    self.assertFalse(any(arg.startswith("--audio") for arg in args))
                if mode == "both":
                    self.assertIn("mic ; $(literal)", self.calls("ffmpeg")[-2])
                    self.assertIn("-filter_complex", self.calls("ffmpeg")[-1])

    def test_full_screen_keeps_the_output_as_one_argument(self):
        path = self.root / "screen.mp4"
        process = subprocess.Popen(["/usr/bin/python3", "-I", str(HELPER), "record", "--path", str(path),
                                    "--audio", "none", "--output", "display ; literal"], env=self.env,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, bufsize=1)
        self.processes.append(process)
        self.assertEqual(self.event(process)["event"], "started")
        self.finish(process)
        self.assertEqual(self.calls("wf-recorder")[-1][:2], ["-o", "display ; literal"])

    def test_area_on_a_monitor_with_negative_coordinates(self):
        process, _ = self.start("none", geometry="-1920,-200 800x600")
        self.assertEqual(self.event(process)["event"], "started")
        self.finish(process)
        self.assertEqual(self.calls("wf-recorder")[-1][:4], ["-o", "DP-2", "-g", "-1920,-200 800x600"])

    def test_invalid_area_or_unspecified_output_does_not_start_full_screen(self):
        for geometry, output in (("", "DP-2"), ("1,1 0x9", "DP-2"), ("0,0 4294967296x9", "DP-2"),
                                 ("0,0 8x9", "interactive"), ("0,0 8x9", "")):
            with self.subTest(geometry=geometry, output=output):
                process, path = self.start("none", geometry=geometry, output=output)
                self.assertEqual(self.event(process)["event"], "error")
                self.assertEqual(process.wait(timeout=3), 1)
                self.assertFalse(path.exists())
        self.assertFalse((self.root / "calls").exists())

    def test_missing_microphone_fails_without_falling_back(self):
        process, path = self.start("microphone", microphone="removed-mic")
        error = self.event(process)
        self.assertEqual(error["reason"], "record-microphone-missing")
        self.assertEqual(process.wait(timeout=3), 1)
        self.assertFalse(path.exists())
        self.assertEqual(self.calls("wf-recorder"), [])

    def test_missing_optional_programs_are_reported_and_silent_video_still_works(self):
        (self.bin / "pactl").unlink()
        process, path = self.start("system")
        self.assertEqual(self.event(process)["event"], "error")
        self.assertEqual(process.wait(timeout=3), 1)
        (self.bin / "ffmpeg").unlink()
        process, _ = self.start("both")
        self.assertIn("FFmpeg", self.event(process)["message"])
        self.assertEqual(process.wait(timeout=3), 1)
        process, _ = self.start("none")
        self.assertEqual(self.event(process)["event"], "started")
        self.finish(process)

    def test_early_failure_stops_the_other_recorder_and_allows_retry(self):
        (self.root / "fail-start").touch()
        process, path = self.start("both")
        self.assertEqual(self.event(process)["event"], "error")
        self.assertEqual(process.wait(timeout=7), 1)
        self.assertFalse(path.exists())
        (self.root / "fail-start").unlink()
        process, _ = self.start("both")
        self.assertEqual(self.event(process)["event"], "started")
        self.finish(process)

    def test_mix_failure_preserves_video_and_microphone(self):
        (self.root / "fail-mix").touch()
        process, path = self.start("both")
        self.assertEqual(self.event(process)["event"], "started")
        process.send_signal(signal.SIGTERM)
        output, error = process.communicate(timeout=10)
        self.assertEqual(process.returncode, 1, error)
        self.assertTrue(path.is_file())
        self.assertTrue(list(self.root.glob("*.microphone.wav")))
        self.assertIn('"event": "recovered"', output)
        self.assertIn('"event": "error"', output)

    def test_disconnected_microphone_stops_instead_of_switching_inputs(self):
        process, path = self.start("both")
        self.assertEqual(self.event(process)["event"], "started")
        (self.root / "removed").touch()
        output, error = process.communicate(timeout=10)
        self.assertEqual(process.returncode, 1, error)
        self.assertIn("disconnected", output)
        self.assertTrue(path.is_file())
        self.assertTrue(list(self.root.glob("*.microphone.wav")))
        self.assertEqual(len(self.calls("wf-recorder")), 1)

    def test_device_list_excludes_monitors_and_reports_unavailable_service(self):
        command = ["/usr/bin/python3", "-I", str(HELPER), "devices"]
        result = subprocess.run(command, env=self.env, capture_output=True, text=True, timeout=5, check=True)
        data = json.loads(result.stdout)
        self.assertEqual(data["microphones"], [{"id": "mic ; $(literal)", "label": "USB microphone"}])
        self.assertEqual(data["defaultMicrophone"], "mic ; $(literal)")
        self.assertTrue(data["recorder"])
        (self.root / "removed").touch()
        result = subprocess.run(command, env=self.env, capture_output=True, text=True, timeout=5, check=True)
        self.assertEqual(json.loads(result.stdout)["defaultMicrophone"], "")
        (self.bin / "pactl").unlink()
        result = subprocess.run(command, env=self.env, capture_output=True, text=True, timeout=5, check=True)
        self.assertFalse(json.loads(result.stdout)["ok"])


@unittest.skipUnless(shutil.which("ffmpeg"), "FFmpeg is not installed")
class AudioMixTests(unittest.TestCase):
    def test_real_mix_contains_both_tones_and_preserves_video(self):
        with tempfile.TemporaryDirectory(prefix="pentad-audio-mix-") as temp:
            root = Path(temp)
            video, microphone, output, wav = [root / name for name in ("video.mp4", "microphone.wav", "mixed.mp4", "mixed.wav")]
            def ffmpeg(*args):
                subprocess.run(["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", *map(str, args)],
                               check=True, timeout=15, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            ffmpeg("-f", "lavfi", "-i", "color=size=64x64:rate=10:duration=1", "-f", "lavfi", "-i",
                   "sine=frequency=400:duration=1", "-c:v", "mpeg4", "-c:a", "aac", video)
            ffmpeg("-f", "lavfi", "-i", "sine=frequency=1000:duration=1.1", microphone)
            subprocess.run(recording.mix_command(video, microphone, output, 0.1), check=True,
                           timeout=15, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            ffmpeg("-i", output, "-map", "0:a:0", "-ac", "1", "-ar", "8000", wav)
            with wave.open(str(wav)) as audio:
                samples = struct.unpack('<' + 'h' * audio.getnframes(), audio.readframes(audio.getnframes()))
            def energy(frequency):
                real = sum(value * math.cos(2 * math.pi * frequency * i / 8000) for i, value in enumerate(samples))
                imag = sum(value * math.sin(2 * math.pi * frequency * i / 8000) for i, value in enumerate(samples))
                return real * real + imag * imag
            for tone in (400, 1000):
                self.assertGreater(energy(tone), 100 * energy(1700))
            ffmpeg("-i", output, "-map", "0:v:0", "-f", "null", "-")


if __name__ == "__main__":
    unittest.main()
