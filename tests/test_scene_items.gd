extends "res://tests/test_scene_chaos.gd"
## Интеграционные проверки сцены для предметов-помощников (этап 3):
## публичные запасы, «Молоток» и «Пепельница» кликами, отмена и двойное
## подтверждение, несовместимость с картами, шах, перчатка с предметом,
## перезапуск, клики во время анимации и свободные клетки 6/8/10 под HUD.

const HAMMER := ChaosGame.Item.HAMMER
const ASHTRAY := ChaosGame.Item.ASHTRAY
const POS_HAMMER := 14
const POS_ASHTRAY := 15


func run_async(p_tree: SceneTree) -> void:
	tree = p_tree
	main = load("res://scenes/main.tscn").instantiate()
	main.initial_mode = ChaosMatch.Mode.TWO_PLAYERS  # этапы 1–4: локальная игра вдвоём
	tree.root.add_child(main)
	await frames(3)
	await test_public_stock()
	await test_hammer_by_clicks()
	await test_card_and_item_exclusive()
	await test_items_blocked_in_check()
	await test_ashtray_by_clicks()
	await test_ashtray_preview_keeps_randomness()
	await test_black_glove_item_and_spam()
	await test_restart_during_item()
	await test_open_hand_leaves_items_accessible()
	await test_hud_leaves_board_clickable()
	main.queue_free()
	await frames(2)


func test_open_hand_leaves_items_accessible() -> void:
	main.forced_hands = [[S, S, S], [E, E, E]]
	main.load_test_position(0)
	main.toggle_hand()
	await frames(3)
	var hand: Control = main.hud._hand_panels[0]
	var items: Control = main.hud._item_panels[0]
	check(not hand.get_global_rect().intersects(items.get_global_rect()),
		"an open hand with three blocked cards fits above the items")
	# Рука — компактный ряд мини-карт: все три видны без прокрутки.
	var scroll: ScrollContainer = main.hud._hand_scrolls[0]
	var last_card: Control = main.hud._hand_cards[0].get_child(2)
	check(scroll.get_global_rect().encloses(last_card.get_global_rect())
		and not last_card.get_global_rect().intersects(items.get_global_rect()),
		"the last card is fully visible in the compact hand")
	await click_gui(item_face(0, HAMMER).get_global_rect().get_center())
	check(main.mode == main.Mode.ITEM and main.item_kind == HAMMER and not main.hand_open,
		"clicking an item with the hand open selects the item")
	main.forced_hands.clear()
	main.load_test_position(0)


func item_face(color: int, kind: int) -> ItemFace:
	for f in main.hud.item_faces(color):
		if f.kind == kind:
			return f
	return null


## Все видимые тексты интерфейса (панели, статусы, подсказки).
func all_hud_texts() -> String:
	var out := ""
	for l in main.hud.find_children("*", "Label", true, false):
		if l.is_visible_in_tree():
			out += l.text + "\n"
	return out


func offer_names() -> Array:
	var out := []
	for s in main.hammer_offer:
		out.append(main.game.square_name(s))
	return out


func test_public_stock() -> void:
	main.load_test_position(0)
	for color in [ChessGame.WHITE, ChessGame.BLACK]:
		check(main.game.item_count(color, HAMMER) == 2 and main.game.item_count(color, ASHTRAY) == 2, "round starts with 2+2 items (%d)" % color)
		var faces: Array[ItemFace] = main.hud.item_faces(color)
		check(faces.size() == 2, "two item rows for side %d" % color)
		for f in faces:
			var t := "\n".join(f.texts())
			check(t.contains(ChaosGame.ITEM_NAMES[f.kind]) and t.contains("×2") and t.contains(ChaosGame.ITEM_TEXT[f.kind]), "row shows name, count and text: " + t)
	check(item_face(0, HAMMER).playable, "white: hammer usable")
	check(item_face(1, HAMMER).playable == false, "opponent rows are not clickable")
	# В обычной партии у чёрных три карты, поэтому пепельница доступна.
	check(item_face(0, ASHTRAY).playable == (main.game.hand(1).size() > 0), "ashtray availability follows opponent hand")
	# Счётчики публичны и обновляются у обеих сторон.
	check(main.choose_item(HAMMER), "choose hammer from start")
	click_sq(main.hammer_offer[0])
	click_piece(sq("d2"))
	click_sq(sq("d4"))
	main._unhandled_input(_key(KEY_ENTER))
	await wait_animation()
	check(item_face(0, HAMMER).texts()[0].contains("×1") and item_face(0, ASHTRAY).texts()[0].contains("×2"), "white stock visible after use")
	check(main.game.side_to_move == ChessGame.BLACK and item_face(1, HAMMER).playable, "black rows clickable on black's turn")


