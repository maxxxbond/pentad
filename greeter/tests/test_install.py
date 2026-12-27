"""Standalone staging cannot mutate display manager state or install services."""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

GREETER=Path(__file__).resolve().parents[1]

class StagingTest(unittest.TestCase):
    def test_isolated_stage_only(self):
        with tempfile.TemporaryDirectory() as td:
            stage=Path(td)/"stage";stage.mkdir()
            env=dict(os.environ,DESTDIR=str(stage))
            completed=subprocess.run([str(GREETER/"install.sh")],env=env,check=True,capture_output=True,text=True,timeout=20)
            self.assertIn("Existing login service is unchanged",completed.stdout)
            self.assertTrue((stage/"usr/bin/pentad-greeter").is_file())
            self.assertTrue((stage/"usr/bin/pentad-greeter-session").is_file())
            self.assertTrue((stage/"usr/bin/pentad-greeter-sync").is_file())
            self.assertTrue((stage/"usr/lib/pentad-greeter/pentad-greeter-appearance-helper").is_file())
            self.assertTrue((stage/"usr/share/licenses/pentad-greeter/LICENSE").is_file())
            self.assertTrue((stage/"usr/share/licenses/pentad-greeter/geist-OFL-1.1.txt").is_file())
            self.assertTrue((stage/"usr/share/licenses/pentad-greeter/material-symbols-Apache-2.0.txt").is_file())
            self.assertFalse((stage/"etc").exists())
            self.assertFalse((stage/"var").exists())
            self.assertFalse((stage/"usr/lib/systemd").exists())
            self.assertEqual(list(stage.iterdir()),[stage/"usr"])
if __name__=="__main__":unittest.main()
