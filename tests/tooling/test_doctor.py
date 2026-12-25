import importlib.util
import io
import json
import re
import shutil
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
from pseudo_catalog import write_pseudo_catalog  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("pentad_doctor", ROOT / "tools/pentad_doctor.py")
doctor = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = doctor  # dataclasses resolve annotations through the module registry
SPEC.loader.exec_module(doctor)

def write(path: Path, text: str = "", mode: int = 0o644) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    path.chmod(mode)

class DoctorTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="pentad-doctor-test-")
        self.addCleanup(temp.cleanup)
        self.temp = Path(temp.name)
        self.system = self.temp / "system"
        self.bin = self.temp / "bin"
        self.root = self.temp / "runtime"
        write(self.root / "shell.qml")
        write(self.root / "builtin-registry.json", "[]\n")
        write(self.system / "etc/os-release", 'NAME="Arch Linux"\nID=arch\n')
        write(self.system / "etc/pam.d/login", "auth include system-local-login\n")
        qml = self.system / "usr/lib/qt6/qml"
        write(qml / "QtQuick/qmldir")
        write(qml / "Qt5Compat/GraphicalEffects/qmldir")
        write(self.system / "usr/lib/qt6/plugins/imageformats/libqsvg.so")
        self.fake("qs", 'echo "quickshell 0.3.2, revision 0123456"')
        self.fake("fc-list", 'printf "%s\\n" "Geist" "Noto Color Emoji,Noto Color Emoji"')
        self.fake("Hyprland")
        for feature in doctor.FEATURES:
            for need in feature.needs:
                if need.kind == "program":
                    self.fake(need.name)
                elif need.kind == "ladspa":
                    write(self.temp / "ladspa" / f"{need.name}.so")
        self.fake("busctl", 'echo "b false"')
        self.fake("hyprctl", "echo '{}'")
        self.env = {"PATH": str(self.bin), "LANG": "en_US.UTF-8", "HYPRLAND_INSTANCE_SIGNATURE": "test",
                    "XDG_DATA_HOME": str(self.temp / "data"), "XDG_DATA_DIRS": str(self.system / "usr/share"),
                    "LADSPA_PATH": str(self.temp / "ladspa")}
        self.proc(1500, "hyprpolkitagent", ["/usr/lib/hyprpolkitagent/hyprpolkitagent"])
        modules = patch.object(doctor.importlib.util, "find_spec", return_value=object())
        modules.start()
        self.addCleanup(modules.stop)

    def fake(self, name: str, body: str = "true") -> None:
        write(self.bin / name, f"#!/bin/sh\n{body}\n", 0o755)

    def run_doctor(self) -> tuple[str, int]:
        output = io.StringIO()
        with redirect_stdout(output):
            status = doctor.main(["--root", str(self.root), "--qs", "qs"], self.env, self.system)
        return output.getvalue(), status

    def proc(self, pid: int, comm: str, cmdline: list[str] | None = None, cgroup: str = "", ppid: int = 1371,
             tty: int = 0, started: int = 1000, environment: dict[str, str] | None = None) -> None:
        write(self.system / f"proc/{pid}/comm", comm + "\n")
        write(self.system / f"proc/{pid}/environ", "".join(f"{key}={value}\0" for key, value in (environment or {}).items()))
        write(self.system / f"proc/{pid}/cmdline", "\0".join(cmdline or [comm]) + "\0")
        fields = ["S", str(ppid), "1", "1", str(tty), "-1", "4194560"] + ["0"] * 12 + [str(started), "0", "0"]
        write(self.system / f"proc/{pid}/stat", f"{pid} ({comm}) " + " ".join(fields) + "\n")
        children = self.system / f"proc/{ppid}/task/{ppid}/children"  # the kernel's child list, which the parent link implies
        known = children.read_text(encoding="utf-8").split() if children.is_file() else []
        if str(pid) not in known:
            write(children, " ".join(known + [str(pid)]) + "\n")
        if not (self.system / f"proc/{pid}/task/{pid}/children").exists():
            write(self.system / f"proc/{pid}/task/{pid}/children", "\n")
        if cgroup:
            write(self.system / f"proc/{pid}/cgroup", cgroup + "\n")

    def notification_owner(self, pid: int) -> None:
        self.fake("busctl", 'case "$*" in\n*NameHasOwner*) echo "b true";;\n'
                            f'*GetConnectionUnixProcessID*) echo "u {pid}";;\nesac')

    def layers(self, *surfaces: tuple[int, int, str]) -> None:
        """Make hyprctl print one monitor with (level, pid, namespace) surfaces."""
        levels = {str(level): [] for level in range(4)}
        for level, pid, namespace in surfaces:
            levels[str(level)].append({"namespace": namespace, "pid": pid})
        reply = json.dumps({"DP-1": {"levels": levels}})
        self.fake("hyprctl", f"echo '{reply}'")

    def hypr_config(self) -> Path:
        """Point HOME and XDG_CONFIG_HOME at temporary directories and return the hypr directory."""
        home = self.temp / "home"
        self.env["HOME"] = str(home)
        self.env["XDG_CONFIG_HOME"] = str(home / ".config")
        return home / ".config/hypr"

    def pentad_process(self, pid: int, flags: list[str]) -> None:
        self.proc(pid, "qs", ["qs", "--no-duplicate", *flags])

    def test_complete_system_passes_and_names_a_notification_daemon_from_dbus(self):
        self.proc(42, "mako", ["/usr/bin/mako"])
        self.notification_owner(42)
        output, status = self.run_doctor()
        self.assertEqual(status, 0, output)
        self.assertNotIn("missing", output)
        self.assertIn("ok       Quickshell 0.3.2", output)
        self.assertIn("/usr/bin/mako (pid 42) holds: notifications.", output)
        self.assertIn("Remove it from autostart and start Pentad with `pentad start`", output)
        self.assertNotIn("pacman", output)

    def test_a_clean_system_has_no_heads_up(self):
        output, status = self.run_doctor()
        self.assertEqual(status, 0, output)
        self.assertNotIn("Heads-up", output)
        self.assertNotIn("Could not check", output)

    def test_easy_anti_cheat_is_checked_only_once_epics_launcher_is_installed(self):
        output, _ = self.run_doctor()
        self.assertNotIn("Easy Anti-Cheat", output)
        write(self.temp / "data/applications/pentad-epic-games-launcher.desktop", "[Desktop Entry]\n")
        write(self.temp / "data/pentad/apps/epic-games/EpicGamesLauncher.AppImage")
        write(self.system / ("sys/firmware/efi/efivars/SecureBoot-" + doctor.anticheat.EFI_GLOBAL), "\x06\x00\x00\x00\x00")
        output, status = self.run_doctor()
        self.assertEqual(status, 0, output)
        self.assertIn("Games with Easy Anti-Cheat (Fortnite)", output)
        self.assertIn("missing  Secure Boot: Secure Boot is off.", output)
        self.assertIn("Step by step: " + doctor.anticheat.GUIDE, output)

    def test_a_missing_polkit_agent_is_named_with_its_package(self):
        shutil.rmtree(self.system / "proc/1500")
        self.proc(7, "polkitd", ["/usr/lib/polkit-1/polkitd", "--no-debug"])
        output, status = self.run_doctor()
        self.assertEqual(status, 0, output)
        self.assertIn("missing  Polkit agent: without one, administrator password prompts", output)
        self.assertIn("hyprpolkitagent", output.split("For every feature: ")[1])

        # comm is cut to 15 characters; the command line still names the agent.
        self.proc(8, "polkit-gnome-au", ["/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1"])
        output, _ = self.run_doctor()
        self.assertIn("ok       Polkit agent", output)

        del self.env["HYPRLAND_INSTANCE_SIGNATURE"]
        shutil.rmtree(self.system / "proc/8")
        output, _ = self.run_doctor()
        self.assertIn("unknown  Polkit agent", output)

    def test_pentads_own_polkit_agent_counts_while_its_process_lives(self):
        shutil.rmtree(self.system / "proc/1500")
        runtime = self.temp / "xdg-runtime"
        runtime.mkdir()
        self.env["XDG_RUNTIME_DIR"] = str(runtime)
        state = runtime / "pentad-polkit.state"
        state.write_text("registered 4242\n", encoding="utf-8")
        self.proc(4242, "qs", ["qs", "-p", "shell.qml"])
        output, _ = self.run_doctor()
        self.assertIn("ok       Polkit agent: Pentad", output)

        # A file left by a shell that has since stopped says nothing.
        shutil.rmtree(self.system / "proc/4242")
        output, _ = self.run_doctor()
        self.assertIn("missing  Polkit agent", output)

        state.write_text("", encoding="utf-8")
        output, _ = self.run_doctor()
        self.assertIn("missing  Polkit agent", output)

    def test_firewall_that_keeps_an_installed_app_out_gets_a_note(self):
        text = lambda source, **values: source.format(**values)
        state = {"running": True, "zone": "public", "services": ["ssh"], "ports": ["53317/tcp"],
                 "available": ["ssh", "kdeconnect"]}
        everything = lambda name: True
        notes = doctor.firewall_notes(state, everything, text)
        self.assertEqual(len(notes), 2)
        self.assertIn("KDE Connect", notes[0])
        self.assertIn("LocalSend", notes[1])
        self.assertEqual(doctor.firewall_notes(state, lambda name: False, text), [], "nothing installed: nothing to say")
        state.update(services=["kdeconnect"], ports=["53317/tcp", "53317/udp"])
        self.assertEqual(doctor.firewall_notes(state, everything, text), [])
        self.assertEqual(doctor.firewall_notes({"running": False}, everything, text), [])
        self.assertEqual(doctor.firewall_notes(None, everything, text), [])

    def test_nvidia_without_modeset_gets_a_note(self):
        with tempfile.TemporaryDirectory() as root:
            system = Path(root)
            card = system / "sys/class/drm/card1/device"
            card.mkdir(parents=True)
            (card / "vendor").write_text("0x10de\n")
            text = lambda source, **values: source.format(**values)
            self.assertEqual(doctor.nvidia_notes(system, text), [], "no nvidia_drm module: nothing to say")
            modeset = system / "sys/module/nvidia_drm/parameters/modeset"
            modeset.parent.mkdir(parents=True)
            modeset.write_text("N\n")
            self.assertIn("nvidia-drm.modeset=1", doctor.nvidia_notes(system, text)[0])
            modeset.write_text("Y\n")
            self.assertEqual(doctor.nvidia_notes(system, text), [])
            (card / "vendor").write_text("0x1002\n")
            modeset.write_text("N\n")
            self.assertEqual(doctor.nvidia_notes(system, text), [], "an AMD card")

    def test_graphics_notes_name_graphics_too_old_for_hyprland(self):
        text = lambda source, **values: source.format(**values)
        self.assertEqual(doctor.graphics_notes(None, text), [], "unknown: nothing to say")
        self.assertEqual(doctor.graphics_notes((3, 0), text), [])
        self.assertEqual(doctor.graphics_notes((3, 2), text), [])
        self.assertIn("OpenGL ES 2.0 only", doctor.graphics_notes((2, 0), text)[0])

    def test_lock_notes_name_a_missing_pam_service_and_lock_cmd(self):
        (self.system / "etc/pam.d/login").unlink()
        hypr = self.hypr_config()
        output, _ = self.run_doctor()
        self.assertIn("does not start without /etc/pam.d/login, so hyprlock locks instead.", output)
        self.assertIn("~/.config/hypr/hypridle.conf has no lock_cmd", output)

        write(self.system / "usr/lib/pam.d/login")
        write(hypr / "hypridle.conf", "general {\n    # lock_cmd = hyprlock\n    before_sleep_cmd = loginctl lock-session\n}\n")
        output, _ = self.run_doctor()
        self.assertIn("copy /usr/lib/pam.d/login to /etc/pam.d", output)
        self.assertIn("has no lock_cmd", output)

        write(self.system / "etc/pam.d/login")
        output, _ = self.run_doctor()
        self.assertNotIn("pam.d", output)

        write(hypr / "hypridle.conf", "$lock = pentad lock\ngeneral {\n    lock_cmd = $lock\n}\n")
        output, _ = self.run_doctor()
        self.assertNotIn("lock_cmd", output)

    def test_a_whole_shell_is_listed_with_its_start_lines_and_key_bindings(self):
        hypr = self.hypr_config()
        self.proc(2411, "qs", ["qs", "-c", "ii"])
        self.pentad_process(100, ["--path", str(self.root)])
        self.notification_owner(2411)
        self.layers((0, 2411, "wallpaper"), (1, 2411, "bar"), (3, 2411, "osd"), (2, 100, "pentad-bar"))
        write(self.root / "defaults/hyprland-quickshell.lua")
        write(hypr / "hyprland.lua", 'require("hyprland.execs")\n')
        write(hypr / "extra.conf", '# exec-once = qs -c ii\nexec-once = qs -c ii # shell\nexec-once = qsx\n')
        # Shaped like illogical-impulse's own files.
        write(hypr / "hyprland/execs.lua",
              'hl.exec_cmd("qs -c $qsConfig")\n-- hl.exec_cmd("qs -c old")\nhl.exec_cmd("waybar")\n'
              'hl.exec_cmd("uwsm app -- qs -c ii") -- through uwsm\n'
              "hl.exec_cmd(\"wl-paste --type text --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'\")\n")
        write(hypr / "hyprland/keybinds.lua",
              'hl.bind("SUPER+R", hl.dsp.exec_cmd("qs -c ii ipc call overview toggle"))\n'
              'hl.bind("CTRL+SUPER+R", hl.dsp.exec_cmd("killall qs; qs -c $qsConfig &"))\n'
              'hl.bind("SUPER + SUPER_L", hl.dsp.global("quickshell:searchToggleRelease"))\n')
        write(hypr / ".git/hidden.lua", 'hl.exec_cmd("qs -c ii")\n')
        write(hypr / "big.lua", 'hl.exec_cmd("qs -c ii")\n' + "-- padding\n" * 30000)
        output, status = self.run_doctor()
        self.assertEqual(status, 0, output)
        self.assertIn(
            "Heads-up\n"
            "  qs -c ii (pid 2411) holds: notifications, wallpaper, panels and overlays.\n"
            "    Started from ~/.config/hypr/extra.conf:2\n"
            "                 ~/.config/hypr/hyprland/execs.lua:1\n"
            "                 ~/.config/hypr/hyprland/execs.lua:4\n"
            "    Also called from ~/.config/hypr/hyprland/execs.lua:5\n"
            "    These lines may do other work too: change them so they stop calling it rather than delete them.\n"
            "    Also called by 3 key bindings in ~/.config/hypr.\n"
            f'    Pentad\'s key bindings unbind the keys it uses first: add dofile("{self.root}/defaults/hyprland-quickshell.lua")'
            " at the end of your key bindings.\n"
            "    Remove it from autostart and start Pentad with `pentad start`, then run pentad doctor again, "
            "or run `pentad setup` to do that for you.\n",
            output)
        self.assertNotIn("pid 100", output)

    def test_pentad_bindings_already_loaded_get_no_hint(self):
        hypr = self.hypr_config()
        self.proc(2411, "qs", ["qs", "-c", "ii"])
        self.layers((1, 2411, "bar"))
        write(self.root / "defaults/hyprland-quickshell.lua")
        write(hypr / "hyprland.lua", "")
        write(hypr / "keybinds.lua", 'hl.bind("SUPER + SUPER_L", hl.dsp.global("quickshell:searchToggleRelease"))\n')
        loaded = {
            "a copy": 'hl.bind("SUPER + Tab", hl.dsp.global("pentad:overview"))\n',
            "the shipped file": f'dofile("{self.root}/defaults/hyprland-quickshell.lua")\n',
            "a commented dofile": f'-- dofile("{self.root}/defaults/hyprland-quickshell.lua")\n',
        }
        for label, content in loaded.items():
            with self.subTest(label):
                write(hypr / "custom/pentad.lua", content)
                output, _ = self.run_doctor()
                self.assertIn("Also called by 1 key binding in ~/.config/hypr.\n", output)
                if label == "a commented dofile":
                    self.assertIn("Pentad's key bindings unbind the keys it uses first", output)
                else:
                    self.assertNotIn("Pentad's key bindings", output)

    def test_a_config_that_does_not_start_pentad_gets_the_line_to_add(self):
        hypr = self.hypr_config()
        lua_line = 'hl.on("hyprland.start", function () hl.exec_cmd("pentad start") end)'
        cases = {
            "lua, nothing": ("hyprland.lua", "", f"Add {lua_line} to ~/.config/hypr/hyprland.lua"),
            "lua, commented": ("hyprland.lua", f"-- {lua_line}\n", f"Add {lua_line} to ~/.config/hypr/hyprland.lua"),
            "lua, only a key binding": ("hyprland.lua", 'hl.bind("SUPER+P", hl.dsp.exec_cmd("pentad start"))\n',
                                         f"Add {lua_line} to ~/.config/hypr/hyprland.lua"),
            "conf, nothing": ("hyprland.conf", "exec-once = waybar\n",
                              "Add exec-once = pentad start to ~/.config/hypr/hyprland.conf"),
            "lua, started": ("hyprland.lua", '    hl.exec_cmd("uwsm app -- pentad start --safe-mode")\n', None),
            "conf, started": ("hyprland.conf", "exec-once = pentad start\n", None),
        }
        for label, (name, content, expected) in cases.items():
            with self.subTest(label):
                for old in ("hyprland.lua", "hyprland.conf"):
                    (hypr / old).unlink(missing_ok=True)
                write(hypr / name, content)
                output, status = self.run_doctor()
                self.assertEqual(status, 0, output)
                if expected:
                    self.assertIn("Pentad found no line in ~/.config/hypr that starts Pentad with Hyprland. "
                                  f"{expected}, unless your session starts it another way.\n", output)
                else:
                    self.assertNotIn("starts Pentad with Hyprland", output)

    def test_only_five_start_lines_are_listed(self):
        hypr = self.hypr_config()
        self.proc(2411, "waybar")
        self.layers((1, 2411, "waybar"))
        write(hypr / "autostart.conf", "".join(f"exec-once = waybar -c {n}\n" for n in range(7)))
        output, _ = self.run_doctor()
        self.assertIn("Started from ~/.config/hypr/autostart.conf:1\n", output)
        self.assertIn("~/.config/hypr/autostart.conf:5\n", output)
        self.assertNotIn("autostart.conf:6", output)
        self.assertIn("                 and 2 more\n", output)

    def test_a_single_key_binding_is_not_pluralised(self):
        hypr = self.hypr_config()
        self.proc(2411, "waybar")
        self.layers((1, 2411, "waybar"))
        write(self.root / "defaults/hyprland-quickshell.lua")
        # A hyprland.conf setup cannot dofile a Lua file, and quickshell: shortcuts are not waybar's.
        write(hypr / "keys.conf", "bind = SUPER, B, exec, waybar\nbind = SUPER, A, global, quickshell:overview\n")
        output, _ = self.run_doctor()
        self.assertIn("Also called by 1 key binding in ~/.config/hypr.\n"
                      f"    Pentad's key bindings are in {self.root}/defaults/hyprland-quickshell.lua; copy the ones you want.\n",
                      output)
        self.assertIn("Pentad found no start line for it in ~/.config/hypr. If you already removed it, it is still running from this session", output)

    def test_a_holder_is_known_by_its_launchers_scripts_and_quickshell_config(self):
        hypr = self.hypr_config()
        self.proc(1371, "Hyprland", ["Hyprland"], ppid=1)
        self.proc(2, "systemd", ["/usr/lib/systemd/systemd", "--user"], ppid=1)
        # DankMaterialShell: `dms run` starts Quickshell; the config names the launcher, not qs.
        self.proc(310, "dms", ["dms", "run"])
        self.proc(311, "qs", ["qs", "-p", str(self.temp / "home/.config/quickshell/dms/shell.qml")], ppid=310)
        # HyprPanel: a shell-script wrapper runs gjs with a bundle called main.js.
        self.proc(330, "hyprpanel", ["/bin/sh", "/usr/bin/hyprpanel"])
        self.proc(331, "gjs", ["gjs", "-m", "/usr/lib/hyprpanel/main.js"], ppid=330)
        # Caelestia: a Python CLI daemonises Quickshell, which ends up under systemd --user.
        self.proc(320, "qs", ["qs", "-c", "caelestia", "-n", "-d"], ppid=2)
        # Started by hand from a terminal: the terminal is not its launcher.
        self.proc(400, "foot", ["foot"], tty=5)
        self.proc(401, "zsh", ["zsh"], ppid=400, tty=5)
        self.proc(402, "qs", ["qs", "-c", "ii"], ppid=401, tty=5)
        self.layers((1, 311, "dank-bar"), (1, 331, "bar-0"), (1, 320, "caelestia-bar"), (1, 402, "ii-bar"))
        write(hypr / "hyprland.conf", "exec-once = dms run\nexec-once = hyprpanel\nexec-once = gjs -m /other/main.js\n"
                                      "exec-once = foot\nexec-once = caelestia shell -d\n"
                                      "exec-once = python ~/.config/quickshell/dms/shell.qml\n")
        write(hypr / "notes.lua", '--[[\nhl.exec_cmd("qs -c ii")\nhl.exec_cmd("dms run")\n]]\nx = [[\nhl.exec_cmd("hyprpanel")\n]]\n')
        output, _ = self.run_doctor()
        self.assertIn("(pid 311) holds: panels and overlays.\n    Started from ~/.config/hypr/hyprland.conf:1\n", output)
        self.assertIn("(pid 331) holds: panels and overlays.\n    Started from ~/.config/hypr/hyprland.conf:2\n", output)
        self.assertIn("(pid 320) holds: panels and overlays.\n    Started from ~/.config/hypr/hyprland.conf:5\n", output)
        self.assertIn("qs -c ii (pid 402) holds: panels and overlays.\n    Pentad found no start line for it", output)
        self.assertNotIn("hyprland.conf:3", output)  # gjs is an interpreter, never a word
        self.assertNotIn("hyprland.conf:4", output)
        self.assertNotIn("notes.lua", output)
        words = doctor.holder_words(311, doctor.command_line(311, self.system), "qs", self.system)
        self.assertEqual(words, {"qs", "quickshell", "dms"})
        self.assertEqual(doctor.holder_words(331, doctor.command_line(331, self.system), "gjs", self.system), {"hyprpanel/main.js", "hyprpanel"})
        self.assertEqual(doctor.script_words_for("/usr/share/hyprpanel/main.js"), {"hyprpanel/main.js", "hyprpanel"})
        self.assertEqual(doctor.script_words_for("/opt/ax-shell/src/cli.py"), {"src/cli.py", "ax-shell"})
        self.assertEqual(doctor.script_words_for("/usr/bin/caelestia"), {"caelestia"})
        self.assertEqual(doctor.holder_words(320, doctor.command_line(320, self.system), "qs", self.system), {"qs", "quickshell", "caelestia"})
        self.assertEqual(doctor.holder_words(402, doctor.command_line(402, self.system), "qs", self.system), {"qs", "quickshell", "ii"})
        self.assertEqual(doctor.program_words(["qs", "-c", "noctalia-shell"], "qs"), {"qs", "quickshell", "noctalia-shell", "noctalia"})
        self.assertEqual(doctor.program_words(["qs", "-p", "/x/shell.qml"], "qs"), {"qs", "quickshell", "x"})
        self.assertEqual(doctor.program_words(["/usr/bin/python3", "-m", "caelestia", "shell"], "python3"), {"caelestia"})
        self.assertEqual(doctor.program_words(["bash", "-c", "env FOO=1 waybar -b x"], "bash"), {"waybar"})
        self.assertEqual(doctor.program_words(["bash", "-c", "python x.py"], "bash"), set())
        self.assertEqual(doctor.program_words(["zsh"], "zsh"), set())
        self.assertEqual(doctor.program_words(["uwsm", "app", "--", "waybar"], "uwsm"), set())
        holder = doctor.describe_holder(311, set(), [], self.system)
        self.assertTrue(doctor.same_process(holder, self.system))
        self.proc(311, "qs", ["qs", "-p", str(self.temp / "home/.config/quickshell/dms/shell.qml")], ppid=310, started=2000)
        self.assertFalse(doctor.same_process(holder, self.system))  # the pid was reused: same command line, later start

    def test_autostart_entries_the_config_in_use_and_dbus_activation_are_reported(self):
        hypr = self.hypr_config()
        self.proc(1371, "Hyprland", ["Hyprland", "--config", str(self.temp / "home/dots/hypr.conf")], ppid=1)
        self.proc(350, "waybar", ["waybar"])
        self.proc(360, "mako", ["mako"])
        self.notification_owner(360)
        layers = json.dumps({"DP-1": {"levels": {"0": [], "1": [{"namespace": "waybar", "pid": 350}], "2": [], "3": []}}})
        self.fake("hyprctl", 'case "$*" in "-j instances") echo \'[{"instance": "test", "time": 1, "pid": 1371, "wl_socket": "w"}]\';; '
                             f"*) echo '{layers}';; esac")
        write(self.temp / "home/.config/autostart/waybar.desktop", "[Desktop Entry]\nExec=waybar\n")
        write(self.system / "usr/share/dbus-1/services/fr.emersion.mako.service",
              "[D-BUS Service]\nName=org.freedesktop.Notifications\nExec=/usr/bin/mako\n")
        write(hypr / "hyprland.conf", "exec-once = pentad start\n")
        output, _ = self.run_doctor()
        self.assertIn("waybar (pid 350) holds: panels and overlays.\n"
                      "    Started by the XDG autostart entry ~/.config/autostart/waybar.desktop.\n"
                      "    Remove it from autostart and start Pentad with `pentad start`, then run pentad doctor again, "
                      "or run `pentad setup` to do that for you.\n", output)
        self.assertIn("  Hyprland was started with the config ~/dots/hypr.conf, so the files in ~/.config/hypr are not the ones in use; "
                      "pentad setup will not edit them and only shows its plan.\n", output)
        self.assertIn(f"  The D-Bus activation file {self.system}/usr/share/dbus-1/services/fr.emersion.mako.service starts mako as soon as "
                      "something asks for notifications while no notification server runs.", output)
        write(self.system / "usr/share/dbus-1/services/org.kde.plasma.Notifications.service",
              "[D-BUS Service]\nName=org.freedesktop.Notifications\nExec=/usr/bin/plasma_waitforname org.freedesktop.Notifications\n")
        (self.system / "usr/share/dbus-1/services/fr.emersion.mako.service").unlink()
        output, _ = self.run_doctor()
        self.assertNotIn("D-Bus activation", output)  # a bystander, not a daemon that would come back


    def test_launchers_count_only_below_hyprland_and_never_for_units_or_autostart(self):
        hypr = self.hypr_config()
        self.proc(1371, "Hyprland", ["Hyprland"], ppid=1)
        self.proc(2, "systemd", ["/usr/lib/systemd/systemd", "--user"], ppid=1)
        # swaync spawned by walker's GApplication service: walker is not its launcher in the config sense.
        self.proc(500, "walker", ["walker", "--gapplication-service"], ppid=2,
                  cgroup="0::/user.slice/user-1000.slice/user@1000.service/app.slice/walker.service")
        self.proc(501, "swaync", ["swaync"], ppid=500, cgroup="0::/user.slice/user-1000.slice/user@1000.service/app.slice/walker.service")
        self.notification_owner(501)
        write(hypr / "hyprland.conf", "exec-once = walker --gapplication-service\nexec-once = swaync\n")
        write(self.temp / "home/.config/autostart/walker.desktop", "[Desktop Entry]\nExec=walker --gapplication-service\n")
        output, _ = self.run_doctor()
        self.assertIn("swaync (pid 501) holds: notifications.\n    Started from ~/.config/hypr/hyprland.conf:2\n", output)
        self.assertNotIn("hyprland.conf:1", output)
        self.assertNotIn("walker", output)
        holder = doctor.survey(self.root, self.env, self.system).holders[0]
        self.assertEqual((holder.words, holder.own_words, holder.unit, holder.autostart, holder.launchers),
                         (frozenset({"swaync"}), frozenset({"swaync"}), None, (), ()))
        # Under Hyprland's own exec, a launcher's unit name must still not be taken for the holder's.
        self.proc(310, "dms", ["dms", "run"], cgroup="0::/user.slice/user-1000.slice/user@1000.service/app.slice/dms.service")
        self.proc(311, "qs", ["qs", "-c", "other"], ppid=310, cgroup="0::/user.slice/user-1000.slice/user@1000.service/app.slice/dms.service")
        self.layers((1, 311, "bar"))
        holder = [holder for holder in doctor.survey(self.root, self.env, self.system).holders if holder.pid == 311][0]
        self.assertEqual((holder.unit, holder.words, [launcher.pid for launcher in holder.launchers]), (None, frozenset({"qs", "quickshell", "other", "dms"}), [310]))
        # The same chain with a second child of the launcher, or a holder started long after it: no launcher words.
        self.proc(312, "foot", ["foot"], ppid=310)
        holder = [holder for holder in doctor.survey(self.root, self.env, self.system).holders if holder.pid == 311][0]
        self.assertEqual((holder.words, holder.launchers), (frozenset({"qs", "quickshell", "other"}), ()))
        shutil.rmtree(self.system / "proc/312")
        write(self.system / "proc/310/task/310/children", "311\n")
        self.proc(311, "qs", ["qs", "-c", "other"], ppid=310, started=1000 + 11 * 100, cgroup="0::/x/dms.service")
        holder = [holder for holder in doctor.survey(self.root, self.env, self.system).holders if holder.pid == 311][0]
        self.assertEqual(holder.launchers, ())
        self.proc(311, "qs", ["qs", "-c", "other"], ppid=310, started=1000 + 9 * 100, cgroup="0::/x/dms.service")
        holder = [holder for holder in doctor.survey(self.root, self.env, self.system).holders if holder.pid == 311][0]
        self.assertEqual([launcher.pid for launcher in holder.launchers], [310])
        self.assertEqual(doctor.program_words(["sh", "-c", "sleep 2; waybar"], "sh"), set())
        self.assertEqual(doctor.program_words(["sh", "-c", "waybar &"], "sh"), {"waybar"})

    def test_a_qs_line_is_listed_only_for_the_quickshell_config_it_selects(self):
        hypr = self.hypr_config()
        self.proc(1371, "Hyprland", ["Hyprland"], ppid=1)
        self.proc(2411, "qs", ["qs", "-c", "ii"], environment={"qsConfig": "ii"})
        self.proc(2412, "qs", ["qs"])
        self.layers((1, 2411, "bar"), (2, 2412, "default-bar"))
        write(hypr / "hyprland.lua", 'hl.on("hyprland.start", function ()\n  hl.exec_cmd("qs -c $qsConfig")\n  hl.exec_cmd("qs -c clock")\n'
                                     '  hl.exec_cmd("qs -p ~/src/pentad/quickshell")\n  hl.exec_cmd("qs -c $unknown")\n  hl.exec_cmd("qs")\n'
                                     '  hl.exec_cmd("qs -c ${qsConfig}")\nend)\n')
        output, _ = self.run_doctor()
        self.assertIn("qs -c ii (pid 2411) holds: panels and overlays.\n"
                      "    Started from ~/.config/hypr/hyprland.lua:2\n"
                      "                 ~/.config/hypr/hyprland.lua:5\n"
                      "                 ~/.config/hypr/hyprland.lua:7\n", output)
        # The default-config holder: lines with an unknown variable are listed too, a path ending in /quickshell is not.
        self.assertIn("qs (pid 2412) holds: panels and overlays.\n"
                      "    Started from ~/.config/hypr/hyprland.lua:2\n"
                      "                 ~/.config/hypr/hyprland.lua:5\n"
                      "                 ~/.config/hypr/hyprland.lua:6\n"
                      "                 ~/.config/hypr/hyprland.lua:7\n", output)
        write(hypr / "extra.conf", "exec-once = wl-paste --watch qs -c ii\nexec-once = /usr/bin/qs -c ii\n")
        output, _ = self.run_doctor()
        self.assertIn("    Started from ~/.config/hypr/extra.conf:1\n                 ~/.config/hypr/extra.conf:2\n", output)

    def test_a_nix_wrapped_quickshell_is_still_found(self):
        hypr = self.hypr_config()
        self.proc(900, ".quickshell-wra", ["/nix/store/abc-quickshell/bin/.quickshell-wrapped", "-c", "ii"])
        self.layers((1, 900, "bar"))
        write(hypr / "autostart.conf", "exec-once = qs -c ii\n")
        output, _ = self.run_doctor()
        self.assertIn("Started from ~/.config/hypr/autostart.conf:1\n", output)

    def test_pentad_itself_is_ignored_however_it_names_its_path(self):
        self.notification_owner(100)
        self.layers((0, 100, "wallpaper"), (1, 100, "bar"))
        for flags in (["--path", str(self.root)], ["-p", str(self.root / "../runtime")], [f"--path={self.root}"]):
            with self.subTest(flags=flags):
                self.pentad_process(100, flags)
                output, status = self.run_doctor()
                self.assertEqual(status, 0, output)
                self.assertNotIn("Heads-up", output)

    def test_another_quickshell_config_is_not_taken_for_pentad(self):
        self.notification_owner(100)
        self.pentad_process(100, ["--path", str(self.temp / "other-shell")])
        output, _ = self.run_doctor()
        self.assertIn("(pid 100) holds: notifications.", output)

    def test_a_systemd_user_service_gets_its_disable_command(self):
        self.hypr_config()
        self.proc(700, "waybar", ["waybar"], "0::/user.slice/user-1000.slice/user@1000.service/app.slice/waybar.service")
        self.proc(701, "foot", ["foot"], "0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-foot-701.service")
        self.proc(702, "swaync", ["swaync"], "0::/user.slice/user-1000.slice/user@1000.service/app.slice/app@1.service")
        # Started by hand from a footclient terminal: it inherits the terminal server's cgroup.
        self.proc(703, "qs", ["qs", "-c", "ii"], "0::/user.slice/user-1000.slice/user@1000.service/app.slice/foot-server.service")
        self.layers((1, 700, "waybar"), (2, 701, "foot"), (2, 702, "swaync"), (2, 703, "bar"))
        output, _ = self.run_doctor()
        self.assertIn("waybar (pid 700) holds: panels and overlays.\n"
                      "    Runs as the systemd user service waybar.service: `pentad setup` masks it, or disable it yourself: "
                      "systemctl --user disable --now waybar.service\n",
                      output)
        self.assertEqual(output.count("Runs as the systemd user service"), 1)
        self.assertIn("systemctl --user disable --now waybar.service\n"
                      "    Remove it from autostart and start Pentad with `pentad start`, then run pentad doctor again, "
                      "or run `pentad setup` to do that for you.\n", output)
        self.assertNotIn("foot-server.service", output)
        self.assertIn("foot (pid 701) holds: panels and overlays.\n    Pentad found no start line for it in ~/.config/hypr. If you already removed it, it is still running from this session", output)

    def test_a_holder_without_a_start_line_says_where_it_looked(self):
        self.hypr_config()
        self.proc(42, "mako")
        self.notification_owner(42)
        output, _ = self.run_doctor()
        self.assertIn("Pentad found no start line for it in ~/.config/hypr. If you already removed it, it is still running "
                      "from this session: log out and back in. Otherwise check that folder and your session's autostart.\n"
                      "    Remove it from autostart and start Pentad with `pentad start`, then run pentad doctor again.\n",
                      output)
        self.assertNotIn("pentad setup", output)  # setup cannot act without a start line

    def test_without_a_config_location_the_scan_is_skipped_and_said_so(self):
        self.proc(42, "mako")
        self.notification_owner(42)
        output, _ = self.run_doctor()
        self.assertIn("Its start line was not searched for", output)

    def test_missing_or_broken_busctl_is_reported_not_ignored(self):
        (self.bin / "busctl").unlink()
        output, status = self.run_doctor()
        self.assertEqual(status, 0, output)
        self.assertIn("Could not check who shows notifications", output)
        for body in ("exit 1", "echo 'what'", 'case "$*" in\n*NameHasOwner*) echo "b true";;\nesac'):
            with self.subTest(body=body):
                self.fake("busctl", body)
                output, _ = self.run_doctor()
                self.assertIn("Could not check who shows notifications", output)

    def test_layers_are_not_probed_outside_a_hyprland_session(self):
        marker = self.temp / "hyprctl-was-called"
        self.fake("hyprctl", f': > "{marker}"')  # a builtin: PATH holds only the fake bin
        del self.env["HYPRLAND_INSTANCE_SIGNATURE"]
        output, _ = self.run_doctor()
        self.assertFalse(marker.exists())
        self.assertIn("This is not a Hyprland session right now", output)
        self.assertNotIn("Could not check wallpaper", output)

    def test_failing_or_unreadable_hyprctl_is_reported_inside_a_session(self):
        for body in ("exit 1", "echo 'not json'", "echo '[1]'", "echo '{\"DP-1\": {}}'"):
            with self.subTest(body=body):
                self.fake("hyprctl", body)
                output, status = self.run_doctor()
                self.assertEqual(status, 0, output)
                self.assertIn("Could not check wallpaper and panels", output)
        (self.bin / "hyprctl").unlink()
        output, _ = self.run_doctor()
        self.assertIn("Could not check wallpaper and panels", output)

    def test_old_quickshell_fails_with_the_arch_package(self):
        self.fake("qs", 'echo "quickshell 0.2.1"')
        output, status = self.run_doctor()
        self.assertEqual(status, 1)
        self.assertIn("missing  Quickshell 0.2.1: version 0.3.2 or newer is needed", output)
        self.assertIn("sudo pacman -S --needed quickshell", output)

    def test_quickshell_built_for_another_qt_fails(self):
        self.fake("qs", 'case "$1" in --private-check-compat) echo "COMPATIBILITY WARNING: Quickshell was built against '
                        'Qt 6.12.0 but the system has updated to Qt 6.12.1 without rebuilding the package."; exit 1;; '
                        '*) echo "quickshell 0.3.2";; esac')
        output, status = self.run_doctor()
        self.assertEqual(status, 1)
        self.assertIn("missing  Quickshell for this Qt: built for Qt 6.12.0, but Qt 6.12.1 is installed", output)

    def test_quickshell_without_the_compatibility_check_passes(self):
        self.fake("qs", 'case "$1" in --private-check-compat) echo "unknown option" >&2; exit 109;; '
                        '*) echo "quickshell 0.3.2";; esac')
        output, _ = self.run_doctor()
        self.assertNotIn("Quickshell for this Qt", output)

    def test_required_packages_lists_only_what_pentad_cannot_start_without(self):
        self.fake("qs", 'echo "quickshell 0.2.1"')
        (self.bin / "wf-recorder").unlink()
        output = io.StringIO()
        with redirect_stdout(output):
            doctor.main(["--root", str(self.root), "--required-packages"], self.env, self.system)
        self.assertEqual(output.getvalue(), "quickshell\n")
        write(self.system / "etc/os-release", "ID=fedora\n")
        output = io.StringIO()
        with redirect_stdout(output):
            doctor.main(["--root", str(self.root), "--required-packages"], self.env, self.system)
        self.assertEqual(output.getvalue(), "\n")

    def test_missing_runtime_files_fail(self):
        (self.root / "builtin-registry.json").unlink()
        output, status = self.run_doctor()
        self.assertEqual(status, 1)
        self.assertIn("missing  Pentad files", output)

    def test_missing_optional_program_only_disables_its_feature(self):
        (self.bin / "wf-recorder").unlink()
        (self.bin / "wl-copy").unlink()
        output, status = self.run_doctor()
        self.assertEqual(status, 0)
        self.assertIn("missing  Screen recording: needs wf-recorder", output)
        self.assertIn("missing  Screenshots: needs wl-copy (wl-clipboard)", output)
        self.assertRegex(output, r"For every feature: sudo pacman -S --needed wl-clipboard wf-recorder\n")

    def test_missing_filter_library_names_its_package_once(self):
        (self.temp / "ladspa/sc4_1882.so").unlink()
        (self.temp / "ladspa/gate_1410.so").unlink()
        output, status = self.run_doctor()
        self.assertEqual(status, 0)
        self.assertIn("ok       Equalizer and sound filters", output)
        self.assertIn("ok       Noise suppression", output)
        self.assertIn("missing  Noise gate, compressor and limiter: needs sc4_1882 (swh-plugins), gate_1410 (swh-plugins)", output)
        self.assertRegex(output, r"For every feature: sudo pacman -S --needed swh-plugins\n")

    def test_one_alternative_is_enough(self):
        (self.bin / "brightnessctl").unlink()
        output, _ = self.run_doctor()
        self.assertIn("ok       Brightness", output)

    def test_other_distributions_get_program_names_without_pacman(self):
        write(self.system / "etc/os-release", "ID=fedora\n")
        (self.bin / "wl-copy").unlink()
        (self.bin / "qs").unlink()
        output, status = self.run_doctor()
        self.assertEqual(status, 1)
        self.assertIn("Screenshots: needs wl-copy\n", output)
        self.assertNotIn("pacman", output)
        self.assertIn("distribution's package manager", output)

    def test_unknown_qt_layout_is_not_a_failure(self):
        for path in sorted((self.system / "usr/lib/qt6").rglob("*"), reverse=True):
            path.unlink() if path.is_file() else path.rmdir()
        output, status = self.run_doctor()
        self.assertEqual(status, 0, output)
        self.assertIn("unknown  Qt SVG", output)

    def use_pseudo_language(self):
        write_pseudo_catalog(self.root / "catalogs")
        self.env["PENTAD_CATALOG_DIR"] = str(self.root / "catalogs")
        self.env["LANG"] = "xx_XX.UTF-8"

    def test_translated_report(self):
        self.use_pseudo_language()
        del self.env["HYPRLAND_INSTANCE_SIGNATURE"]
        output, _ = self.run_doctor()
        self.assertTrue(output.startswith("[Pentad doctor]\n"), output)
        self.assertIn("  [ok]     [Screenshots]\n", output)
        self.assertIn("[This is not a Hyprland session right now; Pentad runs inside Hyprland.]", output)
        # Product names and versions are not translated.
        self.assertIn("  [ok]     Quickshell 0.3.2\n", output)

    def test_translated_conflict_report(self):
        self.use_pseudo_language()
        hypr = self.hypr_config()
        self.proc(2411, "qs", ["qs", "-c", "ii"])
        self.proc(700, "waybar", cgroup="0::/user.slice/user-1000.slice/user@1000.service/app.slice/waybar.service")
        self.notification_owner(2411)
        self.layers((0, 2411, "wallpaper"), (1, 700, "waybar"))
        write(hypr / "execs.conf", "exec-once = qs -c ii\nbind = SUPER, R, exec, qs -c ii ipc call overview toggle\n")
        output, _ = self.run_doctor()
        self.assertIn(
            "[Heads-up]\n"
            "  [waybar (pid 700) holds: [panels and overlays].]\n"
            "    [Runs as the systemd user service waybar.service: `pentad setup` masks it, or disable it yourself: "
            "systemctl --user disable --now waybar.service]\n",
            output)
        self.assertIn("  [qs -c ii (pid 2411) holds: [notifications], [wallpaper].]\n"
                      "    [Started from ]~/.config/hypr/execs.conf:1\n"
                      "    [Also called by 1 key binding in ~/.config/hypr.]\n", output)
        (self.bin / "busctl").unlink()
        output, _ = self.run_doctor()
        self.assertIn("[Could not check who shows notifications: busctl is missing or did not answer.]", output)

    def test_language_without_a_catalog_is_english(self):
        self.env["LANG"] = "xx_XX.UTF-8"
        output, _ = self.run_doctor()
        self.assertTrue(output.startswith("Pentad doctor\n"), output)

    def test_arch_package_lists_every_package_the_doctor_suggests(self):
        pkgbuild = (ROOT / "packaging/arch/PKGBUILD").read_text(encoding="utf-8")
        listed = set(re.findall(r"^  '([^':]+):", pkgbuild, re.MULTILINE))
        listed.update(name.split(">=")[0] for name in re.findall(r"'([^']+)'", pkgbuild.split("depends=(", 1)[1].split(")", 1)[0]))
        suggested = {package for feature in doctor.FEATURES for need in feature.needs for package in need.arch.split()}
        suggested.discard("systemd")
        self.assertEqual(suggested - listed, set())
        self.assertLessEqual({"quickshell", "hyprland", "qt6-5compat", "qt6-svg"}, listed)

    def test_text_recognition_brings_the_english_language_pack(self):
        # Without a pack named, pacman asks which of its 128 providers to install, defaulting to Afrikaans.
        (self.bin / "tesseract").unlink()
        output, _ = self.run_doctor()
        self.assertIn("missing  Text recognition: needs tesseract\n", output)
        self.assertRegex(output, r"For every feature: sudo pacman -S --needed tesseract tesseract-data-eng\n")

    def run_install(self, answer: str) -> tuple[str, int, list[list[str]]]:
        calls: list[list[str]] = []
        def runner(command):
            calls.append(command)
            return 0
        output = io.StringIO()
        with redirect_stdout(output):
            status = doctor.main(["--root", str(self.root), "--qs", "qs", "--install"], self.env, self.system,
                                 io.StringIO(answer), runner)
        return output.getvalue(), status, calls

    def test_install_runs_one_pacman_command_after_a_yes(self):
        self.fake("pacman")
        (self.bin / "wf-recorder").unlink()
        (self.bin / "qs").unlink()
        output, status, calls = self.run_install("y\n")
        self.assertEqual(status, 0, output)
        self.assertIn("  Or let pentad doctor --install run it for you.\n", output)
        self.assertEqual(calls, [["sudo", "pacman", "-S", "--needed", "quickshell", "wf-recorder"]])
        self.assertIn('Install them now with "sudo pacman -S --needed quickshell wf-recorder"? [y/N] ', output)
        self.assertTrue(output.endswith("Done. Run pentad doctor again to see what Pentad finds now.\n"), output)

    def test_install_enables_the_polkit_agent_it_installed(self):
        self.fake("pacman")
        shutil.rmtree(self.system / "proc/1500")
        output, status, calls = self.run_install("y\n")
        self.assertEqual(status, 0, output)
        self.assertEqual(calls, [["sudo", "pacman", "-S", "--needed", "hyprpolkitagent"],
                                 ["systemctl", "--user", "enable", "--now", "hyprpolkitagent"]])

    def test_install_declined_or_not_needed_runs_nothing(self):
        self.fake("pacman")
        (self.bin / "wf-recorder").unlink()
        output, status, calls = self.run_install("\n")
        self.assertEqual((status, calls), (1, []))
        self.assertIn("Nothing installed. Install them later with: sudo pacman -S --needed wf-recorder\n", output)
        self.fake("wf-recorder")
        output, status, calls = self.run_install("")
        self.assertEqual((status, calls), (0, []))
        self.assertTrue(output.endswith("Nothing to install: every package Pentad uses is already here.\n"), output)

    def test_install_elsewhere_points_to_the_distribution(self):
        write(self.system / "etc/os-release", "ID=fedora\n")
        output, status, calls = self.run_install("y\n")
        self.assertEqual((status, calls), (1, []))
        self.assertIn("pentad doctor --install uses pacman, which is for Arch Linux", output)

    def test_the_bundled_geist_counts_without_the_system_font(self):
        self.fake("fc-list", 'echo "Noto Sans"')
        output, _ = self.run_doctor()
        self.assertIn("missing  Geist font", output)
        write(self.root / "assets/fonts/Geist-Variable.ttf")
        output, _ = self.run_doctor()
        self.assertIn("ok       Geist font", output)

if __name__ == "__main__":
    unittest.main()