func test_hammer_by_clicks() -> void:
	main.load_test_position(POS_HAMMER)
	await frames(2)
	var fen: String = main.game.to_fen()
	var face := item_face(0, HAMMER)
	check(face != null and face.playable, "hammer row playable")
	await click_gui(face.get_global_rect().get_center())
	check(main.mode == main.Mode.ITEM and main.item_kind == HAMMER, "mouse click on hammer row enters item mode")
	check(offer_names() == ["b6", "g7", "h7"], "position offer b6, g7, h7")
	for s in main.hammer_offer:
		check(main.board.mark_of(s) == BoardView.Mark.HAMMER_OFFER, "offer highlighted on board " + main.game.square_name(s))
	check(main.hud.is_action_open() and main.hud._action_label.text.contains("оранжевых") and main.hud._confirm_button.disabled, "action panel explains target choice")
	check(item_face(0, HAMMER).selected and item_face(0, ASHTRAY).reason != "", "selected row marked, other row locked")
	# Своя фигура до выбора цели не выбирается.
	click_piece(sq("a1"))
	check(main.selected == ChessMove.NO_SQUARE, "own piece waits for the hammer target")
	click_piece(sq("g7"))
	check(main.hammer_target == sq("g7") and main.board.mark_of(sq("g7")) == BoardView.Mark.HAMMER_TARGET, "target g7 chosen")
	click_piece(sq("b6"))
	check(main.hammer_target == sq("b6") and main.board.mark_of(sq("g7")) == BoardView.Mark.HAMMER_OFFER, "switch target to b6")
	check(main.aim_prop != null and main.board.mark_of(sq("b6")) == BoardView.Mark.HAMMER_TARGET, "hammer hovers over chosen target")
	click_piece(sq("a1"))
	click_sq(sq("a8"))
	check(main.pending != null and not main.hud._confirm_button.disabled and main.game.history.is_empty(), "target + move pending, nothing applied")
	check(main.hud._action_label.text.contains("конь b6") and main.hud._action_label.text.contains("a1 → a8"), "action text names target and move")
	# Отмена возвращает всё как было; повторное открытие — тот же набор.
	main._unhandled_input(_key(KEY_ESCAPE))
	check(main.mode == main.Mode.NORMAL and not main.hud.is_action_open() and main.aim_prop == null, "Esc cancels hammer")
	check(main.game.to_fen() == fen and main.game.item_count(0, HAMMER) == 2 and main.game.hand(1).size() == 3, "cancel keeps position, stock and hands")
	check(main.game.history.is_empty() and main.game.side_to_move == ChessGame.WHITE and main.game.frozen[1] == ChessMove.NO_SQUARE, "cancel keeps turn, no mark")
	check(main.board.mark_of(sq("b6")) == BoardView.Mark.NONE, "offer marks removed")
	main._unhandled_input(_key(KEY_M))
	check(main.mode == main.Mode.ITEM and offer_names() == ["b6", "g7", "h7"] and main.hammer_target == ChessMove.NO_SQUARE, "M reopens with the same offer")
	main.hud.action_cancelled.emit()
	check(main.mode == main.Mode.NORMAL, "Cancel button cancels item")
	main.choose_item(HAMMER)
	click_piece(sq("b6"))
	click_piece(sq("a1"))
	click_sq(sq("a8"))
	click_sq(sq("a8"))
	check(main.busy and main.game.history.size() == 1, "second click on the target square confirms")
	check(main.confirm_card_action() == false, "double confirm ignored")
	main.hud.action_confirmed.emit()
	main._unhandled_input(_key(KEY_ENTER))
	check(main.game.history.size() == 1 and main.game.item_count(0, HAMMER) == 1, "hammer applied exactly once")
	await wait_animation()
	check(main.game.result == ChessGame.Result.CHECKMATE and main.game.winner == ChessGame.WHITE, "frozen knight -> mate")
	check(main.hud._result_panel.visible and main.hud._last_label.text.contains("«Молоток»") and main.hud._last_label.text.contains("конь b6"), "log names hammer and target")
	check(main.board.mark_of(sq("b6")) == BoardView.Mark.FROZEN and main.board.frozen_marker_count() == 1, "restriction shown on b6")
	check(layout_matches(), "layout after hammer mate")
	for f in main.hud.item_faces(1):
		check(not f.playable, "no items after round end")
	check(main.choose_item(ASHTRAY) == false, "choose_item refused after round end")
	click_piece(sq("h8"))
	check(main.selected == ChessMove.NO_SQUARE, "board locked after round end")


