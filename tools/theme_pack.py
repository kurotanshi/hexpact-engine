"""Offline counterpart to game/theme_pack.gd for asset tools and exports."""
import argparse
import json
import os
import re
import shutil
import struct
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = (ROOT / "project.godot").read_text(encoding="utf-8")
BASE = re.search(r'^base="([\w-]+)"', PROJECT, re.M)
DEFAULT = ROOT / "themes" / (BASE[1] if BASE else "demo")
if not (DEFAULT / "pack.json").is_file():
    DEFAULT = ROOT / "themes/demo"
# Overrides themes/active when no --theme is given. The engine's own Python
# tests set it to demo so a project's active theme cannot change their results.
THEME_ENV = "HEXPACT_THEME"


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def overlay(base, changes):
    for key, value in changes.items():
        if isinstance(value, dict) and isinstance(base.get(key), dict):
            overlay(base[key], value)
        else:
            base[key] = value
    return base


def selected(args=None):
    parser = argparse.ArgumentParser(add_help=False, allow_abbrev=False)
    setting = re.search(r'^active="([^"]+)"', PROJECT, re.M)
    active = os.environ.get(THEME_ENV) or (setting[1] if setting else DEFAULT.name)
    parser.add_argument("--theme", default=active)
    options, rest = parser.parse_known_args(args)
    name = options.theme
    pack = DEFAULT.parent / name
    manifest = pack / "pack.json"
    if (not re.fullmatch(r"[\w-]+", name) or not manifest.is_file()
            or read(manifest).get("id") != name):
        parser.error(f"Unknown theme: {name}")
    return pack, rest


def fallback(pack):
    manifest = pack / "pack.json"
    return pack if manifest.is_file() and read(manifest).get("standalone") else DEFAULT


def resolve(pack, file):
    if Path(file).is_absolute() or ".." in Path(file).parts:
        raise ValueError(f"Expected a pack-relative path: {file}")
    path = pack / file
    return path if path.is_file() else fallback(pack) / file


def check_pixel_size(path, data, key):
    if not isinstance(data, dict):
        raise ValueError(f"{path}: expected an object")
    if key in data:
        value = data[key]
        if type(value) not in (int, float) or not 0 < value < float("inf"):
            raise ValueError(f"{path}: {key} must be a positive finite number")


GROUNDING_LIMITS = {"shadow_strength": 1.0, "shadow_length": 4.0, "hop_height": 1.0, "breath_amplitude": 0.2}


def finite(value, low, high):
    return type(value) in (int, float) and low <= value <= high


def check_camera_and_grounding(path, data):
    camera = data.get("camera", {})
    if not isinstance(camera, dict):
        raise ValueError(f"{path}: camera must be an object")
    if "pitch" in camera and not finite(camera["pitch"], 20, 70):
        raise ValueError(f"{path}: camera.pitch must be a number from 20 to 70")
    grounding = data.get("grounding")
    if grounding is None:
        return
    if not isinstance(grounding, dict):
        raise ValueError(f"{path}: grounding must be an object")
    for key, value in grounding.items():
        if key not in GROUNDING_LIMITS:
            raise ValueError(f"{path}: unknown grounding.{key}")
        if not finite(value, 0, GROUNDING_LIMITS[key]):
            raise ValueError(f"{path}: grounding.{key} must be a number from 0 to {GROUNDING_LIMITS[key]:g}")


MATERIAL_TYPES = (".tres", ".res", ".material", ".gdshader")


def check_presentation(path, data):
    """Companion sprite, per-terrain styles and other optional looks."""
    companion = data.get("companion", {})
    if not isinstance(companion, dict):
        raise ValueError(f"{path}: companion must be an object")
    if "pixel_size" in companion:
        check_pixel_size(path, companion, "pixel_size")
    offset = companion.get("offset")
    if offset is not None and (not isinstance(offset, list) or len(offset) != 2
                               or not all(finite(v, -4, 4) for v in offset)):
        raise ValueError(f"{path}: companion.offset must be [left, up] from -4 to 4")
    if companion.get("presence", "float") not in ("float", "actor"):
        raise ValueError(f"{path}: companion.presence must be \"float\" or \"actor\"")
    styles = data.get("tile_styles", {})
    if not isinstance(styles, dict):
        raise ValueError(f"{path}: tile_styles must be an object")
    terrain = {row["id"] for row in read(ROOT / "data/balance/terrain.json")}
    for key, style in styles.items():
        if key not in terrain or not isinstance(style, dict):
            raise ValueError(f"{path}: tile_styles.{key} must be a terrain ID with an object")
        if "surface" in style and not finite(style["surface"], -0.2, 0.2):
            raise ValueError(f"{path}: tile_styles.{key}.surface must be from -0.2 to 0.2")
        material = style.get("material")
        if material is not None and (not isinstance(material, str) or not material.endswith(MATERIAL_TYPES)):
            raise ValueError(f"{path}: tile_styles.{key}.material must be a material or shader file")


