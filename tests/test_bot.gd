extends "res://tests/test_match.gd"
## Тесты перчаток-соперника (этап 5) без сцены: мат в один ход, ответ на
## шах, превращение, полезные карты и предметы (ровно одно подтверждение),
## предпочтение обычного хода, независимость от скрытых карт игрока,
## нетронутая случайность партии, устаревшие решения, выбор карт между
## раундами и полный одиночный матч без решений за соперника.

const KIND := GloveBot.Kind


func bot(seed := 7) -> GloveBot:
	var b := GloveBot.new(seed)
	b.max_ms = 0
	return b


func uci(g: ChessGame, a: Dictionary) -> String:
	if a.is_empty():
		return "-"
	return g.square_name(a.from) + g.square_name(a.to)


func run() -> void:
	test_mate_in_one()
	test_answers_check_legally()
	test_promotion()
	test_prefers_normal_move()
	test_rook_step_card_mate()
	test_resize_card_when_useful()
	test_hammer_mate_once()
	test_ashtray_last_card_once()
	test_search_keeps_game_rng()
	test_hidden_hand_invariance()
	test_threefold_repetition()
	test_stale_decisions()
	test_keep_choice()
	test_solo_match_flow()
	if not OS.get_cmdline_user_args().has("--skip-full"): test_full_solo_match()


func test_mate_in_one() -> void:
	var g := igame("rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2", [E, S, R], [E, R, R])
	var a := bot().choose(g)
	check(a.kind == KIND.MOVE and uci(g, a) == "d8h4" and a.mate, "black gloves find the mate in one with a normal move")
	check(GloveBot.apply_action(a, g) and g.result == ChessGame.Result.CHECKMATE and g.winner == B, "mate applied")
	var w := igame("r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 4 4", [E, S, R], [E, E, R])
	var aw := bot(3).choose(w)
	check(uci(w, aw) == "f3f7" and aw.kind == KIND.MOVE, "white gloves: Qxf7#")
	# Мат в один ход важнее выигрыша ферзя.
	var q := igame("6k1/5ppp/8/8/8/8/3q4/R5K1 w - - 0 1", [], [])
	var aq := bot().choose(q)
	check(uci(q, aq) == "a1a8", "mate beats material (Ra8# instead of anything else)")


func test_answers_check_legally() -> void:
	# Чёрные под шахом ферзя e2 с картами и предметами: только обычный ответ.
	var g := igame("4k3/8/8/8/8/8/4Q3/4K3 b - - 0 1", [E, S, R], [E, R, R])
	check(not g.item_status(HAMMER).ok and not g.card_status(card(g, E)).ok, "check closes cards and items")
	for seed in [1, 2, 3]:
		var h := g.duplicate_game() as ChaosGame
		var a := bot(seed).choose(h)
		check(a.kind == KIND.MOVE, "check answered with a normal move (seed %d)" % seed)
		check(GloveBot.apply_action(a, h) and not h.is_in_check(B) and h.history.size() == 1, "check answer is legal (seed %d)" % seed)
	# Отвечая на шах, не подставляется под мат в один ход.
	var q := igame("6k1/5ppp/8/8/8/8/5PPP/r3R1K1 w - - 0 1", [], [])
	var a2 := bot().choose(q)
	check(GloveBot.apply_action(a2, q) and q.result != ChessGame.Result.CHECKMATE and not q.is_in_check(W), "check answer: Rxa1 / legal reply")


func test_promotion() -> void:
	var g := igame("8/P6k/8/8/8/8/8/K7 w - - 0 1", [], [])
	var a := bot().choose(g)
	check(uci(g, a) == "a7a8" and a.promotion == ChessGame.QUEEN, "white gloves promote to a queen")
	check(GloveBot.apply_action(a, g) and piece(g, "a8") == ChessGame.QUEEN, "promotion applied")
	var b := igame("k7/8/8/8/8/8/p6K/8 b - - 0 1", [], [])
	var ab := bot().choose(b)
	check(uci(b, ab) == "a2a1" and ab.promotion == ChessGame.QUEEN, "black gloves promote too")
	check(GloveBot.apply_action(ab, b) and piece(b, "a1") == -ChessGame.QUEEN, "black promotion applied")


