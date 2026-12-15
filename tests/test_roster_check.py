"""Run with python3 -m unittest discover -s tests -p test_roster_check.py."""
import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

from tests import engine_theme  # noqa: F401  (before any tool reads the theme)
from tools import roster_check as check


class RosterCheckTest(unittest.TestCase):
    def test_theme_campaign(self):
        output = io.StringIO()
        with redirect_stdout(output):
            check.main(["--theme=demo"])
        self.assertIn("ford  hero vs master_01", output.getvalue())
        self.assertIn("P n=4", output.getvalue())
        self.assertIn("O n=6", output.getvalue())

        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp) / "test"
            pack.mkdir()
            (pack / "pack.json").write_text('{"id":"test","standalone":true}')
            stage = {"id": "bridge", "opponent_id": "master_01", "opponent_creatures": []}
            (pack / "campaign.json").write_text(json.dumps([stage]))
            output = io.StringIO()
            with patch.object(check.theme_pack, "DEFAULT", Path(tmp) / "demo"), redirect_stdout(output):
                check.main(["--theme=test"])
            self.assertIn("bridge  hero vs master_01", output.getvalue())
            self.assertIn("O n=0", output.getvalue())

    def test_first_playthrough(self):
        stages = [
            {"opponent_id": "master_01", "unlock_creatures": ["earth_3"]},
            {"player_master": "master_02", "opponent_id": "master_01",
             "player_creatures": ["sky_5"], "opponent_creatures": ["fire_6"],
             "unlock_creatures": ["earth_3", "water_4"]},
            {"player_master": "master_02", "opponent_id": "master_01"},
            {"player_master": "hero", "player_creatures": [], "opponent_id": "master_01"},
        ]
        first, override, ally, hero = list(check.rosters(stages))
        initial = set(check.MASTERS["master_00"])
        self.assertEqual(first[1:3], (initial, set(check.MASTERS["master_01"])))
        self.assertEqual(override[1:3], ({"sky_5"}, {"fire_6"}))
        self.assertEqual(ally[1], set(check.MASTERS["master_02"]))
        self.assertEqual(hero[1], initial | {"earth_3", "water_4"})

    def test_tiers_and_cost(self):
        player = {"earth_2", "earth_5"}
        self.assertEqual(check.summary(player, {"earth_5"}),
                         "n=2 2/0/0/0 tier=4 mean_mp=44.00 | earth_2 earth_5 | only: earth_2")
        self.assertEqual(list(check.flags({"water_1"}, {"fire_3"})), [])
        self.assertEqual(list(check.flags({"water_1"}, {"fire_2"})), ["tier gap +3"])

    def test_element_threshold_and_direction(self):
        self.assertEqual(list(check.flags({"sky_1"}, {"fire_1", "earth_1", "water_1"})), [])
        for attack, defense in [("sky", "earth"), ("earth", "water"), ("water", "fire"), ("fire", "sky")]:
            opponent = {defense + "_1", defense + "_2", attack + "_1", attack + "_2"}
            self.assertIn(f"{defense} 2/4, no {attack} counter", check.flags(set(), opponent))
            self.assertEqual(list(check.flags({attack + "_6"}, {defense + "_2"})), [])

    def test_duplicate_roster(self):
        stage = {"opponent_id": "master_01", "opponent_creatures": ["earth_1", "earth_1", "fire_1"]}
        _, _, opponent, warnings = next(check.rosters([stage]))
        self.assertEqual(opponent, {"earth_1", "fire_1"})
        self.assertEqual(warnings, ["opponent_creatures duplicate creature 'earth_1'"])

    def test_invalid_and_empty_rosters(self):
        stage = {"opponent_id": "master_01", "opponent_creatures": ["fire_7"],
                 "player_master": "master_02", "player_creatures": []}
        _, player, opponent, warnings = next(check.rosters([stage]))
        self.assertEqual(warnings, ["opponent_creatures unknown creature 'fire_7'"])
        self.assertEqual(list(check.flags(player, opponent)), [])
        self.assertIn("mean_mp=-", check.summary(player, opponent))
        stage = {"opponent_id": "master_01", "player_creatures": "earth_1"}
        _, player, _, warnings = next(check.rosters([stage]))
        self.assertEqual(warnings, ["player_creatures must be an array"])
        self.assertEqual(player, set(check.MASTERS["master_00"]))

    def test_extended_pack(self):
        pack = check.theme_pack.ROOT / "tests/extended"
        rows = check.theme_pack.balance(pack, "creatures.json")
        self.assertEqual(rows["earth_1"]["move"], 4)
        self.assertEqual(list(rows), [*check.CREATURES, "earth_7"])
        self.assertEqual(check.theme_pack.names(pack, "creatures.json")["earth_7"]["en"], "Stonebud")
        self.assertEqual(check.highest(["earth_7"], rows), 1)
        self.assertEqual(check.highest(["stonebud"], {"stonebud": {"summon_mp": 17}}), 2)
        output = io.StringIO()
        with patch.object(check.theme_pack, "selected", return_value=(pack, [])), redirect_stdout(output):
            check.main()
        self.assertIn("O n=1 1/0/0/0 tier=1 mean_mp=16.00 | earth_7", output.getvalue())
        self.assertNotIn("unknown creature", output.getvalue())
