"""Check cutscene scripts in the selected theme and render design/cutscenes.md.

Usage: python3 tools/scenes.py          # check, then rewrite design/cutscenes.md
       python3 tools/scenes.py --check  # check only, exit 1 on problems

Mirrors game/cutscene/scene_script.gd so the scripts can be checked without Godot.
"""
import json
import re
import sys

if __package__:
    from . import theme_pack
else:
    import theme_pack

ROOT = theme_pack.ROOT
DATA = ROOT / "data"
PACK, _ = theme_pack.selected()
OUTPUT = ROOT / "design" / ("cutscenes.md" if PACK == theme_pack.DEFAULT else f"cutscenes-{PACK.name}.md")

TERRAIN = json.loads((DATA / "balance/terrain.json").read_text(encoding="utf-8"))
TILE_INDEX = {row["id"]: i for i, row in enumerate(TERRAIN)}
TUNING = json.loads((DATA / "balance/tuning.json").read_text(encoding="utf-8"))
CREATURES = theme_pack.balance(PACK, "creatures.json")
NAMES = theme_pack.names(PACK, "creatures.json")
MASTERS = theme_pack.names(PACK, "masters.json")
STAGES = theme_pack.content(PACK, "campaign.json")
TERMS = theme_pack.content(PACK, "terms.json")
HERO = theme_pack.content(PACK, "protagonist.json")["default_name"]["male"]["zh"]
ADVISOR = TERMS["advisor"]["zh"].split("·")[0].strip()
CRYSTAL = TERMS["crystal"]["zh"]
THEME = theme_pack.content(PACK, "theme.json")
COMPANION = THEME.get("companion", {}) if isinstance(THEME.get("companion", {}), dict) else {}
ADVISOR_ACTS = COMPANION.get("presence", "float") == "actor"

STEPS = [(-2, 0), (-1, -1), (1, -1), (2, 0), (1, 1), (-1, 1)]
EMOTES = {"exclaim": "！", "question": "？", "dots": "……", "note": "♪", "sweat": "汗", "anger": "怒", "spark": "靈光"}
MOTIONS = {"attack": "出手", "cast": "施法", "hit": "踉蹌"}
COMMANDS = {
    "fade": [], "camera": [], "enter": ["who", "at"], "walk": ["who", "to"], "leave": ["who", "to"],
    "face": ["who", "to"], "act": ["who", "motion"], "emote": ["who", "icon"],
    "summon": ["who", "by", "at"], "dismiss": ["who"], "sparkle": ["at"], "shake": [],
    "wait": ["time"], "say": ["line"], "tide": ["level"], "wither": ["at"], "filter": ["to"],
    "weather": ["to"], "place": ["id", "image", "at"], "slide": ["id", "to"], "remove": ["id"], "focus": [],
}
FILTERS = {"none": "原色", "gray": "灰階", "sepia": "泛黃"}
LIGHTS = {"dusk": "黃昏", "day": "白天", "night": "夜晚"}
FOCUS_MODES = {"cast": "焦點回到全體角色", "speaker": "焦點只留在說話的人", "off": "景深關閉，整個畫面清楚"}
WEATHER = {"none": "放晴", "rain": "下起雨來", "snow": "飄起雪來", "fog": "起了霧"}
PHASES = {"pre": "戰前", "post": "戰後", "defeat": "敗北", "post_defeat": "敗北後劇情繼續"}
STORY = theme_pack.content(PACK, "story.json") if theme_pack.resolve(PACK, "story.json").is_file() else {}
OUTCOMES = ("won", "lost")


def cost(tile, profile, landing):
    """Port of core/movement.gd cost()."""
    movement = profile.get("movement", TUNING["master_movement"])
    if tile == 16:
        return -1
    if tile in (3, 7, 8, 9):
        if profile.get("element") == "fire":
            return -1
        if movement == 4:
            return -1 if landing else TUNING["flyover_cost"]
    if tile in (10, 11):
        return TUNING["flyover_cost"] if movement == 4 and not landing else -1
    costs = TERRAIN[tile]["costs"]
    entry = None if costs is None else costs[movement]
    return -1 if entry is None else entry


class Board:
    def __init__(self, stage_id, stage=None):
        data = theme_pack.read(theme_pack.resolve(PACK, f"maps/{stage_id}.json"))
        # A fallback map does not determine which masters lead the stage.
        self.stage = stage if stage is not None else next((s for s in STAGES if s["id"] == stage_id), {})
        self.width, self.height = data["width"], data["height"]
        self.terrain = [[TILE_INDEX[t] for t in row] for row in data["terrain"]]
        self.starts = [tuple(p) for p in data["starts"]]
        self.name = data.get("name_zh", stage_id)
        self.start_time = data.get("start_time", "")
        self.lighting = data.get("lighting", "")
        if self.stage.get("id", stage_id) != stage_id:
            # On a fallback map the stage's map_features set the lighting, as Campaign.board_for does.
            features = self.stage.get("map_features", {})
            lighting = features.get("lighting", "outdoor") if isinstance(features, dict) else "outdoor"
            self.lighting = lighting if isinstance(lighting, str) and lighting.startswith("indoor_") else "outdoor"
        # Placed units that dialogue conditions and cameras can name.
        self.placed = [u["id"] for u in data.get("units", []) if isinstance(u, dict) and isinstance(u.get("id"), str)]
        # Named third-party units stand for a character ("as"), which triggers can name too.
        for team in data.get("third_parties", []) if isinstance(data.get("third_parties"), list) else []:
            for member in team.get("units", []) if isinstance(team, dict) and isinstance(team.get("units"), list) else []:
                if isinstance(member, dict) and isinstance(member.get("as"), str):
                    self.placed.append(member["as"])
        # Objects standing on the map from the start (#73); the game warns about the rest.
        self.objects = {}
        for entry in data.get("objects", []) if isinstance(data.get("objects"), list) else []:
            if isinstance(entry, dict) and not object_problem(self, entry, cell(entry.get("face")) if "face" in entry else None) \
                    and entry["id"] not in self.objects and isinstance(entry.get("battle", False), bool):
                self.objects[entry["id"]] = placed_object(entry, cell(entry.get("face")))

    def contains(self, p):
        return 0 <= p[0] < self.width and 0 <= p[1] < self.height

    def tile(self, p):
        return self.terrain[p[1]][p[0]]