PICTURE_TYPES = (".png", ".svg", ".webp", ".jpg", ".jpeg")
VISTA_LIMITS = {"parallax": (0, 1), "distance": (20, 200), "height": (2, 100), "lift": (-20, 20)}
PROP_LIMITS = {"density": (0, 1), "height": (0.1, 4), "light_radius": (0, 4), "light_energy": (0, 4)}
CORNERS = ("top_left", "top_right", "bottom_left", "bottom_right")
GAUGES = ("hp", "hp_timeline", "mp", "income", "upkeep")
MENU_PAGES = ("title", "new", "stages", "defeat", "dialogue", "album", "log", "settings", "save", "continue", "pause")
COLOR = re.compile(r"#?([0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})")


def picture(path, where, value):
    if not isinstance(value, str) or not value.lower().endswith(PICTURE_TYPES):
        raise ValueError(f"{path}: {where} must be a picture file in the pack")


def colour(value):
    return isinstance(value, str) and COLOR.fullmatch(value) is not None


def check_light_row(path, where, row):
    if (not isinstance(row, list) or len(row) != 5 or not finite(row[0], 0, 90) or not finite(row[2], 0, 8)
            or not all(colour(row[i]) for i in (1, 3, 4))):
        raise ValueError(f"{path}: {where} must be [angle, colour, energy, ambient, background]")


def check_scenery_set(path, where, entry, terrain):
    if not isinstance(entry, dict):
        raise ValueError(f"{path}: {where} must be an object")
    for key in ("side", "bank"):
        if key in entry:
            picture(path, f"{where}.{key}", entry[key])
    looks = entry.get("terrain", {})
    if not isinstance(looks, dict):
        raise ValueError(f"{path}: {where}.terrain must be an object")
    for key, look in looks.items():
        if key not in terrain or not isinstance(look, dict):
            raise ValueError(f"{path}: {where}.terrain.{key} must be a terrain ID with an object")
        tops = look.get("tops", [])
        if not isinstance(tops, list) or len(tops) > 16:
            raise ValueError(f"{path}: {where}.terrain.{key}.tops must list up to 16 pictures")
        for top in tops:
            picture(path, f"{where}.terrain.{key}.tops", top)
        if "side" in look:
            picture(path, f"{where}.terrain.{key}.side", look["side"])
    vista = entry.get("vista")
    if vista is not None:
        if not isinstance(vista, dict):
            raise ValueError(f"{path}: {where}.vista must be an object")
        picture(path, f"{where}.vista.image", vista.get("image"))
        if "reverse" in vista:
            picture(path, f"{where}.vista.reverse", vista["reverse"])
        for key, (low, high) in VISTA_LIMITS.items():
            if key in vista and not finite(vista[key], low, high):
                raise ValueError(f"{path}: {where}.vista.{key} must be from {low} to {high}")
    lights = entry.get("lights", [])
    if not isinstance(lights, list) or len(lights) > 32:
        raise ValueError(f"{path}: {where}.lights must list up to 32 lights")
    for light in lights:
        at = light.get("at") if isinstance(light, dict) else None
        if (not isinstance(at, list) or len(at) != 2 or not all(finite(v, 0, 1) for v in at)
                or not colour(light.get("color")) or not finite(light.get("size", 0.01), 0.001, 0.2)):
            raise ValueError(f"{path}: {where}.lights entries need at [0-1, 0-1], a colour and a size from 0.001 to 0.2")
    stars = entry.get("stars", 0)
    if type(stars) is not int or not 0 <= stars <= 400:
        raise ValueError(f"{path}: {where}.stars must be a whole number from 0 to 400")
    if "night_light" in entry:
        check_light_row(path, f"{where}.night_light", entry["night_light"])
    props = entry.get("props", [])
    if not isinstance(props, list) or len(props) > 16:
        raise ValueError(f"{path}: {where}.props must list up to 16 kinds")
    for prop in props:
        if not isinstance(prop, dict):
            raise ValueError(f"{path}: {where}.props entries must be objects")
        picture(path, f"{where}.props.image", prop.get("image"))
        kinds = prop.get("terrain")
        if not isinstance(kinds, list) or not kinds or any(k not in terrain for k in kinds):
            raise ValueError(f"{path}: {where}.props.terrain must list terrain IDs")
        for key, (low, high) in PROP_LIMITS.items():
            if key in prop and not finite(prop[key], low, high):
                raise ValueError(f"{path}: {where}.props.{key} must be from {low} to {high}")
        if "lit" in prop and not isinstance(prop["lit"], bool):
            raise ValueError(f"{path}: {where}.props.lit must be true or false")
        if "glow" in prop and not colour(prop["glow"]):
            raise ValueError(f"{path}: {where}.props.glow must be a colour")
        if "glow_mask" in prop:
            picture(path, f"{where}.props.glow_mask", prop["glow_mask"])


