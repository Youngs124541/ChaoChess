extends "res://tests/test_items.gd"
## Тесты матча до трёх матов (этап 4) без сцены: счёт, ровно одно очко
## за раунд, ничьи, решающий мат и ничья при 2:2, выбор и перенос карт,
## пустая рука, дубликаты, сыгранные и сожжённые карты, двойные
## подтверждения, скрытие рук, восстановление раунда и новый матч.

const PH := ChaosMatch.Phase
const STALEMATE_IN_1 := "7k/8/6Q1/8/8/8/8/K7 w - - 0 1"


func new_match(seed := 1, hands: Array = []) -> ChaosMatch:
	var m := ChaosMatch.new()
	m.seed_deal(seed)
	m.new_match(hands)
	return m


## Партия раунда матча (как в сцене) с воспроизводимыми предметами.
func round_game(m: ChaosMatch, item_seed := 1) -> ChaosGame:
	var g := ChaosGame.new()
	if not m.setup_round(g):
		check(false, "round setup accepted")
	g.seed_items(item_seed)
	return g


## Мат перчаткой: f2f3 e7e5 g2g4 d8h4.
func fool_mate(g: ChaosGame) -> void:
	check(play(g, "f2f3 e7e5 g2g4 d8h4") and g.result == ChessGame.Result.CHECKMATE and g.winner == B, "fool's mate by the gloves")


## Пат: позиция задаётся поверх раунда, затем g6f7.
func stalemate(g: ChaosGame) -> void:
	g.setup(STALEMATE_IN_1, g.hand_kinds(W), g.hand_kinds(B), ChaosGame.full_stock())
	g.hands = [[], []]
	check(play(g, "g6f7") and g.result == ChessGame.Result.STALEMATE, "stalemate reached")


func kinds_of(cards: Array) -> Array:
	var out := []
	for c in cards:
		out.append(c.kind)
	return out


func ids_of(cards: Array) -> Array:
	var out := []
	for c in cards:
		out.append(c.id)
	return out


## Проходит экраны между раундами: оба выбирают сброс (или указанное).
func finish_choices(m: ChaosMatch, white_keep := -1, black_keep := -1) -> void:
	check(m.begin_handoff(), "handoff starts")
	for keep in [white_keep, black_keep]:
		check(m.confirm_ready(), "ready confirmed")
		if keep >= 0:
			check(m.choose_keep(keep), "keep accepted")
		else:
			check(m.choose_redraw(), "redraw accepted")


func run() -> void:
	test_new_match_state()
	test_mate_scores_once()
	test_draws_keep_score()
	test_mate_after_card_and_hammer()
	test_decisive_mate_at_two_all()
	test_draw_at_two_all()
	test_keep_one_draw_two()
	test_full_exchange()
	test_empty_hand()
	test_duplicates()
	test_played_and_burned_not_carried()
	test_double_confirmations()
	test_hidden_between_players()
	test_next_round_restores()
	test_new_match_resets()
	test_phase_guards()


func test_new_match_state() -> void:
	var m := new_match()
	check(m.phase == PH.PLAYING and m.score == [0, 0] and m.round_number == 1 and m.match_winner == -1, "match starts 0:0, round 1")
	check(m.round_hands[0].size() == 3 and m.round_hands[1].size() == 3, "first deal: 3 cards each")
	var g := round_game(m)
	check(g.to_fen() == START and g.width == 8 and g.side_to_move == W, "classic 8x8, white first")
	check(g.hand(W).size() == 3 and g.hand(B).size() == 3 and g.used == [0, 0], "3 cards and 2 activations each")
	for c in [W, B]:
		check(g.item_count(c, HAMMER) == 2 and g.item_count(c, ASHTRAY) == 2, "2 hammers and 2 ashtrays (%d)" % c)
	var forced := new_match(1, [[E, S, R], [R, R, E]])
	check(forced.round_hands == [[E, S, R], [R, R, E]], "explicit first hands")


