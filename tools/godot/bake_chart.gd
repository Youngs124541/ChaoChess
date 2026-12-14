extends SceneTree
## godot --headless --path . -s tools/godot/bake_chart.gd
## Пятна и волокна запекаются один раз поверх векторной туши.

func _initialize() -> void:
	var paper := Image.new()
	if paper.load_svg_from_string(FileAccess.get_file_as_string("res://art/room/soundings.svg")) != OK:
		quit(1)
		return
	var noise := FastNoiseLite.new()
	noise.seed = 1817
	noise.frequency = 0.024
	for y in paper.get_height():
		for x in paper.get_width():
			var edge := mini(mini(x, paper.get_width() - x), mini(y, paper.get_height() - y))
			var stain := noise.get_noise_2d(x, y)
			var fibre := noise.get_noise_2d(x * 13, y * 30)
			var wear := smoothstep(0, 50, edge + 19 * stain + 6 * fibre)
			var c := paper.get_pixel(x, y) * (0.91 + 0.17 * stain + 0.14 * fibre)
			paper.set_pixel(x, y, Color(c.r, c.g, c.b) * Color(0.7, 0.49, 0.28).lerp(Color.WHITE, wear))
	quit(paper.save_png("res://assets/room/soundings.png"))
