"""Theme selection and fallback for the offline tools."""
import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tests import engine_theme  # noqa: F401  (before any tool reads the theme)
from tools import theme_pack as packs


class ThemeToolsTest(unittest.TestCase):
    def test_invalid_atlas_pixel_size_blocks_export(self):
        with tempfile.TemporaryDirectory(dir=packs.ROOT) as tmp, tempfile.TemporaryDirectory() as output:
            pack = Path(tmp)
            (pack / "hero_motion.svg").touch()
            (pack / "hero_motion.json").write_text('{"pixel_size":0}')
            with self.assertRaisesRegex(ValueError, "pixel_size"):
                packs.stage_export(pack, Path(output))

    def test_invalid_alternate_sheet_pixel_size_blocks_export(self):
        with tempfile.TemporaryDirectory(dir=packs.ROOT) as tmp, tempfile.TemporaryDirectory() as output:
            pack = Path(tmp)
            (pack / "hero_sheet_alt.png").touch()
            (pack / "hero_sheet_alt.json").write_text('{"pixel_size":-1}')
            with self.assertRaisesRegex(ValueError, "pixel_size"):
                packs.stage_export(pack, Path(output))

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

    def test_active_theme_does_not_reach_engine_tests(self):
        project = 'active="downstream"\nbase="demo"\n'
        with patch.object(packs, "PROJECT", project):
            self.assertEqual(packs.selected([])[0].name, "demo")
            self.assertEqual(packs.selected(["--theme=demo"])[0].name, "demo")
            with patch.dict("os.environ", {packs.THEME_ENV: ""}), \
                    contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                packs.selected([])

    def test_save_namespace(self):
        with tempfile.TemporaryDirectory(dir=packs.ROOT) as tmp, tempfile.TemporaryDirectory() as output:
            pack = Path(tmp)
            for good in ("harbor", "harbor-2", "h_1"):
                (pack / "pack.json").write_text(json.dumps({"id": pack.name, "save_namespace": good}))
                self.assertEqual(packs.check_manifest(pack)["save_namespace"], good)
            for bad in ("", "Harbor", "-x", "a/b", "x" * 33, 3):
                (pack / "pack.json").write_text(json.dumps({"id": pack.name, "save_namespace": bad}))
                with self.subTest(bad=bad), self.assertRaisesRegex(ValueError, "save_namespace"):
                    packs.stage_export(pack, Path(output))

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

    def test_piece_pixel_size(self):
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            theme = pack / "theme.json"
            theme.write_text('{"piece_pixel_size":0.022}')
            self.assertEqual(packs.content(pack, "theme.json")["piece_pixel_size"], 0.022)
            for value in (0, -1, True, None, "0.022", [], {}, float("inf"), float("nan")):
                theme.write_text(json.dumps({"piece_pixel_size": value}))
                with self.assertRaisesRegex(ValueError, "piece_pixel_size"):
                    packs.content(pack, "theme.json")
                with self.assertRaisesRegex(ValueError, "pixel_size"):
                    packs.check_pixel_size("hero_motion.json", {"pixel_size": value}, "pixel_size")

    def test_piece_outline(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            theme = pack / "theme.json"
            theme.write_text("{}")
            self.assertEqual(packs.content(pack, "theme.json")["piece_outline"], "ink")
            (pack / "pack.json").write_text('{"standalone": true}')
            self.assertNotIn("piece_outline", packs.content(pack, "theme.json"))
            for mode in ("ink", "side"):
                theme.write_text(json.dumps({"piece_outline": mode}))
                self.assertEqual(packs.content(pack, "theme.json")["piece_outline"], mode)
            for mode in ("Ink", "", None, True, 1, [], {}):
                theme.write_text(json.dumps({"piece_outline": mode}))
                with self.assertRaisesRegex(ValueError, "piece_outline"):
                    packs.content(pack, "theme.json")

    def test_camera_pitch_and_grounding(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            theme = pack / "theme.json"
            good = {"camera": {"pitch": 35}, "grounding": {"shadow_strength": 0.5, "shadow_length": 1.6, "hop_height": 0.12, "breath_amplitude": 0.015}}
            theme.write_text(json.dumps(good))
            self.assertEqual(packs.content(pack, "theme.json")["grounding"]["hop_height"], 0.12)
            theme.write_text(json.dumps({"grounding": {}}))
            self.assertEqual(packs.content(pack, "theme.json")["grounding"], {})
            for camera in ({"pitch": 19.9}, {"pitch": 71}, {"pitch": "35"}, {"pitch": True}, []):
                theme.write_text(json.dumps({"camera": camera}))
                with self.assertRaisesRegex(ValueError, "camera"):
                    packs.content(pack, "theme.json")
            for grounding in ([], {"shadow_strength": 1.5}, {"breath_amplitude": -0.1}, {"hop_height": None}, {"glow": 1}):
                theme.write_text(json.dumps({"grounding": grounding}))
                with self.assertRaisesRegex(ValueError, "grounding"):
                    packs.content(pack, "theme.json")

    def test_companion_and_tile_styles(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            theme = pack / "theme.json"
            good = {"companion": {"pixel_size": 0.044, "offset": [0.5, 1.2], "presence": "actor"},
                    "tile_styles": {"terrain_crystal1": {"surface": 0.04, "material": "art/terrain/gem.tres"}}}
            theme.write_text(json.dumps(good))
            self.assertEqual(packs.content(pack, "theme.json")["companion"]["offset"], [0.5, 1.2])
            for bad in ({"companion": []}, {"companion": {"pixel_size": 0}}, {"companion": {"offset": [1]}},
                        {"companion": {"offset": [9, 0]}}, {"companion": {"presence": "walk"}}, {"tile_styles": []},
                        {"tile_styles": {"terrain_lava": {}}}, {"tile_styles": {"terrain_plain": {"surface": 0.5}}},
                        {"tile_styles": {"terrain_plain": {"material": "gem.png"}}}):
                theme.write_text(json.dumps(bad))
                with self.assertRaises(ValueError):
                    packs.content(pack, "theme.json")

    def test_weather_pictures(self) -> None:
        packs.check_weather("theme.json", {})
        packs.check_weather("theme.json", {"weather": {"rain": "art/weather/rain.png", "fog": "art/weather/fog.png"}})
        for bad in ([], {"hail": "a.png"}, {"rain": ""}, {"snow": 3}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                packs.check_weather("theme.json", {"weather": bad})

    def test_focus_and_turn_styles(self) -> None:
        packs.check_motion_styles("theme.json", {})
        packs.check_motion_styles("theme.json", {"cutscene_focus": "speaker", "turn": "hop"})
        packs.check_motion_styles("theme.json", {"cutscene_focus": "off", "turn": "instant"})
        for bad in ({"cutscene_focus": "blur"}, {"cutscene_focus": None}, {"turn": "spin"}, {"turn": 1}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                packs.check_motion_styles("theme.json", bad)

    def test_prop_light_fields(self) -> None:
        def scenery(**light):
            prop = {"image": "art/s/lamp.png", "terrain": ["terrain_plain"], "lit": True, **light}
            return {"scenery": {"sets": {"night": {"props": [prop]}}}}
        packs.check_scenery("theme.json", scenery(light_radius=2.5, light_energy=1.5))
        packs.check_scenery("theme.json", scenery(glow_mask="art/s/lamp_glow.png"))
        for bad in ({"light_radius": 5}, {"light_radius": -1}, {"light_energy": 9}, {"light_energy": "x"},
                    {"glow_mask": 3}, {"glow_mask": "lamp_glow.txt"}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                packs.check_scenery("theme.json", scenery(**bad))

    def test_scenery_and_ornaments(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            theme = pack / "theme.json"
            harbor = {"name": {"zh": "港口", "en": "Harbor"}, "side": "art/s/side.png", "bank": "art/s/bank.png",
                      "terrain": {"terrain_grass": {"tops": ["art/s/grass_a.png", "art/s/grass_b.png"]}},
                      "vista": {"image": "art/s/far.png", "reverse": "art/s/far_back.png", "parallax": 0.2},
                      "lights": [{"at": [0.4, 0.6], "color": "ffd27a", "size": 0.02}], "stars": 120,
                      "night_light": [44, "89aaff", 0.74, "6478ae", "10182e"],
                      "props": [{"image": "art/s/lamp.png", "terrain": ["terrain_plain"], "density": 0.3, "lit": True}]}
            good = {"scenery": {"default": "harbor", "sets": {"harbor": harbor, "field": {}}},
                    "ornaments": {"corners": {"top_left": {"image": "corner_a", "scale": 0.5}, "bottom_right": "corner_b"},
                                  "inset": {"image": "inset", "distance": 6}, "texture": "weave", "divider": "rule"}}
            theme.write_text(json.dumps(good))
            self.assertEqual(packs.content(pack, "theme.json")["scenery"]["default"], "harbor")
            bad_sets = ({"sets": []}, {"sets": {"a": {"terrain": {"terrain_lava": {}}}}},
                        {"sets": {"a": {"terrain": {"terrain_grass": {"tops": ["a.txt"]}}}}},
                        {"sets": {"a": {"vista": {"image": "far.png", "parallax": 2}}}},
                        {"sets": {"a": {"lights": [{"at": [2, 0], "color": "fff"}]}}},
                        {"sets": {"a": {"stars": 1000}}}, {"sets": {"a": {"night_light": [44, "zz", 1, "fff", "000"]}}},
                        {"sets": {"a": {"props": [{"image": "lamp.png", "terrain": []}]}}},
                        {"sets": {"a": {"props": [{"image": "lamp.png", "terrain": ["terrain_plain"], "density": 3}]}}},
                        {"sets": {"a": {}}, "default": "b"})
            bad_trim = ({"corners": {"middle": "a"}}, {"corners": {"top_left": {"image": "a", "scale": 9}}},
                        {"inset": {"image": "a", "distance": -1}}, {"divider": 3}, [])
            for bad in [{"scenery": s} for s in bad_sets] + [{"ornaments": o} for o in bad_trim]:
                theme.write_text(json.dumps(bad))
                with self.subTest(bad=bad), self.assertRaises(ValueError):
                    packs.content(pack, "theme.json")

    def test_gauges_and_hud(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            theme = pack / "theme.json"
            good = {"gauges": {"hp": {"frame": "gauge_frame", "fill": "gauge_fill", "empty": "gauge_empty",
                                      "margins": [6, 3, 6, 3], "tint": True, "segments": True,
                                      "height": 10, "inset": True, "gap": 1},
                               "mp": {"fill": "gauge_fill", "tick": "gauge_tick", "crop": True},
                               "hp_timeline": {}, "income": {"fill": "thin"}, "upkeep": {"fill": "thin"}},
                    "hud": {"side_numbers": False, "meter_padding": 2}}
            theme.write_text(json.dumps(good))
            self.assertFalse(packs.content(pack, "theme.json")["hud"]["side_numbers"])
            bad = ({"gauges": []}, {"gauges": {"shield": {}}}, {"gauges": {"hp": "fill"}},
                   {"gauges": {"hp": {"fill": 3}}}, {"gauges": {"mp": {"tint": "yes"}}},
                   {"gauges": {"hp": {"margins": [1, 2]}}}, {"gauges": {"hp": {"margins": [0, 0, 0, 300]}}},
                   {"gauges": {"mp": {"height": 0}}}, {"gauges": {"mp": {"height": 40}}},
                   {"gauges": {"mp": {"inset": 1}}}, {"gauges": {"hp": {"gap": 9}}}, {"hud": {"meter_padding": 9}}, {"hud": []}, {"hud": {"side_numbers": "no"}})
            for entry in bad:
                theme.write_text(json.dumps(entry))
                with self.subTest(bad=entry), self.assertRaises(ValueError):
                    packs.content(pack, "theme.json")

    def test_menu(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            theme = pack / "theme.json"
            good = {"menu": {"background": "menu_bg", "backgrounds": {"dialogue": "menu_scroll", "defeat": "menu_ash"},
                             "rings": False, "dim": 0.4, "title_logo": "title_logo", "title_subtitle": False,
                             "title_art": False}}
            theme.write_text(json.dumps(good))
            self.assertEqual(packs.content(pack, "theme.json")["menu"]["dim"], 0.4)
            good["menu"]["title_art"] = "title_hero"
            theme.write_text(json.dumps(good))
            packs.content(pack, "theme.json")
            bad = ({"menu": []}, {"menu": {"background": 3}}, {"menu": {"background": ""}},
                   {"menu": {"backgrounds": []}}, {"menu": {"backgrounds": {"battle": "bg"}}},
                   {"menu": {"backgrounds": {"title": 1}}}, {"menu": {"rings": "no"}},
                   {"menu": {"dim": 1.5}}, {"menu": {"dim": "half"}}, {"menu": {"title_logo": None}},
                   {"menu": {"title_subtitle": 0}}, {"menu": {"title_art": True}}, {"menu": {"title_art": ""}})
            for entry in bad:
                theme.write_text(json.dumps(entry))
                with self.subTest(bad=entry), self.assertRaises(ValueError):
                    packs.content(pack, "theme.json")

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
                path.unlink()

    def test_master_overrides(self):
        pack = packs.ROOT / "tests/extended"
        masters = packs.balance(pack, "masters.json")
        self.assertEqual(masters["master_00"]["skills"][:2], ["spell_rime", "spell_slate"])
        row = masters["master_02"]
        self.assertEqual(row["skills"], [])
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

    def test_add_campaign_master(self):
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            (pack / "balance").mkdir()
            path = pack / "balance/masters.json"
            row = {"id": "master_17", "class_id": "class_03", "creatures": ["earth_1"],
                   "skills": ["spell_bind"], "skirmish": False}
            path.write_text(json.dumps([row]))
            self.assertEqual(packs.balance(pack, "masters.json")["master_17"], row)
            for field in ("class_id", "creatures", "skills"):
                with self.subTest(field=field), self.assertRaisesRegex(ValueError, "masters.json"):
                    path.write_text(json.dumps([{k: v for k, v in row.items() if k != field}]))
                    packs.balance(pack, "masters.json")
            for change in ({"id": "master_017"}, {"id": "master_1"}, {"class_id": "invalid"},
                           {"creatures": ["invalid"]}, {"skills": ["invalid"]}, {"skirmish": 0}):
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, "masters.json"):
                    path.write_text(json.dumps([row | change]))
                    packs.balance(pack, "masters.json")
            path.write_text(json.dumps([row, row]))
            with self.assertRaisesRegex(ValueError, "duplicate id"):
                packs.balance(pack, "masters.json")

    def test_export_new_master(self):
        with tempfile.TemporaryDirectory(dir=packs.ROOT) as tmp, tempfile.TemporaryDirectory() as output:
            pack = Path(tmp)
            target = Path(output)
            (pack / "balance").mkdir()
            (pack / "balance/masters.json").write_text(json.dumps([
                {"id": "master_17", "class_id": "class_03", "creatures": [], "skills": [], "skirmish": False},
                {"id": "master_18", "class_id": "class_03", "creatures": [], "skills": []}]))
            (pack / "theme.json").write_text('{"roots":{"sprites":"custom"}}')
            labels = [{"id": key, "name": {"zh": "旅人", "en": "Traveler"}} for key in ("master_17", "master_18")]
            for bad in (labels[:1], labels + [labels[1]], [labels[0], {"id": "master_18", "name": {"zh": "旅人", "en": " "}}]):
                (pack / "masters.json").write_text(json.dumps(bad))
                with self.subTest(labels=bad), self.assertRaisesRegex(ValueError, "master_18"):
                    packs.stage_export(pack, target)
            (pack / "masters.json").write_text(json.dumps(labels))
            self.assertEqual(packs.names(pack, "masters.json")["master_17"]["en"], "Traveler")
            for key in ("master_17", "master_18"):
                sprites = ["_motion"] if key == "master_17" else ["_front", "_back"]
                files = [f"art/portraits/{key}.png", f"art/avatars/{key}.png"]
                files.extend(f"custom/{key}{suffix}.svg" for suffix in sprites)
                for file in files:
                    with self.subTest(missing=file), self.assertRaisesRegex(ValueError, key):
                        packs.stage_export(pack, target)
                    (pack / file).parent.mkdir(exist_ok=True, parents=True)
                    (pack / file).touch()
                    if "_motion" in file:
                        (pack / file).write_text('<svg width="96" height="96"/>')
                        with self.assertRaisesRegex(ValueError, "768x1152"):
                            packs.stage_export(pack, target)
                        (pack / file).write_text('<svg width="768" height="1152"/>')
            for roster in (["master_00", "master_17"], ["master_00", "master_99"], ["master_01"] * 2, "master_01"):
                (pack / "pack.json").write_text(json.dumps({"skirmish_masters": roster}))
                with self.subTest(roster=roster), self.assertRaisesRegex(ValueError, "skirmish_masters"):
                    packs.stage_export(pack, target)
            (pack / "pack.json").write_text('{"skirmish_masters":["master_00","master_17","master_18"]}')
            packs.stage_export(pack, target)
            self.assertTrue((target / pack.name / "custom/master_17_motion.svg").is_file())

    def test_master_spells(self):
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            (pack / "balance").mkdir()
            spells = pack / "balance/spells.json"
            masters = pack / "balance/masters.json"
            spell = dict(packs.balance(pack, "spells.json")["spell_bind"], id="spell_new", action=48, master=True)
            spells.write_text(json.dumps([spell]))
            defaults = list(packs.balance(pack, "spells.json"))[:6]
            for skills in ([], ["spell_new", "spell_bind"], defaults):
                masters.write_text(json.dumps([{"id": "master_00", "skills": skills}]))
                self.assertEqual(packs.balance(pack, "masters.json")["master_00"]["skills"], skills)
            for skills in (None, [1], [{}], "spell_new", ["skill_sky_2"], ["unknown"],
                           ["spell_new", "spell_new"], defaults + ["spell_new"]):
                masters.write_text(json.dumps([{"id": "master_00", "skills": skills}]))
                with self.assertRaisesRegex(ValueError, "invalid skills"):
                    packs.balance(pack, "masters.json")
            for bad in ({"master": 1}, {"action": 15}, {"action": 16}, {"action": None}, {"id": "spell_bind"},
                        {"id": "spell_bind", "action": 15, "master": False}):
                spells.write_text(json.dumps([{**spell, **bad}]))
                with self.assertRaisesRegex(ValueError, "invalid master"):
                    packs.balance(pack, "spells.json")

    def test_master_status_duration(self):
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            (pack / "balance").mkdir()
            spells = pack / "balance/spells.json"
            jobs = packs.read(packs.ROOT / "data/balance/classes.json")
            magic = [stats["magic"] for job in jobs for stats in job["adjustments"]]
            low = -min(magic)
            high = len(packs.read(packs.ROOT / "data/balance/status_minutes.json")) - 1 - max(magic)
            for correction in (low, float(high)):
                spells.write_text(json.dumps([{"id": "spell_bind", "correction": correction}]))
                self.assertEqual(packs.balance(pack, "spells.json")["spell_bind"]["correction"], correction)
            for correction in (low - 1, high + 1, False, None, 0.5):
                spells.write_text(json.dumps([{"id": "spell_bind", "correction": correction}]))
                with self.assertRaisesRegex(ValueError, "duration table"):
                    packs.balance(pack, "spells.json")

    def test_merged_spell_actions_and_creature_skills(self):
        with tempfile.TemporaryDirectory() as tmp:
            pack = Path(tmp)
            (pack / "balance").mkdir()
            spells = pack / "balance/spells.json"
            creatures = pack / "balance/creatures.json"
            spells.write_text('[{"id":"skill_water_2","action":20}]')
            with self.assertRaisesRegex(ValueError, "duplicate action 20"):
                packs.balance(pack, "spells.json")
            spells.write_text('[{"id":"skill_water_2","action":20},{"id":"skill_sky_2","action":33}]')
            self.assertEqual(packs.balance(pack, "spells.json")["skill_water_2"]["action"], 20)
            spells.write_text('[{"id":"skill_water_2","master":true}]')
            for table in ("creatures.json", "spells.json"):
                with self.assertRaisesRegex(ValueError, "water_2.*skill_water_2"):
                    packs.balance(pack, table)
            creatures.write_text('[{"id":"water_2","skill":null}]')
            self.assertTrue(packs.balance(pack, "spells.json")["skill_water_2"]["master"])
            creatures.write_text('[{"id":"water_2","skill":"spell_bind"}]')
            with self.assertRaisesRegex(ValueError, "water_2.*spell_bind"):
                packs.balance(pack, "creatures.json")
            # #62: named creatures with one to three creature skills.
            spells.write_text('[{"id":"skill_water_2","action":20},{"id":"skill_sky_2","action":33}]')
            creatures.write_text('[{"id":"officer","skills":["skill_water_2","skill_sky_2"],"named":true}]')
            self.assertTrue(packs.balance(pack, "creatures.json")["officer"]["named"])
            for row in ({"skills": []}, {"skills": ["skill_water_2"] * 2}, {"skills": ["spell_bind"]},
                        {"skills": ["skill_sky_2"], "skill": "skill_water_2"}, {"named": 1}):
                creatures.write_text(json.dumps([dict({"id": "officer"}, **row)]))
                with self.subTest(row=row), self.assertRaisesRegex(ValueError, "officer"):
                    packs.balance(pack, "creatures.json")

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
