extends SceneTree
## Review still of physical props on the archive cloth, beside the chessboard.
func _initialize() -> void:
	shoot.call_deferred()

func shoot() -> void:
	var game := preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	for layer in game.find_children("*", "CanvasLayer", true, false):
		layer.visible = false
	for tray in game.get_node("Archive").trays:
		tray.visible = false
	var focus := Vector3(-6.5, 0, -1.7)
	var kinds := [ChaosGame.Card.SIDE_STEP, ChaosGame.Card.BARRIER, ChaosGame.Card.RIFT]
	for i in kinds.size():
		var card := CardProp.make(kinds[i])
		game.add_child(card)
		card.position = focus+Vector3((i-1)*1.14, 0.005, 0.16 if i==1 else -0.07)
		card.rotation_degrees = Vector3(-90, [-12, 3, 14][i], 0)
	var back := CardProp.make(ChaosGame.Card.BARRIER)
	game.add_child(back)
	back.rotation_degrees = Vector3(90, 64, 0)
	back.position = focus+Vector3(-0.25, -0.008, -1.42)
	var lamp := OmniLight3D.new()
	game.add_child(lamp)
	lamp.position = focus+Vector3(-1.5, 2.4, -1.7)
	lamp.light_color = Color("ffe6bf")
	lamp.light_energy = 1.6
	lamp.omni_range = 6
	lamp.shadow_enabled = true
	var camera: Camera3D = game.camera
	camera.position = focus+Vector3(0.32, 3.18, 2.10)
	camera.look_at(focus+Vector3(0, 0, -0.25))
	camera.fov = 39.0
	for frame in 4:
		await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image().save_png("res://screenshots/chaos_table_detail.png")
	quit(0 if result == OK else 1)