func test_prefers_normal_move() -> void:
	for seed in [1, 2, 3, 4]:
		var g := igame(START, [E, S, R], [E, R, S], seed)
		var a := bot(seed).choose(g)
		check(a.kind == KIND.MOVE, "opening: gloves keep cards and items (seed %d)" % seed)


func test_rook_step_card_mate() -> void:
	# Белые: «Косой шаг» e7→f8 — мат; обычного мата нет.
	var g := igame("4B2k/4R1pp/8/8/8/8/8/K7 w - - 0 1", [R], [E, E])
	var a := bot().choose(g)
	check(a.kind == KIND.ROOK_STEP and uci(g, a) == "e7f8" and a.card_kind == R, "rook step chosen for the mate")
	var hist := g.history.size()
	check(GloveBot.apply_action(a, g) and g.result == ChessGame.Result.CHECKMATE, "rook step mate applied")
	check(g.history.size() == hist + 1 and g.used[W] == 1 and g.hand(W).is_empty(), "card confirmed exactly once")
	check(not GloveBot.apply_action(a, g) and g.history.size() == hist + 1, "second confirmation rejected")


func test_resize_card_when_useful() -> void:
	# Чёрным некуда ходить, но есть «Расширение»: раунд продолжается, и
	# перчатки сами играют карту + ход короля на новую вертикаль i.
	var g := igame("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1", [], [E, S], 2)
	check(not g.is_over() and g.legal_moves().is_empty(), "no normal move, the card keeps the round going")
	var a := bot().choose(g)
	check(a.kind == KIND.RESIZE and a.card_kind == E, "gloves play Expansion")
	check(GloveBot.apply_action(a, g) and g.width == 10 and g.history.size() == 1 and g.used[B] == 1, "expansion + move applied once")
	check(g.history[-1].card_kind == E and g.hand(B).size() == 1, "one card spent")
	# Карта не тратится без пользы: при обычных ходах — обычный ход.
	var h := igame("7k/8/8/8/8/8/5Q2/K7 b - - 0 1", [], [E, S], 2)
	check(bot().choose(h).kind == KIND.MOVE, "with normal moves available the card is kept")


func test_hammer_mate_once() -> void:
	var g := igame("7k/6pp/1n6/8/8/8/8/R5K1 w - - 0 1", [E, S, R], [E, R, R], 14)
	g.set_hammer_candidates(["b6", "g7", "h7"])
	var a := bot().choose(g)
	check(a.kind == KIND.ITEM and a.item_kind == HAMMER and g.square_name(a.target) == "b6" and uci(g, a) == "a1a8", "hammer on the only defender, then Ra8#")
	check(GloveBot.apply_action(a, g) and g.result == ChessGame.Result.CHECKMATE and g.winner == W, "hammer mate applied")
	check(g.item_count(W, HAMMER) == 1 and g.history.size() == 1, "hammer confirmed exactly once")
	check(not GloveBot.apply_action(a, g) and g.item_count(W, HAMMER) == 1, "repeat rejected")
	# Тот же приём чёрными: цель только из штатного набора.
	var b := igame("r5k1/8/8/8/8/1N6/6PP/7K b - - 0 1", [E], [E, S, R], 5)
	b.set_hammer_candidates(["b3", "g2", "h2"])
	var ab := bot().choose(b)
	check(ab.kind == KIND.ITEM and ab.item_kind == HAMMER and b.square_name(ab.target) == "b3" and uci(b, ab) == "a8a1", "black gloves: hammer b3, Ra1#")
	var c := igame("r5k1/8/8/8/8/1N6/6PP/7K b - - 0 1", [E], [E, S, R], 5)
	c.set_hammer_candidates(["g2", "h2"])
	var ac := bot().choose(c)
	check(not (ac.kind == KIND.ITEM and ac.item_kind == HAMMER and c.square_name(ac.target) == "b3"), "target outside the offer never chosen")


