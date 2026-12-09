extends SceneTree
## Отладка: запускает один набор проверок. -- --suite=res://tests/test_scene_items.gd
func _initialize() -> void:
	var path := "res://tests/test_scene_items.gd"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--suite="):
			path = a.get_slice("=", 1)
	var s = load(path).new()
	if s.has_method("run_async"):
		await s.run_async(self)
	else:
		s.run()
	print("Checks passed: %d, failed: %d" % [s.passed, s.failures.size()])
	quit(1 if s.failures.size() > 0 else 0)