func test_card_and_item_exclusive() -> void:
	main.load_test_position(POS_EXPAND)
	main.toggle_hand()
	check(main.choose_card(card_of(E)), "card chosen")
	check(main.choose_item(HAMMER) == false and main.mode == main.Mode.RESIZE_PREVIEW, "item refused during card preview")
	var f := item_face(0, ASHTRAY)
	check(not f.playable and f.reason.contains("не совмещается"), "item row explains card lock")
	main._unhandled_input(_key(KEY_P))
	check(main.mode == main.Mode.RESIZE_PREVIEW, "P ignored in card mode")
	main.cancel_card_mode()
	check(main.choose_item(ASHTRAY), "item chosen")
	main._unhandled_input(_key(KEY_H))
	check(not main.hand_open and main.hud.visible_card_faces().is_empty(), "hand cannot be opened in item mode")
	main.hand_open = true
	check(main.choose_card(card_of(E)) == false and main.mode == main.Mode.ITEM, "card refused in item mode")
	main.hand_open = false
	main._unhandled_input(_key(KEY_M))
	check(main.item_kind == ASHTRAY, "other item cannot be stacked")
	click_piece(sq("e2"))
	click_sq(sq("e4"))
	main._unhandled_input(_key(KEY_ENTER))
	await wait_animation()
	check(main.game.history.size() == 1 and main.game.used == [0, 0] and main.game.hand(0).size() == 3, "item turn spent no card")
	check(main.game.hand(1).size() == 2 and main.game.item_count(0, ASHTRAY) == 1, "ashtray burned one black card")


func test_items_blocked_in_check() -> void:
	main.load_test_position(POS_STEP)
	main.toggle_hand()
	main.choose_card(card_of(R))
	click_piece(vsq("f8"))
	click_sq(vsq("e7"))
	main.confirm_card_action()
	await wait_animation()
	check(main.game.is_in_check(ChessGame.WHITE), "white in check")
	for f in main.hud.item_faces(0):
		check(not f.playable and f.reason.contains("шахом"), "item row shows check reason (%d)" % f.kind)
	check(main.choose_item(HAMMER) == false and main.choose_item(ASHTRAY) == false, "items refused in check")
	await play_clicks("e1f1")
	check(main.game.side_to_move == ChessGame.BLACK, "ordinary reply works")


func test_ashtray_by_clicks() -> void:
	main.load_test_position(POS_ASHTRAY)
	check(main.game.hand(1).size() == 1, "black holds one card")
	main._unhandled_input(_key(KEY_P))
	check(main.mode == main.Mode.ITEM and main.item_kind == ASHTRAY, "P chooses ashtray")
	check(main.hud._action_label.text.contains("в руке 1"), "action panel shows opponent hand size")
	click_piece(sq("g6"))
	click_sq(sq("f7"))
	check(main.game.hand(1).size() == 1 and main.game.history.is_empty(), "nothing burned before confirm")
	main.hud.action_confirmed.emit()
	check(main.busy and main.game.hand(1).is_empty(), "confirm burns the card")
	var saw_burn := false
	var guard := 0
	while main.busy and guard < 600:
		if main.hud.burn_effect_active():
			saw_burn = true
		await tree.process_frame
		guard += 1
	check(saw_burn, "card back burns to ash in the opponent hand")
	check(hand_texts(1).contains("Карт: 0"), "new hand size shown to both")
	check(main.hud._last_label.text.contains("«Пепельницу»") and main.hud._last_label.text.contains("в руке 0"), "log shows the burn and new size")
	var texts := all_hud_texts()
	for n in ChaosGame.CARD_NAMES.values():
		check(not texts.contains(n), "burned card kind not leaked: " + n)
	check(main.game.result == ChessGame.Result.STALEMATE and main.hud._result_reason.text.begins_with("Пат"), "burning the saving Expand -> stalemate")
	check(layout_matches(), "layout after ashtray")


