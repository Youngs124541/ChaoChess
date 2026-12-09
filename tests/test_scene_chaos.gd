extends "res://tests/test_scene.gd"
## Интеграционные проверки сцены для карт хаоса: рука и её скрытие,
## просмотр и подтверждение карт размера, «Косой шаг» кликами, перчатка
## с картой, перезапуск посреди карты, клики по углам доски 6 и 10.

const E := ChaosGame.Card.EXPAND
const S := ChaosGame.Card.SHRINK
const R := ChaosGame.Card.ROOK_STEP
const POS_EXPAND := 11
const POS_SHRINK := 12
const POS_STEP := 13


func run_async(p_tree: SceneTree) -> void:
	tree = p_tree
	main = load("res://scenes/main.tscn").instantiate()
	main.initial_mode = ChaosMatch.Mode.TWO_PLAYERS  # этапы 1–4: локальная игра вдвоём
	tree.root.add_child(main)
	await frames(3)
	await test_deal_and_hidden_hands()
	await test_lower_edge_hand()
	await test_expand_by_clicks()
	await test_preview_cancel()
	await test_shrink_by_buttons()
	await test_corner_picking_wide_and_narrow()
	await test_rook_step_by_clicks()
	await test_check_blocks_cards()
	await test_restart_during_card()
	await test_scripted_card_promotion()
	main.queue_free()
	await frames(2)


func test_scripted_card_promotion() -> void:
	main.forced_hands = [[E], []]
	main.load_test_position(7)
	main._play_queue = PackedStringArray(["E:a7a8n"])
	main._play_next_scripted()
	await wait_animation()
	check(main.game.width == 10 and main.game.piece_at(vsq("a8")) == ChessGame.KNIGHT
		and main.game.history.size() == 1 and main.game.hand(ChessGame.WHITE).is_empty(),
		"scripted expansion commits an explicitly chosen underpromotion")
	main.forced_hands.clear()


## Клетка по устойчивому имени на доске, которую сейчас показывает сцена.
func vsq(n: String) -> Vector2i:
	return main.view_game().square_from_name(n)


## Ходы кликами в устойчивой нотации на доске любой ширины.
func play_vclicks(moves: String) -> void:
	for u in moves.split(" ", false):
		click_piece(vsq(u.substr(0, 2)))
		click_sq(vsq(u.substr(2, 2)))
		await wait_animation()


