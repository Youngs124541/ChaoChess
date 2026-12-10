extends SceneTree
## Запуск: godot --headless --path . -s res://tests/run_tests.gd
## Код возврата 0 — все проверки прошли.

func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var suites := [load("res://tests/test_rules.gd").new(), load("res://tests/test_chaos.gd").new(), load("res://tests/test_items.gd").new(), load("res://tests/test_match.gd").new(), load("res://tests/test_bot.gd").new(), load("res://tests/test_effects.gd").new()]
	var scene_suite: String = "res://tests/test_scene.gd"
	if FileAccess.file_exists(scene_suite) and not OS.get_cmdline_user_args().has("--rules-only"):
		suites.append(load(scene_suite).new())
		suites.append(load("res://tests/test_scene_chaos.gd").new())
		suites.append(load("res://tests/test_scene_items.gd").new())
		suites.append(load("res://tests/test_scene_match.gd").new())
		suites.append(load("res://tests/test_scene_bot.gd").new())
		suites.append(load("res://tests/test_scene_effects.gd").new())
		suites.append(load("res://tests/test_scene_item_models.gd").new())
		suites.append(load("res://tests/test_scene_board.gd").new())
	var failed := 0
	var passed := 0
	for s in suites:
		if s.has_method("run_async"):
			await s.run_async(self)
		else:
			s.run()
		failed += s.failures.size()
		passed += s.passed
	print("Checks passed: %d, failed: %d (%d ms)" % [passed, failed, Time.get_ticks_msec() - t0])
	quit(1 if failed > 0 else 0)