func test_ashtray_preview_keeps_randomness() -> void:
	main.item_seed = 99
	main.forced_hands = [[E, S, R], [E, E, R]]
	main.load_test_position(0)
	main.choose_item(ASHTRAY)
	click_piece(sq("e2"))
	click_sq(sq("e4"))
	main.cancel_card_mode()
	main.choose_item(ASHTRAY)
	main.cancel_card_mode()
	main.choose_item(ASHTRAY)
	click_piece(sq("e2"))
	click_sq(sq("e4"))
	main.confirm_card_action()
	await wait_animation()
	var ref := ChaosGame.new()
	ref.setup(ChessGame.START_FEN, [E, S, R], [E, E, R], ChaosGame.full_stock())
	ref.seed_items(99)
	ref.apply_item(ASHTRAY, ChessMove.NO_SQUARE, sq("e2"), sq("e4"))
	check(main.game.hand_kinds(1) == ref.hand_kinds(1), "previews and cancels do not change the seeded burn")
	main.item_seed = -1
	main.forced_hands.clear()


func test_black_glove_item_and_spam() -> void:
	main.item_seed = 5
	main.load_test_position(0)
	await play_clicks("e2e4")
	check(main.choose_item(HAMMER), "black chooses hammer")
	var target: Vector2i = main.hammer_offer[0]
	click_sq(target)
	if main.hammer_target != target:
		click_piece(target)
	check(main.hammer_target == target, "black picks a white target")
	click_piece(sq("e7"))
	click_sq(sq("e5"))
	main._unhandled_input(_key(KEY_ENTER))
	check(main.busy and main.game.history.size() == 2, "black hammer confirmed")
	var fen: String = main.game.to_fen()
	var saw_item_in_glove := false
	var guard := 0
	while main.busy and guard < 900:
		if main.item_prop != null and is_instance_valid(main.item_prop) and main.item_prop.get_parent() == main.active_glove:
			saw_item_in_glove = true
		if guard % 3 == 0:
			click_piece(sq("d2"))
			click_sq(sq("d4"))
			main._unhandled_input(_key(KEY_M))
			main._unhandled_input(_key(KEY_P))
			main._unhandled_input(_key(KEY_ENTER))
			main.hud.item_chosen.emit(ASHTRAY)
		await tree.process_frame
		guard += 1
	check(saw_item_in_glove, "glove shows the hammer before carrying the piece")
	check(main.item_prop == null, "item removed after animation")
	check(main.game.to_fen() == fen and main.game.history.size() == 2 and main.mode == main.Mode.NORMAL, "input ignored during black's item animation")
	check(main.selected == ChessMove.NO_SQUARE and layout_matches(), "no selection, layout ok")
	check(main.game.frozen[0] == target and main.board.frozen_marker_count() == 1, "white target frozen and marked")
	check(main.hud._frozen_label.visible and main.hud._frozen_label.text.contains(main.game.square_name(target)), "status line names the restricted piece")
	click_piece(target)
	check(main.selected == target and main.targets.is_empty(), "frozen piece offers no moves")
	main._deselect()
	await play_clicks("g1f3" if target != sq("g1") else "b1c3")
	check(main.game.frozen[0] == ChessMove.NO_SQUARE and main.board.frozen_marker_count() == 0, "mark gone after white's turn")
	main.item_seed = -1


func test_restart_during_item() -> void:
	# Перезапуск посреди выбора цели.
	main.load_test_position(POS_HAMMER)
	main.choose_item(HAMMER)
	click_piece(sq("b6"))
	check(main.aim_prop != null, "aim prop shown")
	main._unhandled_input(_key(KEY_R))
	check(main.mode == main.Mode.NORMAL and main.aim_prop == null and not main.hud.is_action_open(), "R during choice resets mode")
	check(main.game.item_count(0, HAMMER) == 2 and main.board.mark_of(sq("b6")) == BoardView.Mark.NONE, "R during choice keeps full stock")
	# Перезапуск посреди анимации предмета чёрных.
	main.load_test_position(0)
	await play_clicks("e2e4")
	main.choose_item(ASHTRAY)
	click_piece(sq("e7"))
	click_sq(sq("e5"))
	main.confirm_card_action()
	var guard := 0
	while main.item_prop == null and guard < 300:
		await tree.process_frame
		guard += 1
	check(main.item_prop != null and main.busy, "item shown mid-animation")
	await frames(20)
	main._unhandled_input(_key(KEY_R))
	check(not main.busy and main.item_prop == null and main.mode == main.Mode.NORMAL, "restart clears item animation")
	check(not main.hud.burn_effect_active(), "restart clears ash effect")
	for c in [0, 1]:
		check(main.game.item_count(c, HAMMER) == 2 and main.game.item_count(c, ASHTRAY) == 2 and main.game.hand(c).size() == 3, "restart: full stock and new hand (%d)" % c)
	check(main.game.frozen[0] == ChessMove.NO_SQUARE and main.game.frozen[1] == ChessMove.NO_SQUARE and main.board.frozen_marker_count() == 0, "restart: no marks")
	await frames(60)
	check(layout_matches() and main.game.to_fen() == ChessGame.START_FEN, "restart: clean start board")
	check(main.glove_left.idle and main.glove_right.idle, "gloves idle after restart")
	# Перезапуск посреди удара молотком белыми.
	main.load_test_position(POS_HAMMER)
	main.choose_item(HAMMER)
	click_piece(sq("b6"))
	click_piece(sq("a1"))
	click_sq(sq("a8"))
	main.confirm_card_action()
	await frames(8)
	main._unhandled_input(_key(KEY_R))
	await frames(30)
	check(not main.busy and main.game.history.is_empty() and main.board.frozen_marker_count() == 0 and layout_matches(), "restart mid hammer strike -> clean position")


