extends "res://tests/test_scene_items.gd"
## Интеграционные проверки сцены для матча до трёх матов (этап 4):
## счёт на экране, ровно одно очко за мат, экраны между раундами, закрытая
## передача и выбор карт, блокировка доски, следующий раунд с чистым
## столом, R с подтверждением, итог матча и отдельный режим тестовых позиций.

const PH := ChaosMatch.Phase
const W := ChessGame.WHITE
const B := ChessGame.BLACK


func run_async(p_tree: SceneTree) -> void:
	tree = p_tree
	main = load("res://scenes/main.tscn").instantiate()
	main.initial_mode = ChaosMatch.Mode.TWO_PLAYERS  # этапы 1–4: локальная игра вдвоём
	tree.root.add_child(main)
	await frames(3)
	await test_starts_as_match()
	await test_mate_scores_once_in_scene()
	await test_handoff_and_choice_hide_hands()
	await test_next_round_restores_table()
	await test_r_confirmation()
	await test_match_over_at_two_all()
	await test_draw_at_two_all_in_scene()
	await test_test_positions_are_separate()
	main.queue_free()
	await frames(2)


func ms() -> ChaosMatch:
	return main.match_state


func overlay_text() -> String:
	return main.overlay.visible_texts()


func card_names_in(text: String) -> Array:
	var out := []
	for k in ChaosGame.CARD_NAMES:
		if text.contains(ChaosGame.CARD_NAMES[k]):
			out.append(ChaosGame.CARD_NAMES[k])
	return out


## Новый матч с явными руками первого раунда.
func fresh_match(hands: Array = []) -> void:
	main.forced_hands = hands
	main.start_new_match()
	main.forced_hands = []
	await frames(2)


## Мат перчаткой кликами: f2f3 e7e5 g2g4 d8h4.
func fool_mate_clicks() -> void:
	await play_clicks("f2f3 e7e5 g2g4 d8h4")


func button(path: String) -> Button:
	return main.overlay.find_child(path, true, false) as Button


func press(path: String) -> void:
	var b := button(path)
	check(b != null and b.is_visible_in_tree(), "button %s visible" % path)
	if b != null:
		await click_gui(b.get_global_rect().get_center())


func test_starts_as_match() -> void:
	check(not main.sandbox and ms().phase == PH.PLAYING and ms().score == [0, 0] and ms().round_number == 1, "scene starts a match 0:0, round 1")
	check(main.hud.match_line().contains("раунд 1") and main.hud.match_line().contains("Игрок 0 : 0 Перчатки"), "score and round shown during play")
	check(main.game.to_fen() == ChessGame.START_FEN and main.game.hand(W).size() == 3 and main.game.hand(B).size() == 3, "match round: start position, 3 cards each")
	check(not main.overlay.is_open() and not main.is_board_locked(), "board open while playing")


func test_mate_scores_once_in_scene() -> void:
	await fresh_match()
	await play_clicks("f2f3 e7e5 g2g4")
	click_piece(sq("d8"))
	click_sq(sq("h4"))
	await frames(10)
	check(main.busy and ms().phase == PH.PLAYING and ms().score == [0, 0], "no point while the mating move animates")
	await wait_animation()
	check(ms().phase == PH.ROUND_RESULT and ms().score == [0, 1] and ms().points_awarded == 1, "mate: one point to the gloves")
	check(main.overlay.shown_phase == PH.ROUND_RESULT and overlay_text().contains("Игрок 0 : 1 Перчатки"), "result screen shows the score")
	check(overlay_text().contains("Мат") and overlay_text().contains("+1 очко: перчаткам"), "result screen names the winner")
	check(not main.hud._result_panel.visible, "single-round result panel is not used in the match")
	check(main.hud.match_line().contains("Игрок 0 : 1 Перчатки"), "score panel updated")
	# Повторы: завершение анимации, обновление интерфейса, клики по доске.
	main._finish_move()
	main._sync_match()
	main._refresh()
	main._refresh_match_ui()
	click_piece(sq("e2"))
	await click_gui(square_screen(sq("e4")))
	check(ms().score == [0, 1] and ms().points_awarded == 1, "repeats do not add points")
	check(main.selected == ChessMove.NO_SQUARE and main.is_board_locked(), "board locked on the result screen")
	main.toggle_hand()
	check(not main.choose_item(HAMMER) and not main.hand_open, "hand and items locked between rounds")
	# Двойной клик по «К выбору карт».
	var cont := button("ContinueButton")
	var at := cont.get_global_rect().get_center()
	await click_gui(at)
	await click_gui(at)
	check(ms().phase == PH.HANDOFF and ms().chooser == W, "double click: one step to white's handoff")


