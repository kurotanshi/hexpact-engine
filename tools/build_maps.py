"""Build validated odd-row maps from PLAN.md sources."""
import json
import re

if __package__:
    from . import theme_pack
else:
    import theme_pack

ROOT = theme_pack.ROOT / "data"
TERRAIN = json.loads((ROOT / "balance/terrain.json").read_text(encoding="utf-8"))
CREATURES = {row["id"]: row for row in json.loads((ROOT / "balance/creatures.json").read_text(encoding="utf-8"))}
TILES = dict(zip('.:",*%~123#_CW', [*range(13), 16]))
FIELDS = "id name_zh name_en size lighting start_time day_cycle_hours masters".split()


def parse(source: str, stem: str) -> dict:
    lines = source.splitlines()
    fields = {}
    locations = {}

    def fail(line, col, message):
        raise ValueError(f"{line}:{col}: {message}")

    def invalid(key, message):
        fail(*locations[key], message)

    i = 0
    while i < len(lines) and not lines[i].startswith("---"):
        line = lines[i].partition("#")[0].rstrip()
        i += 1
        if not line:
            continue
        key, sep, value = line.partition(":")
        if not sep or key not in FIELDS + ["units"] or key in fields or not value.strip():
            fail(i, 1, "unknown, duplicate or empty header: " + key)
        fields[key] = value.strip()
        locations[key] = i, len(line) - len(fields[key]) + 1
    for key in FIELDS:
        if key not in fields:
            fail(i + 1, 1, "missing " + key)
    if fields["id"] != stem:
        invalid("id", "must match filename")
    if not re.fullmatch(r"[0-9]{1,2}x[0-9]{1,2}", fields["size"]):
        invalid("size", "expected WIDTHxHEIGHT")
    w, h = map(int, fields["size"].split("x"))
    if not (1 <= w <= 32 and 1 <= h <= 32):
        invalid("size", "dimensions must be 1..32")
    if fields["lighting"] not in ("outdoor", "indoor_bright", "indoor_dim", "indoor_dark"):
        invalid("lighting", "unknown lighting")
    if not re.fullmatch(r"(?:[01][0-9]|2[0-3]):[0-5][0-9]", fields["start_time"]):
        invalid("start_time", "expected HH:MM")
    if not re.fullmatch(r"[1-9][0-9]*", fields["day_cycle_hours"]):
        invalid("day_cycle_hours", "expected positive integer")

    def layer(marker, alphabet):
        nonlocal i
        if i >= len(lines) or lines[i] != marker:
            fail(i + 1, 1, "expected " + marker)
        i += 1
        rows = []
        for _ in range(h):
            if i >= len(lines) or len(lines[i]) != w:
                length = len(lines[i]) if i < len(lines) else 0
                fail(i + 1, min(length, w) + 1, f"{marker} expected {w} columns, got {length}")
            for x, char in enumerate(lines[i]):
                if char not in alphabet:
                    fail(i + 1, x + 1, f"invalid {marker} character {char!r}")
            rows.append(lines[i])
            i += 1
        return rows

    first = i + 2
    rows = layer("---terrain", TILES)
    heights = [list(map(int, row)) for row in layer("---height", "0123456789")]
    if i != len(lines):
        fail(i + 1, 1, "unexpected extra row")
    terrain = [[TERRAIN[TILES[c]]["id"] for c in row] for row in rows]
    crystals = [[x, y, -1] for y, row in enumerate(rows) for x, c in enumerate(row) if c == "C"]

    def walkable(x, y):
        costs = TERRAIN[TILES[rows[y][x]]]["costs"]
        return costs and costs[1] is not None

    starts = {}
    line, column = locations["masters"]
    for entry in re.finditer(r"\S+", fields["masters"]):
        token = entry.group()
        match = re.fullmatch(r"([01])@([0-9]+),([0-9]+)", token)
        if not match:
            fail(line, column + entry.start(), "expected side@x,y")
        side, x, y = map(int, match.groups())
        if side in starts or (x, y) in starts.values() or x >= w or y >= h:
            fail(line, column + entry.start(), "duplicate or out-of-bounds start " + token)
        if not walkable(x, y):
            fail(first + y, x + 1, "illegal master start")
        starts[side] = x, y
    if len(starts) != 2:
        invalid("masters", "expected both sides")

    units = []
    occupied = set(starts.values())
    counts = [1, 1]  # Masters count toward the creation limit.
    for token in fields.get("units", "").split():
        match = re.fullmatch(r"([01]):(\w+)@([0-9]+),([0-9]+)", token)
        if not match or match[2] not in CREATURES:
            invalid("units", "expected side:creature@x,y with a known creature")
        side, creature, x, y = int(match[1]), match[2], int(match[3]), int(match[4])
        if x >= w or y >= h or (x, y) in occupied:
            invalid("units", "duplicate or out-of-bounds unit " + token)
        profile = CREATURES[creature]
        move = profile["movement"]
        tile = TILES[rows[y][x]]
        # Same landing restrictions as Movement.cost(..., true).
        if (tile in (10, 11, 16)
                or (tile in (3, 7, 8, 9) and (move == 4 or profile["element"] == "fire"))
                or TERRAIN[tile]["costs"][move] is None):
            fail(first + y, x + 1, "illegal creature start")
        counts[side] += 1
        if counts[side] > 25:
            invalid("units", "creation limit exceeded")
        occupied.add((x, y))
        units.append({"side": side, "creature": creature, "x": x, "y": y})

    def neighbors(x, y):
        for ny in range(max(0, y - 1), min(h, y + 2)):
            left = x - 1 if ny == y else x - 1 + (y & 1)
            for nx in range(max(0, left), min(w, left + (3 if ny == y else 2))):
                if (nx, ny) != (x, y) and walkable(nx, ny) and abs(heights[ny][nx] - heights[y][x]) <= 1:
                    yield nx, ny

    for x, y in starts.values():
        if len(set(neighbors(x, y)).difference(starts.values())) < 3:
            fail(first + y, x + 1, "fewer than three legal summon neighbors")
    # Every finite Walk2 cost fits a fresh turn. An occupied enemy start
    # is a destination for connectivity, never a shortcut to a crystal.
    for side, start in starts.items():
        enemy = starts[1 - side]
        seen = {start}
        todo = [start]
        while todo:
            for p in neighbors(*todo.pop()):
                if p not in seen:
                    seen.add(p)
                    if p != enemy:
                        todo.append(p)
        for x, y in [enemy, *((x, y) for x, y, _ in crystals)]:
            if (x, y) not in seen:
                fail(first + y, x + 1, f"Walk2 cannot reach ({x},{y}) from side {side}")
    return {**{k: fields[k] for k in ("name_zh", "name_en", "lighting", "start_time")},
            **({"units": units} if units else {}),
            "day_cycle_hours": int(fields["day_cycle_hours"]), "width": w, "height": h,
            "terrain": terrain, "heights": heights, "crystals": crystals, "starts": [starts[0], starts[1]]}


