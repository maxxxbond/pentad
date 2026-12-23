import io
import json
import os
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch
import urllib.error
import urllib.request
from itertools import count
from pathlib import Path
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[2] / "tools"
sys.path.insert(0, str(TOOLS))
import pentad_adapter_rules as rules  # noqa: E402
import pentad_game_adapters as adapters  # noqa: E402

ME, MATE = "76561198000000001", "76561198000000002"


def cs2_manifest(**changes):
    manifest = {
        "adapterApi": 1, "id": "someone.cs2", "name": "CS2 highlights", "version": "1.0.0", "minPentad": "0.2",
        "games": ["steam/730"], "docs": "https://developer.valvesoftware.com/wiki/Counter-Strike",
        "sources": [{"id": "gsi", "type": "valve-gsi", "folder": "game/csgo/cfg",
                     "data": ["provider", "map", "round", "player_id", "player_state", "player_match_stats"]}],
        "own": "provider.steamid == player.steamid",
        "scopes": {"round": {"key": "map.round", "start": "player.state.round_kills > 0",
                             "ends": "round.phase == 'over' || player.state.health == 0", "quietSeconds": 6}},
        "rules": [
            {"id": "ace", "scope": "round", "when": "player.state.round_kills >= 5",
             "emit": {"kind": "ace", "label": "Ace", "weight": 1.0}},
            {"id": "3k", "scope": "round", "when": "player.state.round_kills >= 3",
             "emit": {"kind": "multikill", "label": "3 kills", "weight": 0.6}},
            {"id": "mvp", "scope": "round", "when": "rises(player.match_stats.mvps) && player.state.round_kills > 0",
             "emit": {"kind": "mvp", "label": "Round MVP", "weight": 0.5}},
        ],
    }
    manifest.update(changes)
    return manifest


def log_manifest(**changes):
    manifest = {
        "adapterApi": 1, "id": "someone.minecraft", "name": "Minecraft", "version": "1.0.0", "games": ["window/minecraft"],
        "docs": "https://minecraft.wiki/w/Logs",
        "sources": [{"id": "log", "type": "log", "path": "${home}/game/logs/latest.log"}],
        "remember": [{"match": "Setting user: (?P<name>\\w{1,16})$", "set": {"player": "m.name"}}],
        "rules": [
            {"id": "goal", "match": "\\[CHAT\\] (?P<who>\\w{1,16}) has reached the goal \\[(?P<what>[^\\]]{1,60})\\]",
             "when": "m.who == vars.player", "emit": {"kind": "achievement", "label": "{m.what}", "weight": 0.7}},
            {"id": "any", "match": "\\[CHAT\\] (?P<who>\\w{1,16}) has", "when": "m.who == vars.player",
             "emit": {"kind": "custom", "label": "Something", "weight": 0.2}},
        ],
    }
    manifest.update(changes)
    return manifest


def gsi(round_number, kills, *, steam=ME, phase="live", health=100, mvps=0, total=0, deaths=0):
    return {"provider": {"steamid": ME}, "map": {"phase": "live", "round": round_number}, "round": {"phase": phase},
            "player": {"steamid": steam, "state": {"health": health, "round_kills": kills},
                       "match_stats": {"mvps": mvps, "kills": total, "deaths": deaths}}}


CS2_STATS = [
    {"id": "kills", "label": "Kills", "labels": {"uk": "Вбивства"}, "value": "player.match_stats.kills"},
    {"id": "deaths", "label": "Deaths", "value": "player.match_stats.deaths"},
    {"id": "best_round", "label": "Best round", "value": "player.state.round_kills", "keep": "max"},
    {"id": "aces", "label": "Aces", "when": "rises(player.state.round_kills) && player.state.round_kills == 5", "keep": "count"},
]


class ConditionTests(unittest.TestCase):
    def run_condition(self, text, scope):
        return rules.evaluate(rules.compile_condition(text), scope)

    def test_fields_comparisons_and_logic(self):
        scope = {"a": {"b": 3, "name": "Ace", "list": [1, 2]}, "flag": True}
        self.assertTrue(self.run_condition("a.b >= 3 && flag", scope))
        self.assertTrue(self.run_condition("a.b + 1 == 4 || false", scope))
        self.assertTrue(self.run_condition("!(a.b < 2) && a['name'].startsWith('A') && a.list[1] == 2", scope))
        self.assertTrue(self.run_condition("size(a.list) == 2 && int('12') == 12 && has(a.b) && !has(a.missing)", scope))
        self.assertTrue(self.run_condition("a.name.contains(\"c\") && 'it\\'s'.endsWith('s')", scope))

    def test_missing_fields_are_null_and_never_order(self):
        self.assertFalse(self.run_condition("a.b.c > 0", {}))
        self.assertFalse(self.run_condition("a.b.c < 0", {}))
        self.assertTrue(self.run_condition("a.b == null", {}))
        self.assertIsNone(self.run_condition("1 / 0", {}))
        self.assertFalse(self.run_condition("'3' == 3", {}))
        self.assertTrue(self.run_condition("3 == 3.0", {}))

    def test_refuses_what_is_not_in_the_language(self):
        for text in ["", "a.b(", "exec('x')", "a.b.lower()", "a = 1", "rises(1)", "a ? b : c", "x" * 600,
                     "(" * 30 + "1" + ")" * 30, " + ".join(["a"] * 200), "'\\x41'"]:
            with self.subTest(text=text[:40]):
                with self.assertRaises(rules.ManifestError):
                    rules.compile_condition(text)


