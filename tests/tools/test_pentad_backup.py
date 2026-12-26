import importlib.util
import io
import json
import sys
import tarfile
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[2] / "tools"
sys.path.insert(0, str(TOOLS))
SPEC = importlib.util.spec_from_file_location("pentad_backup", TOOLS / "pentad_backup.py")
backup = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(backup)

NO_APPS = lambda: {"repo": ["fish", "kitty"], "aur": ["quickshell-git"], "flatpak": ["org.gimp.GIMP"]}


def write_json(path: Path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value), encoding="utf-8")


def tar_with(path: Path, members: dict):
    with tarfile.open(path, "w:gz") as archive:
        for name, data in members.items():
            if isinstance(data, tarfile.TarInfo):
                archive.addfile(data)
                continue
            raw = data if isinstance(data, bytes) else json.dumps(data).encode()
            info = tarfile.TarInfo(name)
            info.size = len(raw)
            archive.addfile(info, io.BytesIO(raw))


class BackupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.old = Path(self.temp.name) / "old"
        self.new = Path(self.temp.name) / "new"
        self.old.mkdir()
        self.new.mkdir()
        self.env_old = {"HOME": str(self.old)}
        self.env_new = {"HOME": str(self.new)}
        config = self.old / ".config/pentad"
        write_json(config / "theme.json", {"schemaVersion": 1, "accent": "#112233"})
        write_json(config / "models.json", {"schemaVersion": 1, "providers": [
            {"id": "openai", "credential": "secret://pentad/providers/openai", "baseUrl": "https://user:pw@api.example.com/v1"}]})
        write_json(config / "layout.json", {"schemaVersion": 1, "widgets": [
            {"moduleId": "pentad.chat", "settings": {"apiKey": "sk-live-123", "apiKeyEnv": "OPENAI", "maxTokens": 400}}]})
        write_json(config / "displays.json", {"schemaVersion": 1, "profiles": {"DP-1": {}}})
        pictures = self.old / "Pictures/Wallpapers"
        pictures.mkdir(parents=True)
        (pictures / "lake.jpg").write_bytes(b"lake")
        (pictures / "notes.txt").write_text("not a wallpaper")
        outside = Path(self.temp.name) / "shared"
        outside.mkdir()
        (outside / "dunes.png").write_bytes(b"dunes")
        write_json(config / "wallpaper.json", {"schemaVersion": 1, "path": str(outside / "dunes.png"),
                                               "directory": "~/Pictures/Wallpapers", "outputs": {}})
        self.stamp = datetime(2026, 12, 23, 10, 0, tzinfo=timezone.utc)

    def export(self, **request):
        return backup.export(dict({"operation": "export"}, **request), self.env_old, NO_APPS, self.stamp)

    def test_modes_and_their_pictures_travel_but_the_active_snapshot_does_not(self):
        picture = self.old / 'mode.png'
        picture.write_bytes(b'mode picture')
        config = self.old / '.config/pentad'
        write_json(config / 'modes.json', {'schemaVersion': 1, 'items': [
            {'id': 'study', 'name': 'Study', 'wallpaper': '~/mode.png'}]})
        write_json(self.old / '.local/state/pentad/mode-state.json', {'activeId': 'study'})
        reply = self.export()
        self.assertEqual(reply['wallpapers'], 3)
        with tarfile.open(reply['path']) as archive:
            self.assertIn('config/modes.json', archive.getnames())
            self.assertNotIn('config/mode-state.json', archive.getnames())
            self.assertTrue(any(name.endswith('-mode.png') for name in archive.getnames()))

    def test_export_writes_one_file_without_secrets_or_machine_documents(self):
        reply = self.export()
        self.assertTrue(reply["ok"])
        self.assertEqual(Path(reply["path"]).name, "pentad-backup-2026-12-23.tar.gz")
        self.assertEqual(reply["wallpapers"], 2)
        self.assertEqual(reply["apps"], 4)
        with tarfile.open(reply["path"]) as archive:
            names = archive.getnames()
            raw = b"".join(archive.extractfile(name).read() for name in names if name.startswith("config/"))
        self.assertIn("config/theme.json", names)
        self.assertNotIn("config/displays.json", names)
        for secret in (b"secret://", b"sk-live-123", b"user:pw", b"OPENAI"):
            self.assertNotIn(secret, raw)
        self.assertIn(b"maxTokens", raw)
        self.assertEqual(oct(Path(reply["path"]).stat().st_mode & 0o777), "0o600")
        # A second backup the same day keeps the first one.
        self.assertTrue(self.export()["path"].endswith("2026-12-23-2.tar.gz"))

    def test_a_safety_copy_goes_to_the_state_folder_without_wallpapers(self):
        reply = self.export(safety=True, folder="/ignored")
        self.assertEqual(Path(reply["path"]).parent, self.old / ".local/state/pentad/backups")
        self.assertTrue(Path(reply["path"]).name.startswith("before-restore-2026-12-23"))
        self.assertEqual((reply["wallpapers"], reply["apps"]), (0, 0))

    def test_scrub_keeps_structure_and_harmless_values(self):
        value = {"credentialRef": "secret://pentad/x", "authToken": "t", "maxTokens": 3, "list": ["secret://a", "ok"],
                 "url": "https://me@cal.example.com/dav", "token": 5}
        self.assertEqual(backup.scrub(value), {"credentialRef": "", "authToken": "", "maxTokens": 3, "list": ["", "ok"],
                                               "url": "https://cal.example.com/dav", "token": 5})

    def test_inspect_and_restore_on_another_computer(self):
        path = self.export()["path"]
        reply = backup.inspect({"path": path}, self.env_new)
        self.assertTrue(reply["ok"])
        self.assertEqual(sorted(reply["documents"]), ["layout", "models", "theme", "wallpaper"])
        self.assertEqual(json.loads(reply["documents"]["theme"])["accent"], "#112233")
        self.assertEqual(reply["apps"], {"repo": 2, "aur": 1, "flatpak": 1})
        self.assertEqual(reply["wallpapers"], 2)
        # A different picture already sits where lake.jpg goes: it stays, the restored one gets a new name.
        taken = self.new / "Pictures/Wallpapers/lake.jpg"
        taken.parent.mkdir(parents=True)
        taken.write_bytes(b"someone else's lake")
        restored = backup.restore_wallpapers({"path": path}, self.env_new)
        self.assertEqual(restored["failed"], [])
        moved = restored["moved"]
        self.assertEqual(moved["~/Pictures/Wallpapers/lake.jpg"], "~/Pictures/Wallpapers/lake (2).jpg")
        dunes = next(key for key in moved if key.endswith("dunes.png"))
        self.assertEqual(moved[dunes], "~/Pictures/Wallpapers/dunes.png")
        self.assertEqual(taken.read_bytes(), b"someone else's lake")
        self.assertEqual((self.new / "Pictures/Wallpapers/lake (2).jpg").read_bytes(), b"lake")
        # Restoring twice reuses the copies instead of making more.
        again = backup.restore_wallpapers({"path": path}, self.env_new)["moved"]
        self.assertEqual(again, moved)

    def test_a_crafted_backup_cannot_place_files_where_programs_read_them(self):
        path = Path(self.temp.name) / "crafted.tar.gz"
        manifest = {"format": "pentad-backup", "version": 1, "documents": [], "apps": {"repo": ["fish; rm -rf /", "ok"]},
                    "wallpapers": [{"stored": "~/x.png", "relative": "~/.config/autostart/x.png", "member": "wallpapers/0-x.png"},
                                   {"stored": "~/y.png", "relative": "~/../../etc/y.png", "member": "wallpapers/1-y.png"},
                                   {"stored": "~/z.desktop", "relative": "~/z.desktop", "member": "wallpapers/2-z.desktop"}]}
        tar_with(path, {"manifest.json": manifest, "wallpapers/0-x.png": b"x", "wallpapers/1-y.png": b"y",
                        "wallpapers/2-z.desktop": b"[Desktop Entry]"})
        moved = backup.restore_wallpapers({"path": str(path)}, self.env_new)["moved"]
        self.assertEqual(moved, {"~/x.png": "~/Pictures/Wallpapers/x.png", "~/y.png": "~/Pictures/Wallpapers/y.png"})
        self.assertFalse((self.new / ".config").exists())
        self.assertEqual(backup.read_manifest(tarfile.open(path))["apps"]["repo"], ["ok"])

    def test_refusals(self):
        with self.assertRaises(backup.BackupError) as caught:
            backup.export({"folder": "relative"}, self.env_old, NO_APPS)
        self.assertEqual(caught.exception.reason, "invalid-request")
        with self.assertRaises(backup.BackupError) as caught:
            backup.inspect({"path": "relative.tar.gz"})
        self.assertEqual(caught.exception.reason, "invalid-request")
        not_tar = Path(self.temp.name) / "photo.jpg"
        not_tar.write_bytes(b"\xff\xd8 jpeg")
        with self.assertRaises(backup.BackupError) as caught:
            backup.inspect({"path": str(not_tar)})
        self.assertEqual(caught.exception.reason, "not-a-backup")
        newer = Path(self.temp.name) / "newer.tar.gz"
        tar_with(newer, {"manifest.json": {"format": "pentad-backup", "version": 99}})
        with self.assertRaises(backup.BackupError) as caught:
            backup.inspect({"path": str(newer)})
        self.assertEqual(caught.exception.reason, "too-new")
        link = Path(self.temp.name) / "link.tar.gz"
        info = tarfile.TarInfo("config/theme.json")
        info.type = tarfile.SYMTYPE
        info.linkname = "/etc/shadow"
        tar_with(link, {"manifest.json": {"format": "pentad-backup", "version": 1}, "config/theme.json": info})
        with self.assertRaises(backup.BackupError) as caught:
            backup.inspect({"path": str(link)})
        self.assertEqual(caught.exception.reason, "not-a-backup")

    def test_install_apps_opens_one_terminal_for_what_is_missing(self):
        path = self.export()["path"]
        started = []
        with patch.object(backup, "installed_here", lambda: {"fish"}), \
                patch.object(backup, "available", lambda names: set(names)), \
                patch.object(backup, "aur_helper", lambda: "paru"), \
                patch.object(backup.shutil, "which", lambda name: f"/usr/bin/{name}"), \
                patch.object(backup, "terminal_command", lambda preferred, inner: ["kitty", "--", *inner]), \
                patch.object(backup.subprocess, "Popen", lambda argv, **kwargs: started.append(argv)):
            reply = backup.install_apps({"path": path}, self.env_new)
        self.assertEqual(reply, {"ok": True, "repo": 1, "aur": 1, "flatpak": 1, "opened": True})
        self.assertEqual(started[0][-4:], ["kitty", "quickshell-git", "paru", "org.gimp.GIMP"])
        with patch.object(backup, "installed_here", lambda: {"fish", "kitty", "quickshell-git", "org.gimp.GIMP"}), \
                patch.object(backup, "available", lambda names: set(names)), \
                patch.object(backup, "aur_helper", lambda: "paru"), \
                patch.object(backup.shutil, "which", lambda name: f"/usr/bin/{name}"):
            self.assertEqual(backup.install_apps({"path": path}, self.env_new)["opened"], False)

    def test_main_speaks_json(self):
        out = io.StringIO()
        backup.main(io.StringIO('{"operation": "nope"}\n'), out)
        self.assertEqual(json.loads(out.getvalue()), {"ok": False, "reason": "invalid-request"})


if __name__ == "__main__":
    unittest.main()
