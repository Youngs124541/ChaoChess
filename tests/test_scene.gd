extends RefCounted
## Интеграционные проверки сцены: выбор клеток лучом, перчатка, блокировка
## ввода во время анимации, итоговая расстановка и перезапуск.

var failures: Array[String] = []
var passed := 0
var tree: SceneTree
var main: Node3D


func check(cond: bool, name: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(name)
		printerr("FAIL: ", name)


func sq(n: String) -> Vector2i:
	return Vector2i(n.unicode_at(0) - 97, n.substr(1).to_int() - 1)


func frames(n: int) -> void:
	for i in n:
		await tree.process_frame


## Экранная точка центра клетки (на поверхности доски).
func square_screen(s: Vector2i) -> Vector2:
	return main.camera.unproject_position(main.board.square_to_world(s))


## Экранная точка середины фигуры — туда реально кликает игрок.
func piece_screen(s: Vector2i) -> Vector2:
	var node: Node3D = main.board.piece_node(s)
	var h := PieceFactory.height_of(absi(node.get_meta("piece")))
	return main.camera.unproject_position(node.global_position + Vector3(0, h * 0.6, 0))


func click_piece(s: Vector2i) -> void:
	main.click_screen(piece_screen(s))


func click_sq(s: Vector2i) -> void:
	main.click_screen(square_screen(s))


func wait_animation() -> void:
	var start := Time.get_ticks_msec()
	while main.busy and Time.get_ticks_msec() - start < 15000:
		await tree.process_frame
	check(not main.busy, "animation finished within 15 s")


## Фигуры сцены совпадают с состоянием партии клетка в клетку.
func layout_matches() -> bool:
	var g: ChessGame = main.game
	var count := 0
	for y in g.height:
		for x in g.width:
			var s := Vector2i(x, y)
			var p := g.piece_at(s)
			var node: Node3D = main.board.piece_node(s)
			if p == 0:
				if node != null:
					return false
				continue
			if node == null or node.get_meta("piece") != p:
				return false
			if node.position.distance_to(main.board.square_to_world(s)) > 0.001 or not node.visible:
				return false
			count += 1
	var loose := 0
	for c in main.board.get_node("Pieces").get_children():
		if not c.is_queued_for_deletion():
			loose += 1
	return count == main.board.pieces.size() and loose == count


func run_async(p_tree: SceneTree) -> void:
	tree = p_tree
	main = load("res://scenes/main.tscn").instantiate()
	main.initial_mode = ChaosMatch.Mode.TWO_PLAYERS  # этапы 1–4: локальная игра вдвоём
	tree.root.add_child(main)
	await frames(3)
	test_piece_geometry()
	test_glove_contacts()
	await test_picking_edges()
	await test_click_move_and_glove()
	await test_spam_during_animation()
	await test_special_moves_layout()
	await test_promotion_choice()
	await test_restart_mid_animation()
	await test_game_over_locks_input()
	main.queue_free()
	await frames(2)


## Проверяем реальные границы сеток, которыми пользуются молоток и луч выбора.
func test_piece_geometry() -> void:
	var shapes := {}
	for square in main.board.pieces:
		var piece: Node3D = main.board.piece_node(square)
		var kind := absi(piece.get_meta("piece"))
		var carving: MeshInstance3D = piece.get_node("Carving")
		if kind == ChessGame.KNIGHT:
			var opposite: Vector3 = main.board.square_to_world(Vector2i(square.x, 7 - square.y))
			var facing := piece.basis * carving.basis * Vector3.LEFT
			check(facing.dot(piece.position.direction_to(opposite)) > 0.999,
				"knight on %s faces the opposite rank" % square)
		var mesh: Mesh = carving.mesh
		var bounds := mesh.get_aabb()
		check(is_zero_approx(bounds.position.y) and absf(bounds.end.y - PieceFactory.height_of(kind)) < 0.001,
			"base and contact height match the carving on %s" % square)
		check(shapes.get(kind, mesh) == mesh, "both sides share the mesh for %d" % kind)
		shapes[kind] = mesh
		var top: Vector3 = main._hammer_contact(square)
		check(absf(top.y - piece.global_position.y - bounds.end.y - 0.02) < 0.001,
			"hammer clearance on %s" % square)
	check(shapes.size() == 6, "six different carvings at the start")

## Проходим один и тот же Tween малыми шагами независимо от частоты кадров.
func test_glove_contacts() -> void:
	for glove: Glove in [main.glove_left, main.glove_right]:
		# Высота контакта и расстояние от оси фигуры до центра подушечки.
		for sample in [["a7", "a5", 0.52, 0.22], ["b8", "c6", 0.72, 0.19], ["d8", "h4", 0.85, 0.29]]:
			main.load_test_position(1)
			glove.idle = false
			var start := sq(sample[0])
			var end := sq(sample[1])
			var piece: Node3D = main.board.piece_node(start)
			var a := piece.position
			var b: Vector3 = main.board.square_to_world(end)
			var grip := glove.grip_transform(absi(piece.get_meta("piece")))
			var t := main.create_tween()
			t.pause()
			main._add_glove_carry(t, glove, start, end, main.game.find_move(start, end))
			var before := false
			var after := false
			var lifted := false
			var stable := true
			for i in 200:
				if not t.custom_step(0.01):
					break
				var center: Vector3 = piece.position + Vector3.UP * sample[2]
				var index := glove.index_tip() - center
				var thumb := glove.thumb_tip() - center
				var closed := index.x * thumb.x < 0 and absf(index.y) < 0.02 and absf(thumb.y) < 0.02 \
					and absf(index.length() - sample[3]) < 0.02 and absf(thumb.length() - sample[3]) < 0.02 \
					and glove.to_global(Glove.HAND_OFFSET).y > center.y + 0.25 \
					and glove.finger_curl(1) > 0.8 and glove.finger_curl(2) > 0.8
				if piece.position.y > a.y + 0.001:
					lifted = true
					stable = stable and closed and glove.position.distance_to(piece.position + grip.origin) < 0.001
				elif closed and piece.position.is_equal_approx(a):
					before = true
				elif closed and piece.position.is_equal_approx(b):
					after = true
			check(before and lifted and after and stable, "contact before lift, rigid carry and landing " + sample[0])
			check(glove.index_tip().distance_to(glove.thumb_tip()) > 2.0 * sample[3] + 0.1, "open after landing " + sample[0])
			t.kill()
		glove.set_pose(Glove.Pose.OPEN)
		var relaxed := glove.to_local(glove.index_tip())
		var relaxed_thumb := glove.to_local(glove.thumb_tip())
		glove.wrap_piece(1.0, ChessGame.PAWN)
		main.load_test_position(1)
		check(glove.to_local(glove.index_tip()).distance_to(relaxed) < 0.001 and \
			glove.to_local(glove.thumb_tip()).distance_to(relaxed_thumb) < 0.001, "reset restores finger lengths")
		glove.idle = false
		var reveal := main.create_tween()
		reveal.pause()
		main._add_card_show(reveal, glove, ChaosGame.Card.BARRIER)
		var back := false
		var face := false
		var gripped := true
		var reached := false
		var released := false
		var start_pivot := Vector3.ZERO
		for i in 250:
			if not reveal.custom_step(0.01):
				break
			if main.card_prop == null:
				continue
			var card: CardProp = main.card_prop
			var facing := card.global_basis.z.normalized().dot(main.camera.global_basis.z)
			if glove.pose != Glove.Pose.PINCH:
				reached = reached or (not back and facing < -0.8)
				released = released or face
				continue
			if not back:
				start_pivot = card.global_position
			back = back or facing < -0.8
			face = face or (back and facing > 0.99 and card.global_position.distance_to(start_pivot) > 0.5)
			var finger := card.to_local(glove.index_tip())
			var thumb := card.to_local(glove.thumb_tip())
			gripped = gripped and finger.z < -0.04 and thumb.z > 0.04 \
				and Vector2(finger.x, finger.y).length() < 0.001 and Vector2(thumb.x, thumb.y).length() < 0.001
		check(reached and released, "card visible before grasp and after release")
		check(back and face and gripped, "moving card stays between thumb and index throughout turn")
		check(main.card_prop == null and glove.pose == Glove.Pose.OPEN, "card released")
		reveal.kill()


func test_picking_edges() -> void:
	main.load_test_position(0)
	# Ближний край (горизонталь 1) и дальний (горизонталь 8), углы и фигуры.
	for n in ["a1", "h1", "e1", "a8", "h8", "d8", "a2", "h7"]:
		check(main.screen_to_square(piece_screen(sq(n))) == sq(n), "pick piece " + n)
	for n in ["a3", "h3", "a6", "h6", "d4", "e5"]:
		check(main.screen_to_square(square_screen(sq(n))) == sq(n), "pick empty square " + n)
	# Точки чуть внутри углов пустых клеток дальнего ряда (позиция без фигур на 8-м ряду).
	main.game.load_fen("4k3/8/8/8/8/8/8/4K3 w - - 0 1")
	main.board.sync_from(main.game)
	for n in ["a8", "h8", "a1", "h1"]:
		var c: Vector3 = main.board.square_to_world(sq(n))
		for off in [Vector3(-0.4, 0, -0.4), Vector3(0.4, 0, 0.4), Vector3(0.4, 0, -0.4), Vector3(-0.4, 0, 0.4)]:
			var p: Vector2 = main.camera.unproject_position(c + off)
			check(main.screen_to_square(p) == sq(n), "pick corner of %s %s" % [n, off])
	# Клик мимо доски.
	check(main.screen_to_square(Vector2(20, 450)) == ChessMove.NO_SQUARE, "click outside board")
	main.load_test_position(0)


func test_click_move_and_glove() -> void:
	main.load_test_position(0)
	click_piece(sq("e7"))
	check(main.selected == ChessMove.NO_SQUARE, "cannot select black on white's turn")
	click_piece(sq("e2"))
	check(main.selected == sq("e2"), "select e2 by click")
	check(main.targets.size() == 2 and main.targets.has(sq("e3")) and main.targets.has(sq("e4")), "e2 shows exactly e3, e4")
	click_sq(sq("e5"))
	check(main.selected == ChessMove.NO_SQUARE and main.game.history.is_empty(), "click non-target deselects")
	click_piece(sq("e2"))
	click_sq(sq("e4"))
	check(main.busy and main.game.history.size() == 1, "white move starts animation")
	await wait_animation()
	check(layout_matches(), "layout after e2e4")
	# Ход чёрных с дальнего края.
	var rest_l: Vector3 = main.glove_left.rest_position
	click_piece(sq("b8"))
	check(main.selected == sq("b8"), "select far-edge knight b8")
	click_sq(sq("c6"))
	check(main.busy and main.active_glove == main.glove_left, "left glove takes b8 knight")
	await frames(20)
	check(not main.glove_left.idle and main.glove_right.idle, "one glove moves, other stays idle")
	check(main.glove_left.position.distance_to(rest_l) > 0.5, "glove left its rest spot")
	var saw_close := false
	var guard := 0
	# Точка хвата коня: перчатка обхватывает его сбоку на нужной высоте.
	var knight_grip: Vector3 = main.glove_left.grip_transform(ChessGame.KNIGHT).origin
	while main.busy and guard < 600:
		var knight: Node3D = main.board.piece_node(sq("b8"))
		if knight and main.glove_left.position.distance_to(knight.position + knight_grip) < 0.05:
			saw_close = true
		await tree.process_frame
		guard += 1
	check(saw_close, "glove held the knight during carry")
	check(main.glove_left.idle and main.glove_left.position.distance_to(rest_l) < 0.2, "glove returned to rest")
	check(layout_matches(), "layout after Nc6")
	click_piece(sq("g1"))
	click_sq(sq("f3"))
	await wait_animation()
	click_piece(sq("g8"))
	click_sq(sq("f6"))
	check(main.active_glove == main.glove_right, "right glove takes g8 knight")
	await wait_animation()
	check(layout_matches(), "layout after Nf6")


func test_spam_during_animation() -> void:
	main.load_test_position(0)
	click_piece(sq("d2"))
	click_sq(sq("d4"))
	await wait_animation()
	click_piece(sq("d7"))
	click_sq(sq("d5"))
	check(main.busy, "black animation running")
	var fen: String = main.game.to_fen()
	for i in 40:
		click_piece(sq("c2"))
		click_sq(sq("c4"))
		click_sq(sq("e4"))
		main._unhandled_input(_mouse(square_screen(sq("g1"))))
		main._unhandled_input(_mouse(square_screen(sq("f3"))))
		if i % 4 == 0:
			await tree.process_frame
	check(main.game.to_fen() == fen and main.game.history.size() == 2, "spam clicks ignored during animation")
	check(main.selected == ChessMove.NO_SQUARE and main.targets.is_empty(), "no selection made during animation")
	check(main.execute_move(main.game.find_move(sq("c2"), sq("c4"))) == false, "execute_move refused while busy")
	await wait_animation()
	check(layout_matches(), "layout after spam")
	click_piece(sq("c2"))
	check(main.selected == sq("c2"), "input works again after animation")
	main._deselect()


func _mouse(pos: Vector2) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = pos
	return e


func play_clicks(moves: String) -> void:
	for u in moves.split(" ", false):
		click_piece(sq(u.substr(0, 2)))
		click_sq(sq(u.substr(2, 2)))
		await wait_animation()


func test_special_moves_layout() -> void:
	# Рокировки обеих сторон (чёрные — перчаткой).
	main.load_test_position(5)
	await play_clicks("e1g1 e8c8")
	check(main.game.history.size() == 2 and main.game.history[1].flag == ChessMove.Flag.CASTLE_QUEEN, "castles played by clicks")
	check(layout_matches(), "layout after both castlings")
	check(main.board.piece_node(sq("d8")).get_meta("piece") == -ChessGame.ROOK, "black rook on d8 after O-O-O")
	# Рокировка через атакованное поле недоступна.
	main.load_test_position(4)
	click_piece(sq("e1"))
	check(not main.targets.has(sq("g1")) and main.targets.has(sq("c1")), "UI hides castling through attacked square")
	main._deselect()
	# Взятие на проходе перчаткой и белыми.
	main.load_test_position(6)
	await play_clicks("b2b4 c4b3")
	check(main.game.history[-1].flag == ChessMove.Flag.EN_PASSANT and main.game.piece_at(sq("b4")) == 0, "black en passant")
	check(layout_matches(), "layout after black ep")
	await play_clicks("e1e2 d7d5 e5d6")
	check(main.game.history[-1].flag == ChessMove.Flag.EN_PASSANT and main.game.piece_at(sq("d5")) == 0, "white en passant")
	check(layout_matches(), "layout after white ep")


func test_promotion_choice() -> void:
	main.load_test_position(7)
	click_piece(sq("a7"))
	click_sq(sq("b8"))
	check(main.hud.is_promotion_open() and not main.busy, "promotion dialog opens")
	click_piece(sq("h2"))
	check(main.selected == sq("a7") and main.game.history.is_empty(), "board locked while choosing")
	main._unhandled_input(_key(KEY_ESCAPE))
	check(not main.hud.is_promotion_open() and main.pending_promotion.is_empty(), "Esc cancels promotion dialog")
	main.hud.promotion_chosen.emit(ChessGame.QUEEN)
	check(main.game.history.is_empty(), "stale promotion choice ignored")
	click_piece(sq("a7"))
	click_sq(sq("b8"))
	main.hud.promotion_chosen.emit(ChessGame.KNIGHT)
	check(not main.hud.is_promotion_open() and main.busy, "choice starts move")
	await wait_animation()
	check(main.game.piece_at(sq("b8")) == ChessGame.KNIGHT, "promoted to knight")
	check(layout_matches(), "layout after white promotion")
	click_piece(sq("a2"))
	click_sq(sq("b1"))
	main.hud.promotion_chosen.emit(ChessGame.QUEEN)
	await wait_animation()
	check(main.game.piece_at(sq("b1")) == -ChessGame.QUEEN, "glove promotes to queen")
	check(layout_matches(), "layout after black promotion")
	for kind in [ChessGame.ROOK, ChessGame.BISHOP]:
		main.load_test_position(7)
		click_piece(sq("a7"))
		click_sq(sq("b8"))
		main.hud.promotion_chosen.emit(kind)
		await wait_animation()
		var promoted: Node3D = main.board.piece_node(sq("b8"))
		check(promoted.get_meta("piece") == kind and layout_matches(), "promotion mesh %d" % kind)
		check(main.screen_to_square(piece_screen(sq("b8"))) == sq("b8"), "pick promoted piece %d" % kind)


func test_restart_mid_animation() -> void:
	main.load_test_position(0)
	await play_clicks("e2e4")
	click_piece(sq("e7"))
	click_sq(sq("e5"))
	await frames(25)
	check(main.busy and not main.active_glove.idle, "glove mid-animation")
	main._unhandled_input(_key(KEY_R))
	check(not main.busy and main.game.history.is_empty(), "R resets immediately")
	check(main.glove_left.idle and main.glove_right.idle, "gloves idle after reset")
	check(main.glove_right.position.distance_to(main.glove_right.rest_position) < 0.2, "glove back at rest after reset")
	await frames(90)
	check(layout_matches(), "clean layout after mid-animation restart")
	check(main.game.to_fen() == ChessGame.START_FEN, "start FEN after restart")
	click_piece(sq("g1"))
	check(main.targets.size() == 2, "playable after restart")
	main._deselect()


func _key(k: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = k
	e.pressed = true
	return e


func test_game_over_locks_input() -> void:
	main.load_test_position(1)
	click_piece(sq("d8"))
	click_sq(sq("h4"))
	await frames(10)
	check(main.hud._turn_label.text.begins_with("Перчатка") and not main.hud._result_panel.visible, "result hidden until animation ends")
	await wait_animation()
	check(main.game.result == ChessGame.Result.CHECKMATE, "mate by glove")
	var panel: Control = main.hud._result_panel
	check(panel.visible and main.hud._result_title.text.contains("перчаток"), "result panel shows winner")
	click_piece(sq("e2"))
	check(main.selected == ChessMove.NO_SQUARE, "no input after mate")
	var btn: Button = panel.find_child("NewRoundButton", true, false)
	btn.pressed.emit()
	check(not panel.visible and main.game.history.is_empty(), "new round button restarts")
	main.load_test_position(3)
	await play_clicks("g6f7")
	check(main.game.result == ChessGame.Result.STALEMATE and main.hud._result_reason.text.begins_with("Пат"), "stalemate shown")
	main.load_test_position(8)
	await play_clicks("a1a2")
	check(main.game.result == ChessGame.Result.FIFTY_MOVE_RULE and panel.visible, "fifty-move draw shown")
	main.load_test_position(9)
	await play_clicks("e1d2")
	check(main.game.result == ChessGame.Result.DEAD_POSITION, "dead position shown")
	main.load_test_position(10)
	await play_clicks("g1f3 e8d8 f3g1 d8e8 g1f3 e8d8 f3g1 d8e8")
	check(main.game.result == ChessGame.Result.THREEFOLD_REPETITION, "threefold shown")
	main.load_test_position(0)