def check_scenery(path, data):
    scenery = data.get("scenery")
    if scenery is None:
        return
    if not isinstance(scenery, dict) or not isinstance(scenery.get("sets"), dict):
        raise ValueError(f"{path}: scenery must be an object with sets")
    terrain = {row["id"] for row in read(ROOT / "data/balance/terrain.json")}
    for name, entry in scenery["sets"].items():
        if not name:
            raise ValueError(f"{path}: scenery set names must not be empty")
        check_scenery_set(path, f"scenery.sets.{name}", entry, terrain)
    default = scenery.get("default", "")
    if not isinstance(default, str) or (default and default not in scenery["sets"]):
        raise ValueError(f"{path}: scenery.default must name one of the sets")


def check_ornaments(path, data):
    ornaments = data.get("ornaments")
    if ornaments is None:
        return
    if not isinstance(ornaments, dict):
        raise ValueError(f"{path}: ornaments must be an object")
    corners = ornaments.get("corners", {})
    if not isinstance(corners, dict):
        raise ValueError(f"{path}: ornaments.corners must be an object")
    for key, entry in corners.items():
        if isinstance(entry, str):
            entry = {"image": entry}
        if (key not in CORNERS or not isinstance(entry, dict) or not isinstance(entry.get("image"), str)
                or not finite(entry.get("scale", 1), 0.1, 4)):
            raise ValueError(f"{path}: ornaments.corners.{key} needs a UI picture name and a scale from 0.1 to 4")
    inset = ornaments.get("inset")
    if isinstance(inset, str):
        inset = {"image": inset}
    if inset is not None and (not isinstance(inset, dict) or not isinstance(inset.get("image"), str)
                              or not finite(inset.get("distance", 4), 0, 64)):
        raise ValueError(f"{path}: ornaments.inset needs a UI picture name and a distance from 0 to 64")
    for key in ("texture", "divider"):
        if key in ornaments and not isinstance(ornaments[key], str):
            raise ValueError(f"{path}: ornaments.{key} must name a UI picture")


def check_gauges(path, data):
    gauges = data.get("gauges")
    if gauges is not None:
        if not isinstance(gauges, dict):
            raise ValueError(f"{path}: gauges must be an object")
        for kind, entry in gauges.items():
            if kind not in GAUGES or not isinstance(entry, dict):
                raise ValueError(f"{path}: gauges.{kind} must be one of {', '.join(GAUGES)} with an object")
            for key in ("frame", "fill", "empty", "tick"):
                if key in entry and not isinstance(entry[key], str):
                    raise ValueError(f"{path}: gauges.{kind}.{key} must name a UI picture")
            for key in ("tint", "segments", "crop", "inset"):
                if key in entry and not isinstance(entry[key], bool):
                    raise ValueError(f"{path}: gauges.{kind}.{key} must be true or false")
            if "gap" in entry and not finite(entry["gap"], 0, 8):
                raise ValueError(f"{path}: gauges.{kind}.gap must be from 0 to 8")
            if "height" in entry and not finite(entry["height"], 1, 16):
                raise ValueError(f"{path}: gauges.{kind}.height must be from 1 to 16")
            margins = entry.get("margins", [0, 0, 0, 0])
            if (not isinstance(margins, list) or len(margins) != 4
                    or not all(finite(n, 0, 256) for n in margins)):
                raise ValueError(f"{path}: gauges.{kind}.margins must be [left, top, right, bottom] from 0 to 256")
    hud = data.get("hud")
    if hud is not None and (not isinstance(hud, dict) or not isinstance(hud.get("side_numbers", True), bool)):
        raise ValueError(f"{path}: hud must be an object and hud.side_numbers true or false")
    if hud is not None and not finite(hud.get("meter_padding", 0), 0, 8):
        raise ValueError(f"{path}: hud.meter_padding must be from 0 to 8")