class PatternTests(unittest.TestCase):
    def test_safe_patterns(self):
        self.assertTrue(rules.compile_pattern(r"\[CHAT\] (?P<who>\w{1,16}) has made \[(?P<what>[^\]]{1,60})\]").search(
            "[CHAT] Steve has made [Stone Age]"))

    def test_slow_or_unbounded_patterns_are_refused(self):
        for pattern in [r"(a+)+$", r"(\w*)*x", r"(a|aa)+(b+)+", r"(.)\1", r"(?=a)a", r"(?<!a)b", "x" * 400, "(", r"(?:a{2,}){3,}"]:
            with self.subTest(pattern=pattern[:30]):
                with self.assertRaises(rules.ManifestError):
                    rules.compile_pattern(pattern)


class ManifestTests(unittest.TestCase):
    def test_valid_manifests(self):
        self.assertEqual(rules.validate(cs2_manifest())["id"], "someone.cs2")
        self.assertEqual(rules.validate(log_manifest())["sources"][0]["paths"], ["${home}/game/logs/latest.log"])

    def refused(self, manifest):
        with self.assertRaises(rules.ManifestError):
            rules.validate(manifest)

    def test_unknown_keys_and_wrong_shapes(self):
        self.refused(cs2_manifest(script="rm -rf ~"))
        self.refused(cs2_manifest(adapterApi=2))
        self.refused(cs2_manifest(id="CS2"))
        self.refused(cs2_manifest(docs="http://example.org"))
        self.refused(cs2_manifest(games=["/usr/bin/cs2"]))
        source = dict(cs2_manifest()["sources"][0], template='"exec" "autoexec"')
        self.refused(cs2_manifest(sources=[source]))
        self.refused(cs2_manifest(sources=[dict(source, folder="../../.config")]))
        self.refused(cs2_manifest(sources=[dict(cs2_manifest()["sources"][0], data=["provider", "rm"])]))
        self.refused(log_manifest(games=["window/minecraft"], sources=[{"id": "gsi", "type": "valve-gsi", "folder": "cfg", "data": ["map"]}]))

    def test_paths_stay_in_their_folders(self):
        for path in ["/etc/passwd", "${home}/../x.log", "${home}/.ssh/known_hosts.txt", "${home}/a/**/x.log", "${home}/notes.md",
                     "${home}/.local/share/keyrings/x.json", "${install}/x.log", "$HOME/x.log", "${home}/a\\b.log"]:
            with self.subTest(path=path):
                self.refused(log_manifest(sources=[{"id": "log", "type": "log", "path": path}]))

    def test_rules_emit_and_scopes(self):
        rule = cs2_manifest()["rules"][0]
        self.refused(cs2_manifest(rules=[dict(rule, emit=dict(rule["emit"], kind="explode"))]))
        self.refused(cs2_manifest(rules=[dict(rule, emit=dict(rule["emit"], weight=2))]))
        self.refused(cs2_manifest(rules=[dict(rule, emit=dict(rule["emit"], label="{player.name}"))]))
        self.refused(cs2_manifest(rules=[dict(rule, scope="match")]))
        self.refused(cs2_manifest(rules=[dict(rule, match="x")]))
        self.refused(cs2_manifest(rules=[rule, rule]))

    def test_stats_and_the_card(self):
        checked = rules.validate(cs2_manifest(stats=CS2_STATS, card=["kills", "aces"]))
        self.assertEqual([stat["id"] for stat in checked["stats"]], ["kills", "deaths", "best_round", "aces"])
        self.assertEqual(checked["stats"][0]["labels"], {"uk": "Вбивства"})
        self.assertEqual(checked["card"], ["kills", "aces"])
        # Without a card the first three stats are on it.
        self.assertEqual(rules.validate(cs2_manifest(stats=CS2_STATS))["card"], ["kills", "deaths", "best_round"])
        self.assertEqual(rules.validate(cs2_manifest())["stats"], [])
        stat = CS2_STATS[0]
        self.refused(cs2_manifest(stats=[dict(stat, id="kills") for _ in range(2)]))
        self.refused(cs2_manifest(stats=[dict(stat, id=f"s{index}") for index in range(7)]))
        self.refused(cs2_manifest(stats=[dict(stat, label="A label much longer than the card has room for")]))
        self.refused(cs2_manifest(stats=[dict(stat, labels={"Ukrainian": "Вбивства"})]))
        self.refused(cs2_manifest(stats=[dict(stat, labels={"uk": "x\u001b[31m"})]))
        self.refused(cs2_manifest(stats=[dict(stat, keep="average")]))
        self.refused(cs2_manifest(stats=[dict(stat, keep="count")]))
        self.refused(cs2_manifest(stats=[{"id": "x", "label": "X"}]))
        self.refused(cs2_manifest(stats=[dict(stat, value="player.name(")]))
        self.refused(cs2_manifest(stats=[dict(stat, match="kills")]))
        self.refused(cs2_manifest(stats=[dict(stat, script="x")]))
        self.refused(cs2_manifest(stats=CS2_STATS, card=["kills", "kills"]))
        self.refused(cs2_manifest(stats=CS2_STATS, card=["kills", "deaths", "aces", "best_round"]))
        self.refused(cs2_manifest(stats=CS2_STATS, card=["headshots"]))
        # Stats read what the sources already give: they ask for nothing new.
        self.assertEqual(rules.permissions_hash(rules.validate(cs2_manifest())),
                         rules.permissions_hash(rules.validate(cs2_manifest(stats=CS2_STATS))))

    def test_permissions_follow_the_sources_only(self):
        first = rules.validate(cs2_manifest())
        kinds = [item["kind"] for item in rules.permissions(first)]
        self.assertEqual(kinds, ["listen-local", "game-file-add", "save-clips"])
        other_rules = rules.validate(cs2_manifest(rules=cs2_manifest()["rules"][:1], version="1.1.0"))
        self.assertEqual(rules.permissions_hash(first), rules.permissions_hash(other_rules))
        more_data = rules.validate(cs2_manifest(sources=[dict(cs2_manifest()["sources"][0], data=["provider", "allplayers_state"])]))
        self.assertNotEqual(rules.permissions_hash(first), rules.permissions_hash(more_data))
        self.assertEqual([item["kind"] for item in rules.permissions(rules.validate(log_manifest()))], ["read-file", "save-clips"])


