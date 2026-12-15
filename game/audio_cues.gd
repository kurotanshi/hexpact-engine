extends RefCounted

const Style = preload("battle/skin.gd")
const Combat = preload("../core/combat.gd")
const HEAL := "spell_heal"
var last: Dictionary = {}

func allow(id: String, now_ms: int) -> bool:
	var gap := 120 if id.begins_with("ui_") or id.begins_with("step_") else 220
	if last.has(id) and now_ms-last[id]<gap:
		return false
	last[id] = now_ms
	return true

static func resolve(table: Dictionary, id: String, phase: String, skirmish: bool = false) -> String:
	var maps: Dictionary = table.get("skirmish" if skirmish else "stages",{})
	return maps.get(id,{}).get(phase,"battle_day" if phase=="battle" else "story_calm")

static func path(id: String, music: bool) -> String:
	return Style.Pack.asset("audio",("music/%s.ogg" if music else "sfx/%s.wav") % id)

static func step(movement: int) -> String:
	return ["step_walk","step_walk","step_water","step_water","step_fly"][movement]

static func attack(mode: int) -> String:
	return ["attack_melee","attack_arc","attack_line","attack_line"][mode]

static func spell(kind: int, element: int) -> String:
	match kind:
		1,5: return HEAL
		2,3: return "spell_status"
		4: return "spell_water"
		_: return "spell_"+Style.ELEMENTS[element] if element else "attack_line"

static func hit(attacker: int, victim: int) -> String:
	return {"neutral":"hit","strong":"hit_strong","weak":"hit_weak","resisted":"hit_resist"}[Combat.affinity(attacker,victim)]
