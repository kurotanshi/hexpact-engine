"""Theme selection and fallback for the offline tools."""
import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path

from tools import theme_pack as packs


class ThemeToolsTest(unittest.TestCase):
    def test_selection(self):
        pack, rest = packs.selected(["--check", "--theme=demo"])
        self.assertEqual(rest, ["--check"])
        self.assertEqual(pack.name, "demo")
        self.assertEqual(packs.content(pack, "campaign.json")[0]["id"], "ford")
        self.assertEqual(packs.resolve(pack, "maps/ford.json"), pack / "maps/ford.json")
        self.assertEqual(packs.resolve(pack, "maps/stage_01.json"), pack / "maps/stage_01.json")
        self.assertEqual(packs.audio_dir(pack), pack / "audio")
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            packs.selected(["--theme=../data"])
        with self.assertRaises(ValueError):
            packs.resolve(pack, "../data/balance/terrain.json")

    def test_demo_export(self):
        pack, _ = packs.selected(["--theme=demo"])
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp)
            packs.stage_export(pack, target)
            self.assertEqual(list((target / "themes").iterdir()), [target / "themes/demo"])
            settings = (target / "project.godot").read_text()
            self.assertIn('active="demo"', settings)
            self.assertIn('base="demo"', settings)
            accent = packs.content(pack, "theme.json")["colors"]["accent"]
            self.assertIn(f"accent-color:#{accent}", (target / "export_presets.cfg").read_text())
            self.assertEqual(set(packs.content(pack, "audio.json")["music"]), {"title"})
            self.assertEqual(packs.names(pack, "creatures.json")["sky_6"]["zh"], "sky_6")
            self.assertFalse((target / "themes/demo/art/samples").exists())

    def test_partial_translation_and_audio_root(self):
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            record = {"id": "master_00", "name": {"en": "Guest"}, "class_id": "class_01"}
            (pack / "masters.json").write_text(json.dumps([record]))
            original = packs.names(packs.DEFAULT, "masters.json")
            names = packs.names(pack, "masters.json")
            self.assertEqual(names["master_00"], dict(original["master_00"], en="Guest"))
            self.assertEqual(names["master_01"], original["master_01"])
            (pack / "theme.json").write_text('{"audio_root":"music-bank","colors":{"gold":"123456"}}')
            self.assertEqual(packs.audio_dir(pack), pack / "music-bank")
            colors = packs.content(pack, "theme.json")["colors"]
            self.assertEqual(colors["gold"], "123456")
            self.assertIn("earth", colors)
            (pack / "theme.json").write_text('{"audio_root":"../escape"}')
            with self.assertRaises(ValueError):
                packs.audio_dir(pack)

    def test_balance_ids(self):
        cases = packs.read(packs.ROOT / "tests/balance_ids.json")
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            (pack / "balance").mkdir()
            for table in ("creatures.json", "spells.json"):
                path = pack / "balance" / table
                path.write_text(json.dumps([{"id": key} for key in cases["valid"]]))
                self.assertTrue(set(cases["valid"]).issubset(packs.balance(pack, table)))
                for key in cases["invalid"]:
                    with self.subTest(table=table, key=key):
                        path.write_text(json.dumps([{"id": key}]))
                        with self.assertRaisesRegex(ValueError, "invalid id"):
                            packs.balance(pack, table)

    def test_master_overrides(self):
        pack = packs.ROOT / "tests/extended"
        row = packs.balance(pack, "masters.json")["master_02"]
        self.assertEqual((row["class_id"], row["creatures"]), ("class_03", ["earth_7"]))
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            (pack / "balance").mkdir()
            path = pack / "balance/masters.json"
            for change in ({"id": "new"}, {"extra": 1}, {"class_id": "bad"},
                           {"creatures": ["bad"]}, {"creatures": ["fire_1", "fire_1"]}):
                path.write_text(json.dumps([{"id": "master_02", **change}]))
                with self.assertRaisesRegex(ValueError, "masters.json"):
                    packs.balance(pack, "masters.json")

    def test_integral_basic_id(self):
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            (pack / "balance").mkdir()
            path = pack / "balance/basics.json"
            path.write_text('[{"id": 1.0, "range": 2}]')
            row = packs.balance(pack, "basics.json")[1]
            self.assertIs(type(row["id"]), int)
            self.assertEqual(row["range"], 2)
            for key in (0, 1.5, 2**63):
                path.write_text(json.dumps([{"id": key}]))
                with self.assertRaisesRegex(ValueError, "invalid id"):
                    packs.balance(pack, "basics.json")

    def test_invalid_balance_rows(self):
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            (pack / "balance").mkdir()
            for name, rows in (("creatures", {}), ("creatures", [None]), ("basics", [{"id": True}]),
                               ("spells", [{"id": "same"}, {"id": "same"}])):
                path = pack / "balance" / f"{name}.json"
                path.write_text(json.dumps(rows))
                with self.assertRaisesRegex(ValueError, path.name):
                    packs.balance(pack, path.name)
