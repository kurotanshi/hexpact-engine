extends RefCounted

# A folder under tests/ runs in its own process with the theme in its tests.json.
# Downstream packs can keep their tests in folders like this one.
const Pack = preload("res://game/theme_pack.gd")

func test_runs_in_own_process() -> bool:
	var args := OS.get_cmdline_user_args()
	return Pack.id=="demo" and "--theme=demo" in args and "--dir=res://tests/theme_suite" in args