## Ни одна видимая панель, кнопка или строка интерфейса не перекрывает
## клетки доски 6×8, 8×8 и 10×8 — ни в обычном режиме, ни с открытой рукой,
## ни в режиме предмета, ни в просмотре карты.
func test_hud_leaves_board_clickable() -> void:
	var setups := [
		["3k2/1pppp1/6/6/6/6/1PPPP1/3K2 w - - 0 1", "hand"],
		["3k2/1pppp1/6/6/6/6/1PPPP1/3K2 w - - 0 1", "hammer"],
		[ChessGame.START_FEN, "hand"],
		[ChessGame.START_FEN, "hammer"],
		["r4k3r/10/10/10/10/10/10/R4K3R w - - 0 1", "hand"],
		["r4k3r/10/10/10/10/10/10/R4K3R w - - 0 1", "ashtray"],
	]
	for spec in setups:
		main.load_test_position(0)
		main.game.setup(spec[0], [E, S, R], [E, R, R], ChaosGame.full_stock())
		main.board.build_for(main.game)
		main.board.sync_from(main.game)
		main._refresh()
		match spec[1]:
			"hand": main.toggle_hand()
			"hammer": main.choose_item(HAMMER)
			"ashtray": main.choose_item(ASHTRAY)
		await frames(3)
		_check_board_free("%d-wide %s" % [main.game.width, spec[1]])
	# Просмотр «Расширения» 10×8 с панелью подтверждения: настоящие клики через GUI.
	main.load_test_position(POS_EXPAND)
	main.toggle_hand()
	main.choose_card(card_of(E))
	await frames(3)
	_check_board_free("10-wide card preview")
	await click_gui(piece_screen(vsq("a1")))
	check(main.selected == vsq("a1"), "GUI click reaches rook a1 on 10-wide preview")
	await click_gui(square_screen(vsq("z1")))
	check(main.pending != null and main.pending.to == vsq("z1"), "GUI click reaches corner z1 next to white items")
	await click_gui(piece_screen(vsq("h1")))
	await click_gui(square_screen(vsq("i1")))
	check(main.pending != null and main.pending.to == vsq("i1"), "GUI click reaches corner i1 next to black items")
	main.cancel_card_mode()
	# Режим молотка: клик через GUI по цели на дальнем ряду под панелью подтверждения.
	main.load_test_position(POS_HAMMER)
	main.choose_item(HAMMER)
	await frames(2)
	await click_gui(piece_screen(sq("h7")))
	check(main.hammer_target == sq("h7"), "GUI click reaches far-rank target under the action panel")
	main.cancel_card_mode()
	main.load_test_position(0)


func _check_board_free(label: String) -> void:
	var blockers: Array[Control] = main.hud.blocking_controls()
	var bad := []
	for y in main.board.ranks:
		for x in main.board.files:
			var c: Vector3 = main.board.square_to_world(Vector2i(x, y))
			for off in [Vector3.ZERO, Vector3(-0.35, 0, -0.35), Vector3(0.35, 0, 0.35), Vector3(0.35, 0, -0.35), Vector3(-0.35, 0, 0.35)]:
				var p: Vector2 = main.camera.unproject_position(c + off)
				for ctl in blockers:
					if ctl.get_global_rect().has_point(p):
						bad.append("%s@%s by %s" % [main.view_game().square_name(Vector2i(x, y)), off, ctl.name])
	check(bad.is_empty(), "HUD leaves every square clickable (%s): %s" % [label, str(bad.slice(0, 4))])
