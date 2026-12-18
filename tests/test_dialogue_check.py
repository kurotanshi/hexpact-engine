import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch

from tests import engine_theme  # noqa: F401  (before any tool reads the theme)
from tools import scenes


class DialogueCheckTest(unittest.TestCase):
    def setUp(self):
        self.board = scenes.Board("ford")
        self.entries = scenes.theme_pack.read(scenes.ROOT / "tests/extended/dialogue/ford.json")["battle"]
        self.hp, self.pylon = self.entries[:2]
        self.line = self.hp["lines"][0]

    def test_conditions(self):
        self.assertEqual(scenes.check_battle(self.entries, self.board), [])
        for entry, changes in (
            (self.hp, {"type": "unknown"}), (self.hp, {"side": 2}),
            (self.hp, {"at_most": 0}), (self.hp, {"at_most": 10}), (self.hp, {"at_most": 1.5}),
            (self.pylon, {"by": True}), (self.pylon, {"pos": [4, True]}),
            (self.pylon, {"pos": [0, 0]}), (self.pylon, {"pos": [-1, 1]}),
        ):
            with self.subTest(changes=changes):
                invalid = dict(entry, when=dict(entry["when"], **changes))
                self.assertTrue(scenes.check_battle([invalid], self.board))

    def test_placed_units_and_camera(self):
        self.board.placed = ["gatekeeper", "scout"]
        line = [{"speaker": "hero", "text": {"zh": "看。", "en": "Look."}}]
        for when, camera in (({"type": "death", "target": "gatekeeper"}, "scout"),
                             ({"type": "master_hp", "target": "scout", "at_most": 2}, "hero"),
                             ({"type": "adjacent", "a": "hero", "b": "gatekeeper"}, "master_01"),
                             ({"type": "attack", "by": "scout", "target": "gatekeeper"}, "gatekeeper")):
            entry = {"id": "x", "when": when, "camera": camera, "lines": line}
            self.assertEqual(scenes.check_battle([entry], self.board), [], when)
        for camera in ("nobody", 3, ""):
            entry = {"id": "x", "when": {"type": "death", "target": "scout"}, "camera": camera, "lines": line}
            self.assertTrue(scenes.check_battle([entry], self.board), camera)
        entry = {"id": "x", "when": {"type": "death", "target": "ghost"}, "lines": line}
        self.assertTrue(scenes.check_battle([entry], self.board))

    def test_flashback_filter(self):
        beats = [{"do": "filter", "to": "sepia", "time": 0, "vignette": 0.5},
                 {"do": "filter", "to": "gray", "strength": 0.6, "nowait": True},
                 {"do": "filter", "to": "none"}]
        self.assertEqual(scenes.check({"beats": beats}, [], self.board), [])
        self.assertEqual(scenes.direction(beats[0], self.board), "畫面轉為泛黃，四周變暗。")
        self.assertEqual(scenes.direction(beats[2], self.board), "畫面恢復原色。")
        whole = {"do": "filter", "to": "gray", "dialogue": True}
        self.assertEqual(scenes.check({"beats": [whole]}, [], self.board), [])
        self.assertEqual(scenes.direction(whole, self.board), "畫面連同對話框轉為灰階。")
        for beat in ({"do": "filter"}, {"do": "filter", "to": "blue"}, {"do": "filter", "to": ["sepia"]},
                     {"do": "filter", "to": "gray", "time": -1},
                     {"do": "filter", "to": "gray", "time": "slow"}, {"do": "filter", "to": "gray", "strength": 2},
                     {"do": "filter", "to": "sepia", "vignette": True}, {"do": "filter", "to": "gray", "dialogue": 1}):
            with self.subTest(beat=beat):
                self.assertTrue(scenes.check({"beats": [beat]}, [], self.board))

    def test_weather_command(self):
        beats = [{"do": "weather", "to": "rain", "time": 0},
                 {"do": "weather", "to": "fog", "strength": 0.5, "nowait": True},
                 {"do": "weather", "to": "none"}]
        self.assertEqual(scenes.check({"beats": beats}, [], self.board), [])
        self.assertEqual([scenes.direction(b, self.board) for b in beats], ["下起雨來。", "起了霧。", "天氣放晴。"])
        for beat in ({"do": "weather"}, {"do": "weather", "to": "hail"}, {"do": "weather", "to": ["rain"]},
                     {"do": "weather", "to": "rain", "time": -1}, {"do": "weather", "to": "snow", "strength": 2},
                     {"do": "weather", "to": "snow", "strength": True}):
            with self.subTest(beat=beat):
                self.assertTrue(scenes.check({"beats": [beat]}, [], self.board))

    def test_focus_command(self):
        image = "art/portraits/master_00.png"
        place = {"do": "place", "id": "train", "image": image, "at": [2, 3], "cells": 2}
        beats = [place, {"do": "focus", "mode": "off"}, {"do": "focus", "mode": "speaker", "time": 0.6},
                 {"do": "focus", "on": ["hero", "train"]}, {"do": "focus", "mode": "cast", "on": ["train"], "time": 0}]
        scene = {"cast": {"hero": {"at": [1, 1]}}, "beats": beats}
        self.assertEqual(scenes.check(scene, [], self.board), [])
        self.assertIn("焦點對準", scenes.direction(beats[3], self.board))
        for beat in ({"do": "focus"}, {"do": "focus", "mode": "blurry"}, {"do": "focus", "on": []},
                     {"do": "focus", "on": ["nobody"]}, {"do": "focus", "mode": "off", "on": ["hero"]},
                     {"do": "focus", "mode": "cast", "time": -1}, {"do": "focus", "on": "hero"}):
            with self.subTest(beat=beat):
                self.assertTrue(scenes.check({"cast": {"hero": {"at": [1, 1]}}, "beats": [beat]}, [], self.board))

    def test_stage_objects(self):
        image = "art/portraits/master_00.png"
        scene = {"cast": {"hero": {"at": [1, 1]}}, "beats": [
            {"do": "place", "id": "train", "image": image, "at": [2, 3], "cells": 3, "face": [6, 3]},
            {"do": "face", "who": "hero", "to": "train"},
            {"do": "camera", "to": "train", "time": 0},
            {"do": "slide", "id": "train", "to": [6, 3], "time": 1.2, "nowait": True},
            {"do": "remove", "id": "train"},
            {"do": "place", "id": "gate", "image": image, "at": [5, 5], "face": "hero"}]}
        self.assertEqual(scenes.check(scene, [], self.board), [])
        self.assertEqual(scenes.direction(scene["beats"][4], self.board), "「train」被移走。")
        self.assertTrue(scenes.direction(scene["beats"][0], self.board).startswith("「train」出現在"))
        bad = (
            {"do": "place", "id": "", "image": image, "at": [2, 3]},
            {"do": "place", "id": "hero", "image": image, "at": [2, 3]},
            {"do": "place", "id": "cart", "image": "art/missing.png", "at": [2, 3]},
            {"do": "place", "id": "cart", "image": image, "at": [20, 3]},
            {"do": "place", "id": "cart", "image": image, "at": [2, 3], "cells": 0},
            {"do": "place", "id": "cart", "image": image, "at": [2, 3], "cells": 2.5},
            {"do": "place", "id": "cart", "image": image, "at": [9, 3], "cells": 3},
            {"do": "place", "id": "cart", "image": image, "at": [2, 3], "face": "nobody"},
            {"do": "slide", "id": "cart", "to": [3, 3]},
            {"do": "remove", "id": "cart"},
        )
        for beat in bad:
            with self.subTest(beat=beat):
                self.assertTrue(scenes.check({"cast": {"hero": {"at": [1, 1]}}, "beats": [beat]}, [], self.board))
        placed = {"do": "place", "id": "cart", "image": image, "at": [2, 3], "cells": 2}
        for beat in ({"do": "slide", "id": "cart", "to": [10, 3]}, {"do": "slide", "id": "cart", "to": [3, 3], "time": -1},
                     dict(placed)):
            with self.subTest(after_place=beat):
                self.assertTrue(scenes.check({"beats": [placed, beat]}, [], self.board))

    def test_indoor_phase_light(self):
        self.board.lighting = "indoor_bright"
        self.assertEqual(scenes.check({"light": "night"}, [], self.board), [])
        self.assertTrue(scenes.check({"light": "midnight"}, [], self.board))
        self.board.lighting = "outdoor"
        self.assertTrue(scenes.check({"light": "night"}, [], self.board))

    def test_fallback_map_lighting_follows_stage(self):
        # On a fallback map the stage's map_features set indoor or outdoor, as Campaign.board_for does.
        indoor = scenes.Board("ford", {"id": "extra", "map_features": {"lighting": "indoor_dim"}})
        self.assertEqual(indoor.lighting, "indoor_dim")
        self.assertEqual(scenes.check({"light": "night"}, [], indoor), [])
        for features in ({}, {"lighting": "outdoor"}, {"lighting": "cave"}):
            board = scenes.Board("ford", {"id": "extra", "map_features": features})
            self.assertEqual(board.lighting, "outdoor", features)
            self.assertTrue(scenes.check({"light": "night"}, [], board))

    def test_objectives_on_a_fallback_map(self):
        # A stage without its own map is checked against the skirmish map Campaign.board_for picks.
        stage = {"id": "extra", "objectives": {"win": [{"type": "reach", "tiles": [[20, 20]], "side": 0}]}}
        with patch.object(scenes, "STAGES", [stage]):
            errors = scenes.story_errors({}, {"extra"})
        self.assertTrue(any("outside the map" in e for e in errors), errors)

    def test_unit_ids(self):
        team = {"allied_with": 0, "units": [{"creature": "earth_1", "x": 2, "y": 3, "id": "gate"}]}
        placed = {"side": 1, "creature": "earth_1", "x": 3, "y": 3, "id": "gate"}
        self.assertTrue(scenes.ids_errors({"units": [placed], "third_parties": [team]}, "maps/x.json"))
        self.assertTrue(scenes.ids_errors({"units": [dict(placed, id="hero")]}, "maps/x.json"))
        self.assertTrue(scenes.ids_errors({"units": [dict(placed, id="master_01")]}, "maps/x.json"))
        self.assertEqual(scenes.ids_errors({"units": [placed], "third_parties": [dict(team, units=[dict(team["units"][0], id="cart")])]}, "maps/x.json"), [])

    def test_object_scale(self):
        image = "art/portraits/master_00.png"
        for scale in (0.5, 1, 2.5, 3):
            beat = {"do": "place", "id": "loco", "image": image, "at": [2, 3], "scale": scale}
            self.assertEqual(scenes.check({"beats": [beat]}, [], self.board), [], scale)
        for scale in (0.2, 4, "2", True, None):
            beat = {"do": "place", "id": "loco", "image": image, "at": [2, 3], "scale": scale}
            with self.subTest(scale=scale):
                self.assertTrue(scenes.check({"beats": [beat]}, [], self.board))

    def test_map_objects_start_on_stage(self):
        board = scenes.Board("ford")
        board.objects = {"boat": scenes.placed_object({"at": [4, 5], "cells": 2}, None)}
        scene = {"cast": {"hero": {"at": [1, 1]}}, "beats": [{"do": "face", "who": "hero", "to": "boat"},
                                                              {"do": "slide", "id": "boat", "to": [6, 5]},
                                                              {"do": "remove", "id": "boat"}]}
        self.assertEqual(scenes.check(scene, [], board), [])
        self.assertEqual(board.objects["boat"]["middle"], (5, 5))
        self.assertEqual(scenes.span((4, 5), 3, 3), [(4, 5), (5, 5), (6, 5)])

    def test_named_third_party_characters(self):
        data = scenes.theme_pack.read(scenes.theme_pack.resolve(scenes.PACK, "maps/ford.json"))
        member = {"creature": "earth_1", "x": 1, "y": 1, "as": "master_05"}
        data = dict(data, third_parties=[{"allied_with": 0, "units": [member]}])
        with patch.object(scenes.theme_pack, "read", return_value=data):
            board = scenes.Board("ford")
        self.assertIn("master_05", board.placed)
        for when in ({"type": "death", "target": "master_05"},
                     {"type": "master_hp", "target": "master_05", "at_most": 3}):
            self.assertEqual(scenes.check_battle([dict(self.hp, when=when)], board), [], when)
        self.assertTrue(scenes.check_battle([dict(self.hp, when={"type": "death", "target": "master_05"})], self.board))

    def test_hp_and_death_targets(self):
        hp = {"type": "master_hp", "target": "master_01", "at_most": 3}
        death = {"type": "death", "target": "hero"}
        for when in (hp, dict(hp, target="hero"), dict(hp, target="master_00"),
                     {"type": "master_hp", "side": 0, "at_most": 1}, death, dict(death, target="master_01")):
            self.assertEqual(scenes.check_battle([dict(self.hp, when=when)], self.board), [])
        for when in ({"type": "master_hp", "at_most": 3}, dict(hp, side=1), dict(hp, side=None),
                     dict(hp, at_most=10), dict(hp, target="master_02"), dict(hp, target=[]),
                     {"type": "death"}, {"type": "death", "side": 0}, dict(death, side=0),
                     dict(death, target="master_02"), dict(death, target="unknown"), dict(death, target=1)):
            with self.subTest(when=when):
                self.assertTrue(scenes.check_battle([dict(self.hp, when=when)], self.board))

    def test_ambiguous_master(self):
        board = scenes.Board("ford", {"player_master": "master_01", "opponent_id": "master_01"})
        self.assertEqual(scenes.check_battle([self.hp], board), [])
        death = dict(self.hp, when={"type": "death", "target": "master_01"})
        self.assertTrue(scenes.check_battle([death], board))

    def test_interactions(self):
        attack = {"type": "attack", "by": "hero", "target": "master_01"}
        adjacent = {"type": "adjacent", "a": "master_01", "b": "hero"}
        for condition in (attack, dict(attack, by="master_01", target="hero", melee=True),
                          adjacent, dict(adjacent, a="master_00", b="master_01")):
            self.assertEqual(scenes.check_battle([dict(self.hp, when=condition)], self.board), [])
        for condition in (dict(attack, melee=1), dict(attack, target="master_00"),
                          dict(attack, by="master_02"), dict(attack, target="unknown"),
                          dict(adjacent, a="hero"), dict(adjacent, b=None), dict(adjacent, b=[])):
            with self.subTest(condition=condition):
                self.assertTrue(scenes.check_battle([dict(self.hp, when=condition)], self.board))

    def test_guest_leader_on_fallback_map(self):
        stage = {"id": "extra", "player_master": "master_02", "opponent_id": "master_03"}
        board = scenes.Board("ford", stage)
        when = {"type": "attack", "by": "master_02", "target": "master_03"}
        self.assertEqual(scenes.check_battle([dict(self.hp, when=when)], board), [])
        self.assertTrue(scenes.check_battle([dict(self.hp, when=dict(when, by="master_01"))], board))
        for condition in (dict(when, by="hero"), {"type": "master_hp", "at_most": 1, "target": "hero"},
                          {"type": "death", "target": "hero"}):
            with redirect_stderr(io.StringIO()) as warnings:
                self.assertEqual(scenes.check_battle([dict(self.hp, when=condition)], board), [])
            self.assertIn("player_master is master_02", warnings.getvalue())

    def test_ids_and_lines(self):
        for entries in (None, [None], [self.hp, self.hp], [dict(self.hp, id=" ")],
                        [dict(self.hp, lines=[])], [dict(self.hp, lines=[None])]):
            self.assertTrue(scenes.check_battle(entries, self.board))
        for change in ({"speaker": "unknown"}, {"text": {"zh": "好"}}, {"text": {"zh": " ", "en": "OK"}}):
            invalid = dict(self.hp, lines=[dict(self.line, **change)])
            self.assertTrue(scenes.check_battle([invalid], self.board))

    def test_dialogue_without_cutscene(self):
        with tempfile.TemporaryDirectory() as root, patch.object(sys, "argv", ["scenes.py", "--check"]):
            pack = Path(root)
            (pack / "dialogue").mkdir()
            (pack / "dialogue/extra.json").write_text(json.dumps({"battle": [self.hp, self.hp]}))
            output = io.StringIO()
            with patch.object(scenes, "PACK", pack), patch.object(scenes, "STAGES", [{"id": "extra"}]), \
                    redirect_stdout(output), self.assertRaises(SystemExit):
                scenes.main()
            self.assertIn("dialogue/extra.json battle[1]: missing or duplicate id", output.getvalue())

    def test_missing_fallback(self):
        with tempfile.TemporaryDirectory() as root:
            pack = Path(root)
            (pack / "dialogue").mkdir()
            (pack / "dialogue/extra.json").write_text(json.dumps({"battle": [self.pylon]}))
            (pack / "skirmish.json").write_text("[]")
            output = io.StringIO()
            with patch.object(scenes, "PACK", pack), patch.object(scenes, "STAGES", [{"id": "extra"}]), \
                    redirect_stdout(output), self.assertRaises(SystemExit):
                scenes.main()
            self.assertIn("extra: missing map and skirmish fallback", output.getvalue())

    def test_portrait_variants(self):
        for good in ("worried", "smile_2", "01"):
            self.assertTrue(scenes.portrait_variant(good))
        for bad in ("", "Worried", "../x", "a b", 3, "x" * 33):
            self.assertFalse(scenes.portrait_variant(bad))
        line = dict(self.line, portrait="Worried")
        entry = dict(self.hp, lines=[line])
        self.assertTrue(any("portrait" in e for e in scenes.check_battle([entry], self.board)))

    @patch.object(scenes, "ADVISOR_ACTS", True)
    def test_invalid_positions_before_walk(self):
        enter = {"do": "enter", "who": "advisor", "at": [1, 1]}
        walk = {"do": "walk", "who": "advisor", "to": [2, 1]}
        for scene in ({"cast": {"advisor": {"at": [0]}}, "beats": [walk]},
                      {"beats": [enter | {"at": [0]}, walk]},
                      {"beats": [enter, walk | {"to": [0]}, walk]}):
            with self.subTest(scene=scene):
                errors = scenes.check(scene, [], self.board)
                self.assertTrue(errors)
                self.assertIn("[0]", errors[0])

    def test_acting_advisor(self):
        walks = {"cast": {"hero": {"at": [0, 1]}}, "beats": [
            {"do": "enter", "who": "advisor", "at": [1, 1]},
            {"do": "walk", "who": "advisor", "to": [2, 1]},
            {"do": "leave", "who": "advisor", "to": [3, 1]}]}
        self.assertTrue(any("advisor is not a character" in e for e in scenes.check(walks, [], self.board)))
        self.assertTrue(scenes.check({"cast": {"advisor": {"at": [1, 1]}}}, [], self.board))
        with patch.object(scenes, "ADVISOR_ACTS", True):
            self.assertEqual(scenes.check(walks, [], self.board), [])
            self.assertEqual(scenes.check({"cast": {"advisor": {"at": [1, 1]}}}, [], self.board), [])
            self.assertFalse(scenes.floats({"hero": (0, 1)}, "advisor"))