func test_handoff_and_choice_hide_hands() -> void:
	await fresh_match([[E, S, R], [R, R, E]])
	await fool_mate_clicks()
	var left_w: Array = ms().leftover[W].duplicate(true)
	var left_b: Array = ms().leftover[B].duplicate(true)
	main._unhandled_input(_key(KEY_ENTER))
	check(ms().phase == PH.HANDOFF, "Enter: result -> handoff")
	await frames(2)
	# Закрытая передача белым: ни одной руки, ни одного названия карты.
	check(not main.hud.visible and main.overlay._cover.visible, "handoff: table covered, HUD hidden")
	check(main.overlay.visible_card_faces().is_empty() and main.hud.visible_card_faces().is_empty(), "handoff: no face-up cards")
	check(card_names_in(overlay_text()).is_empty(), "handoff: no card names")
	check(overlay_text().contains("Передайте устройство: игроку") and overlay_text().contains("чёрные"),
		"handoff tells the player about the switch to black")
	await press("ReadyButton")
	check(ms().phase == PH.CHOOSING and ms().chooser == W, "white confirmed ready")
	await frames(2)
	var faces: Array = main.overlay.visible_card_faces()
	var face_ids := []
	for f in faces:
		face_ids.append(f.card_id)
	check(faces.size() == 3 and face_ids == [left_w[0].id, left_w[1].id, left_w[2].id], "only white's leftover is revealed")
	check(main.overlay.keep_buttons.size() == 3 and main.overlay.redraw_button != null, "keep and redraw options shown")
	# Белые оставляют «Косой шаг» (третья карта) кликом; двойной клик.
	var keep_btn: Button = main.overlay.keep_buttons[left_w[2].id]
	var at := keep_btn.get_global_rect().get_center()
	await click_gui(at)
	await click_gui(at)
	check(ms().has_chosen(W) and ms().choices[W].keep_kind == R, "white's choice recorded once")
	check(ms().phase == PH.HANDOFF and ms().chooser == B, "next: closed handoff to the gloves")
	await frames(2)
	var t := overlay_text()
	check(card_names_in(t).is_empty() and main.overlay.visible_card_faces().is_empty(), "black's handoff: white's cards gone")
	check(not t.contains("Оставить") and not t.contains("Сбросить") and not t.contains("Косой"), "black's handoff: white's choice not shown")
	check(t.contains("перчаткам"), "handoff to the gloves")
	check(main.game.hand(W).size() == 3 and ms().round_hands[W] == [E, S, R], "nothing dealt after one choice")
	main._unhandled_input(_key(KEY_SPACE))
	await frames(2)
	face_ids.clear()
	for f in main.overlay.visible_card_faces():
		face_ids.append(f.card_id)
	check(face_ids == [left_b[0].id, left_b[1].id, left_b[2].id], "black sees only black's leftover")
	check(not overlay_text().contains("Игрок (чёрные)"), "the opponent's screen omits the first participant's choice")
	# Чёрные: сброс всего, двойное подтверждение клавишей 0.
	main._unhandled_input(_key(KEY_0))
	main._unhandled_input(_key(KEY_0))
	await frames(2)
	check(ms().phase == PH.PLAYING and ms().round_number == 2 and not main.overlay.is_open(), "round 2 starts after both choices")
	check(main.game.hand(W).size() == 3 and main.game.hand(B).size() == 3, "3 cards each, no extras")
	check(ms().drawn_counts == [2, 3] and main.hud._deal_backs.size() == 5,
		"the deck deals only the new cards after keeping one and redrawing the other hand")
	check(main.game.hand(B)[0].kind == R, "the player's kept Rook step follows them to black")
	check(main.hud.visible and main.hud.open_hand == -1 and main.hud.visible_card_faces().is_empty(), "round 2 starts with closed hands")
	check(card_names_in(overlay_text()).is_empty(), "no card names left on the match screens")
	check(main.hud.match_line().contains("раунд 2") and main.hud.match_line().contains("0 : 1"), "round 2 and 0:1 shown")
	check(main.board.view_from_black and main.hud.player_color == B
		and main.board.square_to_world(sq("h8")).z > 0 and main.board.square_to_world(sq("h8")).x < 0,
		"black's home rank is nearest the player and coordinates face the camera")
	check(main.hud._hand_titles[0].text == "Чёрные" and main.hud._hand_titles[1].text == "Белые — перчатки",
		"HUD keeps participant panels in place and shows their new colors")
	await click_gui(piece_screen(sq("e2")))
	await click_gui(square_screen(sq("e4")))
	check(main.busy and main.active_glove == main.glove_left and not main.glove_left.idle,
		"opponent moves white with the glove on the correct side of the flipped board")
	await wait_animation()
	main.toggle_hand()
	check(main.hud.open_hand == B and main.hud.visible_card_faces()[0].kind == R,
		"only the player's retained black hand opens on their turn")
	await click_gui(piece_screen(sq("e7")))
	await click_gui(square_screen(sq("e5")))
	check(main.busy and main.glove_left.idle and main.glove_right.idle,
		"the player's move with black leaves both gloves idle")
	await wait_animation()
	check(layout_matches(), "round 2's displayed position matches the game")


