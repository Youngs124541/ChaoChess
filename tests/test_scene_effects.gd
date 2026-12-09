extends "res://tests/test_scene_bot.gd"
## Интеграционные проверки этапа 6А: «Боковой шаг», «Барьер», «Раскол поля»
## и «Наручники» кликами в сцене; клики по видимым клеткам раздвинутой
## доски; ввод закрыт, пока идёт анимация эффекта; перезапуск убирает
## преграду, раскол, цепь, летящий предмет и отложенное решение перчаток;
## закрытая рука соперника не выдаёт редкость; перчатки применяют
## новые эффекты в сцене.

const SIDE := ChaosGame.Card.SIDE_STEP
const BAR := ChaosGame.Card.BARRIER
const RIFT := ChaosGame.Card.RIFT
const CUFFS := ChaosGame.Item.CUFFS


func run_async(p_tree: SceneTree) -> void:
	tree = p_tree
	main = load("res://scenes/main.tscn").instantiate()
	main.initial_mode = MODE.VS_GLOVES
	main.bot_seed = 7
	main.bot_min_think_ms = 120
	tree.root.add_child(main)
	await frames(3)
	await test_sidestep_by_clicks()
	await test_barrier_by_clicks()
	await test_rift_clicks_match_visible_cells()
	await test_cuffs_on_gloves()
	await test_gloves_cuff_player()
	await test_restart_clears_effects()
	await test_closed_hand_hides_rarity()
	await test_gloves_play_new_cards()
	main.queue_free()
	await frames(2)


func pos_index(prefix: String) -> int:
	for i in TestPositions.LIST.size():
		if TestPositions.LIST[i].name.begins_with(prefix):
			return i
	return -1


func card_id(kind: int) -> int:
	for c in main.game.hand(main.game.side_to_move):
		if c.kind == kind:
			return c.id
	return -1


func open_and_choose(kind: int) -> bool:
	main.hand_open = true
	main._refresh()
	return main.choose_card(card_id(kind))


## Клики во время анимации ничего не меняют.
func spam_clicks_during_animation(names: Array) -> void:
	var before: int = main.game.history.size()
	for n in names:
		click_sq(sq(n))
		main._unhandled_input(_key(KEY_ENTER))
	check(main.game.history.size() == before and main.mode == main.Mode.NORMAL, "clicks during effect animation are ignored")


func test_sidestep_by_clicks() -> void:
	main.load_test_position(pos_index("«Боковой шаг»"))
	await frames(2)
	check(open_and_choose(SIDE) and main.mode == main.Mode.SIDE_STEP, "side step chosen from hand")
	check(main.board.mark_of(sq("a4")) != BoardView.Mark.NONE, "pawn that can step is marked")
	click_piece(sq("a4"))
	check(main.targets.has(sq("b4")) and main.targets.size() == 1, "only the legal side square is highlighted")
	check(main.board.mark_of(sq("a5")) == BoardView.Mark.NONE, "forward square is not offered")
	click_sq(sq("b4"))
	click_sq(sq("b4"))
	check(main.busy and main.game.piece_at(sq("b4")) == ChessGame.PAWN, "pawn stepped aside after confirmation")
	spam_clicks_during_animation(["a1", "a8"])
	await wait_animation()
	check(layout_matches() and main.game.history[-1].flag == ChessMove.Flag.SIDE_STEP, "side step is the whole move")


func test_barrier_by_clicks() -> void:
	main.load_test_position(pos_index("«Барьер»"))
	await frames(2)
	check(open_and_choose(BAR) and main.mode == main.Mode.BARRIER, "barrier chosen from hand")
	check(main.hud.is_action_open() and main.hud._action_label.text.contains("клетк"), "action panel asks for the barrier square")
	click_sq(sq("h7"))
	check(main.barrier_pick == sq("h7") and main.board.has_barrier_visual() and main.board.barrier_square() == sq("h7"),
		"click puts the barrier preview on h7")
	check(main.game.history.is_empty() and not main.game.has_barrier(), "game untouched during barrier preview")
	click_piece(sq("a1"))
	check(main.targets.has(sq("a8")), "rook a8 is offered with the barrier")
	click_sq(sq("a8"))
	main._unhandled_input(_key(KEY_ENTER))
	check(main.busy and main.game.has_barrier() and main.game.history.size() == 1, "barrier and move applied together")
	spam_clicks_during_animation(["g1", "h8"])
	await wait_animation()
	check(main.game.is_over() and main.board.has_barrier_visual(), "barrier stays on the board at mate")
	# Отмена просмотра убирает преграду.
	main.load_test_position(pos_index("«Барьер»"))
	await frames(2)
	open_and_choose(BAR)
	click_sq(sq("h7"))
	main.cancel_card_mode()
	check(not main.board.has_barrier_visual() and main.mode == main.Mode.NORMAL, "cancel removes barrier preview")