class StoryCheckTest(unittest.TestCase):
    FLAGS = {"xuzhou_lost": False, "turns": 0, "alliance": "none"}
    STAGES = {"ford", "pass"}

    def errors(self, condition):
        return scenes.condition_errors(condition, "t", self.FLAGS, self.STAGES)

    def test_conditions(self):
        for good in ({"flag": "xuzhou_lost", "is": True}, {"flag": "turns", "is": 3},
                     {"flag": "alliance", "is": "sun_liu"}, {"outcome": "ford", "is": "lost"},
                     {"all": [{"flag": "turns", "is": 1}, {"not": {"outcome": "pass", "is": "won"}}]},
                     {"any": [{"flag": "alliance", "is": "none"}]}):
            with self.subTest(good=good):
                self.assertEqual(self.errors(good), [])
        for bad in ([], {}, {"flag": "missing", "is": True}, {"flag": "xuzhou_lost", "is": 1},
                    {"flag": "turns", "is": "3"}, {"flag": "turns", "is": True}, {"flag": "turns"},
                    {"outcome": "nowhere", "is": "won"}, {"outcome": "ford", "is": "draw"},
                    {"all": []}, {"any": {"flag": "turns", "is": 1}}, {"not": {"flag": "x", "is": 1}},
                    {"flag": "turns", "is": 1, "extra": 2}, {"when": 1}):
            with self.subTest(bad=bad):
                self.assertTrue(self.errors(bad))

    def test_sets(self):
        self.assertEqual(scenes.sets_errors([{"flag": "turns", "to": 2}, {"flag": "alliance", "to": "x"}], "t", self.FLAGS), [])
        for bad in ({"flag": "turns", "to": 2}, [{"flag": "turns"}], [{"flag": "missing", "to": 1}],
                    [{"flag": "xuzhou_lost", "to": "yes"}], [{"flag": "turns", "to": 1, "x": 0}]):
            with self.subTest(bad=bad):
                self.assertTrue(scenes.sets_errors(bad, "t", self.FLAGS))

    def test_on_defeat_sets(self):
        # A loss that moves the story on (#54): its sets and its post_defeat lines are checked too.
        stages = [{"id": "ford", "on_defeat": {"continue": True, "sets": [{"flag": "missing", "to": 1}]}},
                  {"id": "pass", "on_defeat": "yes"}]
        with patch.object(scenes, "STAGES", stages):
            errors = scenes.story_errors(self.FLAGS, self.STAGES)
        self.assertTrue(any("ford.on_defeat" in error for error in errors), errors)
        self.assertTrue(any("pass.on_defeat" in error for error in errors), errors)
        self.assertIn("post_defeat", scenes.PHASES)

    def test_unlocks(self):
        # Story unlocks (#86): known creatures and collectibles, at least one.
        stages = [{"id": "ford", "collectibles": [{"creature": "earth_7"}]}]
        with patch.object(scenes, "STAGES", stages):
            self.assertEqual(scenes.unlocks_errors({"creatures": ["earth_1"], "collectibles": ["earth_7"], "notice": True}, "t"), [])
            for bad in ("x", {}, {"creatures": []}, {"creatures": ["missing"]}, {"creatures": ["earth_1", "earth_1"]},
                        {"collectibles": ["earth_1"]}, {"creatures": ["earth_1"], "notice": 1}, {"gives": ["earth_1"]}):
                with self.subTest(bad=bad):
                    self.assertTrue(scenes.unlocks_errors(bad, "t"))
        # A named kind can't be summoned, so the story can't unlock it either.
        named = dict(scenes.CREATURES, officer={**scenes.CREATURES["earth_1"], "named": True})
        with patch.object(scenes, "CREATURES", named), patch.object(scenes, "STAGES", stages):
            self.assertTrue(any("named" in e for e in scenes.unlocks_errors({"creatures": ["officer"]}, "t")))

    def test_choices(self):
        text = {"zh": "放他走", "en": "Let him go"}
        good = [{"text": text, "sets": [{"flag": "xuzhou_lost", "to": True}]},
                {"text": text, "requires": {"flag": "turns", "is": 1}}]
        self.assertEqual(scenes.choices_errors(good, "t", self.FLAGS, self.STAGES), [])
        for bad in ([], {"text": text}, [{"text": {"zh": "走"}}], [{"text": text, "sets": [{"flag": "missing", "to": 1}]}],
                    [{"text": text, "sets": [{"flag": "turns", "to": "1"}]}],
                    [{"text": text, "requires": {"flag": "turns", "is": 1}}]):
            with self.subTest(bad=bad):
                self.assertTrue(scenes.choices_errors(bad, "t", self.FLAGS, self.STAGES))