def neighbor(p, facing):
    vx = 2 * p[0] + (p[1] & 1) + STEPS[facing][0]
    vy = p[1] + STEPS[facing][1]
    return ((vx - (vy & 1)) // 2, vy)


def profile(actor):
    return CREATURES.get(actor, {})


def stands(board, actor, p):
    return board.contains(p) and cost(board.tile(p), profile(actor), True) >= 0


def route(board, actor, a, b):
    """Breadth-first hex route, same neighbour order as scene_script.gd route()."""
    if a == b:
        return []
    came = {a: None}
    queue = [a]
    while queue:
        p = queue.pop(0)
        for f in range(6):
            n = neighbor(p, f)
            if n in came or not board.contains(n):
                continue
            if cost(board.tile(n), profile(actor), n == b) < 0:
                continue
            came[n] = p
            if n == b:
                path = [n]
                while came[path[-1]] != a:
                    path.append(came[path[-1]])
                return path[::-1]
            queue.append(n)
    return None


OBJECT_FACING = 3
MOST_CELLS = 8


def hex_direction(a, b):
    v = (2 * b[0] + (b[1] & 1) - 2 * a[0] - (a[1] & 1), b[1] - a[1])
    best, result = -1, 0
    for i, step in enumerate(STEPS):
        score = v[0] * step[0] + 3 * v[1] * step[1]
        if score > best:
            best, result = score, i
    return result


def facing_to(a, goal):
    return OBJECT_FACING if goal is None or goal == a else hex_direction(a, goal)


def span(a, size, facing):
    cells = [a]
    while len(cells) < size:
        cells.append(neighbor(cells[-1], facing))
    return cells


def object_size(value):
    return value if type(value) is int and 1 <= value <= MOST_CELLS else 0


def object_problem(board, entry, goal):
    """Mirrors StageObject.problem in game/battle/stage_object.gd."""
    if not isinstance(entry.get("id"), str) or not entry["id"]:
        return "needs an id"
    image = entry.get("image")
    if not isinstance(image, str) or not image or not theme_pack.resolve(PACK, image).is_file():
        return "image must be a picture in the pack"
    a = cell(entry.get("at"))
    if a is None or not board.contains(a):
        return "at must be a cell on the board"
    size = object_size(entry.get("cells", 1))
    if not size:
        return f"cells must be a whole number from 1 to {MOST_CELLS}"
    if "face" in entry and (goal is None or not board.contains(goal)):
        return "face must be a cell on the board or someone on stage"
    scale = entry.get("scale", 1)
    if not isinstance(scale, (int, float)) or isinstance(scale, bool) or not 0.5 <= scale <= 3:
        return "scale must be a number from 0.5 to 3"
    if not all(board.contains(p) for p in span(a, size, facing_to(a, goal))):
        return "the object does not fit on the board"
    return ""


def placed_object(entry, goal):
    a = cell(entry["at"])
    size = object_size(entry.get("cells", 1))
    facing = facing_to(a, goal)
    return {"cells": size, "facing": facing, "middle": span(a, size, facing)[size // 2]}


def cell(value):
    if isinstance(value, list) and len(value) == 2 and all(type(v) is int for v in value):
        return (value[0], value[1])
    return None


def check_masters(when: dict, stage: dict, tag: str, placed=()) -> list[str]:
    errors = []
    player = stage.get("player_master", "hero")
    present = ("master_00" if player == "hero" else player, stage.get("opponent_id"))
    fields = {"attack": ("by", "target"), "adjacent": ("a", "b")}.get(when["type"], ("target",))
    actors = [when.get(field) for field in fields]
    if present[0] == present[1] and not all(actor in placed for actor in actors):
        return [f"{tag}: both sides use {present[0]}, master ID is ambiguous"]
    for field, actor in zip(fields, actors):
        if isinstance(actor, str) and actor in placed:
            continue
        if actor == "hero":
            if player != "hero":
                print(f"{stage['id']} {tag}: warning: {field} uses hero but player_master is {player}",
                      file=sys.stderr)
        elif not isinstance(actor, str) or actor not in MASTERS:
            errors.append(f"{tag}: unknown master {field}={actor!r}")
        elif actor not in present:
            errors.append(f"{tag}: {field}={actor} is not on stage")
    if len(actors) == 2 and (actors[0] == actors[1] or ("hero" in actors and "master_00" in actors)):
        errors.append(f"{tag}: {fields[0]} and {fields[1]} must be different masters")
    if when["type"] == "attack" and not isinstance(when.get("melee", False), bool):
        errors.append(f"{tag}: melee must be a boolean")
    return errors


def check_battle(entries, board):
    if not isinstance(entries, list):
        return ["battle must be an array"]
    errors = []
    seen = set()
    for i, entry in enumerate(entries):
        tag = f"battle[{i}]"
        if not isinstance(entry, dict):
            errors.append(f"{tag}: expected an object")
            continue
        key = entry.get("id")
        if not isinstance(key, str) or not key.strip() or key in seen:
            errors.append(f"{tag}: missing or duplicate id {key!r}")
        else:
            seen.add(key)
        when = entry.get("when")
        kind = when.get("type") if isinstance(when, dict) else None
        if kind == "master_hp":
            if ("side" in when) == ("target" in when):
                errors.append(f"{tag}: master_hp requires exactly one of side or target")
            elif "target" in when:
                errors.extend(check_masters(when, board.stage, tag, board.placed))
            elif type(when["side"]) is not int or when["side"] not in (0, 1):
                errors.append(f"{tag}: side must be 0 or 1")
            hp = when.get("at_most")
            if type(hp) is not int or not 1 <= hp < TUNING["start_hp"]:
                errors.append(f"{tag}: at_most must be in 1..{TUNING['start_hp'] - 1}")
        elif kind == "pylon":
            if type(when.get("by")) is not int or when["by"] not in (0, 1):
                errors.append(f"{tag}: by must be 0 or 1")
            p = cell(when.get("pos"))
            if p is None or not board.contains(p) or board.tile(p) not in (12, 13, 14, 15):
                errors.append(f"{tag}: pos {when.get('pos')} is not a pylon")
        elif kind in ("attack", "adjacent", "death"):
            if kind == "death" and "side" in when:
                errors.append(f"{tag}: death requires target and does not accept side")
            errors.extend(check_masters(when, board.stage, tag, board.placed))
        else:
            errors.append(f"{tag}: unknown when.type {kind!r}")
        if "camera" in entry:
            camera = entry["camera"]
            if not isinstance(camera, str) or (camera not in board.placed and check_masters(
                    {"type": "death", "target": camera}, board.stage, tag, board.placed)):
                errors.append(f"{tag}: camera must name a master, hero or placed unit")
        lines = entry.get("lines")
        if not isinstance(lines, list) or not lines:
            errors.append(f"{tag}: expected nonempty lines array")
            continue
        for j, line in enumerate(lines):
            label = f"{tag}.lines[{j}]"
            if not isinstance(line, dict):
                errors.append(f"{label}: expected an object")
                continue
            actor = line.get("speaker")
            if not isinstance(actor, str) or (actor not in MASTERS and actor not in ("hero", "advisor", "narrator")):
                errors.append(f"{label}: unknown speaker {actor!r}")
            if "portrait" in line and not portrait_variant(line["portrait"]):
                errors.append(f"{label}: portrait must be a lowercase name such as worried")
            text = line.get("text")
            for lang in ("zh", "en"):
                if not isinstance(text, dict) or not isinstance(text.get(lang), str) or not text[lang].strip():
                    errors.append(f"{label}: missing text.{lang}")
    return errors


# Story state (#61). Mirrors Campaign.condition_error and Campaign.sets_error.
def story_flags():
    flags = STORY.get("flags", {}) if isinstance(STORY, dict) else None
    return flags if isinstance(flags, dict) else None


def same_type(value, default):
    return type(value) is type(default)


def condition_errors(condition, tag, flags, stage_ids):
    if not isinstance(condition, dict) or len(condition) not in (1, 2):
        return [f"{tag}: must be one condition object"]
    if "flag" in condition and len(condition) == 2:
        name = condition["flag"]
        if not isinstance(name, str) or name not in flags:
            return [f"{tag}: undeclared flag {name!r}"]
        if "is" not in condition or not same_type(condition["is"], flags[name]):
            return [f"{tag}: flag {name} needs is of the same type as its default"]
        return []
    if "outcome" in condition and len(condition) == 2:
        if condition["outcome"] not in stage_ids:
            return [f"{tag}: unknown stage {condition['outcome']!r}"]
        if condition.get("is") not in OUTCOMES:
            return [f"{tag}: outcome is must be won or lost"]
        return []
    if len(condition) == 1 and ("all" in condition or "any" in condition):
        parts = next(iter(condition.values()))
        if not isinstance(parts, list) or not parts:
            return [f"{tag}: all and any need a nonempty array"]
        return [error for part in parts for error in condition_errors(part, tag, flags, stage_ids)]
    if len(condition) == 1 and "not" in condition:
        return condition_errors(condition["not"], tag, flags, stage_ids)
    return [f"{tag}: must use flag, outcome, all, any or not"]


def sets_errors(effects, tag, flags):
    if not isinstance(effects, list):
        return [f"{tag}: sets must be an array"]
    errors = []
    for effect in effects:
        if (not isinstance(effect, dict) or len(effect) != 2 or effect.get("flag") not in flags
                or "to" not in effect):
            errors.append(f"{tag}: sets needs declared flags as {{\"flag\", \"to\"}}")
        elif not same_type(effect["to"], flags[effect["flag"]]):
            errors.append(f"{tag}: flag {effect['flag']} needs a value of the same type as its default")
    return errors


def collectible_ids():
    """Every collectible ID (its creature): stages, their on_defeat and collectibles.json (#86)."""
    ids = set()
    lists = []
    if theme_pack.resolve(PACK, "collectibles.json").is_file():
        lists.append(theme_pack.content(PACK, "collectibles.json"))
    for stage in STAGES:
        lists.append(stage.get("collectibles", []))
        rules = stage.get("on_defeat", {})
        lists.append(rules.get("collectibles", []) if isinstance(rules, dict) else [])
    for items in lists:
        for item in items if isinstance(items, list) else []:
            if isinstance(item, dict) and isinstance(item.get("creature"), str):
                ids.add(item["creature"])
    return ids


def unlocks_errors(value, tag):
    """Mirrors Campaign.unlocks_error (#86)."""
    if not isinstance(value, dict):
        return [f"{tag}.unlocks: must be an object"]
    extra = set(value) - {"creatures", "collectibles", "notice"}
    if extra:
        return [f"{tag}.unlocks: unknown key {sorted(extra)[0]!r}"]
    if "notice" in value and not isinstance(value["notice"], bool):
        return [f"{tag}.unlocks.notice: must be true or false"]
    errors = []
    count = 0
    for key, known in (("creatures", set(CREATURES)), ("collectibles", collectible_ids())):
        ids = value.get(key, [])
        if not isinstance(ids, list):
            errors.append(f"{tag}.unlocks.{key}: must be an array")
            continue
        for item in ids:
            if not isinstance(item, str) or ids.count(item) > 1 or item not in known:
                errors.append(f"{tag}.unlocks.{key}: unknown or repeated ID {item!r}")
            elif key == "creatures" and CREATURES[item].get("named"):
                errors.append(f"{tag}.unlocks.creatures: named creature {item!r} can't be summoned")
        count += len(ids)
    if not errors and count == 0:
        errors.append(f"{tag}.unlocks: must name a creature or a collectible")
    return errors


def choices_errors(choices, tag, flags, stage_ids):
    """Mirrors Campaign.choices_error (#81)."""
    if not isinstance(choices, list) or not choices:
        return [f"{tag}: choices must be a nonempty array"]
    errors = []
    for k, choice in enumerate(choices):
        label = f"{tag}.choices[{k}]"
        text = choice.get("text") if isinstance(choice, dict) else None
        if not isinstance(text, dict) or not all(isinstance(text.get(lang), str) and text[lang].strip() for lang in ("zh", "en")):
            errors.append(f"{label}: needs text in zh and en")
            continue
        errors.extend(gate_errors(choice, label, flags, stage_ids))
        if "sets" in choice:
            errors.extend(sets_errors(choice["sets"], label, flags))
        if "unlocks" in choice:
            errors.extend(unlocks_errors(choice["unlocks"], label))
    if not errors and all("requires" in choice for choice in choices):
        errors.append(f"{tag}: choices need one option without requires")
    return errors


def gate_errors(entry, tag, flags, stage_ids):
    if isinstance(entry, dict) and "requires" in entry:
        return condition_errors(entry["requires"], f"{tag}.requires", flags, stage_ids)
    return []


OBJECTIVE_KEYS = {
    "survive_until": {"type", "minutes", "text"},
    "reach": {"type", "tiles", "side", "unit", "master", "text"},
    "unit_dead": {"type", "unit", "text"},
}


def translated(text):
    return isinstance(text, dict) and all(isinstance(text.get(lang), str) and text[lang].strip() for lang in ("zh", "en"))


def objective_units(data):
    """IDs objectives can name: placed units and third-party members (#55)."""
    ids = {u["id"] for u in data.get("units", []) if isinstance(u, dict) and isinstance(u.get("id"), str)}
    for team in data.get("third_parties", []) if isinstance(data.get("third_parties"), list) else []:
        for member in team.get("units", []) if isinstance(team, dict) and isinstance(team.get("units"), list) else []:
            if isinstance(member, dict) and isinstance(member.get("id"), str):
                ids.add(member["id"])
    return ids


def ids_errors(data, tag):
    """Mirrors Board.ids_error: placement and third-party ids valid and unique together."""
    entries = list(data.get("units", [])) if isinstance(data.get("units"), list) else []
    for team in data.get("third_parties", []) if isinstance(data.get("third_parties"), list) else []:
        if isinstance(team, dict) and isinstance(team.get("units"), list):
            entries.extend(team["units"])
    taken = set()
    for entry in entries:
        if isinstance(entry, dict) and "id" in entry:
            uid = entry["id"]
            if not isinstance(uid, str) or not uid.strip() or uid in taken or uid in ("hero", "advisor", "narrator") or uid in MASTERS:
                return [f"{tag}: has an invalid or duplicate unit id {uid}"]
            taken.add(uid)
    return []


def objectives_errors(value, tag, data):
    """Mirrors Objectives.error. data is the stage map, or None when it falls back."""
    if not isinstance(value, dict):
        return [f"{tag}.objectives: expected an object"]
    errors = []
    count = 0
    units = objective_units(data) if data else None
    for key, conditions in value.items():
        if key not in ("win", "lose") or not isinstance(conditions, list):
            errors.append(f"{tag}.objectives.{key}: expected win or lose with an array")
            continue
        for i, cond in enumerate(conditions):
            count += 1
            label = f"{tag}.objectives.{key}[{i}]"
            kind = cond.get("type") if isinstance(cond, dict) else None
            if kind not in OBJECTIVE_KEYS:
                errors.append(f"{label}: type must be one of {', '.join(OBJECTIVE_KEYS)}")
                continue
            extra = set(cond) - OBJECTIVE_KEYS[kind]
            if extra:
                errors.append(f"{label}: unknown keys {sorted(extra)}")
            if "text" in cond and not translated(cond["text"]):
                errors.append(f"{label}.text: requires zh and en text")
            if kind == "survive_until" and (not isinstance(cond.get("minutes"), int) or isinstance(cond.get("minutes"), bool) or cond["minutes"] < 1):
                errors.append(f"{label}: minutes must be a positive integer")
            if kind == "reach":
                tiles = cond.get("tiles")
                if not isinstance(tiles, list) or not tiles or not all(isinstance(t, list) and len(t) == 2 and all(isinstance(n, int) for n in t) for t in tiles):
                    errors.append(f"{label}: tiles must list [x, y] pairs")
                elif data and not all(0 <= t[0] < data.get("width", 0) and 0 <= t[1] < data.get("height", 0) for t in tiles):
                    errors.append(f"{label}: has a tile outside the map")
                elif len({tuple(t) for t in tiles}) != len(tiles):
                    errors.append(f"{label}: lists a tile twice")
                if ("side" in cond) == ("unit" in cond):
                    errors.append(f"{label}: needs either side or unit")
                elif "side" in cond and cond["side"] not in (0, 1):
                    errors.append(f"{label}: side must be 0 or 1")
                if "master" in cond and (not isinstance(cond["master"], bool) or "side" not in cond):
                    errors.append(f"{label}: master must be a boolean beside side")
            if kind == "unit_dead" or (kind == "reach" and "unit" in cond):
                if not isinstance(cond.get("unit"), str) or (units is not None and cond["unit"] not in units):
                    errors.append(f"{label}: names an unknown unit {cond.get('unit')}")
    if not count:
        errors.append(f"{tag}.objectives: needs at least one condition")
    return errors


def story_errors(flags, stage_ids):
    """Requires and sets in campaign.json, dialogue files and stage maps."""
    errors = []
    for index, stage in enumerate(STAGES):
        tag = f"campaign.json {stage['id']}"
        errors.extend(gate_errors(stage, tag, flags, stage_ids))
        on_win = stage.get("on_win", {})
        if not isinstance(on_win, dict):
            errors.append(f"{tag}.on_win: expected an object")
        elif "sets" in on_win:
            errors.extend(sets_errors(on_win["sets"], f"{tag}.on_win", flags))
        on_defeat = stage.get("on_defeat", {})
        if not isinstance(on_defeat, dict):
            errors.append(f"{tag}.on_defeat: expected an object")
        elif "sets" in on_defeat:
            errors.extend(sets_errors(on_defeat["sets"], f"{tag}.on_defeat", flags))
        for ending in stage.get("endings", []) if isinstance(stage.get("endings", []), list) else []:
            errors.extend(gate_errors(ending, f"{tag}.endings {ending.get('id') if isinstance(ending, dict) else ending}", flags, stage_ids))
        file = f"dialogue/{stage['id']}.json"
        talk = theme_pack.content(PACK, file) if theme_pack.resolve(PACK, file).is_file() else {}
        if isinstance(talk, dict):
            for phase in PHASES:
                for j, line in enumerate(talk.get(phase, []) if isinstance(talk.get(phase, []), list) else []):
                    errors.extend(gate_errors(line, f"{file} {phase}[{j}]", flags, stage_ids))
                    if isinstance(line, dict) and "choices" in line:
                        errors.extend(choices_errors(line["choices"], f"{file} {phase}[{j}]", flags, stage_ids))
                    if isinstance(line, dict) and "unlocks" in line:
                        errors.extend(unlocks_errors(line["unlocks"], f"{file} {phase}[{j}]"))
            battle = talk.get("battle", [])
            for i, entry in enumerate(battle if isinstance(battle, list) else []):
                label = f"{file} battle[{i}]"
                errors.extend(gate_errors(entry, label, flags, stage_ids))
                if isinstance(entry, dict) and "sets" in entry:
                    errors.extend(sets_errors(entry["sets"], label, flags))
                if isinstance(entry, dict) and "unlocks" in entry:
                    errors.extend(unlocks_errors(entry["unlocks"], label))
                lines = entry.get("lines", []) if isinstance(entry, dict) else []
                for j, line in enumerate(lines if isinstance(lines, list) else []):
                    errors.extend(gate_errors(line, f"{label}.lines[{j}]", flags, stage_ids))
                    if isinstance(line, dict) and "choices" in line:
                        errors.append(f"{label}.lines[{j}]: choices are only for pre, post, defeat and post_defeat dialogue")
                    if isinstance(line, dict) and "unlocks" in line:
                        errors.append(f"{label}.lines[{j}]: unlocks go on the entry, not its lines")
        board = theme_pack.resolve(PACK, f"maps/{stage['id']}.json")
        # Without its own map a stage plays the skirmish map Campaign.board_for picks.
        map_file = board
        if not board.is_file():
            skirmish = theme_pack.content(PACK, "skirmish.json")
            map_file = theme_pack.resolve(PACK, f"maps/{skirmish[index % len(skirmish)]}.json") if skirmish else board
        data = json.loads(map_file.read_text(encoding="utf-8")) if map_file.is_file() else None
        map_tag = f"maps/{map_file.stem}.json"
        if data:
            errors.extend(ids_errors(data, map_tag))
        if "objectives" in stage:
            errors.extend(objectives_errors(stage["objectives"], tag, data))
        elif data and "objectives" in data:
            errors.extend(objectives_errors(data["objectives"], map_tag, data))
        if board.is_file():
            teams = json.loads(board.read_text(encoding="utf-8")).get("third_parties", [])
            for i, team in enumerate(teams if isinstance(teams, list) else []):
                errors.extend(gate_errors(team, f"maps/{stage['id']}.json third_parties[{i}]", flags, stage_ids))
    return errors


def portrait_variant(value):
    # Mirrors Campaign.portrait_variant: the picture is <speaker>_<variant>.png.
    return isinstance(value, str) and re.fullmatch(r"[a-z0-9_]{1,32}", value) is not None


def floats(here, actor):
    # A floating advisor rides beside the hero while the hero is on stage.
    return actor == "advisor" and "hero" in here and not ADVISOR_ACTS


def cast_member(actor):
    # An acting advisor (companion.presence "actor") enters and walks like anyone else.
    return actor == "hero" or actor in MASTERS or (actor == "advisor" and ADVISOR_ACTS)


def check(scene, lines, board):
    errors = []
    here = {}
    for actor, entry in scene.get("cast", {}).items():
        p = cell(entry.get("at"))
        if actor == "advisor" and not ADVISOR_ACTS:
            errors.append("cast advisor: the advisor floats unless companion.presence is \"actor\"")
        elif p is None or not stands(board, actor, p):
            errors.append(f"cast {actor}: bad position {entry.get('at')}")
        else:
            here[actor] = p

    if "light" in scene:
        if not isinstance(scene["light"], str) or scene["light"] not in LIGHTS:
            errors.append("light is dusk, day or night")
        elif getattr(board, "lighting", "") not in ("indoor_dim", "indoor_bright", "indoor_dark"):
            errors.append("light is only for indoor maps; outdoors the clock sets the light")

    things = {name: dict(entry) for name, entry in board.objects.items()}

    def place(tag, value):
        if isinstance(value, str):
            if value not in here and value not in things:
                errors.append(f"{tag}: {value} is not on stage")
            return
        if cell(value) is None or not board.contains(cell(value)):
            errors.append(f"{tag}: bad cell {value}")

    expected = 0
    for i, beat in enumerate(scene.get("beats", [])):
        kind = beat.get("do", "")
        tag = f"#{i} {kind}"
        if kind not in COMMANDS:
            errors.append(f"{tag}: unknown command")
            continue
        missing = [k for k in COMMANDS[kind] if k not in beat]
        if missing:
            errors.append(f"{tag}: missing {', '.join(missing)}")
            continue
        who = beat.get("who")
        if kind in ("walk", "leave", "face", "act", "emote", "dismiss") and who not in here \
                and not (kind == "emote" and floats(here, who)):
            errors.append(f"{tag}: {who} is not on stage")
            continue
        if kind == "say":
            if beat.get("nowait"):
                errors.append(f"{tag}: a line always waits")
            if beat["line"] != expected:
                errors.append(f"{tag}: line {beat['line']}, expected {expected}")
            if not 0 <= beat["line"] < len(lines):
                errors.append(f"{tag}: no line {beat['line']}")
                continue
            expected = beat["line"] + 1
            if "emote" in beat:
                if beat["emote"] not in EMOTES:
                    errors.append(f"{tag}: unknown emote")
                speaker_id = lines[beat["line"]]["speaker"]
                if speaker_id not in here and not floats(here, speaker_id):
                    errors.append(f"{tag}: emote needs the speaker on stage")
        elif kind == "enter":
            p = cell(beat["at"])
            if who in here:
                errors.append(f"{tag}: {who} is already on stage")
            elif not cast_member(who):
                errors.append(f"{tag}: {who} is not a character")
            elif p is None or not stands(board, who, p):
                errors.append(f"{tag}: {who} cannot stand on {beat['at']}")
            else:
                here[who] = p
            if "face" in beat:
                place(tag, beat["face"])
        elif kind == "summon":
            p = cell(beat["at"])
            if who in here or who not in CREATURES:
                errors.append(f"{tag}: {who} must be a creature not on stage")
            elif beat["by"] not in here:
                errors.append(f"{tag}: summoner {beat['by']} is not on stage")
            elif p is None or not stands(board, who, p):
                errors.append(f"{tag}: {who} cannot stand on {beat['at']}")
            else:
                here[who] = p
        elif kind in ("walk", "leave"):
            goal = cell(beat["to"])
            if goal is None or not stands(board, who, goal):
                errors.append(f"{tag}: {who} cannot stand on {beat['to']}")
            elif route(board, who, here[who], goal) is None:
                errors.append(f"{tag}: no route for {who} to {beat['to']}")
            elif kind == "leave":
                here.pop(who)
            else:
                here[who] = goal
        elif kind == "dismiss":
            here.pop(who)
        elif kind == "face":
            place(tag, beat["to"])
        elif kind == "act":
            if beat["motion"] not in MOTIONS:
                errors.append(f"{tag}: unknown motion")
            if "to" in beat:
                place(tag, beat["to"])
        elif kind == "emote":
            if beat["icon"] not in EMOTES:
                errors.append(f"{tag}: unknown emote")
        elif kind in ("camera", "sparkle"):
            target = beat.get("to" if kind == "camera" else "at", "overview")
            if target != "overview":
                place(tag, target)
        elif kind == "tide":
            if beat["level"] not in (-1, 0, 1):
                errors.append(f"{tag}: tide level is -1, 0 or 1")
        elif kind == "wither":
            p = cell(beat["at"])
            if p is None or not board.contains(p) or board.tile(p) not in (12, 13, 14, 15):
                errors.append(f"{tag}: {beat['at']} is not a crystal")
        elif kind == "fade":
            if beat.get("to", "black") not in ("black", "clear"):
                errors.append(f"{tag}: fade goes to black or clear")
        elif kind == "filter":
            if not isinstance(beat["to"], str) or beat["to"] not in FILTERS:
                errors.append(f"{tag}: filter goes to none, gray or sepia")
            if not amount(beat.get("time", 0.6), float("inf")):
                errors.append(f"{tag}: time must be a number from 0")
            for key in ("strength", "vignette"):
                if not amount(beat.get(key, 0.0), 1.0):
                    errors.append(f"{tag}: {key} must be from 0 to 1")
            if not isinstance(beat.get("dialogue", False), bool):
                errors.append(f"{tag}: dialogue must be true or false")
        elif kind == "place":
            name = beat["id"]
            goal = cell(beat.get("face"))
            if isinstance(beat.get("face"), str):
                goal = things[beat["face"]]["middle"] if beat["face"] in things else here.get(beat["face"])
            if isinstance(name, str) and (name in things or name in here or cast_member(name) or name in CREATURES
                                          or name in ("hero", "advisor", "narrator")):
                errors.append(f"{tag}: {name} is already a name on stage")
                continue
            problem = object_problem(board, beat, goal)
            if problem:
                errors.append(f"{tag}: {problem}")
                continue
            things[name] = placed_object(beat, goal)
        elif kind == "slide":
            name = beat["id"]
            if name not in things:
                errors.append(f"{tag}: {name} is not placed")
                continue
            goal = cell(beat["to"])
            thing = things[name]
            if goal is None or not all(board.contains(p) for p in span(goal, thing["cells"], thing["facing"])):
                errors.append(f"{tag}: {name} does not fit there")
            else:
                thing["middle"] = span(goal, thing["cells"], thing["facing"])[thing["cells"] // 2]
            if not amount(beat.get("time", 1.0), float("inf")):
                errors.append(f"{tag}: time must be a number from 0")
        elif kind == "remove":
            if things.pop(beat["id"], None) is None:
                errors.append(f"{tag}: {beat['id']} is not placed")
        elif kind == "focus":
            if "mode" not in beat and "on" not in beat:
                errors.append(f"{tag}: focus needs mode or on")
            if "mode" in beat and (not isinstance(beat["mode"], str) or beat["mode"] not in FOCUS_MODES):
                errors.append(f"{tag}: mode is cast, speaker or off")
            if "on" in beat:
                if not isinstance(beat["on"], list) or not beat["on"]:
                    errors.append(f"{tag}: on lists the names to keep sharp")
                else:
                    for name in beat["on"]:
                        if not isinstance(name, str) or not (name in here or name in things or floats(here, name)):
                            errors.append(f"{tag}: {name} is not on stage")
                if beat.get("mode") == "off":
                    errors.append(f"{tag}: on needs depth of field, not mode off")
            if not amount(beat.get("time", 0.6), float("inf")):
                errors.append(f"{tag}: time must be a number from 0")
        elif kind == "weather":
            if not isinstance(beat["to"], str) or beat["to"] not in WEATHER:
                errors.append(f"{tag}: weather goes to none, rain, snow or fog")
            if not amount(beat.get("time", 1.0), float("inf")):
                errors.append(f"{tag}: time must be a number from 0")
            if not amount(beat.get("strength", 1.0), 1.0):
                errors.append(f"{tag}: strength must be from 0 to 1")
    if expected != len(lines):
        errors.append(f"uses {expected} of {len(lines)} lines")
    occupied = {}
    for actor, p in here.items():
        if p in occupied:
            errors.append(f"end: {actor} and {occupied[p]} share {p}")
        occupied[p] = actor
    return errors


def display(actor):
    if actor == "hero":
        return HERO
    if actor == "advisor":
        return ADVISOR
    if actor in MASTERS:
        return MASTERS[actor]["zh"]
    if actor in NAMES:
        return NAMES[actor]["zh"]
    return actor


def speaker(actor):
    if actor == "advisor":
        return ADVISOR
    if actor == "narrator":
        return TERMS["narrator"]["zh"]
    return display(actor)


def target(value, board):
    if isinstance(value, str):
        return display(value)
    p = tuple(value)
    if board.contains(p) and board.tile(p) == 12:
        return CRYSTAL
    return f"格位 ({p[0]},{p[1]})"


def amount(value, most):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and 0 <= value <= most


def direction(beat, board):
    kind = beat["do"]
    who = display(beat.get("who", ""))
    if beat.get("note"):
        return beat["note"]
    if kind == "enter":
        return f"{who}登場。"
    if kind == "walk":
        return f"{who}{'跑' if beat.get('run') else '走'}到{target(beat['to'], board)}。"
    if kind == "leave":
        return f"{who}{'跑' if beat.get('run') else '走'}出畫面。"
    if kind == "face":
        return f"{who}轉向{target(beat['to'], board)}。"
    if kind == "act":
        return f"{who}{MOTIONS.get(beat['motion'], beat['motion'])}。"
    if kind == "emote":
        return f"{who}頭上冒出「{EMOTES.get(beat['icon'], beat['icon'])}」。"
    if kind == "summon":
        return f"{display(beat['by'])}召出{who}。"
    if kind == "dismiss":
        return f"{who}化為光點散去。"
    if kind == "camera":
        to = beat.get("to", "overview")
        return "鏡頭拉遠，看見整片戰場。" if to == "overview" else (f"鏡頭移向{target(to, board)}。" if isinstance(to, str) or target(to, board) == CRYSTAL else "鏡頭跟過去。")
    if kind == "sparkle":
        return f"{target(beat['at'], board)}迸出金色光點。"
    if kind == "shake":
        return "地面一震。"
    if kind == "tide":
        return {1: "潮水漲起一階。", -1: "潮水退下一階。", 0: "水位回到原處。"}[beat["level"]]
    if kind == "wither":
        return f"{target(beat['at'], board)}的{CRYSTAL}褪成灰白。"
    if kind == "fade":
        return "畫面轉暗。" if beat.get("to", "black") == "black" else "畫面亮起。"
    if kind == "filter":
        if beat["to"] == "none":
            return "畫面恢復原色。"
        whole = "連同對話框" if beat.get("dialogue") else ""
        return f"畫面{whole}轉為{FILTERS[beat['to']]}{'，四周變暗' if beat.get('vignette') else ''}。"
    if kind == "place":
        return f"「{beat['id']}」出現在{target(beat['at'], board)}。"
    if kind == "slide":
        return f"「{beat['id']}」移向{target(beat['to'], board)}。"
    if kind == "remove":
        return f"「{beat['id']}」被移走。"
    if kind == "weather":
        return f"{'天氣' if beat['to'] == 'none' else ''}{WEATHER[beat['to']]}。"
    if kind == "focus":
        if "on" in beat:
            return f"焦點對準{'、'.join(display(name) for name in beat['on'])}。"
        return f"{FOCUS_MODES[beat['mode']]}。"
    return ""


def render(scripts):
    presence = "有自己的站位，可以進場、走動和離場。" if ADVISOR_ACTS else "沒有自己的站位，主角在場時跟在主角肩旁。"
    out = [
        "# 關卡間過場演出劇本",
        "",
        f"由 `tools/scenes.py` 依 `themes/{PACK.name}/scenes/*.json` 與 `themes/{PACK.name}/dialogue/*.json` 產生，請勿手改。",
        f"台詞一字不改沿用對話檔，〔 〕內是演出指示。主角名以預設的「{HERO}」代入。",
        "",
        f"腳本格式：每關一個 `themes/{PACK.name}/scenes/stage_XX.json`，內含 `pre`（戰前）與 `post`（戰後）。"
        "每段有 `clock`（光線時刻）、`cast`（開場站位與朝向）與依序執行的 `beats`。"
        "指令有 fade、camera、enter、walk、leave、face、act（attack／cast／hit）、emote、summon、dismiss、"
        "sparkle、shake、wait、say、tide、wither、filter（none／gray／sepia）、weather（none／rain／snow／fog）、place／slide／remove（場上物件）、focus（景深：mode cast／speaker／off，或用 on 指定保持清楚的角色與物件）；`say` 以 `line` 序號引用對話檔，每句恰好用一次且照順序；"
        f"加上 `nowait` 的指令和下一步同時進行。畫面轉暗時台詞照樣顯示在黑幕上，可用來交代換場。{ADVISOR}{presence}座標是地圖格位 [x, y]。",
        "",
    ]
    for index, (stage_id, script, board) in enumerate(scripts, 1):
        stage = next(s for s in STAGES if s["id"] == stage_id)
        dialogue = theme_pack.content(PACK, f"dialogue/{stage_id}.json")
        out.append(f"## {index:02d}　{stage['name']['zh']}")
        out.append("")
        for phase, title in PHASES.items():
            scene = script.get(phase)
            if not scene:
                continue
            clock = scene.get("clock", board.start_time)
            out.append(f"### {title}")
            out.append("")
            cast = "、".join(display(a) for a in scene.get("cast", {})) or "無"
            shown = f"（室內光線：{LIGHTS[scene['light']]}）" if scene.get("light") in LIGHTS else ""
            out.append(f"場景：{board.name}　時刻 {clock}{shown}　開場在場：{cast}")
            out.append("")
            if scene.get("note"):
                out.append(scene["note"])
                out.append("")
            together = []
            for beat in scene["beats"]:
                if beat["do"] == "say":
                    if together:
                        out.append(f"〔{''.join(together)}〕")
                        out.append("")
                        together = []
                    entry = dialogue[phase][beat["line"]]
                    text = entry["text"]["zh"].replace("{hero}", HERO)
                    mark = f"（{EMOTES[beat['emote']]}）" if "emote" in beat else ""
                    if entry["speaker"] == "narrator":
                        out.append(f"> {text}")
                    else:
                        out.append(f"**{speaker(entry['speaker'])}**{mark}：「{text}」")
                    out.append("")
                else:
                    words = direction(beat, board)
                    if words:
                        together.append(words)
            if together:
                out.append(f"〔{''.join(together)}〕")
                out.append("")
    return "\n".join(out).rstrip() + "\n"


def main():
    problems = []
    scripts = []
    ids = {stage["id"] for stage in STAGES}
    flags = story_flags()
    if flags is None or not all(isinstance(key, str) and key.strip() and type(value) in (bool, int, str)
                                for key, value in flags.items()):
        problems.append("story.json: flags must map names to true/false, integer or string defaults")
    else:
        problems.extend(story_errors(flags, ids))
    for local in (PACK / "scenes").glob("*.json"):
        if local.stem not in ids:
            problems.append(f"{local.name}: unknown stage")
    for index, stage in enumerate(STAGES):
        stage_id = stage["id"]
        file = f"dialogue/{stage_id}.json"
        dialogue = theme_pack.content(PACK, file) if theme_pack.resolve(PACK, file).is_file() else {}
        if not isinstance(dialogue, dict):
            problems.append(f"{file}: expected an object")
            continue
        path = theme_pack.resolve(PACK, f"scenes/{stage_id}.json")
        if "battle" not in dialogue and not path.is_file():
            continue
        map_id = stage_id
        if not theme_pack.resolve(PACK, f"maps/{map_id}.json").is_file():
            maps = theme_pack.content(PACK, "skirmish.json")
            map_id = maps[index % len(maps)] if maps else None
            if not map_id or not theme_pack.resolve(PACK, f"maps/{map_id}.json").is_file():
                problems.append(f"{stage_id}: missing map and skirmish fallback")
                continue
        board = Board(map_id, stage)
        for error in check_battle(dialogue.get("battle", []), board):
            problems.append(f"{file} {error}")
        for phase in PHASES:
            for j, line in enumerate(dialogue.get(phase, [])):
                if isinstance(line, dict) and "portrait" in line and not portrait_variant(line["portrait"]):
                    problems.append(f"{file} {phase}[{j}]: portrait must be a lowercase name such as worried")
        if not path.is_file():
            continue
        script = json.loads(path.read_text(encoding="utf-8"))
        if script.get("id") != stage_id:
            problems.append(f"{path.name}: id must match filename")
            continue
        for phase in PHASES:
            if phase in script:
                for error in check(script[phase], dialogue.get(phase, []), board):
                    problems.append(f"{stage_id} {phase} {error}")
        scripts.append((stage_id, script, board))
    for problem in problems:
        print(problem)
    if problems:
        sys.exit(1)
    if "--check" not in sys.argv:
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(render(scripts), encoding="utf-8")
        print(f"{len(scripts)} scripts OK, wrote {OUTPUT.relative_to(ROOT)}")
    else:
        print(f"{len(scripts)} scripts OK")


if __name__ == "__main__":
    main()
