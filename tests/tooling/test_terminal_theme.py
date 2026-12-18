import importlib.util
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("pentad_terminal_theme", ROOT / "tools/pentad_terminal_theme.py")
terminal = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = terminal
SPEC.loader.exec_module(terminal)

MARK = terminal.MARK


def files(tag="a"):
    return {"kitty": {name: f"{MARK}\nbackground #{tag * 6}\n" for name in terminal.KITTY_FILES},
            "fish": f"{MARK}\n# name: Pentad\n[dark]\nfish_color_normal {tag * 6}\n"}


class TerminalThemeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.home = Path(self.temp.name)
        self.config = self.home / ".config"
        (self.config / "kitty").mkdir(parents=True)
        (self.config / "fish").mkdir(parents=True)
        self.env = {"HOME": str(self.home), "PATH": "/nonexistent"}
        self.signals = []

    def tearDown(self):
        self.temp.cleanup()

    def apply(self, data):
        return terminal.apply(data, self.env, signal_kitty=self.signals.append, find_kitty=lambda: [4242])

    def test_writes_kitty_auto_themes_and_the_fish_theme_then_reloads_kitty(self):
        result = self.apply(files())
        self.assertTrue(result["ok"])
        self.assertEqual((self.config / "kitty/dark-theme.auto.conf").read_text(), files()["kitty"]["dark"])
        self.assertTrue((self.config / "kitty/no-preference-theme.auto.conf").is_file())
        self.assertEqual((self.config / "fish/themes/pentad.theme").read_text(), files()["fish"])
        hook = (self.config / "fish/conf.d/pentad-theme.fish").read_text()
        self.assertIn("fish_config theme choose pentad --no-override", hook)
        self.assertEqual(self.signals, [[4242]])

    def test_writes_pentads_kitty_conf_without_colours_and_keeps_the_users_own(self):
        self.apply(files())
        conf = (self.config / "kitty/kitty.conf").read_text()
        self.assertTrue(conf.startswith(MARK + "\n"))
        self.assertIn('font_family JetBrainsMono Nerd Font', conf)
        self.assertIn("window_padding_width", conf)
        # Colours belong to the theme files, which follow the light or dark theme.
        self.assertNotRegex(conf, r"(?m)^(foreground|background|color\d+) ")
        own = self.config / "kitty/kitty.conf"
        own.write_text("font_size 14\n")
        result = self.apply(files("b"))
        self.assertEqual(own.read_text(), "font_size 14\n")
        self.assertIn(str(own), result["kept"])

    def test_unchanged_text_writes_nothing_and_does_not_signal(self):
        self.apply(files())
        self.signals.clear()
        result = self.apply(files())
        self.assertEqual(result["written"], [])
        self.assertEqual(self.signals, [])
        result = self.apply(files("b"))
        self.assertIn(str(self.config / "kitty/light-theme.auto.conf"), result["written"])
        self.assertEqual(self.signals, [[4242]])

    def test_keeps_files_the_user_owns(self):
        own = self.config / "kitty/dark-theme.auto.conf"
        own.write_text("background #123456\n")
        target = self.home / "dotfiles-light.conf"
        target.write_text(f"{MARK}\nmine\n")
        os.symlink(target, self.config / "kitty/light-theme.auto.conf")
        result = self.apply(files())
        self.assertEqual(own.read_text(), "background #123456\n")
        self.assertEqual(target.read_text(), f"{MARK}\nmine\n")
        self.assertIn(str(own), result["kept"])
        self.assertIn(str(self.config / "kitty/light-theme.auto.conf"), result["kept"])

    def test_skips_programs_that_are_neither_installed_nor_configured(self):
        (self.config / "fish").rmdir()
        self.apply(files())
        self.assertFalse((self.config / "fish").exists())
        self.assertTrue((self.config / "kitty/dark-theme.auto.conf").exists())

    def test_rejects_payloads_without_the_mark_or_with_missing_files(self):
        self.assertFalse(terminal.valid({"kitty": {"dark": "x"}, "fish": "y"}))
        broken = files()
        broken["fish"] = "fish_color_normal fff\n"
        self.assertFalse(terminal.valid(broken))
        self.assertTrue(terminal.valid(files()))
        self.assertEqual(terminal.main(["x", "not json"], self.env), 2)
        self.assertEqual(terminal.main(["x", json.dumps(broken)], self.env), 2)


    def test_writes_fastfetch_with_the_json_mark_and_keeps_the_users_own(self):
        data = files()
        data["fastfetch"] = terminal.JSON_MARK + "\n{}\n"
        (self.config / "fastfetch").mkdir()
        self.apply(data)
        target = self.config / "fastfetch/config.jsonc"
        self.assertEqual(target.read_text(), data["fastfetch"])
        target.write_text('{"logo": "arch"}\n')
        result = self.apply(data)
        self.assertEqual(target.read_text(), '{"logo": "arch"}\n')
        self.assertIn(str(target), result["kept"])
        data["fastfetch"] = "{}\n"
        self.assertFalse(terminal.valid(data))

    def test_writes_foot_theme_and_conf_then_switches_running_foots(self):
        (self.config / "foot").mkdir()
        switched = []
        data = files()
        data["foot"] = {"theme": f"{MARK}\ninitial-color-theme=light\n", "appearance": "light"}
        terminal.apply(data, self.env, signal_kitty=self.signals.append, find_kitty=lambda: [4242],
                       signal_foot=lambda pids, look: switched.append((pids, look)), find_foot=lambda: [77])
        self.assertEqual((self.config / "foot/pentad-theme.ini").read_text(), data["foot"]["theme"])
        conf = (self.config / "foot/foot.ini").read_text()
        self.assertTrue(conf.startswith(MARK + "\n"))
        # The include comes last so Pentad's colours are not overridden by the alpha sections above it.
        self.assertTrue(conf.rstrip().endswith("include=~/.config/foot/pentad-theme.ini"))
        self.assertEqual(switched, [([77], "light")])
        # Nothing changed: no signal. The user's own foot.ini stays.
        own = self.config / "foot/foot.ini"
        own.write_text("[main]\nfont=monospace:size=12\n")
        switched.clear()
        result = terminal.apply(data, self.env, signal_foot=lambda pids, look: switched.append(look), find_foot=lambda: [77],
                                signal_kitty=lambda pids: None, find_kitty=lambda: [])
        self.assertEqual(switched, [])
        self.assertEqual(own.read_text(), "[main]\nfont=monospace:size=12\n")
        self.assertIn(str(own), result["kept"])

    def test_foot_is_skipped_when_absent_and_its_payload_is_checked(self):
        data = files()
        data["foot"] = {"theme": f"{MARK}\n", "appearance": "dark"}
        self.apply(data)
        self.assertFalse((self.config / "foot").exists())
        self.assertTrue(terminal.valid(data))
        data["foot"] = {"theme": f"{MARK}\n", "appearance": "auto"}
        self.assertFalse(terminal.valid(data))
        data["foot"] = {"theme": "initial-color-theme=dark\n", "appearance": "dark"}
        self.assertFalse(terminal.valid(data))


if __name__ == "__main__":
    unittest.main()