func test_ashtray_last_card_once() -> void:
	# У соперника одна карта и есть активации: «Пепельница» полезнее простого хода.
	var g := igame("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", [S], [E], 3)
	var a := bot().choose(g)
	check(a.kind == KIND.ITEM and a.item_kind == ASHTRAY, "ashtray burns the last enemy card")
	check(GloveBot.apply_action(a, g) and g.hand(B).is_empty() and g.item_count(W, ASHTRAY) == 1 and g.history.size() == 1, "ashtray confirmed exactly once")
	# Три карты у соперника — обычный ход (ресурс бережётся).
	var h := igame("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", [S], [E, R, S], 3)
	check(bot().choose(h).kind == KIND.MOVE, "full enemy hand: keep the ashtray")


func test_search_keeps_game_rng() -> void:
	var g := igame("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", [S], [E], 9)
	var st: int = g.item_rng.state
	var hst: int = g._hammer_rng.state
	var hands_before := str(g.hands)
	var fen := g.to_fen()
	var b := bot()
	b.choose(g)
	b.choose(g)
	check(g.item_rng.state == st and g._hammer_rng.state == hst, "search does not advance the game's item randomness")
	check(str(g.hands) == hands_before and g.to_fen() == fen and g.history.is_empty(), "search does not change the game")
	var clean := true
	for m in g.legal_moves():
		clean = clean and m.item_kind == -1 and m.card_kind == -1 and m.from_name == ""
	check(clean, "simulated items and cards never leak into the game's move objects")
	# Пепельница после поиска сжигает ту же карту, что и без поиска.
	var x := igame("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", [S], [E, R, S], 11)
	var y := igame("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", [S], [E, R, S], 11)
	bot().choose(x)
	check(ashtray(x, "a2a3") and ashtray(y, "a2a3") and str(x.hand_kinds(B)) == str(y.hand_kinds(B)), "burn outcome unaffected by the search")


func test_hidden_hand_invariance() -> void:
	var cases := [
		[START, [E, S, R]],
		["4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", [S]],
		["7k/6pp/1n6/8/8/8/8/R5K1 w - - 0 1", [E, R]],
		["r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3", [R, R, E]],
	]
	var hidden := [[E, E, E], [S, S, S], [R, R, R], [S, R, E]]
	for c in cases:
		var first := ""
		var same := true
		for hk in hidden:
			var g := igame(c[0], c[1], hk, 4)
			var a := bot(21).choose(g)
			var key := "%s|%d|%d|%d|%s" % [uci(g, a), a.kind, a.item_kind, a.card_kind, str(a.target)]
			if first == "":
				first = key
			same = same and key == first
		check(same, "decision independent of the player's hidden cards: " + c[0])
	# Чёрные перчатки: руки белых меняются, решение то же.
	var keys := {}
	for hk in hidden:
		var g := igame("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1", hk, [E, R, S], 2)
		var a := bot(5).choose(g)
		keys[uci(g, a) + str(a.kind)] = true
	check(keys.size() == 1, "black gloves: same decision for any white hand")


func test_threefold_repetition() -> void:
	var actions := []
	for hidden_kind in [E, R]:
		var g := ChaosGame.new()
		g.setup("7k/8/8/4Q3/8/8/8/4K3 b - - 0 1", [], [hidden_kind])
		var repeated := g.position_key()
		check(play(g, "h8h7 e5e2 h7h8 e2e5 h8h7 e5e2 h7h8"),
			"legal queen and king moves build the repetition history")
		var public_game := GloveBot.public_view(g, W)
		check(g.position_counts.get(repeated, 0) == 2 and not public_game.position_counts.has(repeated),
			"the live history retains its private key but the bot cannot see it")
		check(play(public_game, "e2e5") and public_game.result == ChessGame.Result.THREEFOLD_REPETITION,
			"the bot can detect a third repetition from public history alone")
		var decision := bot(9).choose(g)
		actions.append(uci(g, decision))
		check(GloveBot.apply_action(decision, g) and not g.is_over(),
			"the bot avoids an immediate draw with a queen advantage")
	check(actions[0] == actions[1], "repetition-aware decisions do not depend on hidden card kinds")


