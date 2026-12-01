import importlib.util
import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("pentad_appearance", ROOT / "tools/pentad_appearance.py")
appearance = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = appearance
SPEC.loader.exec_module(appearance)


class FakeSettings:
    def __init__(self, values, refuse=()):
        self.values = dict(values)
        self.refuse = set(refuse)
        self.writes = []

    def get(self, key):
        return self.values.get(key)

    def set(self, key, value):
        if (key, value) in self.refuse:
            return False
        self.writes.append((key, value))
        self.values[key] = value
        return True


class GtkThemeTests(unittest.TestCase):
    def test_switches_only_between_installed_variants(self):
        available = {"Adwaita", "Adwaita-dark", "Orchis", "Orchis-Dark", "Lonely"}
        self.assertEqual(appearance.gtk_theme_for("Adwaita", "dark", available), "Adwaita-dark")
        self.assertEqual(appearance.gtk_theme_for("Adwaita-dark", "light", available), "Adwaita")
        self.assertEqual(appearance.gtk_theme_for("Orchis", "dark", available), "Orchis-Dark")
        self.assertEqual(appearance.gtk_theme_for("Orchis-Dark", "light", available), "Orchis")
        self.assertEqual(appearance.gtk_theme_for("Lonely", "dark", available), "Lonely", "no dark variant: left alone")
        self.assertEqual(appearance.gtk_theme_for("Gone-dark", "light", available), "Gone-dark", "light variant missing")
        self.assertEqual(appearance.gtk_theme_for("Orchis-Dark", "dark", available), "Orchis-Dark")

    def test_installed_themes_need_a_gtk3_folder(self):
        with tempfile.TemporaryDirectory() as home:
            (Path(home) / ".themes/Nord/gtk-3.0").mkdir(parents=True)
            (Path(home) / ".themes/Nord-dark/gtk-2.0").mkdir(parents=True)
            names = appearance.installed_themes({"HOME": home, "XDG_DATA_DIRS": home + "/none"})
        self.assertIn("Nord", names)
        self.assertNotIn("Nord-dark", names)
        self.assertIn("Adwaita-dark", names)


class ApplyTests(unittest.TestCase):
    def test_dark_sets_scheme_and_theme_once(self):
        settings = FakeSettings({"color-scheme": "default", "gtk-theme": "Adwaita"})
        result = appearance.apply("dark", settings, {"Adwaita", "Adwaita-dark"})
        self.assertEqual(result, {"ok": True, "changed": ["color-scheme", "gtk-theme"], "reason": ""})
        again = appearance.apply("dark", settings, {"Adwaita", "Adwaita-dark"})
        self.assertEqual(again["changed"], [], "nothing is written when the values already match")

    def test_light_falls_back_to_default_on_old_schemas(self):
        settings = FakeSettings({"color-scheme": "prefer-dark", "gtk-theme": "Custom"}, refuse={("color-scheme", "prefer-light")})
        result = appearance.apply("light", settings, set())
        self.assertTrue(result["ok"])
        self.assertEqual(settings.values["color-scheme"], "default")
        self.assertEqual(settings.values["gtk-theme"], "Custom")

    def test_missing_schema_is_reported(self):
        self.assertEqual(appearance.apply("dark", FakeSettings({}), set())["reason"], "no-schema")

    def test_missing_gsettings_is_not_an_error(self):
        out = io.StringIO()
        with redirect_stdout(out):
            code = appearance.main(["x", "dark"], {"PATH": "/nonexistent"})
        self.assertEqual(code, 0)
        self.assertEqual(json.loads(out.getvalue())["reason"], "missing")

    def test_bad_arguments(self):
        self.assertEqual(appearance.main(["x", "sepia"], {"PATH": ""}), 2)


if __name__ == "__main__":
    unittest.main()
