import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("pentad_camera", ROOT / "tools/pentad_camera.py")
camera = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = camera
SPEC.loader.exec_module(camera)


class HolderTests(unittest.TestCase):
    def fake_proc(self, root, pid, name, binary, targets):
        entry = Path(root) / str(pid)
        (entry / "fd").mkdir(parents=True)
        (entry / "comm").write_text(name + "\n")
        os.symlink("/usr/bin/" + binary, entry / "exe")
        for index, target in enumerate(targets):
            os.symlink(target, entry / "fd" / str(index))

    def test_processes_holding_a_camera_are_listed_once(self):
        with tempfile.TemporaryDirectory() as root:
            self.fake_proc(root, 40, "firefox", "firefox", ["/dev/null", "/dev/video0", "/dev/video1"])
            self.fake_proc(root, 12, "pipewire", "pipewire", ["/dev/video0"])
            self.fake_proc(root, 77, "bash", "bash", ["/dev/pts/1"])
            (Path(root) / "self").mkdir()
            found = camera.holders(["/dev/video0", "/dev/video1"], Path(root))
            self.assertEqual(found, [{"pid": 12, "binary": "pipewire", "name": "pipewire"},
                                     {"pid": 40, "binary": "firefox", "name": "firefox"}])

    def test_no_cameras_or_no_proc_give_no_holders(self):
        self.assertEqual(camera.holders([]), [])
        self.assertEqual(camera.holders(["/dev/video0"], Path("/nonexistent-proc")), [])

    def test_report_and_unknown_operation(self):
        self.assertEqual(json.loads(camera.report([])), {"holders": []})
        out = io.StringIO()
        old, sys.stdout = sys.stdout, out
        try:
            self.assertEqual(camera.main(["x", "nope"]), 2)
        finally:
            sys.stdout = old
        self.assertEqual(json.loads(out.getvalue())["reason"], "unknown-operation")


if __name__ == "__main__":
    unittest.main()