class EngineTests(unittest.TestCase):
    def test_a_multikill_waits_for_the_best_and_spectating_counts_for_nothing(self):
        engine = rules.Engine(cs2_manifest())
        events = []
        for at, payload in [(0, gsi(3, 0)), (10, gsi(3, 1)), (11, gsi(3, 3)), (13, gsi(3, 4)), (14, gsi(3, 5, phase="over")),
                            (20, gsi(4, 0)), (21, gsi(4, 4, steam=MATE)), (30, gsi(4, 0, phase="over"))]:
            events += engine.tick(at) + engine.feed("gsi", payload, at)
        self.assertEqual([(e["rule"], e["seconds"]) for e in events], [("ace", 10)])

    def test_quiet_rounds_finish_on_tick_and_rises_needs_a_baseline(self):
        engine = rules.Engine(cs2_manifest())
        self.assertEqual(engine.feed("gsi", gsi(5, 3, mvps=4), 0), [])
        self.assertEqual(engine.tick(5), [])
        self.assertEqual([e["rule"] for e in engine.tick(6.5)], ["3k"])
        # The first payload after a restart only sets where rises() starts from.
        fresh = rules.Engine(cs2_manifest())
        self.assertEqual(fresh.feed("gsi", gsi(6, 1, phase="over", mvps=4), 0), [])
        self.assertEqual([e["rule"] for e in fresh.feed("gsi", gsi(6, 1, phase="over", mvps=5), 1)], ["mvp"])

    def test_log_rules_remember_the_player_and_take_the_weightiest_rule(self):
        engine = rules.Engine(log_manifest())
        self.assertEqual(engine.feed("log", "[main/INFO]: Setting user: Steve", 0, catch_up=True), [])
        self.assertEqual(engine.feed("log", "[CHAT] Steve has reached the goal [Into Fire]", 0, catch_up=True), [])
        self.assertEqual(engine.feed("log", "[CHAT] Alex has reached the goal [Into Fire]", 1), [])
        found = engine.feed("log", "[CHAT] Steve has reached the goal [Into Fire]", 2)
        self.assertEqual([(e["rule"], e["label"]) for e in found], [("goal", "Into Fire")])

    def test_stats_keep_the_last_the_most_and_a_count_for_the_player_only(self):
        engine = rules.Engine(cs2_manifest(stats=CS2_STATS, card=["kills", "aces"]))
        self.assertIsNone(engine.take_stats())
        engine.feed("gsi", gsi(1, 0, total=3, deaths=1), 0, catch_up=True)
        self.assertIsNone(engine.take_stats(), "what came before Pentad listened counts for nothing")
        engine.feed("gsi", gsi(1, 2, total=5, deaths=1), 1)
        engine.feed("gsi", gsi(1, 5, total=8, deaths=1), 2)
        engine.feed("gsi", gsi(2, 9, total=40, steam=MATE), 3)
        engine.feed("gsi", gsi(2, 1, total=9, deaths=2), 4)
        numbers = engine.take_stats()
        self.assertEqual({item["id"]: item["value"] for item in numbers["items"]},
                         {"kills": 9, "deaths": 2, "best_round": 5, "aces": 1})
        self.assertEqual(numbers["card"], ["kills", "aces"])
        self.assertEqual(numbers["items"][0], {"id": "kills", "label": "Kills", "labels": {"uk": "Вбивства"}, "value": 9})
        self.assertIsNone(engine.take_stats(), "only a change is sent again")
        engine.feed("gsi", gsi(2, 1, total=9, deaths=2), 5)
        self.assertIsNone(engine.take_stats())

    def test_log_stats_count_matching_lines(self):
        manifest = log_manifest(stats=[{"id": "goals", "label": "Goals", "keep": "count",
                                        "match": "\\[CHAT\\] (?P<who>\\w{1,16}) has reached the goal", "when": "m.who == vars.player"}])
        engine = rules.Engine(manifest)
        engine.feed("log", "[main/INFO]: Setting user: Steve", 0, catch_up=True)
        engine.feed("log", "[CHAT] Steve has reached the goal [A]", 1)
        engine.feed("log", "[CHAT] Alex has reached the goal [A]", 2)
        engine.feed("log", "[CHAT] Steve has reached the goal [B]", 3)
        self.assertEqual(engine.take_stats()["items"][0]["value"], 2)

    def test_labels_are_short_plain_text(self):
        manifest = log_manifest(rules=[{"id": "x", "match": "says (?P<text>.{1,200})", "emit": {"kind": "custom", "label": "{m.text}", "weight": 1}}])
        engine = rules.Engine(manifest)
        found = engine.feed("log", "says " + "\x1b[31m" + "a" * 100, 0)
        self.assertEqual(len(found[0]["label"]), rules.MAX_LABEL)
        self.assertNotIn("\x1b", found[0]["label"])


