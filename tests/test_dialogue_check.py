import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

from tools import scenes


class DialogueCheckTest(unittest.TestCase):
    def setUp(self):
        self.board = scenes.Board("ford")
        self.hp, self.pylon = scenes.theme_pack.read(scenes.ROOT / "tests/extended/dialogue/ford.json")["battle"]
        self.line = self.hp["lines"][0]

    def test_conditions(self):
        self.assertEqual(scenes.check_battle([self.hp, self.pylon], self.board), [])
        for entry, changes in (
            (self.hp, {"type": "unknown"}), (self.hp, {"side": 2}),
            (self.hp, {"at_most": 0}), (self.hp, {"at_most": 10}), (self.hp, {"at_most": 1.5}),
            (self.pylon, {"by": True}), (self.pylon, {"pos": [4, True]}),
            (self.pylon, {"pos": [0, 0]}), (self.pylon, {"pos": [-1, 1]}),
        ):
            with self.subTest(changes=changes):
                invalid = dict(entry, when=dict(entry["when"], **changes))
                self.assertTrue(scenes.check_battle([invalid], self.board))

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