def check_menu(path, data):
    menu = data.get("menu")
    if menu is None:
        return
    if not isinstance(menu, dict):
        raise ValueError(f"{path}: menu must be an object")
    for key in ("background", "title_logo"):
        if key in menu and (not isinstance(menu[key], str) or not menu[key]):
            raise ValueError(f"{path}: menu.{key} must name a UI picture")
    pages = menu.get("backgrounds", {})
    if not isinstance(pages, dict):
        raise ValueError(f"{path}: menu.backgrounds must be an object")
    for page, name in pages.items():
        if page not in MENU_PAGES or not isinstance(name, str) or not name:
            raise ValueError(f"{path}: menu.backgrounds.{page} must be one of {', '.join(MENU_PAGES)} with a UI picture name")
    for key in ("rings", "title_subtitle"):
        if key in menu and not isinstance(menu[key], bool):
            raise ValueError(f"{path}: menu.{key} must be true or false")
    if "dim" in menu and not finite(menu["dim"], 0, 1):
        raise ValueError(f"{path}: menu.dim must be from 0 to 1")
    art = menu.get("title_art")
    if "title_art" in menu and art is not False and (not isinstance(art, str) or not art):
        raise ValueError(f"{path}: menu.title_art must name a UI picture or be false")


def check_weather(path, data):
    """#71: optional pictures that replace the drawn rain, snow or fog."""
    weather = data.get("weather")
    if weather is None:
        return
    if not isinstance(weather, dict):
        raise ValueError(f"{path}: weather must be an object")
    for key, file in weather.items():
        if key not in ("rain", "snow", "fog") or not isinstance(file, str) or not file:
            raise ValueError(f"{path}: weather.{key} must be rain, snow or fog with a picture path")


def check_motion_styles(path, data):
    """#75 and #76: cutscene depth of field and how figures turn."""
    if data.get("cutscene_focus", "cast") not in ("cast", "speaker", "off"):
        raise ValueError(f"{path}: cutscene_focus must be 'cast', 'speaker' or 'off'")
    if not isinstance(data.get("unlock_notice", False), bool):
        raise ValueError(f"{path}: unlock_notice must be true or false")
    if data.get("turn", "squash") not in ("squash", "hop", "instant"):
        raise ValueError(f"{path}: turn must be 'squash', 'hop' or 'instant'")


def content(pack, file):
    """Merge dictionaries by key. Lists such as campaigns are replaced."""
    path = resolve(pack, file)
    value = read(path)
    base = fallback(pack) / file
    if path != base and isinstance(value, dict) and base.is_file():
        value = overlay(read(base), value)
    if file == "theme.json":
        check_pixel_size(path, value, "piece_pixel_size")
        if value.get("piece_outline", "side") not in ("ink", "side"):
            raise ValueError(f"{path}: piece_outline must be 'ink' or 'side'")
        check_camera_and_grounding(path, value)
        check_presentation(path, value)
        check_scenery(path, value)
        check_weather(path, value)
        check_motion_styles(path, value)
        check_ornaments(path, value)
        check_gauges(path, value)
        check_menu(path, value)
    return value


