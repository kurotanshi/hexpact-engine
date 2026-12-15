import unittest
from unittest.mock import patch

from tests import engine_theme  # noqa: F401
from tools import scenes, theme_pack


class AdvisorTest(unittest.TestCase):
    def test_actor_commands(self):
        board = scenes.Board("ford")
        at = list(board.starts[0])
        beats = [{"do": "place", "who": "advisor", "at": at},
                 {"do": "move", "who": "advisor", "to": at},
                 {"do": "face", "who": "advisor", "to": list(board.starts[1])},
                 {"do": "leave", "who": "advisor", "to": at}]
        with patch.object(scenes, "ADVISOR_ACTOR", True):
            self.assertEqual(scenes.check({"beats": beats}, [], board), [])
            move = beats[1]
            for scene in ({"cast": {"advisor": {"at": [0]}}, "beats": [move]},
                          {"beats": [beats[0] | {"at": [0]}, move]},
                          {"beats": [beats[0], move | {"to": [0]}, move]}):
                with self.subTest(scene=scene):
                    self.assertTrue(scenes.check(scene, [], board))
            self.assertFalse(scenes.floats({"hero": at}, "advisor"))
            self.assertTrue(scenes.check({"beats": beats + beats[1:2]}, [], board))
        with patch.object(scenes, "ADVISOR_ACTOR", False):
            self.assertTrue(scenes.check({"beats": beats}, [], board))
            self.assertTrue(scenes.floats({"hero": at}, "advisor"))

    def test_advisor_settings(self):
        for setting in ("guide_", {"presence": "float"}, {"presence": "actor"}):
            theme_pack.check_presentation("test", {"advisor": setting})
        for setting in ([], {"presence": "walk"}, {"prefix": 3}):
            with self.assertRaisesRegex(ValueError, "advisor"):
                theme_pack.check_presentation("test", {"advisor": setting})