func test_next_round_restores_table() -> void:
	await fresh_match([[S, S, S], [E, R, R]])
	await play_clicks("f2f3")
	main.toggle_hand()
	check(main.choose_card(card_of(E)), "black picks Expand")
	click_piece(vsq("e7"))
	click_sq(vsq("e5"))
	check(main.confirm_card_action(), "black expands with e7e5")
	await wait_animation()
	await play_vclicks("g2g4")
	main.game.set_hammer_candidates(["b1", "g1", "c1"])
	check(main.choose_item(HAMMER), "black picks the hammer")
	click_piece(vsq("b1"))
	click_piece(vsq("d8"))
	click_sq(vsq("h4"))
	check(main.confirm_card_action(), "hammer on b1 + d8h4")
	await wait_animation()
	var g: ChaosGame = main.game
	check(g.result == ChessGame.Result.CHECKMATE and g.width == 10 and g.frozen[W] != ChessMove.NO_SQUARE, "mate on 10x8 with an active hammer mark")
	check(ms().score == [0, 1], "mate after card and hammer scores")
	main.continue_after_result()
	main.confirm_handoff()
	main.choose_redraw()
	main.confirm_handoff()
	main.choose_redraw()
	await frames(30)
	g = main.game
	check(ms().round_number == 2 and g.to_fen() == ChessGame.START_FEN and g.width == 8 and main.board.files == 8, "next round: classic 8x8")
	check(g.frozen[W] == ChessMove.NO_SQUARE and g.frozen[B] == ChessMove.NO_SQUARE and main.board.frozen_marker_count() == 0, "next round: hammer removed")
	check(g.used == [0, 0] and g.history.is_empty(), "next round: 2 activations, no history")
	for c in [W, B]:
		check(g.item_count(c, HAMMER) == 2 and g.item_count(c, ASHTRAY) == 2, "next round: 2+2 items (%d)" % c)
	check(layout_matches() and main.glove_left.idle and main.glove_right.idle, "next round: clean layout, gloves at rest")
	await play_clicks("e2e4")
	check(g.history.size() == 1, "next round is playable")