## Клик левой кнопкой по точке экрана через вьюпорт (GUI получает событие).
func click_gui(pos: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		# Координаты окна: в headless окно крошечное, а интерфейс растянут.
		var win: Vector2 = main.get_viewport().get_final_transform() * pos
		e.position = win
		e.global_position = win
		main.get_viewport().push_input(e)
	await frames(2)


func card_of(kind: int) -> int:
	for c in main.game.hand(main.game.side_to_move):
		if c.kind == kind:
			return c.id
	return -1


## Тексты всех видимых надписей панелей рук.
func hand_texts(color: int) -> String:
	var out := ""
	for l in main.hud._hand_panels[color].find_children("*", "Label", true, false):
		if l.is_visible_in_tree():
			out += l.text + "\n"
	return out


func test_deal_and_hidden_hands() -> void:
	main.load_test_position(0)
	var g: ChaosGame = main.game
	check(g.hand(0).size() == 3 and g.hand(1).size() == 3, "scene: three cards each at round start")
	check(g.activations_left(0) == 2 and g.activations_left(1) == 2, "scene: two activations each")
	check(main.hud.visible_card_faces().is_empty(), "both hands closed at turn start")
	check(hand_texts(0).contains("Карт: 3 · активаций: 2 из 2") and hand_texts(1).contains("Карт: 3 · активаций: 2 из 2"), "counts visible for both")
	var names := ChaosGame.CARD_NAMES.values()
	for color in [0, 1]:
		for n in names:
			check(not hand_texts(color).contains(n), "closed hand hides name %s (%d)" % [n, color])
	main._unhandled_input(_key(KEY_H))
	check(main.hand_open and main.hud.visible_card_faces().size() == 3, "H opens own hand")
	for f in main.hud.visible_card_faces():
		check(main.game.card_kind(0, f.card_id) >= 0, "open faces belong to active player")
	for n in names:
		check(not hand_texts(1).contains(n), "opponent hand stays face down (%s)" % n)
	# Обычный ход с открытой рукой: карта не тратится, рука закрывается.
	await play_clicks("e2e4")
	check(not main.hand_open and main.hud.visible_card_faces().is_empty(), "hand hidden after turn passes")
	check(main.game.hand(0).size() == 3 and main.game.used == [0, 0], "ordinary move keeps cards")
	for n in names:
		check(not hand_texts(0).contains(n), "no white card names on black's screen (%s)" % n)
	check(not main.hud.is_action_open(), "no card action panel on black's screen")
	main._unhandled_input(_key(KEY_H))
	for f in main.hud.visible_card_faces():
		check(main.game.card_kind(1, f.card_id) >= 0, "black sees only own faces")
	main._unhandled_input(_key(KEY_H))
	check(main.hud.visible_card_faces().is_empty(), "H hides hand again")
	main._unhandled_input(_key(KEY_H))
	main._unhandled_input(_key(KEY_ESCAPE))
	check(not main.hand_open and main.hud.visible_card_faces().is_empty(), "Esc hides hand")
	# Новый раунд — новая раздача (id карт новые).
	var old_ids := []
	for c in main.game.hand(0):
		old_ids.append(c.id)
	main.new_round()
	check(main.game.hand(0)[0].id not in old_ids and main.game.hand(0).size() == 3, "restart deals a new hand")


func move_pointer(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = main.get_viewport().get_final_transform() * point
	event.global_position = event.position
	main.get_viewport().push_input(event)
	await frames(2)


func test_lower_edge_hand() -> void:
	main.load_test_position(POS_EXPAND)
	var viewport_size: Vector2 = main.hud._root.size
	var center := viewport_size * 0.5
	var edge := Vector2(center.x, viewport_size.y - 5)
	await move_pointer(center)
	await move_pointer(edge)
	check(main.hand_open, "moving to the visible card backs opens the hand")
	await move_pointer(center)
	check(not main.hand_open, "looking back at the board lowers the hand")
	await move_pointer(edge)
	await tree.create_timer(0.26).timeout
	var face: CardFace = main.hud.visible_card_faces()[0]
	check(face.size_mode == CardFace.Size.FULL and face.visible_texts().has(ChaosGame.CARD_TEXT[face.kind]),
		"raised cards display the rule before committing")
	await click_gui(face.get_global_rect().get_center())
	check(not main.hand_open and main.mode == main.Mode.RESIZE_PREVIEW,
		"clicking an edge-revealed card enters its normal choice flow")
	main.cancel_card_mode()

func test_expand_by_clicks() -> void:
	main.load_test_position(POS_EXPAND)
	var a1_world: Vector3 = main.board.square_to_world(main.game.square_from_name("a1"))
	var e2_world: Vector3 = main.board.square_to_world(main.game.square_from_name("e2"))
	main.toggle_hand()
	var id := card_of(E)
	# Настоящий клик мышью по карте через вьюпорт.
	var face: CardFace = null
	for f in main.hud.visible_card_faces():
		if f.card_id == id:
			face = f
	check(face != null and face.playable, "expand face playable")
	await tree.create_timer(0.26).timeout  # рука закончила выдвигаться
	await click_gui(face.get_global_rect().get_center())
	check(main.mode == main.Mode.RESIZE_PREVIEW, "mouse click on card face chooses it")
	check(main.mode == main.Mode.RESIZE_PREVIEW and main.board.files == 10, "preview builds 10-wide board")
	check(not main.hand_open and main.hud.visible_card_faces().is_empty(), "hand hidden after choosing")
	check(main.hud.is_action_open() and main.hud._action_label.text.contains("8×8 → 10×8"), "action panel describes preview")
	check(main.board.mark_of(vsq("z4")) == BoardView.Mark.PREVIEW_ADD and main.board.mark_of(vsq("i5")) == BoardView.Mark.PREVIEW_ADD, "new files highlighted")
	check(main.board.square_to_world(vsq("a1")).distance_to(a1_world) < 0.001, "a1 stays at the same table spot")
	check(main.board.square_to_world(vsq("e2")).distance_to(e2_world) < 0.001, "e2 stays at the same table spot")
	check(main.game.width == 8 and main.game.history.is_empty(), "game untouched during preview")
	check(main.hud._result_panel.visible == false, "no result in preview")
	click_piece(vsq("a1"))
	check(main.selected == vsq("a1") and main.targets.has(vsq("z1")), "rook a1 can go to z1 in preview")
	click_sq(vsq("z1"))
	check(main.pending != null and main.game.history.is_empty(), "first click on target only selects")
	check(not main.hud._confirm_button.disabled, "confirm enabled")
	click_sq(vsq("z1"))
	check(main.busy and main.game.history.size() == 1, "second click confirms")
	check(main.confirm_card_action() == false, "double confirm ignored")
	main.hud.action_confirmed.emit()
	click_sq(vsq("z1"))
	check(main.game.history.size() == 1 and main.game.used == [1, 0] and main.game.hand(0).size() == 2, "card applied once")
	await wait_animation()
	check(main.game.width == 10 and main.board.files == 10, "board stays 10x8")
	check(layout_matches(), "layout after expand + Ra1-z1")
	check(main.game.piece_at(vsq("z1")) == ChessGame.ROOK, "rook on z1")
	check(main.hud._last_label.text.contains("«Расширение»") and main.hud._last_label.text.contains("z1"), "public log names card and move")
	# Чёрные ходят с новой крайней клетки? Сначала обычный ход, потом белые ладьёй по z.
	await play_vclicks("h7h6 z1z5")
	check(main.game.piece_at(vsq("z5")) == ChessGame.ROOK and layout_matches(), "move along the new edge by clicks")


func test_preview_cancel() -> void:
	main.load_test_position(POS_EXPAND)
	var fen: String = main.game.to_fen()
	main.toggle_hand()
	main.choose_card(card_of(E))
	click_piece(vsq("b1"))
	click_sq(vsq("z2"))
	check(main.pending != null, "pending knight move")
	main._unhandled_input(_key(KEY_ESCAPE))
	check(main.mode == main.Mode.NORMAL and main.board.files == 8 and not main.hud.is_action_open(), "Esc cancels preview")
	check(main.game.to_fen() == fen and main.game.hand(0).size() == 3 and main.game.used == [0, 0], "cancel keeps position and card")
	check(main.game.history.is_empty() and main.game.side_to_move == ChessGame.WHITE, "cancel keeps turn and history")
	check(layout_matches(), "layout restored after cancel")
	main.toggle_hand()
	main.choose_card(card_of(E))
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_RIGHT
	e.pressed = true
	main._unhandled_input(e)
	check(main.mode == main.Mode.NORMAL and main.board.files == 8, "RMB cancels preview")
	main.toggle_hand()
	main.choose_card(card_of(E))
	main.hud.action_cancelled.emit()
	check(main.mode == main.Mode.NORMAL and main.board.files == 8 and main.game.to_fen() == fen, "Cancel button cancels preview")
	# Ошибочный клик мимо целей сбрасывает выбор, но не карту.
	main.toggle_hand()
	main.choose_card(card_of(E))
	click_piece(vsq("e2"))
	click_sq(vsq("e5"))
	check(main.mode == main.Mode.RESIZE_PREVIEW and main.pending == null and main.selected == ChessMove.NO_SQUARE, "stray click keeps preview")
	main.cancel_card_mode()
	# Шахматный ход после отмены работает как обычно.
	await play_clicks("e2e4")
	check(main.game.width == 8 and main.game.used == [0, 0] and main.game.history.size() == 1, "ordinary move after cancel")


func test_shrink_by_buttons() -> void:
	main.load_test_position(POS_SHRINK)
	main.toggle_hand()
	check(main.choose_card(card_of(S)), "choose Shrink")
	check(main.board.files == 6 and main.board.ghost_count() == 2, "6-wide preview with two vanishing files")
	click_piece(vsq("e2"))
	click_sq(vsq("e4"))
	main.hud.action_confirmed.emit()
	check(main.busy and main.game.width == 6, "confirm button applies shrink")
	await wait_animation()
	check(layout_matches() and main.board.ghost_count() == 0, "layout after shrink")
	check(main.board.letters[0] == "b" and main.board.letters[5] == "g", "labels b..g on 6-wide board")
	# Стартовая позиция: «Сжатие» закрыто с причиной.
	main.load_test_position(POS_EXPAND)
	main.toggle_hand()
	var face: CardFace = null
	for f in main.hud.visible_card_faces():
		if f.kind == S:
			face = f
	check(face != null and not face.playable and face.reason.begins_with("Край занят: a1"), "start position: shrink shows occupied edge")
	check(main.choose_card(card_of(S)) == false and main.mode == main.Mode.NORMAL, "blocked card cannot be chosen")
	main.toggle_hand()


func test_corner_picking_wide_and_narrow() -> void:
	for spec in [["5k4/10/10/10/10/10/10/5K4 w - - 0 1", ["z1", "i1", "z8", "i8", "a1", "h8"]],
			["3k2/6/6/6/6/6/6/3K2 w - - 0 1", ["b1", "g1", "b8", "g8"]]]:
		main.game.setup(spec[0], [], [])
		main.board.build_for(main.game)
		main.board.sync_from(main.game)
		for n in spec[1]:
			var s: Vector2i = main.game.square_from_name(n)
			var c: Vector3 = main.board.square_to_world(s)
			for off in [Vector3.ZERO, Vector3(-0.4, 0, -0.4), Vector3(0.4, 0, 0.4), Vector3(0.4, 0, -0.4), Vector3(-0.4, 0, 0.4)]:
				var p: Vector2 = main.camera.unproject_position(c + off)
				check(main.screen_to_square(p) == s, "pick %s corner %s at width %d" % [n, off, main.game.width])
			var vp: Vector2 = main.get_viewport().get_visible_rect().size
			var p0: Vector2 = main.camera.unproject_position(c)
			check(p0.x > 0 and p0.y > 0 and p0.x < vp.x and p0.y < vp.y, "%s on screen at width %d: %s in %s" % [n, main.game.width, p0, vp])
	# Пикинг фигур на дальнем углу 10-ширины.
	main.game.setup("r4k3r/10/10/10/10/10/10/R4K3R w - - 0 1", [], [])
	main.board.build_for(main.game)
	main.board.sync_from(main.game)
	for n in ["z1", "i1", "z8", "i8"]:
		check(main.screen_to_square(piece_screen(main.game.square_from_name(n))) == main.game.square_from_name(n), "pick piece on " + n)
	main.load_test_position(0)


func test_rook_step_by_clicks() -> void:
	main.load_test_position(POS_STEP)
	check(main.game.side_to_move == ChessGame.BLACK, "step position: black to move")
	main.toggle_hand()
	check(main.choose_card(card_of(R)), "choose Rook step")
	check(main.board.mark_of(vsq("f8")) == BoardView.Mark.CANDIDATE, "available rook highlighted")
	click_piece(vsq("e8"))
	check(main.selected == ChessMove.NO_SQUARE, "king is not selectable for rook step")
	click_piece(vsq("f8"))
	check(main.targets.size() == 1 and main.targets.has(vsq("e7")), "only empty diagonal e7 offered (g7 occupied)")
	click_sq(vsq("e7"))
	check(main.pending != null and main.game.history.is_empty(), "target chosen, not confirmed")
	main._deselect()
	check(main.mode == main.Mode.NORMAL and main.game.hand(1).size() == 3 and main.game.history.is_empty(), "cancel returns to ordinary choice")
	click_piece(vsq("f8"))
	check(main.targets.has(vsq("f1")) == false and main.targets.has(vsq("f7")) == false, "ordinary rook moves after cancel (f7 own pawn)")
	main._deselect()
	main.toggle_hand()
	main.choose_card(card_of(R))
	click_piece(vsq("f8"))
	click_sq(vsq("e7"))
	main._unhandled_input(_key(KEY_ENTER))
	check(main.busy and main.game.history.size() == 1, "Enter confirms rook step")
	var saw_card := false
	var guard := 0
	while main.busy and guard < 600:
		if main.card_prop != null and is_instance_valid(main.card_prop) and main.card_prop.kind == R:
			saw_card = true
		if guard % 3 == 0:
			click_piece(vsq("a2"))
			main.confirm_card_action()
			main._unhandled_input(_key(KEY_H))
		await tree.process_frame
		guard += 1
	check(saw_card, "glove shows the played card")
	check(main.card_prop == null, "card removed after animation")
	check(main.game.history.size() == 1 and main.selected == ChessMove.NO_SQUARE, "input ignored during card animation")
	check(layout_matches(), "layout after rook step")
	check(main.game.is_in_check(ChessGame.WHITE) and main.game.history[-1].flag == ChessMove.Flag.ROOK_STEP, "rook step gives check")
	check(main.game.side_to_move == ChessGame.WHITE, "no second move for black")


func test_check_blocks_cards() -> void:
	# Продолжение предыдущего теста: белые под шахом.
	main.toggle_hand()
	check(hand_texts(0).contains("Шах! Карты недоступны"), "check reason shown in hand")
	for f in main.hud.visible_card_faces():
		check(not f.playable and f.reason.contains("шахом"), "card face explains check")
	check(main.choose_card(main.game.hand(0)[0].id) == false, "cannot choose card in check")
	await play_clicks("e1f1")
	check(main.game.side_to_move == ChessGame.BLACK, "ordinary reply to check works")


func test_restart_during_card() -> void:
	# Перезапуск посреди показа карты перчаткой.
	main.load_test_position(POS_STEP)
	main.toggle_hand()
	main.choose_card(card_of(R))
	click_piece(vsq("f8"))
	click_sq(vsq("e7"))
	main.confirm_card_action()
	var guard := 0
	while (main.card_prop == null) and guard < 300:
		await tree.process_frame
		guard += 1
	check(main.card_prop != null and main.busy, "card shown mid-animation")
	main.load_test_position(0)
	check(not main.busy and main.card_prop == null and main.mode == main.Mode.NORMAL, "restart clears card animation")
	check(main.game.width == 8 and main.board.files == 8, "restart: clean 8x8")
	check(main.game.hand(0).size() == 3 and main.game.hand(1).size() == 3 and main.game.used == [0, 0], "restart: 3 cards and 2 activations each")
	await frames(60)
	check(layout_matches() and main.game.to_fen() == ChessGame.START_FEN, "restart: clean layout")
	# Перезапуск посреди просмотра расширения.
	main.load_test_position(POS_EXPAND)
	main.toggle_hand()
	main.choose_card(card_of(E))
	click_piece(vsq("a1"))
	click_sq(vsq("z1"))
	main._unhandled_input(_key(KEY_R))
	check(main.mode == main.Mode.NORMAL and main.board.files == 8 and main.pending == null, "R during preview resets board")
	check(main.game.hand(0).size() == 3 and main.game.used == [0, 0] and not main.hud.is_action_open(), "R during preview resets cards")
	# Перезапуск во время анимации карты размера.
	main.toggle_hand()
	main.choose_card(card_of(E))
	click_piece(vsq("a1"))
	click_sq(vsq("z1"))
	main.confirm_card_action()
	await frames(5)
	check(main.busy and main.board.files == 10, "expand animation running")
	main._unhandled_input(_key(KEY_R))
	await frames(30)
	check(not main.busy and main.board.files == 8 and main.game.width == 8 and layout_matches(), "R during expand animation -> clean 8x8")
	check(main.game.hand(0).size() == 3 and main.game.activations_left(0) == 2, "R restores hand")
