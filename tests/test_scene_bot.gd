extends "res://tests/test_scene_match.gd"
## Интеграционные проверки одиночного режима (этап 5): выбор режима,
## перчатки ходят чёрными в первом раунде и сами начинают второй белыми,
## ввод закрыт, пока перчатки думают и ходят, карта и предмет перчаток
## через анимацию, только свой выбор карт между раундами, отложенный ход
## не срабатывает после нового матча и тестовых позиций, итог матча.

const MODE := ChaosMatch.Mode
const OPP := ChaosMatch.Participant.OPPONENT
const PLAYER := ChaosMatch.Participant.PLAYER


func run_async(p_tree: SceneTree) -> void:
	tree = p_tree
	main = load("res://scenes/main.tscn").instantiate()
	main.initial_mode = MODE.VS_GLOVES
	main.bot_seed = 7
	main.bot_min_think_ms = 120
	tree.root.add_child(main)
	await frames(3)
	await test_solo_start()
	await test_gloves_answer_black()
	await test_input_locked_while_thinking()
	await test_round_two_gloves_white()
	await test_glove_item_in_scene()
	await test_glove_card_in_scene()
	await test_pending_decision_discarded()
	await test_match_over_solo()
	await test_mode_select_screen()
	await test_two_players_unchanged()
	main.queue_free()
	await frames(2)


func solo_match(hands: Array = []) -> void:
	main.forced_hands = hands
	main.start_new_match(MODE.VS_GLOVES)
	main.forced_hands = []
	await frames(2)


## Ждёт, пока перчатки выберут и доиграют ход (или пока ход не их).
func wait_gloves(limit_ms := 20000) -> void:
	var start := Time.get_ticks_msec()
	while (main.is_bot_turn() or main.bot_thinking or main.busy) and Time.get_ticks_msec() - start < limit_ms:
		await tree.process_frame
	check(not main.busy and not main.bot_thinking, "gloves finished their move in time")


## Позиция поверх текущего раунда (как в тестах этапа 4).
func set_position(fen: String, w: Array = [], b: Array = []) -> void:
	main.game.setup(fen, w, b, ChaosGame.full_stock())
	main.board.build_for(main.game)
	main.board.sync_from(main.game)
	main._refresh()


func test_solo_start() -> void:
	check(ms().mode == MODE.VS_GLOVES and ms().phase == PH.PLAYING and ms().score == [0, 0], "solo match starts 0:0")
	check(main.hud.player_color == W and not main.board.view_from_black, "round 1: player white, near side")
	check(not main.is_bot_turn() and not main.is_board_locked(), "white to move: the player's turn")
	check(main.hud._info_label.text.contains("Против перчаток"), "mode shown in the info line")
	check(main.hud._info_label.text.contains("F2") and
		main.hud._info_label.get_global_rect().end.x <= main.get_viewport().get_visible_rect().end.x,
		"solo mode controls fit on screen, including the F2 shortcut")


func test_gloves_answer_black() -> void:
	await solo_match()
	await play_clicks("e2e4")
	check(main.game.history.size() == 1, "player's move done")
	await wait_gloves()
	check(main.game.history.size() == 2 and main.game.history[-1].piece < 0, "gloves answered with black by themselves")
	check(main.bot_actions_applied >= 1 and main.active_glove != null, "glove animation carried the move")
	check(layout_matches() and main.game.side_to_move == W and not main.is_board_locked(), "board in sync, player's turn again")