func test_r_confirmation() -> void:
	await fresh_match()
	await play_clicks("e2e4 e7e5")
	ms().score = [1, 0]
	main._refresh_match_ui()
	var fen: String = main.game.to_fen()
	main._unhandled_input(_key(KEY_R))
	check(main.overlay.is_confirm_open() and main.is_board_locked(), "R opens new match confirmation")
	check(main.game.to_fen() == fen and ms().score == [1, 0], "nothing reset yet")
	click_piece(sq("g1"))
	main._unhandled_input(_key(KEY_ENTER))
	check(main.selected == ChessMove.NO_SQUARE and main.overlay.is_confirm_open(), "board and Enter locked under the dialog")
	main._unhandled_input(_key(KEY_ESCAPE))
	check(not main.overlay.is_confirm_open() and main.game.to_fen() == fen and ms().score == [1, 0] and ms().phase == PH.PLAYING, "cancel returns to the same state")
	click_piece(sq("g1"))
	check(main.targets.size() == 3, "play continues after cancel")
	main._deselect()
	# Подтверждение кнопкой.
	main._unhandled_input(_key(KEY_R))
	await frames(2)
	await press("ConfirmYes")
	check(ms().score == [0, 0] and ms().round_number == 1 and main.game.history.is_empty(), "confirm: new match 0:0")
	check(main.game.hand(W).size() == 3 and main.game.hand(B).size() == 3, "confirm: fresh deal")
	# Отмена во время экрана выбора возвращает тот же экран.
	await fool_mate_clicks()
	main.continue_after_result()
	main.confirm_handoff()
	main._unhandled_input(_key(KEY_R))
	main._unhandled_input(_key(KEY_1))
	check(ms().phase == PH.CHOOSING and not ms().has_chosen(W), "choice keys locked under the dialog")
	await frames(2)
	await press("ConfirmNo")
	check(ms().phase == PH.CHOOSING and main.overlay.shown_phase == PH.CHOOSING and ms().score == [0, 1], "cancel keeps the choice screen")


func test_match_over_at_two_all() -> void:
	await fresh_match()
	ms().set_score(2, 2)
	main._refresh_match_ui()
	check(main.hud.match_line().contains("раунд 5") and main.hud.match_line().contains("2 : 2"), "2:2 shown")
	await fool_mate_clicks()
	check(ms().phase == PH.MATCH_OVER and ms().score == [2, 3] and ms().match_winner == B, "decisive mate at 2:2 ends the match")
	check(overlay_text().contains("Победа перчаток") and overlay_text().contains("Игрок 2 : 3 Перчатки"), "winner and final score shown")
	var nm := button("NewMatchButton")
	check(nm != null and nm.is_visible_in_tree(), "New match button shown")
	check(main.overlay.keep_buttons.is_empty() and button("ContinueButton") == null, "no card choice after the match")
	main._sync_match()
	main._refresh_match_ui()
	check(ms().score == [2, 3], "final score not changed by refreshes")
	await press("NewMatchButton")
	check(ms().phase == PH.PLAYING and ms().score == [0, 0] and ms().round_number == 1, "New match resets the score")
	check(main.game.to_fen() == ChessGame.START_FEN and main.game.hand(W).size() == 3 and main.game.hand(B).size() == 3, "New match: start position and new cards")
	check(main.hud.match_line().contains("0 : 0") and not main.overlay.is_open(), "New match: 0:0 shown, screens closed")