def git(*args, cwd):
    subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.org", *args], cwd=cwd, check=True, capture_output=True)


class Fixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        base = Path(self.tmp.name)
        self.base = base
        self.library = base / "steam"
        apps = self.library / "steamapps"
        apps.mkdir(parents=True)
        (apps / "appmanifest_730.acf").write_text('"AppState"\n{\n\t"appid"\t\t"730"\n\t"installdir"\t\t"Counter-Strike Global Offensive"\n}\n')
        self.cfg = apps / "common" / "Counter-Strike Global Offensive" / "game" / "csgo" / "cfg"
        self.cfg.mkdir(parents=True)
        self.env = {"HOME": str(base / "home"), "XDG_DATA_HOME": str(base / "data"), "XDG_STATE_HOME": str(base / "state"),
                    "XDG_CACHE_HOME": str(base / "cache"), "PENTAD_STEAM_LIBRARIES": str(self.library),
                    "PATH": os.environ.get("PATH", "")}
        self.repo = base / "repo"
        self.repo.mkdir()
        git("init", "-q", "-b", "main", cwd=self.repo)
        self.write_repo(cs2_manifest())
        old_protocol, old_valid = adapters.git.ALLOWED_PROTOCOL, adapters.git.valid_url
        adapters.git.ALLOWED_PROTOCOL = "file"
        adapters.git.valid_url = lambda url: isinstance(url, str) and url.startswith("file://")

        def restore():
            adapters.git.ALLOWED_PROTOCOL, adapters.git.valid_url = old_protocol, old_valid
        self.addCleanup(restore)
        self.url = self.repo.as_uri()

    def write_repo(self, manifest, extra=None):
        (self.repo / "manifest.json").write_text(json.dumps(manifest))
        for name, text in (extra or {}).items():
            (self.repo / name).write_text(text)
        git("add", "-A", cwd=self.repo)
        git("commit", "-q", "-m", "change", cwd=self.repo)

    def request(self, **payload):
        out = io.StringIO()
        adapters.serve_request(io.StringIO(json.dumps(payload) + "\n"), out, self.env)
        return json.loads(out.getvalue())

    def install(self):
        found = self.request(operation="inspect", url=self.url)
        self.assertTrue(found["ok"], found)
        return self.request(operation="install", token=found["token"], hash=found["hash"])


