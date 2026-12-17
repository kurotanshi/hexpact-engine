"""Advisory comparison of first-playthrough rosters at the start of each battle."""
from collections import Counter

if __package__:
    from . import theme_pack
else:
    import theme_pack

MAX_TIER_GAP = 2
LEAN_SHARE = 0.5  # At least half the opponent's roster belongs to one element.

DATA = theme_pack.ROOT / "data"
ELEMENTS = ("earth", "water", "fire", "sky")  # Damage matrix order in RULES.md.


def load(path):
    return theme_pack.read(DATA / path)


CREATURES = {row["id"]: row for row in load("balance/creatures.json")}
MASTERS = {row["id"]: row["creatures"] for row in load("rules/masters.json")}
AFFINITY = load("balance/elements.json")
NEUTRAL = load("balance/tuning.json")["neutral_affinity"]


def checked(ids, field, warnings, creatures):
    if not isinstance(ids, list):
        warnings.append(f"{field} must be an array")
        return set()
    valid = set()
    for key in ids:
        if isinstance(key, str) and key in creatures:
            if key in valid:
                warnings.append(f"{field} duplicate creature {key!r}")
            if creatures[key].get("named"):
                warnings.append(f"{field} named creature {key!r} cannot be summoned")
            valid.add(key)
        else:
            warnings.append(f"{field} unknown creature {key!r}")
    return valid


def rosters(stages, creatures=CREATURES, masters=MASTERS):
    unlocked = set(masters["master_00"])
    for stage in stages:
        warnings = []
        leader = stage.get("player_master", "hero")
        player = unlocked.copy() if leader == "hero" else set(masters[leader])
        if "player_creatures" in stage:
            override = checked(stage["player_creatures"], "player_creatures", warnings, creatures)
            if leader != "hero":
                player = override
        opponent_ids = stage.get("opponent_creatures", masters[stage["opponent_id"]])
        opponent = checked(opponent_ids, "opponent_creatures", warnings, creatures)
        # Campaign.complete awards these after victory, including ally-led stages.
        rewards = checked(stage.get("unlock_creatures", []), "unlock_creatures", warnings, creatures)
        yield stage, player, opponent, warnings
        unlocked.update(rewards)


def highest(ids, creatures=CREATURES):
    cost = max((creatures[key]["summon_mp"] for key in ids), default=0)
    return (cost + 15) // 16


def counts(ids, creatures):
    return Counter(creatures[key]["element"] for key in ids)


def flags(player, opponent, creatures=CREATURES):
    gap = highest(opponent, creatures) - highest(player, creatures)
    if gap > MAX_TIER_GAP:
        yield f"tier gap +{gap}"
    ours, theirs = counts(player, creatures), counts(opponent, creatures)
    for defender, element in enumerate(ELEMENTS):
        if not theirs[element] or theirs[element] < LEAN_SHARE * len(opponent):
            continue
        # Same strong matchup as Combat.affinity(attacker, defender).
        counters = [name for i, name in enumerate(ELEMENTS)
                    if i != defender and AFFINITY[i][defender] > NEUTRAL]
        if not any(ours[name] for name in counters):
            yield f"{element} {theirs[element]}/{len(opponent)}, no {'/'.join(counters)} counter"


def names(ids, creatures):
    return " ".join(key for key in creatures if key in ids) or "-"


def summary(ids, other, creatures=CREATURES):
    by_element = counts(ids, creatures)
    split = "/".join(str(by_element[name]) for name in ELEMENTS)
    mean = sum(creatures[key]["summon_mp"] for key in ids) / len(ids) if ids else None
    mp = f"{mean:.2f}" if mean is not None else "-"
    return (f"n={len(ids)} {split} tier={highest(ids, creatures)} mean_mp={mp}"
            f" | {names(ids, creatures)} | only: {names(ids - other, creatures)}")


def main(args=None):
    pack, rest = theme_pack.selected(args)
    if rest:
        raise SystemExit("Usage: roster_check.py [--theme=<id>]")
    creatures = theme_pack.balance(pack, "creatures.json")
    masters = {key: row["creatures"] for key, row in theme_pack.balance(pack, "masters.json").items()}
    stages = theme_pack.content(pack, "campaign.json")
    print(f"Counts: {'/'.join(ELEMENTS)} | tier gap > {MAX_TIER_GAP} | lean >= {LEAN_SHARE:.0%}")
    for stage, player, opponent, warnings in rosters(stages, creatures, masters):
        warnings.extend(flags(player, opponent, creatures))
        note = "  ! " + "; ".join(warnings) if warnings else ""
        print(f"{stage['id']}  {stage.get('player_master', 'hero')} vs {stage['opponent_id']}{note}")
        print("  P", summary(player, opponent, creatures))
        print("  O", summary(opponent, player, creatures))


if __name__ == "__main__":
    main()