func test_stale_decisions() -> void:
	var g := igame(START, [E, S, R], [E, R, S])
	var a := bot().choose(g)
	var other := g.duplicate_game() as ChaosGame
	check(not GloveBot.apply_action(a, other) and other.history.is_empty(), "decision for another game is rejected")
	var fresh := igame(START, [E, S, R], [E, R, S])
	check(not GloveBot.apply_action(a, fresh) and fresh.history.is_empty(), "decision for a restarted game is rejected")
	check(GloveBot.apply_action(a, g) and g.history.size() == 1, "decision applies to its own game")
	check(not GloveBot.apply_action(a, g) and g.history.size() == 1, "decision applies only once (ply moved on)")
	var over := igame("rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2", [], [])
	var ao := bot().choose(over)
	GloveBot.apply_action(ao, over)
	check(bot().choose(over).is_empty(), "no decision after the round is over")


func test_keep_choice() -> void:
	check(GloveBot.choose_keep([]) == -1, "empty hand: draw three")
	check(GloveBot.choose_keep([{"id": 5, "kind": S}]) == -1, "only Shrink left: redraw all")
	check(GloveBot.choose_keep([{"id": 5, "kind": S}, {"id": 6, "kind": E}]) == 6, "keep Expansion")
	check(GloveBot.choose_keep([{"id": 7, "kind": R}, {"id": 8, "kind": S}]) == 7, "keep Rook step over Shrink")
	check(GloveBot.choose_keep([{"id": 9, "kind": R}, {"id": 10, "kind": E}, {"id": 11, "kind": E}]) == 10, "best kind, first copy")


func test_solo_match_flow() -> void:
	var m := new_match(3, [[E, S, R], [R, E, S]])
	m.mode = ChaosMatch.Mode.VS_GLOVES
	check(m.vs_gloves() and m.is_bot_color(B) and not m.is_bot_color(W), "round 1: gloves are black")
	var g := round_game(m)
	fool_mate(g)
	check(m.record_result(g) and m.score == [0, 1], "gloves' mate scores for the gloves")
	var gl_left: Array = kinds_of(m.leftover[ChaosMatch.Participant.OPPONENT])
	check(m.begin_handoff() and m.phase == PH.CHOOSING and m.chooser == ChaosMatch.Participant.PLAYER, "solo: straight to the player's own choice")
	check(m.visible_hand(ChaosMatch.Participant.OPPONENT).is_empty(), "gloves' leftover never shown")
	check(not m.confirm_ready(), "no handoff confirmation in solo")
	check(m.choose_redraw(), "player redraws")
	check(m.phase == PH.PLAYING and m.round_number == 2 and m.bot_choices_made == 1, "gloves chose by themselves, round 2 started")
	check(m.is_bot_color(W) and m.color_for(ChaosMatch.Participant.OPPONENT) == W, "round 2: gloves are white")
	var expect_keep := GloveBot.choose_keep(m.leftover[ChaosMatch.Participant.OPPONENT]) # leftover cleared after deal
	check(expect_keep == -1, "leftovers cleared after the deal")
	var kept: Dictionary = m.last_bot_choice
	if gl_left.has(E) or gl_left.has(R):
		check(kept.choice == ChaosMatch.Choice.KEEP_ONE and m.round_hands[ChaosMatch.Participant.OPPONENT][0] == kept.keep_kind, "gloves kept a useful card: kept + 2 new")
	else:
		check(kept.choice == ChaosMatch.Choice.REDRAW_ALL, "gloves redrew")
	check(m.round_hands[ChaosMatch.Participant.OPPONENT].size() == 3 and m.round_hands[ChaosMatch.Participant.PLAYER].size() == 3, "three cards each")
	# Ничья тоже меняет цвета; перчатки с пустой рукой берут три.
	var g2 := round_game(m)
	g2.hands = [[], []]
	g2.setup(STALEMATE_IN_1, [], [], ChaosGame.full_stock())
	check(play(g2, "g6f7") and g2.result == ChessGame.Result.STALEMATE, "round 2 drawn")
	check(m.record_result(g2) and m.score == [0, 1], "draw: no points")
	m.begin_handoff()
	check(m.choose_redraw() and m.round_number == 3 and m.last_bot_choice.choice == ChaosMatch.Choice.REDRAW_ALL, "empty hand: gloves draw three")
	check(m.is_bot_color(B), "round 3: gloves black again")
	# Режим двух игроков не тронут: передача и выбор за обоих людей.
	var d := new_match(3)
	var gd := round_game(d)
	fool_mate(gd)
	d.record_result(gd)
	d.begin_handoff()
	check(d.phase == PH.HANDOFF and not d.is_bot_color(B), "two players: closed handoff remains")
	d.confirm_ready()
	d.choose_redraw()
	check(d.phase == PH.HANDOFF and d.chooser == ChaosMatch.Participant.OPPONENT and d.bot_choices_made == 0, "two players: second human chooses")