func test_input_locked_while_thinking() -> void:
	await solo_match()
	main.bot_min_think_ms = 100000
	await play_clicks("d2d4")
	await frames(3)
	check(main.bot_thinking and main.is_bot_turn() and main.is_board_locked(), "gloves are thinking, board locked")
	check(main.hud._turn_label.text.contains("перчатки выбирают ход"), "thinking shown in the status line")
	check(main.glove_left.thinking and main.glove_right.thinking, "gloves show the thinking pose")
	var fen: String = main.game.to_fen()
	click_piece(sq("d7"))
	click_sq(sq("d5"))
	main.toggle_hand()
	check(not main.choose_item(ChaosGame.Item.HAMMER) and not main.hand_open, "hand and items closed for the player")
	main._unhandled_input(_key(KEY_M))
	main._unhandled_input(_key(KEY_H))
	check(main.game.to_fen() == fen and main.selected == ChessMove.NO_SQUARE and main.mode == main.Mode.NORMAL, "no input reaches the board while gloves think")
	main.bot_min_think_ms = 120
	await wait_gloves()
	check(main.game.history.size() == 2 and not main.glove_left.thinking, "gloves moved after thinking; pose cleared")


func test_round_two_gloves_white() -> void:
	await solo_match()
	# Мат игрока в один ход (белые), у перчаток остаётся «Расширение».
	set_position("r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 4 4", [ChaosGame.Card.SHRINK], [ChaosGame.Card.EXPAND, ChaosGame.Card.SHRINK])
	await play_clicks("f3f7")
	check(main.game.result == ChessGame.Result.CHECKMATE and ms().phase == PH.ROUND_RESULT and ms().score == [1, 0], "player's mate scores 1:0")
	check(main.is_board_locked() and not main.is_bot_turn(), "round over: no glove move")
	await press("ContinueButton")
	check(ms().phase == PH.CHOOSING and ms().chooser == PLAYER, "solo: straight to the player's own choice (no handoff)")
	var faces: Array = main.overlay.visible_card_faces()
	check(faces.size() == 1 and overlay_text().contains("Перчатки выберут свои карты сами"), "only the player's leftover shown")
	check(not overlay_text().contains("Передайте устройство"), "no handoff screen in solo")
	var before: int = ms().bot_choices_made
	main._unhandled_input(_key(KEY_0))
	await frames(2)
	check(ms().bot_choices_made == before + 1 and ms().last_bot_choice.choice == ChaosMatch.Choice.KEEP_ONE and ms().last_bot_choice.keep_kind == ChaosGame.Card.EXPAND, "gloves kept Expansion by themselves")
	check(ms().round_number == 2 and ms().phase == PH.PLAYING and not main.overlay.is_open(), "round 2 started right after the player's choice")
	check(main.hud.player_color == B and main.board.view_from_black, "round 2: player black, still on the near side")
	check(main.is_bot_turn(), "round 2: gloves are white and start")
	await wait_gloves()
	check(main.game.history.size() == 1 and main.game.history[-1].piece > 0, "gloves opened round 2 with white by themselves")
	check(main.game.hand_kinds(W).has(ChaosGame.Card.EXPAND) or main.game.history[-1].card_kind == ChaosGame.Card.EXPAND, "kept card is in the gloves' hand")
	check(not main.is_bot_turn() and not main.is_board_locked(), "then it is the player's turn")
	check(main.overlay.visible_card_faces().is_empty(), "gloves' cards never shown face up")


func test_glove_item_in_scene() -> void:
	await solo_match()
	await play_clicks("e2e4")
	await wait_gloves()
	# Позиция с «Молотком» для чёрных: b3 скован — Ra1#.
	main.game.setup("r5k1/8/8/8/8/1N6/6PP/7K b - - 0 1", [], [ChaosGame.Card.EXPAND], ChaosGame.full_stock())
	main.game.seed_items(5)
	main.game.set_hammer_candidates(["b3", "g2", "h2"])
	main.board.build_for(main.game)
	main.board.sync_from(main.game)
	var applied: int = main.bot_actions_applied
	await frames(1)
	check(main.bot_thinking, "gloves start thinking on their turn")
	await wait_gloves()
	var last: ChessMove = main.game.history[-1]
	check(main.bot_actions_applied == applied + 1 and main.game.history.size() == 1, "one decision, one history entry")
	check(last.item_kind == ChaosGame.Item.HAMMER and last.item_target_name == "b3" and last.to_name == "a1", "gloves used the hammer on b3, then Ra1")
	check(main.game.item_count(B, ChaosGame.Item.HAMMER) == 1, "one hammer spent")
	check(main.game.result == ChessGame.Result.CHECKMATE and ms().score == [0, 1] and ms().phase == PH.ROUND_RESULT, "hammer mate scored for the gloves")