func test_draw_at_two_all_in_scene() -> void:
	await fresh_match()
	ms().set_score(2, 2)
	main.game.load_fen("7k/8/6Q1/8/8/8/8/K7 w - - 0 1")
	main.game.hands = [[], []]
	main.board.sync_from(main.game)
	await play_clicks("g6f7")
	check(main.game.result == ChessGame.Result.STALEMATE and ms().phase == PH.ROUND_RESULT, "stalemate at 2:2 ends the round")
	check(ms().score == [2, 2] and ms().match_winner == -1, "draw at 2:2 keeps 2:2")
	check(overlay_text().contains("Ничья") and overlay_text().contains("Игрок 2 : 2 Перчатки"), "draw and score shown")
	main.continue_after_result()
	main.confirm_handoff()
	check(main.overlay.redraw_button != null and main.overlay.keep_buttons.is_empty(), "empty hand: only the draw-3 option")
	main._unhandled_input(_key(KEY_ENTER))
	main.confirm_handoff()
	main._unhandled_input(_key(KEY_ENTER))
	await frames(2)
	check(ms().round_number == 6 and ms().score == [2, 2] and main.game.hand(W).size() == 3 and main.game.hand(B).size() == 3, "round 6 at 2:2 with 3 new cards each")
	check(main.board.view_from_black and main.hud.player_color == B, "a drawn round also swaps colors")


func test_test_positions_are_separate() -> void:
	await fresh_match()
	await play_clicks("e2e4")
	ms().score = [1, 0]
	main._refresh_match_ui()
	var fen: String = main.game.to_fen()
	main._unhandled_input(_key(KEY_F2))
	check(main.sandbox and main.position_index == 1, "F2 opens test positions")
	check(main.hud.match_line().contains("вне матча"), "test mode labelled")
	await play_clicks("d8h4")
	check(main.game.result == ChessGame.Result.CHECKMATE and main.hud._result_panel.visible, "test mate shows the single-round panel")
	check(ms().score == [1, 0] and ms().phase == PH.PLAYING and not main.overlay.is_open(), "test mate does not change the match")
	main._unhandled_input(_key(KEY_R))
	check(not main.overlay.is_confirm_open() and main.game.history.is_empty(), "R in test mode restarts the position")
	main.load_test_position(2)
	await play_clicks("f3f7")
	check(ms().score == [1, 0], "white's test mate does not score either")
	main._unhandled_input(_key(KEY_F1))
	check(not main.sandbox and main.game.to_fen() == fen and ms().score == [1, 0] and ms().round_number == 1, "F1 returns to the same match state")
	check(main.game.side_to_move == B and layout_matches(), "match board restored")
	await play_clicks("e7e5")
	check(main.game.history.size() == 2, "match continues")
	# Раскрытая рука прячется при уходе в тесты.
	await fresh_match()
	await fool_mate_clicks()
	main.continue_after_result()
	main.confirm_handoff()
	main._unhandled_input(_key(KEY_F2))
	check(main.sandbox and not main.overlay.is_open() and main.overlay.visible_card_faces().is_empty(), "test mode closes the choice screen")
	main._unhandled_input(_key(KEY_F1))
	await frames(2)
	check(ms().phase == PH.HANDOFF and main.overlay.visible_card_faces().is_empty() and ms().score == [0, 1], "back in the match: closed handoff again")
	# Итог матча, начатого в тестовом режиме, засчитывается после возвращения.
	await fresh_match()
	await play_clicks("f2f3 e7e5 g2g4")
	click_piece(sq("d8"))
	click_sq(sq("h4"))
	await frames(5)
	main.load_test_position(3)
	check(ms().score == [0, 0], "mate interrupted by F2 not scored yet")
	main.return_to_match()
	check(ms().score == [0, 1] and ms().phase == PH.ROUND_RESULT, "scored once on return")
	main.return_to_match()
	main._sync_match()
	check(ms().score == [0, 1], "still once")
	await fresh_match()