class InstallTests(Fixture):
    def test_inspect_lists_permissions_and_install_needs_the_same_ones(self):
        found = self.request(operation="inspect", url=self.url)
        self.assertEqual(found["manifest"]["id"], "someone.cs2")
        self.assertEqual([item["kind"] for item in found["permissions"]], ["listen-local", "game-file-add", "save-clips"])
        refused = self.request(operation="install", token=found["token"], hash="0" * 64)
        self.assertEqual(refused["reason"], "consent-changed")
        done = self.request(operation="install", token=found["token"], hash=found["hash"])
        self.assertTrue(done["ok"], done)
        self.assertEqual(done["setup"], "ready")
        listed = self.request(operation="list")["adapters"]
        self.assertEqual([(item["id"], item["enabled"], item["problem"], item["local"]) for item in listed],
                         [("someone.cs2", True, "", False)])
        log = (self.base / "state" / "pentad" / "adapters.log").read_text().splitlines()
        self.assertEqual(json.loads(log[-1])["operation"], "install")

    def test_refuses_links_inside_the_repository(self):
        os.symlink("/etc/passwd", self.repo / "fixtures.json")
        git("add", "-A", cwd=self.repo)
        git("commit", "-q", "-m", "link", cwd=self.repo)
        # git checks the link out as a plain file (core.symlinks=false), so nothing points outside.
        found = self.request(operation="inspect", url=self.url)
        if found["ok"]:
            self.assertFalse((self.base / "cache").joinpath("pentad", "adapter-clones", found["token"], "tree", "fixtures.json").is_symlink())

    def test_changed_files_stop_the_adapter(self):
        self.install()
        manifest = self.base / "data" / "pentad" / "adapters" / "someone.cs2" / "manifest.json"
        manifest.write_text(manifest.read_text().replace('"3 kills"', '"three"'))
        entry = self.request(operation="list")["adapters"][0]
        self.assertEqual((entry["problem"], entry["enabled"]), ("changed", False))

    def test_updates_ask_again_only_when_permissions_change(self):
        self.install()
        self.write_repo(cs2_manifest(version="1.1.0"))
        updated = self.request(operation="update", id="someone.cs2")
        self.assertTrue(updated["changed"], updated)
        self.assertEqual(self.request(operation="update", id="someone.cs2")["changed"], False)
        wider = cs2_manifest(version="1.2.0", sources=[dict(cs2_manifest()["sources"][0], data=["provider", "allplayers_state"])])
        self.write_repo(wider)
        asked = self.request(operation="update", id="someone.cs2")
        self.assertTrue(asked["needsConsent"])
        self.assertEqual(self.request(operation="list")["adapters"][0]["version"], "1.1.0")
        self.assertTrue(any(item.get("data") == ["allplayers_state", "provider"] for item in asked["added"]))
        done = self.request(operation="install", token=asked["token"], hash=asked["hash"], replace=True)
        self.assertTrue(done["ok"], done)
        entry = self.request(operation="list")["adapters"][0]
        self.assertEqual((entry["version"], entry["previous"]), ("1.2.0", "1.1.0"))
        back = self.request(operation="rollback", id="someone.cs2")
        self.assertEqual(back["version"], "1.1.0")
        self.assertEqual(self.request(operation="list")["adapters"][0]["problem"], "")

    def test_disable_and_remove_take_the_file_out_of_the_game(self):
        self.install()
        written = self.cfg / rules.gsi_file_name("someone.cs2")
        self.assertIn('"uri"        "http://127.0.0.1:', written.read_text())
        self.assertNotIn("exec", written.read_text())
        self.request(operation="enable", id="someone.cs2", enabled=False)
        self.assertFalse(written.exists())
        self.assertFalse(self.request(operation="list")["adapters"][0]["enabled"])
        self.request(operation="enable", id="someone.cs2", enabled=True)
        self.assertTrue(written.exists())
        self.assertTrue(self.request(operation="remove", id="someone.cs2")["ok"])
        self.assertFalse(written.exists())
        self.assertEqual(self.request(operation="list")["adapters"], [])

    def test_prepare_keeps_its_port_and_removes_the_old_built_in_file(self):
        (self.cfg / adapters.LEGACY_GSI).write_text('"Pentad highlights"\n{\n}\n')
        (self.cfg / "gamestate_integration_hud.cfg").write_text('"Someone else"\n')
        self.install()
        first = adapters.read_state("someone.cs2", self.env)
        again = self.request(operation="prepare", id="someone.cs2")
        self.assertFalse(again["restartGame"])
        self.assertEqual(adapters.read_state("someone.cs2", self.env)["port"], first["port"])
        self.assertFalse((self.cfg / adapters.LEGACY_GSI).exists())
        self.assertTrue((self.cfg / "gamestate_integration_hud.cfg").exists())

    def test_a_folder_put_there_by_hand_is_local_and_never_replaced(self):
        local = self.base / "data" / "pentad" / "adapters" / "someone.cs2"
        local.mkdir(parents=True)
        (local / "manifest.json").write_text(json.dumps(cs2_manifest()))
        self.assertTrue(self.request(operation="list")["adapters"][0]["local"])
        found = self.request(operation="inspect", url=self.url)
        self.assertEqual(self.request(operation="install", token=found["token"], hash=found["hash"], replace=True)["reason"], "exists-local")
        self.assertEqual(self.request(operation="remove", id="someone.cs2")["reason"], "local")


