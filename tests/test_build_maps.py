import io
import json
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

from tests import engine_theme  # noqa: F401  (before any tool reads the theme)
from tools import build_maps


class LegacyMapTest(unittest.TestCase):
    def test_import_only_missing_json(self):
        with tempfile.TemporaryDirectory() as tmp, redirect_stdout(io.StringIO()):
            maps = Path(tmp)
            source = maps / "src/tiny.txt"
            source.parent.mkdir()
            source.write_text("""id: tiny
name_zh: 測試
name_en: Tiny
size: 5x3
lighting: outdoor
start_time: 08:00
day_cycle_hours: 4
masters: 0@0,1 1@4,1
units: 0:earth_1@1,1,5
---terrain
.....
.....
.....
---height
00000
00000
00000""")
            target = maps / "tiny.json"
            self.assertEqual(build_maps.import_maps(maps), 0)
            board = json.loads(target.read_text())
            target.unlink()
            with patch.object(build_maps.json, "dump", side_effect=OSError("disk full")):
                self.assertEqual(build_maps.import_maps(maps), 1)
            self.assertFalse(target.exists())
            self.assertEqual(board["units"][0]["facing"], 5)
            board["units"][0]["facing"] = 0
            edited = json.dumps(board)
            target.write_text(edited)
            self.assertEqual(build_maps.import_maps(maps), 0)
            self.assertEqual(target.read_text(), edited)
            (source.parent / "broken.txt").write_text("invalid")
            self.assertEqual(build_maps.import_maps(maps), 1)
            self.assertFalse((maps / "broken.json").exists())
