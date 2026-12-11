extends SceneTree
## godot --resolution 1600x900 -s tools/godot/piece_preview.gd -- pieces|pawn|king|knight|black
const GRABS := {"pawn": ["a7", "a5"], "king": ["e8", "c8"], "knight": ["b8", "c6"]}
var game: Node3D

func _initialize() -> void:
	shoot.call_deferred()


func shoot() -> void:
	var args := OS.get_cmdline_user_args()
	var mode := "pieces" if args.is_empty() else args[0]
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	for layer in game.find_children("*", "CanvasLayer", true, false):
		layer.visible = false
	if mode == "pieces":
		lineup()
	elif mode == "black":
		game.board.view_from_black = true
		game.board.build_for(game.game)
		game.board.sync_from(game.game)
	elif GRABS.has(mode):
		grip(mode)
	else:
		quit(1)
		return
	for frame in 5:
		await RenderingServer.frame_post_draw
	var result := root.get_texture().get_image().save_png("res://screenshots/archive_%s.png" % mode)
	quit(0 if result == OK else 1)


func lineup() -> void:
	game.camera.position = Vector3(0.55, 3.8, 6.45)
	game.camera.look_at(Vector3(0, 0.51, 0))
	game.camera.fov = 34.0
	for node in game.board.pieces.values():
		node.hide()
	var kinds := [ChessGame.PAWN, ChessGame.ROOK, ChessGame.KNIGHT,
		ChessGame.BISHOP, ChessGame.QUEEN, ChessGame.KING]
	for side in [1, -1]:
		for i in kinds.size():
			var piece := PieceFactory.create(side * kinds[i])
			game.add_child(piece)
			piece.position = Vector3(i - 2.5, BoardView.TOP_Y, side * 1.1)


func grip(mode: String) -> void:
	game.load_test_position(5 if mode == "king" else 1)
	game.hud.visible = false
	if mode == "king":
		game.game.load_fen("r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R b KQkq - 0 1")
		game.board.sync_from(game.game)
	var start: Vector2i = game.game.square_from_name(GRABS[mode][0])
	var end: Vector2i = game.game.square_from_name(GRABS[mode][1])
	var glove: Glove = game.glove_left
	glove.idle = false
	var motion := game.create_tween()
	motion.pause()
	game._add_glove_carry(motion, glove, start, end, game.game.find_move(start, end))
	var middle: float = game.glove_fly_time + 3.4 * game.glove_grab_time + 0.075 + game.carry_time / 2
	for i in roundi(middle * 200):
		motion.custom_step(0.005)
	var focus: Vector3 = game.board.piece_node(start).global_position + Vector3.UP * 0.89
	game.camera.position = focus + Vector3(0.62, 1.4, 4.1)
	game.camera.look_at(focus)
	game.camera.fov = 33.0
