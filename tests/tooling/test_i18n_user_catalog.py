"""The helpers read the user's own catalogs ($XDG_CONFIG_HOME/pentad/catalogs), like the shell."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import pentad_i18n  # noqa: E402


def write(path: Path, value: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value), encoding="utf-8")


class ShippedCatalogKeysTest(unittest.TestCase):
    def test_each_object_key_is_unique_before_the_catalog_is_loaded(self):
        # Ordinary JSON decoding silently discards an earlier translation with the same key.
        for path in sorted((ROOT / "quickshell/catalogs").glob("*.json")):
            with self.subTest(catalog=path.name):
                def unique(pairs):
                    result = {}
                    for key, value in pairs:
                        if key in result:
                            self.fail(f"duplicate catalog key: {key!r}")
                        result[key] = value
                    return result

                json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)


class UserCatalogTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.shipped = self.root / "shipped"
        self.config = self.root / "config"
        self.env = {"XDG_CONFIG_HOME": str(self.config), "PENTAD_CATALOG_DIR": str(self.shipped), "LANG": "xx_XX.UTF-8"}
        write(self.shipped / "xx.json", {"plural": "east-slavic", "messages": {
            "Settings": "[Settings]", "Open {name}": "[Open {name}]",
            "{count} file": {"one": "[{count} file]", "few": "[{count} files, few]", "many": "[{count} files, many]"}}})

    def test_user_messages_are_layered_over_the_shipped_catalog(self):
        write(self.config / "pentad/catalogs/xx.json", {"messages": {"Settings": "<Settings>", "Extra": "<Extra>"}})
        text = pentad_i18n.Text.from_env(self.env)
        self.assertEqual(text("Settings"), "<Settings>")
        self.assertEqual(text("Extra"), "<Extra>")
        self.assertEqual(text("Open {name}", name="x"), "[Open x]")
        self.assertEqual(text.plural(3, "{count} file", "{count} files"), "[3 files, few]", "the shipped plural rule stays")

    def test_a_user_catalog_alone_adds_a_language(self):
        write(self.config / "pentad/catalogs/yy.json", {"plural": "none", "messages": {"Settings": "<Settings>", "{count} file": {"other": "<{count}>"}}})
        text = pentad_i18n.Text.from_env({**self.env, "LANG": "yy_YY.UTF-8"})
        self.assertEqual(text("Settings"), "<Settings>")
        self.assertEqual(text.plural(1, "{count} file", "{count} files"), "<1>")
        self.assertEqual(text("Open {name}", name="x"), "Open x")

    def test_home_is_used_without_xdg_config_home_and_a_broken_file_is_ignored(self):
        env = {"HOME": str(self.root / "home"), "PENTAD_CATALOG_DIR": str(self.shipped), "LANG": "xx_XX.UTF-8"}
        target = self.root / "home/.config/pentad/catalogs/xx.json"
        target.parent.mkdir(parents=True)
        target.write_text("{ broken", encoding="utf-8")
        self.assertEqual(pentad_i18n.Text.from_env(env)("Settings"), "[Settings]")
        write(target, {"messages": {"Settings": "<Settings>"}})
        self.assertEqual(pentad_i18n.Text.from_env(env)("Settings"), "<Settings>")
        self.assertEqual(pentad_i18n.Text.from_env({"LANG": "xx_XX.UTF-8", "PENTAD_CATALOG_DIR": str(self.shipped)})("Settings"), "[Settings]")


if __name__ == "__main__":
    unittest.main()