func test_rift_clicks_match_visible_cells() -> void:
	main.load_test_position(pos_index("«Раскол поля»"))
	await frames(2)
	var e3_before := square_screen(sq("e3"))
	check(open_and_choose(RIFT) and main.mode == main.Mode.RIFT and main.board.is_rift_open(), "rift preview opens the board")
	check(square_screen(sq("e3")).distance_to(e3_before) < 1.0, "near half stays in place")
	# Каждая видимая клетка выбирается кликом в её центр, щель — пустая.
	var ok := true
	for y in 8:
		for x in 8:
			var s := Vector2i(x, y)
			# Луч камеры через центр видимой клетки до плоскости доски.
			var scr := square_screen(s)
			var o: Vector3 = main.camera.project_ray_origin(scr)
			var d: Vector3 = main.camera.project_ray_normal(scr)
			var hit := o + d * ((BoardView.TOP_Y - o.y) / d.y)
			if main.board.world_to_square(main.board.to_local(hit)) != s:
				ok = false
	check(ok, "every visible cell is picked by clicking its centre")
	var gap_mid: Vector2 = (square_screen(sq("e4")) + square_screen(sq("e5"))) / 2.0
	check(main.screen_to_square(gap_mid) == ChessMove.NO_SQUARE, "the water gap is not a square")
	check(main.board.square_to_world(sq("e5")).distance_to(main.board.square_to_world(sq("e4"))) > BoardView.SQUARE + 0.5, "halves visibly apart")
	click_piece(sq("e1"))
	click_sq(sq("d1"))
	click_sq(sq("d1"))
	check(main.busy and main.game.has_rift(), "rift and king move applied together")
	spam_clicks_during_animation(["e3", "c3"])
	await wait_animation()
	check(main.board.is_rift_open() and layout_matches(), "rift stays open after the owner's move")
	click_piece(sq("d5"))
	check(not main.targets.has(sq("c3")) and not main.targets.has(sq("e3")), "knight cannot jump across the rift")
	main.cancel_card_mode()


func test_cuffs_on_gloves() -> void:
	await solo_match()
	main.game.setup("r3k2r/ppp2ppp/2n5/3pp3/3PP3/2N5/PPP2PPP/R3K2R w KQkq - 0 6", [], [], ChaosGame.test_stock())
	main.board.build_for(main.game)
	main.board.sync_from(main.game)
	main._refresh()
	await frames(2)
	check(main.choose_item(CUFFS) and main.mode == main.Mode.ITEM, "player picks the handcuffs")
	click_piece(sq("a2"))
	click_sq(sq("a3"))
	click_sq(sq("a3"))
	check(main.busy and main.game.cuffed[B] == 1, "handcuffs applied with the move")
	spam_clicks_during_animation(["h2", "h3"])
	await wait_animation()
	check(main.glove_chain != null and main.glove_left.is_cuffed() and main.glove_right.is_cuffed(), "chain locks both gloves")
	check(main.glove_tray_cuffs != null, "handcuffs lie on the gloves' tray")
	check(main.hud.cuffs_badge_visible(1), "gloves' item panel shows the handcuffs badge")
	check(not main.game.item_status(ChaosGame.Item.HAMMER).ok, "gloves cannot use items this turn")
	await wait_gloves()
	check(main.game.history[-1].item_kind < 0, "gloves answered without an item")
	check(main.glove_chain == null and main.glove_tray_cuffs == null and not main.hud.cuffs_badge_visible(1), "chain removed after the restricted turn")



func test_gloves_cuff_player() -> void:
	await solo_match()
	# Перчатки (чёрные) на ходу, у игрока пепельница — им выгодно сковать его.
	main.game.setup("4k3/pppp4/8/8/8/8/PPPP4/4K3 b - - 0 1", [ChaosGame.Card.EXPAND, ChaosGame.Card.EXPAND], [ChaosGame.Card.ROOK_STEP], ChaosGame.test_stock())
	main.board.build_for(main.game)
	main.board.sync_from(main.game)
	main._refresh()
	await wait_gloves()
	var m: ChessMove = main.game.history[-1]
	check(m.item_kind == CUFFS and main.game.cuffed[ChessGame.WHITE] == 1, "gloves use the handcuffs in the scene")
	check(main.player_cuffs != null and main.hud.cuffs_badge_visible(0), "player sees handcuffs on own items")
	var faces: Array = main.hud.item_faces(ChessGame.WHITE)
	var any_ok := false
	for f in faces:
		any_ok = any_ok or f.playable
	check(not any_ok and not main.choose_item(ChaosGame.Item.HAMMER), "player items locked for one turn")
	main.hand_open = true
	main._refresh()
	check(main.choose_card(card_id(ChaosGame.Card.EXPAND)), "cards stay available under handcuffs")
	main.cancel_card_mode()
	click_piece(sq("a2"))
	click_sq(sq("a3"))
	await wait_animation()
	check(main.player_cuffs == null and not main.hud.cuffs_badge_visible(0), "player's handcuffs removed after the turn")
	await wait_gloves()