class RunTests(Fixture):
    def start(self, adapter_id):
        out, stop = io.StringIO(), threading.Event()
        thread = threading.Thread(target=adapters.run, args=(adapter_id,), kwargs={"env": self.env, "stdout": out, "stop": stop})
        thread.start()
        self.addCleanup(lambda: (stop.set(), thread.join(5)))
        deadline = time.time() + 5
        while '"listening"' not in out.getvalue() and time.time() < deadline:
            time.sleep(0.02)
        return out

    def lines(self, out, wanted, timeout=5):
        deadline = time.time() + timeout
        while time.time() < deadline:
            found = [json.loads(line) for line in out.getvalue().splitlines()]
            if len(found) >= wanted:
                return found
            time.sleep(0.05)
        return [json.loads(line) for line in out.getvalue().splitlines()]

    def post(self, port, body):
        request = urllib.request.Request(f"http://127.0.0.1:{port}/", data=json.dumps(body).encode(), method="POST")
        try:
            return urllib.request.urlopen(request, timeout=3).status
        except urllib.error.HTTPError as error:
            return error.code

    def test_valve_gsi_events_end_to_end(self):
        self.install()
        state = adapters.read_state("someone.cs2", self.env)
        out = self.start("someone.cs2")
        self.assertEqual(self.post(state["port"], gsi(1, 5, phase="over")), 403)
        for kills, phase in [(0, "live"), (5, "over")]:
            self.assertEqual(self.post(state["port"], dict(gsi(1, kills, phase=phase), auth={"token": state["token"]})), 200)
        found = self.lines(out, 2)
        self.assertEqual(found[1]["event"]["rule"], "ace")
        self.assertEqual(found[1]["event"]["adapter"], "someone.cs2")

    def test_stats_are_sent_when_they_change(self):
        logs = self.base / "home" / "game" / "logs"
        logs.mkdir(parents=True)
        latest = logs / "latest.log"
        latest.write_text("Setting user: Steve\n")
        local = self.base / "data" / "pentad" / "adapters" / "someone.minecraft"
        local.mkdir(parents=True)
        manifest = log_manifest(stats=[{"id": "goals", "label": "Goals", "keep": "count",
                                        "match": "\\[CHAT\\] (?P<who>\\w{1,16}) has reached the goal", "when": "m.who == vars.player"}])
        (local / "manifest.json").write_text(json.dumps(manifest))
        self.assertTrue(self.request(operation="prepare", id="someone.minecraft")["ok"])
        out = self.start("someone.minecraft")
        with latest.open("a") as handle:
            handle.write("[CHAT] Steve has reached the goal [A]\n")
        found = self.lines(out, 3)
        stats = [line["stats"] for line in found if "stats" in line]
        self.assertEqual(stats, [{"items": [{"id": "goals", "label": "Goals", "labels": {}, "value": 1}], "card": ["goals"],
                                  "adapter": "someone.minecraft"}])

    def test_a_log_is_followed_across_a_new_file(self):
        logs = self.base / "home" / "game" / "logs"
        logs.mkdir(parents=True)
        latest = logs / "latest.log"
        latest.write_text("Setting user: Steve\n[CHAT] Steve has reached the goal [Old]\n")
        local = self.base / "data" / "pentad" / "adapters" / "someone.minecraft"
        local.mkdir(parents=True)
        (local / "manifest.json").write_text(json.dumps(log_manifest()))
        self.assertTrue(self.request(operation="prepare", id="someone.minecraft")["ok"])
        out = self.start("someone.minecraft")
        with latest.open("a") as handle:
            handle.write("[CHAT] Steve has reached the goal [Into Fire]\n")
        found = self.lines(out, 2)
        self.assertEqual(found[1]["event"]["label"], "Into Fire")
        # The game starts a new session: the old log is moved away and a new one written.
        latest.rename(logs / "old.log.txt")
        latest.write_text("Setting user: Steve\n[CHAT] Steve has reached the goal [Into the Nether]\n")
        found = self.lines(out, 3)
        self.assertEqual(found[2]["event"]["label"], "Into the Nether")

    def test_stopping_a_log_adapter_closes_its_open_file(self):
        logs = self.base / "home" / "game" / "logs"
        logs.mkdir(parents=True)
        (logs / "latest.log").write_text("Setting user: Steve\n")
        local = self.base / "data" / "pentad" / "adapters" / "someone.minecraft"
        local.mkdir(parents=True)
        (local / "manifest.json").write_text(json.dumps(log_manifest()))
        # Retain an independent reference: GC after run() must not masquerade as cleanup.
        stop, handles = threading.Event(), []
        original = adapters.Tail.poll
        def stop_after_first_poll(tail):
            original(tail)
            handles.append(tail.handle)
            stop.set()
        with patch.object(adapters.Tail, "poll", stop_after_first_poll):
            self.assertEqual(adapters.run("someone.minecraft", env=self.env, stdout=io.StringIO(), stop=stop), 0)
        self.assertEqual(len(handles), 1)
        self.addCleanup(handles[0].close)
        self.assertTrue(handles[0].closed)

    def test_log_lines_written_at_readiness_are_live_exactly_once(self):
        path = self.base / "home" / "game" / "logs" / "latest.log"
        path.parent.mkdir(parents=True)
        local = self.base / "data" / "pentad" / "adapters" / "someone.minecraft"
        local.mkdir(parents=True)
        source = dict(log_manifest()["sources"][0], encoding="utf-16")
        (local / "manifest.json").write_text(json.dumps(log_manifest(sources=[source])))
        header = "Setting user: Steve\n"
        goal = "[CHAT] Steve has reached the goal [{}]\n"
        original_get = adapters.Inbox.get

        scenarios = [("append", 0), ("rotate", 0), ("create", 0), ("retry", 0), ("retry-rotate", 0),
                     ("append", 2100), ("retry", 2100)]
        for action, old_lines in scenarios:
            with self.subTest(action=action, old_lines=old_lines):
                if action == "create":
                    path.unlink(missing_ok=True)
                else:
                    path.write_text(header + goal.format("Old") + "other log line\n" * old_lines, encoding="utf-16")
                trace = self.base / "trace.jsonl"
                trace.unlink(missing_ok=True)
                stop, messages = threading.Event(), []
                refuse_first_open = action.startswith("retry")

                def open_log(name, mode, **kwargs):
                    nonlocal refuse_first_open
                    if name == path and mode == "rb" and refuse_first_open:
                        refuse_first_open = False
                        raise PermissionError("test: startup log temporarily unreadable")
                    return open(name, mode, **kwargs)

                def on_emit(message, _):
                    messages.append(message)
                    if message.get("status") != "listening":
                        return
                    if action in ("rotate", "retry-rotate"):
                        path.rename(path.with_suffix(".old"))
                    if action in ("rotate", "create", "retry-rotate"):
                        path.write_text(header, encoding="utf-16")
                    with path.open("a", encoding="utf-16") as log:
                        log.write(goal.format("Ünïcode"))

                def drain(inbox, _):
                    item = original_get(inbox, 0)
                    if item is None:
                        stop.set()
                    return item

                # Drive the ordinary poll loop without a scheduler race or a real timeout.
                with patch.object(adapters, "emit", on_emit), patch.object(adapters.Inbox, "get", drain), \
                        patch.object(adapters.time, "monotonic", side_effect=count(1)), \
                        patch.object(adapters, "open", open_log, create=True):
                    self.assertEqual(adapters.run("someone.minecraft", record=str(trace), env=self.env, stop=stop), 0)
                self.assertFalse(refuse_first_open)
                self.assertEqual(messages[0]["status"], "listening")
                self.assertEqual([msg["event"]["label"] for msg in messages if "event" in msg], ["Ünïcode"])
                recorded = [json.loads(line) for line in trace.read_text().splitlines()]
                self.assertEqual([entry["line"] for entry in recorded if not entry.get("catchUp")][-1],
                                 goal.format("Ünïcode").rstrip())
                if old_lines:
                    self.assertTrue(any(entry.get("catchUp") and entry["line"] == goal.format("Old").rstrip()
                                        for entry in recorded))
                    self.assertLessEqual(len(recorded), 2001)

    def test_utf16_logs(self):
        logs = self.base / "home" / "game" / "logs"
        logs.mkdir(parents=True)
        latest = logs / "latest.log"
        latest.write_bytes("Setting user: Steve\n".encode("utf-16"))
        local = self.base / "data" / "pentad" / "adapters" / "someone.minecraft"
        local.mkdir(parents=True)
        source = dict(log_manifest()["sources"][0], encoding="utf-16")
        (local / "manifest.json").write_text(json.dumps(log_manifest(sources=[source])))
        # "listening" comes before the first poll: a line written before the log is open would be
        # read as what happened earlier, so the goal is written only once the adapter has the file.
        opened, original = threading.Event(), adapters.Tail.open

        def open_and_tell(tail, *args, **kwargs):
            original(tail, *args, **kwargs)
            opened.set()
        with patch.object(adapters.Tail, "open", open_and_tell):
            out = self.start("someone.minecraft")
            self.assertTrue(opened.wait(5))
        with latest.open("ab") as handle:
            handle.write("[CHAT] Steve has reached the goal [Ünïcode]\n".encode("utf-16-le"))
        found = self.lines(out, 2)
        self.assertEqual(found[1]["event"]["label"], "Ünïcode")

    def test_an_unchanged_open_log_only_stats_the_path_once(self):
        path = self.base / "test.log"
        path.write_text("first line\n")
        manifest = rules.validate(log_manifest())
        with patch.object(adapters, "resolve_file", return_value=path):
            tail = adapters.Tail(manifest["sources"][0], manifest, adapters.Inbox(), self.env)
            self.addCleanup(tail.close)
            tail.poll()
            with patch.object(adapters.os, "stat", wraps=adapters.os.stat) as stat, \
                    patch.object(adapters.os, "fstat", wraps=adapters.os.fstat) as fstat:
                tail.poll()
            stat.assert_called_once_with(path)
            fstat.assert_not_called()

    def test_shutdown_closes_the_active_log_handle(self):
        path = self.base / "home" / "game" / "logs" / "latest.log"
        path.parent.mkdir(parents=True)
        path.write_text("Setting user: Steve\n")
        local = self.base / "data" / "pentad" / "adapters" / "someone.minecraft"
        local.mkdir(parents=True)
        (local / "manifest.json").write_text(json.dumps(log_manifest()))
        stop = threading.Event()
        poll = adapters.Tail.poll
        handles = []

        def poll_once(tail):
            poll(tail)
            handles.append(tail.handle)
            stop.set()

        with patch.object(adapters.Tail, "poll", poll_once):
            self.assertEqual(adapters.run("someone.minecraft", env=self.env, stdout=io.StringIO(), stop=stop), 0)
        self.assertEqual(len(handles), 1)
        self.addCleanup(handles[0].close)
        self.assertTrue(handles[0].closed)

    def test_a_changed_adapter_does_not_run(self):
        self.install()
        manifest = self.base / "data" / "pentad" / "adapters" / "someone.cs2" / "manifest.json"
        manifest.write_text(manifest.read_text() + " ")
        out = io.StringIO()
        self.assertEqual(adapters.run("someone.cs2", env=self.env, stdout=out), 3)
        self.assertEqual(json.loads(out.getvalue())["problem"], "changed")