func test_mate_scores_once() -> void:
	var m := new_match()
	var g := round_game(m)
	check(not m.record_result(g), "ongoing round gives nothing")
	fool_mate(g)
	check(m.record_result(g), "mate recorded")
	check(m.score == [0, 1] and m.points_awarded == 1 and m.phase == PH.ROUND_RESULT, "mate gives exactly one point to the winner")
	# Повторные вызовы: клик, завершение анимации, обновление интерфейса.
	for i in 3:
		check(not m.record_result(g), "repeat record refused (%d)" % i)
	check(m.score == [0, 1] and m.points_awarded == 1, "score unchanged after repeats")
	check(m.last_result.winner == B and m.last_result.result == ChessGame.Result.CHECKMATE and m.last_result.round == 1, "last result stored")
	# Тот же раунд не засчитывается и после перехода по экранам.
	finish_choices(m)
	check(not m.record_result(g), "old round's game is not scored again in the next round")
	check(m.score == [0, 1] and m.round_number == 2, "still 0:1 in round 2")
	# Мат белыми во втором раунде.
	var g2 := round_game(m)
	check(play(g2, "e2e4 e7e5 f1c4 b8c6 d1h5 g8f6 h5f7"), "scholar's mate")
	check(m.record_result(g2) and m.score == [0, 2] and m.points_awarded == 2,
		"the opponent also scores when playing white in round 2")
	finish_choices(m)
	check(m.color_for(ChaosMatch.Participant.PLAYER) == W, "the player returns to white in round 3")


func test_draws_keep_score() -> void:
	var m := new_match()
	m.set_score(1, 0)
	var g := round_game(m)
	stalemate(g)
	check(m.record_result(g) and m.score == [1, 0] and m.points_awarded == 0, "stalemate: no points")
	check(m.phase == PH.ROUND_RESULT and m.last_result.winner == -1, "draw ends the round")
	check(not m.record_result(g), "draw recorded once")
	for fen_moves in [["4k3/8/8/8/8/8/8/R3K3 w - - 99 80", "a1a2", ChessGame.Result.FIFTY_MOVE_RULE],
			["4k3/8/8/8/8/8/3r4/4K3 w - - 0 1", "e1d2", ChessGame.Result.DEAD_POSITION],
			["r3k3/8/8/8/8/8/8/4K1N1 w - - 0 1", "g1f3 e8d8 f3g1 d8e8 g1f3 e8d8 f3g1 d8e8", ChessGame.Result.THREEFOLD_REPETITION]]:
		var mm := new_match()
		mm.set_score(1, 1)
		var gg := ChaosGame.new()
		gg.setup(fen_moves[0], [], [], ChaosGame.full_stock())
		check(play(gg, fen_moves[1]) and gg.result == fen_moves[2], "draw kind %d reached" % fen_moves[2])
		check(mm.record_result(gg) and mm.score == [1, 1] and mm.phase == PH.ROUND_RESULT, "draw kind %d keeps 1:1" % fen_moves[2])


func test_mate_after_card_and_hammer() -> void:
	# Мат после «Расширения»: чёрные расширяют доску ходом e7e5, затем мат.
	var m := new_match(1, [[S, S, S], [E, R, R]])
	var g := round_game(m)
	check(play(g, "f2f3") and resize(g, E, "e7e5") and g.width == 10, "black expands")
	check(play(g, "g2g4 d8h4") and g.result == ChessGame.Result.CHECKMATE, "mate on 10x8")
	check(m.record_result(g) and m.score == [0, 1], "mate after a card scores")
	# Мат «Молотком» (позиция 14): конь b6 скован, ладья a8.
	var m2 := new_match()
	var g2 := ChaosGame.new()
	g2.setup("7k/6pp/1n6/8/8/8/8/R5K1 w - - 0 1", [], [], ChaosGame.full_stock())
	g2.set_hammer_candidates(["b6", "g7", "h7"])
	check(hammer(g2, "b6", "a1a8") and g2.result == ChessGame.Result.CHECKMATE and g2.winner == W, "hammer mate")
	check(m2.record_result(g2) and m2.score == [1, 0], "mate after hammer scores")


func test_decisive_mate_at_two_all() -> void:
	var m := new_match()
	m.set_score(2, 2)
	check(m.round_number == 5, "2:2 is round 5")
	var g := round_game(m)
	fool_mate(g)
	check(m.record_result(g), "decisive mate recorded")
	check(m.score == [2, 3] and m.phase == PH.MATCH_OVER and m.match_winner == B, "third point ends the match")
	check(not m.begin_handoff() and not m.confirm_ready() and not m.choose_redraw(), "no card choice after the match")
	check(not m.record_result(g) and m.score == [2, 3], "final score fixed")
	# Белые набирают третье очко.
	var w := new_match()
	w.set_score(2, 2)
	var g2 := round_game(w)
	check(play(g2, "e2e4 e7e5 f1c4 b8c6 d1h5 g8f6 h5f7") and w.record_result(g2), "white mate at 2:2")
	check(w.score == [3, 2] and w.match_winner == W and w.phase == PH.MATCH_OVER, "white wins 3:2")
	# Ровно третье очко, а не раньше.
	var e := new_match()
	e.set_score(2, 1)
	var g3 := round_game(e)
	check(play(g3, "e2e4 e7e5 f1c4 b8c6 d1h5 g8f6 h5f7"), "the opponent mates as white at 2:1")
	check(e.record_result(g3) and e.score == [2, 2] and e.phase == PH.ROUND_RESULT, "2:1 -> 2:2 is not the end")