## Полный матч против перчаток: «человек» — случайные легальные ходы и свой
## выбор карт; за соперника никто ничего не вводит. До трёх матов.
func test_full_solo_match() -> void:
	var m := new_match(12)
	m.mode = ChaosMatch.Mode.VS_GLOVES
	var gloves := bot(12)
	var human := RandomNumberGenerator.new()
	human.seed = 99
	var rounds := 0
	var bot_moves := 0
	var human_choices := 0
	var t0 := Time.get_ticks_msec()
	while m.phase != PH.MATCH_OVER and rounds < 9:
		rounds += 1
		var g := round_game(m, rounds)
		var plies := 0
		while not g.is_over() and plies < 400:
			plies += 1
			if m.is_bot_color(g.side_to_move):
				var a := gloves.choose(g)
				if not GloveBot.apply_action(a, g):
					check(false, "gloves' decision applies (round %d)" % rounds)
					return
				bot_moves += 1
			else:
				var ms := g.legal_moves()
				if ms.is_empty():
					# Только действие с картой: «человек» играет первую доступную.
					var a := gloves.choose(g)
					GloveBot.apply_action(a, g)
					continue
				g.apply_move(ms[human.randi_range(0, ms.size() - 1)])
		if not g.is_over():
			# Предел ходов теста: засчитать как ничью нельзя — прерываем раунд
			# так же, как ничейный (повторение для теста не важно).
			g.result = ChessGame.Result.FIFTY_MOVE_RULE
		check(m.record_result(g), "round %d recorded" % rounds)
		if m.phase == PH.MATCH_OVER:
			break
		m.begin_handoff()
		check(m.phase == PH.CHOOSING and m.chooser == ChaosMatch.Participant.PLAYER, "only the player's choice is asked (round %d)" % rounds)
		var mine := m.visible_hand(ChaosMatch.Participant.PLAYER)
		if mine.is_empty():
			m.choose_redraw()
		else:
			m.choose_keep(mine[0].id)
		human_choices += 1
		check(m.phase == PH.PLAYING, "next round starts right after the player's choice")
	check(m.phase == PH.MATCH_OVER and maxi(m.score[0], m.score[1]) == 3, "solo match reaches three mates (score %s, %d rounds)" % [str(m.score), rounds])
	check(m.bot_choices_made == human_choices and m.bot_choices_made == rounds - 1, "gloves chose cards every time by themselves")
	check(bot_moves > 0, "gloves moved by themselves")
	print("  full solo match: score %s, rounds %d, glove moves %d, %d ms" % [str(m.score), rounds, bot_moves, Time.get_ticks_msec() - t0])