def balance(pack, table):
    """Apply only the selected pack's row overrides, preserving engine order."""
    rows = _balance_rows(pack, table)
    if table in ("creatures.json", "spells.json"):
        creatures = rows if table == "creatures.json" else _balance_rows(pack, "creatures.json")
        spells = rows if table == "spells.json" else _balance_rows(pack, "spells.json")
        master_skills = _master_skills(spells)
        for key, creature in creatures.items():
            skill = creature.get("skill")
            if skill is not None and (not isinstance(skill, str) or skill not in spells or skill in master_skills):
                raise ValueError(f"{pack}/balance/creatures.json {key}: invalid creature skill {skill!r}")
            if "skills" in creature:
                # #62: one to three unique creature skills instead of skill.
                owned = creature["skills"]
                if (skill is not None or not isinstance(owned, list) or not 1 <= len(owned) <= 3
                        or len(set(map(str, owned))) != len(owned)
                        or any(not isinstance(s, str) or s not in spells or s in master_skills for s in owned)):
                    raise ValueError(f"{pack}/balance/creatures.json {key}: skills must list one to three unique creature skills")
            if not isinstance(creature.get("named", False), bool):
                raise ValueError(f"{pack}/balance/creatures.json {key}: named must be true or false")
    return rows


def _master_skills(spells):
    return set(list(spells)[:6]) | {key for key, spell in spells.items() if spell.get("master") is True}


def _balance_rows(pack, table):
    folder = "data/rules" if table == "masters.json" else "data/balance"
    rows = {row["id"]: row for row in read(ROOT / folder / table)}
    path = pack / "balance" / table
    if path.is_file() and table in ("creatures.json", "spells.json", "basics.json", "masters.json"):
        changes = read(path)
        if not isinstance(changes, list):
            raise ValueError(f"{path}: expected an array")
        jobs = read(ROOT / "data/balance/classes.json") if table != "basics.json" else []
        classes = {row["id"] for row in jobs}
        if table == "masters.json":
            creatures = _balance_rows(pack, "creatures.json")
            spells = balance(pack, "spells.json")
            master_skills = _master_skills(spells)
        seen = set()
        for index, change in enumerate(changes):
            key = change.get("id") if isinstance(change, dict) else None
            if table == "masters.json":
                valid = isinstance(key, str) and (key in rows or (
                    re.fullmatch(r"master_(?:1[7-9]|[2-9][0-9]|[1-9][0-9]{2,})", key)
                    and key not in creatures and key not in spells))
                if valid:
                    if change.keys() - {"id", "class_id", "creatures", "skills", "skirmish"}:
                        raise ValueError(f"{path}[{index}]: unsupported master field")
                    if not isinstance(change.get("skirmish", True), bool):
                        raise ValueError(f"{path}[{index}]: skirmish must be boolean")
                    if key not in rows and not {"class_id", "creatures", "skills"} <= change.keys():
                        raise ValueError(f"{path}[{index}]: new master requires class_id, creatures and skills")
                    original = rows.get(key, {})
                    job = change.get("class_id", original.get("class_id"))
                    if not isinstance(job, str) or job not in classes:
                        raise ValueError(f"{path}[{index}]: invalid class_id")
                    roster = change.get("creatures", original.get("creatures"))
                    if (not isinstance(roster, list)
                            or any(not isinstance(c, str) or c not in creatures for c in roster)
                            or len(set(roster)) != len(roster)):
                        raise ValueError(f"{path}[{index}]: invalid creatures")
                    skills = change.get("skills", [])
                    if (not isinstance(skills, list) or len(skills) > 6
                            or any(not isinstance(skill, str) or skill not in master_skills for skill in skills)
                            or len(set(skills)) != len(skills)):
                        raise ValueError(f"{path}[{index}]: invalid skills")
            elif table == "basics.json":
                # Godot parses JSON numbers as floats and normalizes integral values.
                if isinstance(key, float) and key.is_integer():
                    key = change["id"] = int(key)
                valid = type(key) is int and 0 < key < 2**63
            else:
                valid = isinstance(key, str) and key.isascii() and key.isidentifier() and key not in classes
            if not valid:
                raise ValueError(f"{path}[{index}]: invalid id {key!r}")
            if key in seen:
                raise ValueError(f"{path}: duplicate id {key!r}")
            seen.add(key)
            rows.setdefault(key, {}).update(change)
            if table == "spells.json" and ("master" in change or "action" in change):
                action = rows[key].get("action")
                if isinstance(action, float) and action.is_integer():
                    action = int(action)
                legacy = key in list(rows)[:6]
                master = change.get("master", legacy)
                if (not isinstance(master, bool) or type(action) is not int
                        or (legacy and (not master or not 10 <= action <= 15))
                        or (not legacy and action < 20)):
                    raise ValueError(f"{path}[{index}]: invalid master flag or action")
        if table == "spells.json":
            magic = [stats["magic"] for job in jobs for stats in job["adjustments"]]
            minutes = len(read(ROOT / "data/balance/status_minutes.json"))
            lower, upper = -min(magic), minutes - max(magic)
            master_skills = _master_skills(rows)
            for key, spell in rows.items():
                if key in master_skills and spell.get("kind") == 2:
                    correction = spell.get("correction")
                    if isinstance(correction, float) and correction.is_integer():
                        correction = int(correction)
                    if type(correction) is not int or not lower <= correction < upper:
                        raise ValueError(f"{path} {key}: status correction outside duration table")
            # Check after merging so a pair of overrides can swap actions.
            actions = {}
            for key, spell in rows.items():
                if "action" not in spell:
                    continue
                action = spell["action"]
                if action in actions:
                    raise ValueError(f"{path}: duplicate action {action} for {actions[action]} and {key}")
                actions[action] = key
    return rows