func test_glove_card_in_scene() -> void:
	await solo_match()
	await play_clicks("e2e4")
	await wait_gloves()
	# «Косой шаг» e2→f1 — мат белым.
	main.game.setup("k7/8/8/8/8/8/4r1PP/4b2K b - - 0 1", [], [ChaosGame.Card.ROOK_STEP], ChaosGame.full_stock())
	main.board.build_for(main.game)
	main.board.sync_from(main.game)
	await wait_gloves()
	var last: ChessMove = main.game.history[-1]
	check(main.game.history.size() == 1 and last.card_kind == ChaosGame.Card.ROOK_STEP and last.to_name == "f1", "gloves played Rook step e2-f1")
	check(main.game.used[B] == 1 and main.game.hand(B).is_empty(), "card confirmed once")
	check(ms().score == [0, 1] and main.game.result == ChessGame.Result.CHECKMATE, "card mate scored")
	check(main.card_prop == null and layout_matches(), "card shown and removed, board in sync")


func test_pending_decision_discarded() -> void:
	# 1. Новый матч, пока решение готово, но не применено.
	await solo_match()
	main.bot_min_think_ms = 100000
	await play_clicks("e2e4")
	var start := Time.get_ticks_msec()
	while not (main.bot_thinking and main.bot.is_done()) and Time.get_ticks_msec() - start < 10000:
		await tree.process_frame
	check(main.bot_thinking and main.bot.is_done(), "decision ready but not applied yet")
	var action: Dictionary = main.bot.decision.duplicate()
	var token: int = main._bot_ctx.token
	main.start_new_match(MODE.VS_GLOVES)
	check(not main.bot_thinking and main.game.history.is_empty(), "new match cancels the pending glove move")
	check(not main.execute_bot_decision(action, token) and main.game.history.is_empty(), "old decision is not applied to the new match")
	check(not GloveBot.apply_action(action, main.game), "rules also reject the old decision")
	# 2. Переход в тестовые позиции (позиция 1 — ход чёрных, как у перчаток).
	await play_clicks("e2e4")
	start = Time.get_ticks_msec()
	while not (main.bot_thinking and main.bot.is_done()) and Time.get_ticks_msec() - start < 10000:
		await tree.process_frame
	action = main.bot.decision.duplicate()
	token = main._bot_ctx.token
	main._unhandled_input(_key(KEY_F2))
	var test_fen: String = main.game.to_fen()
	check(main.sandbox and not main.bot_thinking and not main.is_bot_turn(), "test positions: gloves do not move")
	check(not main.execute_bot_decision(action, token) and main.game.to_fen() == test_fen and main.game.history.is_empty(), "pending move not applied to the test position")
	await frames(5)
	check(main.game.history.is_empty(), "test position stays untouched")
	# 3. Возврат к матчу: перчатки думают заново и ходят в своей партии.
	main.bot_min_think_ms = 120
	main._unhandled_input(_key(KEY_F1))
	check(not main.execute_bot_decision(action, token), "old token stays invalid after return")
	await wait_gloves()
	check(main.game.history.size() == 2 and main.game.history[-1].piece < 0, "gloves move again after returning to the match")
	# 4. Подтверждение «Новый матч» во время раздумий ставит перчаток на паузу.
	main.bot_min_think_ms = 300
	await play_clicks("d2d4")
	await frames(2)
	main._unhandled_input(_key(KEY_R))
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 900:
		await tree.process_frame
	check(main.game.history.size() == 3 and main.overlay.is_confirm_open(), "gloves wait under the dialog")
	main._unhandled_input(_key(KEY_ESCAPE))
	main.bot_min_think_ms = 120
	await wait_gloves()
	check(main.game.history.size() == 4, "after cancel the gloves continue")