func test_restart_clears_effects() -> void:
	# Раскол, преграда, цепь и летящий предмет посреди анимации.
	await solo_match()
	main.game.setup("4k3/8/2p5/3n4/8/2R1Q3/8/4K3 w - - 0 1", [RIFT, BAR], [ChaosGame.Card.ROOK_STEP], ChaosGame.test_stock())
	main.board.build_for(main.game)
	main.board.sync_from(main.game)
	main._refresh()
	open_and_choose(RIFT)
	click_piece(sq("e1"))
	click_sq(sq("d1"))
	click_sq(sq("d1"))
	await frames(5)
	check(main.busy, "rift animation running")
	main.start_new_match(MODE.VS_GLOVES)
	await frames(2)
	check(not main.board.is_rift_open() and not main.board.has_barrier_visual(), "new match closes the rift")
	check(main.glove_chain == null and main.player_cuffs == null and main.item_prop == null, "no chain or item left")
	check(not main.busy and not main.bot_thinking, "no animation or pending decision left")
	# Наручники в полёте + решение перчаток в ожидании.
	main.game.setup("r3k2r/ppp2ppp/2n5/3pp3/3PP3/2N5/PPP2PPP/R3K2R w KQkq - 0 6", [], [], ChaosGame.test_stock())
	main.board.build_for(main.game)
	main.board.sync_from(main.game)
	main._refresh()
	main.choose_item(CUFFS)
	click_piece(sq("a2"))
	click_sq(sq("a3"))
	click_sq(sq("a3"))
	await frames(8)
	main.load_test_position(pos_index("«Барьер»"))
	await frames(2)
	check(main.glove_chain == null and main.item_prop == null and not main.glove_left.is_cuffed(), "test position clears flying handcuffs")
	check(not main.bot_thinking and main.game.history.is_empty(), "pending glove decision discarded")
	main.return_to_match()
	await frames(2)


func test_closed_hand_hides_rarity() -> void:
	main.forced_hands = [[ChaosGame.Card.ROOK_STEP], [RIFT, BAR, SIDE]]
	main.start_new_match(MODE.VS_GLOVES)
	main.forced_hands = []
	await frames(2)
	var backs: Array = main.hud._hand_cards[1].get_children()
	var sigs := {}
	var texts := 0
	for c in backs:
		if c is CardFace:
			sigs[c.back_signature()] = true
			texts += c.visible_texts().size()
			check(not c.face_up and c.kind == -1 and c.card_id == -1, "closed card carries no kind")
	check(backs.size() == 3 and sigs.size() == 1 and texts == 0, "all closed backs look identical")
	main.forced_hands = [[ChaosGame.Card.ROOK_STEP], [ChaosGame.Card.ROOK_STEP, ChaosGame.Card.ROOK_STEP, ChaosGame.Card.ROOK_STEP]]
	main.start_new_match(MODE.VS_GLOVES)
	main.forced_hands = []
	await frames(2)
	var commons: CardFace = main.hud._hand_cards[1].get_child(0)
	check(sigs.has(commons.back_signature()), "epic and common backs are indistinguishable")


func test_gloves_play_new_cards() -> void:
	# Перчатки белыми во втором раунде здесь не нужны: позиция с ходом чёрных.
	await solo_match()
	main.game.setup("4k3/8/2r1q3/8/3N4/2P5/8/4K3 b - - 0 1", [ChaosGame.Card.ROOK_STEP], [RIFT], ChaosGame.test_stock())
	main.game.items[B] = [0, 0, 0]
	main.board.build_for(main.game)
	main.board.sync_from(main.game)
	main._refresh()
	var start := Time.get_ticks_msec()
	var saw_gap := false
	while (main.is_bot_turn() or main.bot_thinking or main.busy) and Time.get_ticks_msec() - start < 20000:
		saw_gap = saw_gap or main.board.is_rift_open()
		await tree.process_frame
	var m: ChessMove = main.game.history[-1] if not main.game.history.is_empty() else null
	check(m != null and m.card_kind == RIFT and main.game.has_rift(), "gloves play the rift card in the scene")
	check(saw_gap and main.board.is_rift_open() and layout_matches(), "gloves' rift is visible on the board")