class AuthorTests(unittest.TestCase):
    def test_samples_are_replayed_and_compared(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / "manifest.json").write_text(json.dumps(cs2_manifest()))
            (root / "fixtures").mkdir()
            lines = [{"t": 0, "source": "gsi", "data": gsi(2, 0)}, {"t": 4, "source": "gsi", "data": gsi(2, 3)}]
            (root / "fixtures" / "three.jsonl").write_text("\n".join(json.dumps(line) for line in lines))
            (root / "fixtures" / "three.expected.json").write_text(json.dumps([{"rule": "3k", "kind": "multikill", "label": "3 kills"}]))
            out = io.StringIO()
            self.assertEqual(adapters.test(root, out), 0, out.getvalue())
            (root / "fixtures" / "three.expected.json").write_text(json.dumps([]))
            self.assertEqual(adapters.test(root, io.StringIO()), 1)
            out = io.StringIO()
            self.assertEqual(adapters.check(root, out), 0)
            self.assertIn("Adds a settings file", out.getvalue())
            # A sample can also say what the stats are at its end.
            (root / "manifest.json").write_text(json.dumps(cs2_manifest(stats=CS2_STATS)))
            (root / "fixtures" / "three.expected.json").write_text(json.dumps([{"rule": "3k", "kind": "multikill", "label": "3 kills"}]))
            (root / "fixtures" / "three.stats.json").write_text(json.dumps({"kills": 0, "deaths": 0, "best_round": 3}))
            out = io.StringIO()
            self.assertEqual(adapters.test(root, out), 0, out.getvalue())
            (root / "fixtures" / "three.stats.json").write_text(json.dumps({"kills": 4}))
            out = io.StringIO()
            self.assertEqual(adapters.test(root, out), 1)
            self.assertIn("three.stats.json", out.getvalue())


if __name__ == "__main__":
    unittest.main()