func test_match_over_solo() -> void:
	await solo_match()
	ms().set_score(2, 2)
	main._refresh_match_ui()
	# Раунд 5: игрок белыми. Перчатки ставят мат в один ход чёрными.
	await play_clicks("f2f3")
	await wait_gloves()
	set_position("rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2", [], [])
	await wait_gloves()
	check(main.game.result == ChessGame.Result.CHECKMATE and main.game.winner == B, "gloves found the decisive mate")
	check(ms().phase == PH.MATCH_OVER and ms().score == [2, 3] and ms().match_winner == OPP, "gloves win the match 3:2")
	check(overlay_text().contains("Победа перчаток"), "match result shown")
	var tg := button("ToggleVsGloves")
	check(tg != null and tg.button_pressed and main.overlay.selected_mode == MODE.VS_GLOVES, "new match keeps the solo mode preselected")
	await press("NewMatchButton")
	check(ms().phase == PH.PLAYING and ms().score == [0, 0] and ms().mode == MODE.VS_GLOVES, "new solo match 0:0")
	# Победа игрока (раунд 5 при 2:2 — игрок белыми).
	ms().set_score(2, 2)
	main._refresh_match_ui()
	check(main.hud.player_color == W and not ms().is_bot_color(W), "round 5 at 2:2: player white")
	set_position("r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 4 4")
	await play_clicks("f3f7")
	check(ms().phase == PH.MATCH_OVER and ms().match_winner == PLAYER and overlay_text().contains("Победа игрока"), "player wins 3:2")
	# Смена режима на итоге матча: T → два игрока.
	main._unhandled_input(_key(KEY_T))
	main._unhandled_input(_key(KEY_ENTER))
	await frames(2)
	check(ms().mode == MODE.TWO_PLAYERS and ms().phase == PH.PLAYING and ms().score == [0, 0], "mode switched to two players for the new match")


func test_mode_select_screen() -> void:
	main.overlay.open_mode_select(MODE.TWO_PLAYERS)
	await frames(2)
	check(main.overlay.is_mode_select_open() and main.is_board_locked(), "mode screen locks the board")
	check(overlay_text().contains("Против перчаток (1)") and overlay_text().contains("Два игрока (2)"), "both modes offered")
	await press("ModeVsGloves")
	check(not main.overlay.is_mode_select_open() and ms().mode == MODE.VS_GLOVES and ms().round_number == 1, "chosen mode starts a new match")
	main.overlay.open_mode_select(MODE.VS_GLOVES)
	main._unhandled_input(_key(KEY_2))
	await frames(2)
	check(ms().mode == MODE.TWO_PLAYERS and not main.overlay.is_open(), "key 2: two players")
	# R → подтверждение: переключатель режима и «Да, новый матч».
	main._unhandled_input(_key(KEY_R))
	main._unhandled_input(_key(KEY_G))
	await frames(2)
	await press("ConfirmYes")
	check(ms().mode == MODE.VS_GLOVES and ms().score == [0, 0], "confirmation can switch to solo")


func test_two_players_unchanged() -> void:
	main.start_new_match(MODE.TWO_PLAYERS)
	await frames(2)
	await play_clicks("e2e4")
	await frames(30)
	check(main.game.history.size() == 1 and not main.bot_thinking and not main.is_bot_turn(), "two players: nobody moves for black")
	await play_clicks("e7e5")
	check(main.game.history.size() == 2, "second human moves black")
	await fresh_match()
	await fool_mate_clicks()
	main.continue_after_result()
	check(ms().phase == PH.HANDOFF and ms().bot_choices_made == 0, "two players: handoff screens kept")
	main.confirm_handoff()
	main.choose_redraw()
	check(ms().phase == PH.HANDOFF and ms().chooser == OPP, "second human chooses their cards")
	main.confirm_handoff()
	main.choose_redraw()
	check(ms().round_number == 2 and main.hud.player_color == B and not main.is_bot_turn(), "two players: colors swap, no glove AI")