func test_draw_at_two_all() -> void:
	var m := new_match()
	m.set_score(2, 2)
	var g := round_game(m)
	stalemate(g)
	check(m.record_result(g) and m.score == [2, 2] and m.phase == PH.ROUND_RESULT and m.match_winner == -1, "draw at 2:2 keeps 2:2")
	finish_choices(m)
	check(m.phase == PH.PLAYING and m.round_number == 6 and m.score == [2, 2], "next round at 2:2")
	var g2 := round_game(m)
	fool_mate(g2)
	check(m.record_result(g2) and m.phase == PH.MATCH_OVER and m.score == [3, 2]
		and m.match_winner == ChaosMatch.Participant.PLAYER, "the player wins as black after a drawn round")


func test_keep_one_draw_two() -> void:
	var m := new_match(5, [[E, S, R], [R, R, E]])
	var g := round_game(m)
	fool_mate(g)
	m.record_result(g)
	check(kinds_of(m.leftover[W]) == [E, S, R] and kinds_of(m.leftover[B]) == [R, R, E], "leftover = unplayed hands")
	check(m.begin_handoff() and m.confirm_ready(), "white reveals")
	var keep_id: int = m.leftover[W][2].id
	# Ожидаемый добор: тот же генератор, белые 2 карты, затем чёрные 2.
	var ref := RandomNumberGenerator.new()
	ref.seed = m.rng.seed
	ref.state = m.rng.state
	var white_new := ChaosGame.draw_kinds(ref, 2)
	var black_new := ChaosGame.draw_kinds(ref, 2)
	check(m.choose_keep(keep_id), "white keeps Rook step")
	check(m.round_hands == [[E, S, R], [R, R, E]], "nothing dealt before both confirmations")
	check(m.confirm_ready() and m.choose_keep(m.leftover[B][2].id), "black keeps Expand")
	check(m.phase == PH.PLAYING and m.round_number == 2, "round 2 starts after both choices")
	check(m.round_hands[W] == [R] + white_new and m.round_hands[B] == [E] + black_new, "kept card + 2 new from the phase-2 pool")
	var g2 := round_game(m)
	check(g2.hand(B).size() == 3 and g2.hand(B)[0].kind == R and g2.hand(W)[0].kind == E,
		"kept cards follow each participant to the new color")


func test_full_exchange() -> void:
	var m := new_match(9, [[E, E, S], [S, S, S]])
	var g := round_game(m)
	fool_mate(g)
	m.record_result(g)
	m.begin_handoff()
	var ref := RandomNumberGenerator.new()
	ref.seed = m.rng.seed
	ref.state = m.rng.state
	var white_new := ChaosGame.draw_kinds(ref, 3)
	var black_new := ChaosGame.draw_kinds(ref, 3)
	check(m.confirm_ready() and m.choose_redraw() and m.confirm_ready() and m.choose_redraw(), "both exchange")
	check(m.round_hands == [white_new, black_new], "full exchange: 3 new cards each")
	for c in [W, B]:
		for k in m.round_hands[c]:
			check(k in ChaosGame.CARD_KINDS, "drawn kind from the pool")
	# Смешанный выбор: белые сбрасывают, чёрные оставляют.
	var m2 := new_match(3, [[E, S, R], [S, R, E]])
	var g2 := round_game(m2)
	fool_mate(g2)
	m2.record_result(g2)
	finish_choices(m2, -1, m2.leftover[B][0].id)
	check(m2.round_hands[W].size() == 3 and m2.round_hands[B].size() == 3 and m2.round_hands[B][0] == S, "mixed choices: 3 + (1 + 2)")


