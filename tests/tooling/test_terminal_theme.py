import importlib.util
import json
import os
import shutil
import sys
import tempfile
import tomllib
import unittest
import zipfile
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

    def tui(self, tag="a"):
        data = files(tag)
        data["btop"] = f"{MARK}\ntheme[main_fg]=\"#{tag * 6}\"\n"
        data["lazygit"] = f"{MARK}\ngui:\n  theme:\n    defaultFgColor: [\"#{tag * 6}\"]\n"
        data["yazi"] = {name: f"{MARK}\n[mgr]\ncwd = {{ fg = \"#{tag * 6}\" }}\n# {name}\n" for name in ("dark", "light")}
        return data

    def test_btop_gets_pentads_theme_and_takes_it_while_btop_conf_names_its_default(self):
        btop = self.config / "btop"
        btop.mkdir()
        reloads = []
        apply = lambda data: terminal.apply(data, self.env, signal_kitty=self.signals.append, find_kitty=lambda: [],
                                            signal_btop=reloads.append, find_btop=lambda: [77])
        apply(self.tui())
        self.assertEqual((btop / "themes/pentad.theme").read_text(), self.tui()["btop"])
        # No btop.conf yet: btop fills in the rest itself at its first start.
        self.assertEqual((btop / "btop.conf").read_text(), 'color_theme = "pentad"\n')
        self.assertEqual(reloads, [[77]])
        conf = '#? Config file for btop v. 1.4.5\n\ncolor_theme = "Default"\n\ntheme_background = True\n'
        (btop / "btop.conf").write_text(conf)
        reloads.clear()
        apply(self.tui())
        self.assertEqual((btop / "btop.conf").read_text(), conf.replace('"Default"', '"pentad"'))
        self.assertEqual(reloads, [[77]])
        reloads.clear()
        result = apply(self.tui())
        self.assertEqual(result["written"], [])
        self.assertEqual(reloads, [])
        # A theme the user picked in btop stays; Pentad's own file still follows the palette.
        picked = conf.replace('"Default"', '"/usr/share/btop/themes/nord.theme"')
        (btop / "btop.conf").write_text(picked)
        result = apply(self.tui("b"))
        self.assertEqual((btop / "btop.conf").read_text(), picked)
        self.assertIn(str(btop / "btop.conf"), result["kept"])
        self.assertIn(str(btop / "themes/pentad.theme"), result["written"])

    def test_btop_is_only_signalled_when_it_reloads_on_sigusr2(self):
        bin_dir = self.home / "bin"
        bin_dir.mkdir()
        fake = bin_dir / "btop"
        env = dict(self.env, PATH=str(bin_dir))
        for version, reloads in (("1.3.0", False), ("1.3.1", True), ("1.4.6", True)):
            fake.write_text(f"#!/bin/sh\necho 'btop version: {version}'\n")
            fake.chmod(0o755)
            self.assertEqual(terminal.btop_reloads(env), reloads, version)
        fake.write_text("#!/bin/sh\nexit 1\n")
        self.assertFalse(terminal.btop_reloads(env))
        self.assertFalse(terminal.btop_reloads(self.env))

    def test_lazygit_gets_a_config_when_there_is_none_and_a_layered_theme_under_the_users_own(self):
        lazygit = self.config / "lazygit"
        lazygit.mkdir()
        self.apply(self.tui())
        self.assertEqual((lazygit / "config.yml").read_text(), self.tui()["lazygit"])
        self.assertFalse((lazygit / "pentad-theme.yml").exists())
        hook = (self.config / "fish/conf.d/pentad-lazygit.fish").read_text()
        self.assertIn("not set -q LG_CONFIG_FILE", hook)
        self.assertIn('$lazygit/pentad-theme.yml,$lazygit/config.yml', hook)
        own = "gui:\n  showIcons: true\n"
        (lazygit / "config.yml").write_text(own)
        result = self.apply(self.tui("b"))
        self.assertEqual((lazygit / "config.yml").read_text(), own)
        self.assertIn(str(lazygit / "config.yml"), result["kept"])
        self.assertEqual((lazygit / "pentad-theme.yml").read_text(), self.tui("b")["lazygit"])

    def test_yazi_gets_both_flavors_and_a_theme_that_picks_them_unless_it_has_its_own(self):
        yazi = self.config / "yazi"
        yazi.mkdir()
        self.apply(self.tui())
        for name in ("dark", "light"):
            self.assertEqual((yazi / f"flavors/pentad-{name}.yazi/flavor.toml").read_text(), self.tui()["yazi"][name])
        theme = tomllib.loads((yazi / "theme.toml").read_text())
        self.assertEqual(theme, {"flavor": {"dark": "pentad-dark", "light": "pentad-light"}})
        (yazi / "theme.toml").write_text('[flavor]\ndark = "dracula"\n')
        result = self.apply(self.tui("b"))
        self.assertEqual((yazi / "theme.toml").read_text(), '[flavor]\ndark = "dracula"\n')
        self.assertIn(str(yazi / "theme.toml"), result["kept"])
        self.assertIn(str(yazi / "flavors/pentad-dark.yazi/flavor.toml"), result["written"])

    def test_tui_apps_that_are_neither_installed_nor_configured_get_nothing(self):
        self.apply(self.tui())
        for name in ("btop", "lazygit", "yazi"):
            self.assertFalse((self.config / name).exists(), name)
        self.assertFalse((self.config / "fish/conf.d/pentad-lazygit.fish").exists())

    def test_rejects_tui_themes_without_the_mark(self):
        self.assertTrue(terminal.valid(self.tui()))
        for name, value in (("btop", "theme[main_fg]=\"#fff\"\n"), ("lazygit", "gui: {}\n"), ("yazi", "x"),
                            ("yazi", {"dark": f"{MARK}\n"})):
            broken = self.tui()
            broken[name] = value
            self.assertFalse(terminal.valid(broken), name)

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

    def apps(self, tag="a"):
        data = files(tag)
        data["alacritty"] = f"{MARK}\n[colors.primary]\nbackground = \"#{tag * 6}\"\n"
        data["ghostty"] = {name: f"{MARK}\nbackground = #{tag * 6}\n" for name in ("dark", "light")}
        data["vscode"] = {name: f"{terminal.JSON_MARK}\n{{\"type\": \"{name}\"}}\n" for name in ("dark", "light")}
        data["firefox"] = f"{terminal.CSS_MARK}\n:root {{}}\n"
        self.assertTrue(terminal.valid(data))
        return data

    def test_alacritty_and_ghostty_get_a_config_only_when_there_is_none(self):
        (self.config / "alacritty").mkdir()
        (self.config / "ghostty").mkdir()
        reloads = []
        run = lambda data: terminal.apply(data, self.env, signal_kitty=lambda pids: None, find_kitty=lambda: [],
                                          signal_ghostty=reloads.append, find_ghostty=lambda: [5])
        run(self.apps())
        conf = tomllib.loads((self.config / "alacritty/alacritty.toml").read_text())
        self.assertEqual(conf["general"]["import"], ["pentad-theme.toml"])
        tomllib.loads((self.config / "alacritty/pentad-theme.toml").read_text())
        self.assertIn("theme = dark:pentad-dark,light:pentad-light", (self.config / "ghostty/config").read_text())
        self.assertEqual(reloads, [[5]])
        run(self.apps())
        self.assertEqual(reloads, [[5]])
        for path in ("alacritty/alacritty.toml", "ghostty/config"):
            (self.config / path).write_text("# mine\n")
        run(self.apps("b"))
        for path in ("alacritty/alacritty.toml", "ghostty/config"):
            self.assertEqual((self.config / path).read_text(), "# mine\n")
        self.assertIn("bbbbbb", (self.config / "alacritty/pentad-theme.toml").read_text())

    def test_an_older_alacritty_config_or_ghosttys_other_name_is_not_hidden(self):
        (self.config / "alacritty").mkdir()
        (self.config / "ghostty").mkdir()
        (self.config / "alacritty/alacritty.yml").write_text("font: {}\n")
        (self.config / "ghostty/config.ghostty").write_text("font-size = 9\n")
        self.apply(self.apps())
        self.assertFalse((self.config / "alacritty/alacritty.toml").exists())
        self.assertFalse((self.config / "ghostty/config").exists())

    def test_vscode_theme_is_installed_once_then_rewritten_in_place(self):
        extensions = self.home / ".vscode-oss/extensions"
        extensions.mkdir(parents=True)
        programs = self.home / "bin"
        programs.mkdir()
        (programs / "codium").write_text("#!/bin/sh\n")
        (programs / "codium").chmod(0o755)
        self.env["PATH"] = str(programs)
        folder = extensions / (terminal.CODE_EXTENSION + "-1.0.0-universal")
        installs = []

        def install(program, target, themes):
            installs.append((Path(program).name, target))
            package = self.home / "theme.vsix"
            terminal.code_package(themes, package)
            with zipfile.ZipFile(package) as archive:
                manifest = json.loads(archive.read("extension/package.json"))
                for theme in manifest["contributes"]["themes"]:
                    (folder / theme["path"]).parent.mkdir(parents=True, exist_ok=True)
                    (folder / theme["path"]).write_bytes(archive.read("extension/" + theme["path"][2:]))
            return True

        run = lambda data: terminal.apply(data, self.env, signal_kitty=lambda pids: None, find_kitty=lambda: [], install_code=install)
        run(self.apps())
        self.assertEqual(installs, [("codium", extensions)])
        dark, light = folder / "themes/pentad-dark.json", folder / "themes/pentad-light.json"
        dark.write_text('{"mine": true}\n')
        newer = self.apps()
        newer["vscode"] = {name: text + "\n" for name, text in newer["vscode"].items()}
        run(newer)
        self.assertEqual(dark.read_text(), '{"mine": true}\n')
        self.assertEqual(light.read_text(), newer["vscode"]["light"])
        # Removed in the editor: it stays removed.
        shutil.rmtree(folder)
        run(self.apps())
        self.assertEqual(len(installs), 1)

    def test_firefox_profiles_get_the_style_and_keep_their_own_userchrome(self):
        base = self.home / ".mozilla/firefox"
        (base / "a.default/chrome").mkdir(parents=True)
        (base / "b.work").mkdir()
        (base / "a.default/chrome/userChrome.css").write_text("/* mine */\n")
        (base / "profiles.ini").write_text("[Profile0]\nIsRelative=1\nPath=a.default\n\n[Profile1]\nIsRelative=1\nPath=b.work\n"
                                           "\n[Profile2]\nIsRelative=1\nPath=gone\n\n[General]\nVersion=2\n")
        self.apply(self.apps())
        self.assertEqual((base / "a.default/chrome/userChrome.css").read_text(), "/* mine */\n")
        self.assertTrue((base / "a.default/chrome/pentad.css").is_file())
        self.assertIn('@import "pentad.css";', (base / "b.work/chrome/userChrome.css").read_text())
        self.assertFalse((base / "gone").exists())
        # The browser's own switch stays the user's.
        self.assertFalse((base / "b.work/user.js").exists())


if __name__ == "__main__":
    unittest.main()