def names(pack, table):
    ids = balance(pack, table)
    result = {key: dict.fromkeys(("zh", "en"), key) for key in ids}
    for source in dict.fromkeys((fallback(pack), pack)):
        if (source / table).is_file():
            for row in read(source / table):
                if row["id"] in result:
                    result[row["id"]].update(row.get("name", {}))
    return result


def audio_dir(pack):
    root = Path(content(pack, "theme.json")["audio_root"])
    if root.is_absolute() or ".." in root.parts:
        raise ValueError("audio_root must stay inside the selected pack")
    return pack / root


SAVE_NAMESPACE = re.compile(r"[a-z0-9][a-z0-9_-]{0,31}")


def check_manifest(pack):
    path = pack / "pack.json"
    manifest = read(path) if path.is_file() else {}
    name = manifest.get("save_namespace")
    if name is not None and (not isinstance(name, str) or not SAVE_NAMESPACE.fullmatch(name)):
        raise ValueError(f"{pack / 'pack.json'}: save_namespace must be 1 to 32 lower-case letters, digits, _ or -")
    return manifest


EXPORT_EXCLUDES = {"samples", "raw", "src", ".DS_Store"}


def check_masters(pack, manifest, theme):
    masters = balance(pack, "masters.json")
    roster = manifest.get("skirmish_masters", list(masters))
    if (not isinstance(roster, list) or any(not isinstance(key, str) or key not in masters for key in roster)
            or len(set(roster)) != len(roster) or sum(masters[key].get("skirmish", True) for key in roster) < 2):
        raise ValueError(f"{pack / 'pack.json'}: skirmish_masters needs valid unique IDs and two playable masters")

    defaults = {row["id"] for row in read(ROOT / "data/rules/masters.json")}
    added = [key for key in masters if key not in defaults]
    if not added:
        return
    path = pack / "masters.json"
    rows = read(path) if path.is_file() else []
    if not isinstance(rows, list):
        raise ValueError(f"{path}: expected an array")
    labels = {}
    for row in rows:
        if not isinstance(row, dict) or not isinstance(row.get("id"), str):
            raise ValueError(f"{path}: expected a display row with an id")
        key = row["id"]
        if key in labels and key not in defaults:
            raise ValueError(f"{path}: duplicate id {key!r}")
        labels[key] = row.get("name")
    for key in added:
        name = labels.get(key)
        if not isinstance(name, dict) or any(
                not isinstance(name.get(lang), str) or not name[lang].strip() for lang in ("zh", "en")):
            raise ValueError(f"{path}: {key} requires a name with zh and en text")

    def art(group, stem):
        roots = theme.get("roots")
        root = roots.get(group) if isinstance(roots, dict) else None
        if not isinstance(root, str) or Path(root).is_absolute() or ".." in root or ":" in root or "\\" in root:
            raise ValueError(f"{pack / 'theme.json'}: invalid roots.{group}")
        if not EXPORT_EXCLUDES.intersection(Path(root).parts):
            for ext in (".png", ".svg"):
                path = pack / root / (stem + ext)
                if path.is_file():
                    return path
        return None

    def usable_sheet(path):
        if not path:
            return False
        if path.suffix == ".png":
            with path.open("rb") as image:
                header = image.read(24)
            return header == b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" + struct.pack(">II", 768, 1152)
        try:
            svg = ET.parse(path).getroot()
            return tuple(float(svg.get(k, "").removesuffix("px")) for k in ("width", "height")) == (768, 1152)
        except (ET.ParseError, ValueError):
            return False

    for key in added:
        for group in ("portraits", "avatars"):
            if not art(group, key):
                raise ValueError(f"{pack}: {key} missing {group} image")
        if not usable_sheet(art("sprites", key + "_motion")) and not all(
                art("sprites", key + suffix) for suffix in ("_front", "_back")):
            raise ValueError(f"{pack}: {key} requires a 768x1152 motion sheet or front and back sprites")