func test_empty_hand() -> void:
	var m := new_match(2, [[R, R], [E]])
	var g := round_game(m)
	g.hands = [[], []]
	fool_mate(g)
	m.record_result(g)
	check(m.leftover == [[], []], "empty leftovers")
	m.begin_handoff()
	check(m.confirm_ready() and m.visible_hand(W).is_empty(), "empty hand revealed as empty")
	check(not m.choose_keep(1) and not m.choose_keep(-1) and m.phase == PH.CHOOSING, "nothing to keep from an empty hand")
	check(m.choose_redraw() and m.confirm_ready() and m.choose_redraw(), "empty hands confirm drawing 3")
	check(m.round_hands[W].size() == 3 and m.round_hands[B].size() == 3, "3 cards each after empty hands")


func test_duplicates() -> void:
	# Остаток из одинаковых карт: можно оставить любую копию.
	var m := new_match(1, [[E, E, E], [R, R, R]])
	var g := round_game(m)
	fool_mate(g)
	m.record_result(g)
	finish_choices(m, m.leftover[W][1].id, m.leftover[B][0].id)
	check(m.round_hands[W][0] == E and m.round_hands[B][0] == R, "a duplicate copy can be kept")
	# Добор допускает повторы: среди 200 раздач есть руки с повторами, и иногда
	# новая карта повторяет оставленную.
	var dup_in_draw := 0
	var dup_with_kept := 0
	for seed in 200:
		var mm := new_match(seed, [[E, S, R], [E, S, R]])
		var gg := round_game(mm)
		play(gg, "f2f3 e7e5 g2g4 d8h4")
		mm.record_result(gg)
		mm.begin_handoff()
		mm.confirm_ready()
		mm.choose_keep(mm.leftover[W][0].id)
		mm.confirm_ready()
		mm.choose_redraw()
		var w: Array = mm.round_hands[W]
		var b: Array = mm.round_hands[B]
		if b[0] == b[1] or b[1] == b[2] or b[0] == b[2]:
			dup_in_draw += 1
		if w[0] in [w[1], w[2]]:
			dup_with_kept += 1
	check(dup_in_draw > 0 and dup_with_kept > 0, "duplicates allowed (%d, %d)" % [dup_in_draw, dup_with_kept])


func test_played_and_burned_not_carried() -> void:
	var m := new_match(1, [[E, S, R], [S, S, S]])
	var g := round_game(m, 7)
	var played := card(g, E, W)
	var before := ids_of(g.hand(W))
	check(resize(g, E, "f2f3"), "white plays Expand")
	check(ashtray(g, "e7e5"), "black burns a white card")
	var after := ids_of(g.hand(W))
	check(after.size() == 1, "white keeps one card after play + burn")
	var burned := -1
	for id in before:
		if id != played and id not in after:
			burned = id
	check(burned > 0, "a burned card is identified")
	check(play(g, "g2g4 d8h4") and g.result == ChessGame.Result.CHECKMATE, "mate after play and burn")
	m.record_result(g)
	var left := ids_of(m.leftover[W])
	check(left == after and played not in left and burned not in left, "played and burned cards are not in the leftover")
	m.begin_handoff()
	m.confirm_ready()
	check(not m.choose_keep(played), "played card cannot be kept")
	check(not m.choose_keep(burned), "burned card cannot be kept")
	check(m.phase == PH.CHOOSING and not m.has_chosen(W), "refused keeps change nothing")
	check(m.choose_keep(after[0]), "remaining card can be kept")


func test_double_confirmations() -> void:
	var m := new_match(4, [[E, S, R], [R, R, E]])
	var g := round_game(m)
	fool_mate(g)
	m.record_result(g)
	check(m.begin_handoff() and not m.begin_handoff(), "handoff once")
	check(m.confirm_ready() and not m.confirm_ready(), "ready once")
	var keep: int = m.leftover[W][0].id
	check(m.choose_keep(keep), "white chooses")
	check(not m.choose_keep(keep) and not m.choose_redraw(), "white cannot choose again (black's handoff now)")
	check(m.has_chosen(W) and m.chooser == B and m.phase == PH.HANDOFF, "black's turn to receive the device")
	check(m.confirm_ready(), "black ready")
	check(not m.choose_keep(keep), "black cannot keep white's card")
	check(m.choose_redraw(), "black chooses")
	check(not m.choose_redraw() and not m.choose_keep(keep) and not m.confirm_ready(), "no extra choices after both")
	check(m.round_hands[W].size() == 3 and m.round_hands[B].size() == 3, "exactly 3 cards each, no extras")