def self_check():
    tiny = """id: tiny
name_zh: 測試
name_en: Tiny
size: 5x3
lighting: outdoor
start_time: 08:00
day_cycle_hours: 4
masters: 1@4,1 0@0,1
---terrain
..#..
..C..
..#..
---height
00000
00100
00000"""
    board = parse(tiny, "tiny")
    assert board["starts"][0] == (0, 1) and board["crystals"] == [[2, 1, -1]]
    placed = tiny.replace("---terrain", "units: 0:earth_1@1,1 1:sky_1@3,1\n---terrain")
    assert parse(placed, "tiny")["units"][1] == {"side": 1, "creature": "sky_1", "x": 3, "y": 1}
    for bad in ("1:sky_1@1,1", "0:fire_1@0,1", "0:sky_1@2,0", "2:earth_1@3,1", "0:unknown@3,1"):
        try:
            parse(placed.replace("1:sky_1@3,1", bad), "tiny")
        except ValueError:
            continue
        raise AssertionError(bad)
    isolated = tiny.replace("..#..", "..C..").replace("00000", "00900")
    try:
        parse(isolated, "tiny")
    except ValueError as exc:
        assert "10:3: Walk2" in str(exc)
    else:
        raise AssertionError("unreachable crystal")
    ids = [f"skirmish_{i:02}" for i in range(1, 5)]
    assert skirmish_list(ids) == ids and skirmish_list(ids[:-1]) == ["fold", "delta", "crown"]
    for old, new, error in [
        ("5x3", "33x3", "dimensions"), ("..C..", "..C.", "columns"),
        ("..C..", "..?..", "character"), ("00100", "00a00", "character"),
        ("1@4,1", "1@0,1", "duplicate"), ("1@4,1", "1@0,0", "neighbors"),
        ("00100", "00200", "Walk2"), ("..C..", "..W..", "Walk2"),
        ("08:00", "24:00", "HH:MM"), ("outdoor", "sun", "lighting"),
        ("hours: 4", "hours: 0", "integer"),
    ]:
        try:
            parse(tiny.replace(old, new), "tiny")
        except ValueError as exc:
            assert re.match(r"\d+:\d+: ", str(exc)) and error in str(exc), exc
        else:
            raise AssertionError(new)


def skirmish_list(valid):
    required = [f"skirmish_{i:02}" for i in range(1, 5)]
    if all(key in valid for key in required):
        return required
    return ["fold", "delta", "crown"]


if __name__ == "__main__":
    self_check()
    pack, _ = theme_pack.selected()
    CREATURES = theme_pack.balance(pack, "creatures.json")
    maps = pack / "maps"
    failed = False
    valid = set()
    for path in sorted((maps / "src").glob("*.txt")):
        try:
            board = parse(path.read_text(encoding="utf-8-sig"), path.stem)
        except ValueError as exc:
            print(f"{path}:{exc}")
            failed = True
            continue
        (maps / (path.stem + ".json")).write_text(
            json.dumps(board, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        valid.add(path.stem)
        print(f"{path.name} OK {board['width']}x{board['height']} {len(board['crystals'])} crystals")
    # Select only this run's validated set, even if old JSON files still exist.
    selected = skirmish_list(valid)
    if pack == theme_pack.DEFAULT and set(selected).issubset(valid):
        (pack / "skirmish.json").write_text(json.dumps(selected) + "\n", encoding="utf-8")
        print("Skirmish:", ", ".join(selected))
    raise SystemExit(int(failed))