def stage_export(pack, target):
    manifest = check_manifest(pack)
    theme = content(pack, "theme.json")
    check_masters(pack, manifest, theme)
    # Import only the engine, the selected pack and its fallback resources.
    for directory in ("core", "game", "data"):
        shutil.copytree(ROOT / directory, target / directory,
                        ignore=shutil.ignore_patterns(".DS_Store", "__pycache__", "*.pyc"))
    shutil.copy2(ROOT / "default_bus_layout.tres", target)
    stages = {row["id"] for row in content(pack, "campaign.json")}
    maps = stages.union(content(pack, "skirmish.json"))
    for source in {fallback(pack), pack}:
        for path in source.rglob("*"):
            local = path.relative_to(source)
            if not path.is_file() or EXPORT_EXCLUDES.intersection(local.parts):
                continue
            if local.parts[0] in ("scenes", "dialogue") and path.stem not in stages:
                continue
            if local.parts[0] == "maps" and path.stem not in maps:
                continue
            if source != pack and (pack / local).is_file():
                # Keep default dictionaries and name rows for partial translations.
                if path.suffix != ".json" or local.parts[0] in ("maps", "scenes") or local.name in ("campaign.json", "skirmish.json"):
                    continue
            if path.name.endswith(("_motion.json", "_sheet_alt.json")) and any(
                    path.with_suffix(ext).is_file() for ext in (".png", ".svg")):
                check_pixel_size(path, read(path), "pixel_size")
            dest = target / path.relative_to(ROOT)
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, dest)

    # Godot reads the splash and project icon before GDScript runs.
    settings = re.sub(r'^base=.*$', f'base="{fallback(pack).name}"', PROJECT, flags=re.M)
    settings = re.sub(r'^active=.*$', f'active="{pack.name}"', settings, flags=re.M)
    # Keep config/name stable: it selects the existing user:// save directory.
    rgb = bytes.fromhex(theme["colors"]["recess"].lstrip("#"))[:3]
    color = ", ".join(str(channel / 255) for channel in rgb)
    settings = re.sub(r"^boot_splash/bg_color=.*$", f"boot_splash/bg_color=Color({color}, 1)", settings, flags=re.M)
    presets = (ROOT / "export_presets.cfg").read_text()
    colors = theme["colors"]
    accent = colors.get("accent", colors["frost"]).lstrip("#")
    if not re.fullmatch(r"[a-fA-F0-9]{6,8}", accent):
        raise ValueError("Expected a hex color for accent")
    presets = re.sub(r"accent-color:#[a-fA-F0-9]+", "accent-color:#" + accent, presets)
    icon = resolve(pack, "icon.png")
    splash = resolve(pack, "art/icon/256.png")
    for key, path in (("config/icon", icon), ("boot_splash/image", splash if splash.is_file() else icon)):
        resource = "res://" + path.relative_to(ROOT).as_posix() if path.is_file() else ""
        settings = re.sub(rf"^{key}=.*$", f'{key}="{resource}"', settings, flags=re.M)
    for ext in ("ico", "icns"):
        path = resolve(pack, "art/icon/icon." + ext)
        resource = "res://" + path.relative_to(ROOT).as_posix() if path.is_file() else ""
        presets = re.sub(rf'^application/icon=".*\.{ext}"$', f'application/icon="{resource}"', presets, flags=re.M)
    (target / "project.godot").write_text(settings)
    (target / "export_presets.cfg").write_text(presets)


if __name__ == "__main__":
    selected_pack, args = selected()
    if len(args) != 1:
        raise SystemExit("Expected a temporary export directory")
    stage_export(selected_pack, Path(args[0]))
    print(selected_pack.name)