func test_hidden_between_players() -> void:
	var m := new_match(4, [[E, S, R], [R, R, E]])
	var g := round_game(m)
	fool_mate(g)
	m.record_result(g)
	check(m.visible_hand(W).is_empty() and m.visible_hand(B).is_empty(), "result screen hides both hands")
	m.begin_handoff()
	check(m.visible_hand(W).is_empty() and m.visible_hand(B).is_empty(), "handoff hides both hands")
	m.confirm_ready()
	check(m.visible_hand(W).size() == 3 and m.visible_hand(B).is_empty(), "only the chooser's hand is revealed")
	m.choose_keep(m.leftover[W][1].id)
	check(m.visible_hand(W).is_empty() and m.visible_hand(B).is_empty(), "after white's choice both hands hidden again")
	m.confirm_ready()
	check(m.visible_hand(W).is_empty() and m.visible_hand(B).size() == 3, "black sees only black's leftover")
	# Уход в тестовые позиции с раскрытой рукой: снова закрытая передача.
	m.conceal()
	check(m.phase == PH.HANDOFF and m.visible_hand(B).is_empty() and not m.has_chosen(B), "conceal returns to the handoff")
	m.choose_redraw()
	check(m.phase == PH.HANDOFF, "no choice while concealed")


func test_next_round_restores() -> void:
	var m := new_match(6, [[E, S, R], [E, R, R]])
	var g := round_game(m)
	check(play(g, "f2f3") and resize(g, E, "e7e5"), "black expands to 10x8")
	check(play(g, "g2g4"), "white g2g4")
	g.set_hammer_candidates(["b1", "g1", "c1"])
	check(hammer(g, "b1", "d8h4") and g.result == ChessGame.Result.CHECKMATE, "hammer + mate")
	check(g.frozen[W] != ChessMove.NO_SQUARE and g.width == 10 and g.used[B] == 1 and g.item_count(B, HAMMER) == 1, "round ends with a mark, 10x8, spent card and item")
	m.record_result(g)
	finish_choices(m)
	var g2 := round_game(m)
	check(g2.to_fen() == START and g2.width == 8 and g2.history.is_empty(), "next round: classic 8x8, no history")
	check(g2.frozen[W] == ChessMove.NO_SQUARE and g2.frozen[B] == ChessMove.NO_SQUARE, "next round: hammer mark removed")
	check(g2.used == [0, 0] and g2.activations_left(W) == 2 and g2.activations_left(B) == 2, "next round: 2 activations each")
	for c in [W, B]:
		check(g2.item_count(c, HAMMER) == 2 and g2.item_count(c, ASHTRAY) == 2, "next round: 2+2 items (%d)" % c)
	check(g2.castling_rights == 15 and g2.ep_square == ChessMove.NO_SQUARE and g2.halfmove_clock == 0, "next round: fresh rights and clocks")
	check(g2.position_counts.size() == 1, "next round: repetition history reset")


func test_new_match_resets() -> void:
	var m := new_match(8)
	m.set_score(2, 1)
	var g := round_game(m)
	check(play(g, "e2e4 e7e5 f1c4 b8c6 d1h5 g8f6 h5f7"), "the opponent mates as white before reset")
	m.record_result(g)
	check(m.score == [2, 2], "2:2 before reset")
	m.new_match()
	check(m.score == [0, 0] and m.round_number == 1 and m.phase == PH.PLAYING and m.points_awarded == 0, "new match: 0:0, round 1")
	check(m.round_hands[0].size() == 3 and m.round_hands[1].size() == 3 and m.leftover == [[], []], "new match: fresh deal")
	var g2 := round_game(m)
	fool_mate(g2)
	check(m.record_result(g2) and m.score == [0, 1], "scoring works again in the new match")
	# Новый матч после победы.
	m.set_score(2, 2)
	m.phase = PH.PLAYING
	m.round_number = 9
	var g3 := round_game(m)
	fool_mate(g3)
	m.record_result(g3)
	check(m.phase == PH.MATCH_OVER, "match over")
	m.new_match()
	check(m.phase == PH.PLAYING and m.score == [0, 0] and m.match_winner == -1, "new match after victory")


func test_phase_guards() -> void:
	var m := new_match()
	check(not m.begin_handoff() and not m.confirm_ready() and not m.choose_redraw() and not m.choose_keep(1), "no screens while playing")
	var preview_game := round_game(m)
	preview_game.is_preview = true
	preview_game.result = ChessGame.Result.CHECKMATE
	preview_game.winner = W
	check(not m.record_result(preview_game) and m.score == [0, 0], "a preview copy never scores")
