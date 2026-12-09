extends "res://tests/test_chaos.gd"
## Тесты правил предметов-помощников (этап 3): запас, «Молоток»,
## «Пепельница», результаты и повторение позиций. Запуск: tests/run_tests.gd.

const HAMMER := ChaosGame.Item.HAMMER
const ASHTRAY := ChaosGame.Item.ASHTRAY
const W := ChessGame.WHITE
const B := ChessGame.BLACK


## Партия обычного раунда: полный запас предметов.
func igame(fen: String, w: Array = [], b: Array = [], seed := 1) -> ChaosGame:
	var g := ChaosGame.new()
	var ok := g.setup(fen, w, b, ChaosGame.full_stock())
	assert(ok, "bad fen " + fen)
	g.seed_items(seed)
	return g


## «Молоток» на клетку target + ход u в устойчивой нотации.
func hammer(g: ChaosGame, target: String, u: String) -> bool:
	var promo := "pnbrqk".find(u[4]) + 1 if u.length() == 5 else 0
	return g.apply_item(HAMMER, at(g, target), at(g, u.substr(0, 2)), at(g, u.substr(2, 2)), promo)


func ashtray(g: ChaosGame, u: String) -> bool:
	return g.apply_item(ASHTRAY, ChessMove.NO_SQUARE, at(g, u.substr(0, 2)), at(g, u.substr(2, 2)))


func names(g: ChessGame, squares: Array) -> Array:
	var out := []
	for s in squares:
		out.append(g.square_name(s))
	return out


func item_code(g: ChaosGame, kind: int) -> int:
	return g.item_status(kind).code


func run() -> void:
	test_stock_and_spending()
	test_cancel_and_double_confirm()
	test_no_card_with_item()
	test_items_blocked()
	test_hammer_offer_stable()
	test_hammer_offer_excludes_king()
	test_frozen_piece_cannot_move()
	test_frozen_rook_and_castling()
	test_frozen_piece_attacks_and_capture()
	test_mark_lifetime()
	test_mark_follows_width()
	test_hammer_removes_only_answer()
	test_ashtray_seeded_burn()
	test_ashtray_edge_cases()
	test_ashtray_recalculates_results()
	test_item_clocks_and_history()
	test_item_repetition_keys()


func test_stock_and_spending() -> void:
	var g := ChaosGame.new()
	check(g.deal(START, 3), "deal normal round")
	for c in [W, B]:
		check(g.item_count(c, HAMMER) == 2 and g.item_count(c, ASHTRAY) == 2, "two hammers and two ashtrays (%d)" % c)
	check(game(START, [E], [S]).item_count(W, HAMMER) == 0, "phase-2 setup without stock keeps no items")
	g = igame(START, [E, S, R], [R, R, E])
	check(g.item_status(HAMMER).ok and g.item_status(ASHTRAY).ok, "both items usable at start")
	var target: Vector2i = g.hammer_candidates()[0]
	check(g.apply_item(HAMMER, target, at(g, "e2"), at(g, "e4")), "hammer + e2e4")
	check(g.item_count(W, HAMMER) == 1 and g.item_count(W, ASHTRAY) == 2, "one hammer copy spent")
	check(g.item_count(B, HAMMER) == 2, "opponent stock untouched")
	check(g.used == [0, 0] and g.hand(W).size() == 3, "item does not use a card activation")
	check(g.side_to_move == B and g.history.size() == 1, "turn passes once")
	check(ashtray(g, "e7e5"), "black ashtray + e7e5")
	check(g.item_count(B, ASHTRAY) == 1 and g.hand(W).size() == 2 and g.used == [0, 0], "ashtray spent, white hand 3->2, no activation used")
	# Две копии — два использования, третьего нет.
	g = igame("4k3/pppppppp/8/8/8/8/PPPPPPPP/4K3 w - - 0 1")
	check(hammer(g, g.square_name(g.hammer_candidates()[0]), "a2a3"), "hammer #1")
	check(play(g, "e8d8"), "black reply")
	check(hammer(g, g.square_name(g.hammer_candidates()[0]), "b2b3"), "hammer #2 (second copy)")
	check(play(g, "d8e8"), "black reply 2")
	check(item_code(g, HAMMER) == ChaosGame.ItemBlock.NONE_LEFT, "third hammer refused: copies spent")
	check(ChaosGame.item_block_text(g.item_status(HAMMER)) == "Копии закончились", "reason text for empty stock")


func test_cancel_and_double_confirm() -> void:
	var g := igame(START, [E, S, R], [E, E, R])
	var fen := g.to_fen()
	var key := g.position_key()
	var counts: Dictionary = g.position_counts.duplicate()
	var rng_state := g.item_rng.state
	# Просмотр «Пепельницы» и проверки статуса не трогают случайность и партию.
	for i in 5:
		g.item_status(ASHTRAY)
		g.item_status(HAMMER)
	check(g.item_rng.state == rng_state, "status checks do not consume randomness")
	var offer := g.hammer_candidates()
	check(g.to_fen() == fen and g.position_key() == key and g.position_counts == counts, "hammer offer leaves position untouched")
	check(g.item_count(W, HAMMER) == 2 and g.hand(B).size() == 3 and g.history.is_empty(), "nothing spent before confirm")
	# Нелегальный ход: ничего не применяется.
	check(not g.apply_item(HAMMER, offer[0], at(g, "e2"), at(g, "e5")), "illegal move refused")
	check(not g.apply_item(HAMMER, at(g, "e8"), at(g, "e2"), at(g, "e4")), "target outside offer refused")
	check(not g.apply_item(ASHTRAY, ChessMove.NO_SQUARE, at(g, "e7"), at(g, "e5")), "opponent's move refused")
	check(g.to_fen() == fen and g.item_count(W, HAMMER) == 2 and g.item_count(W, ASHTRAY) == 2 and g.hand(B).size() == 3, "refusals change nothing")
	check(ashtray(g, "g1f3"), "confirm ashtray")
	check(not ashtray(g, "g1f3") and not g.apply_item(ASHTRAY, ChessMove.NO_SQUARE, at(g, "f3"), at(g, "g5")), "second confirm refused")
	check(g.history.size() == 1 and g.hand(B).size() == 2 and g.item_count(W, ASHTRAY) == 1, "applied exactly once")


func test_no_card_with_item() -> void:
	var g := igame(START, [E, S, R], [E])
	var card_id := card(g, E)
	check(ashtray(g, "e2e4"), "item action")
	check(g.preview_resize(card_id) == null and not resize(g, E, "e7e5"), "white card refused: turn already passed")
	check(g.hand(W).size() == 3 and g.used == [0, 0], "white card kept")
	# Карта, сыгранная первой, тоже закрывает ход: предмет уже нельзя.
	g = igame(START, [E], [])
	check(resize(g, E, "e2e4"), "card action")
	check(g.side_to_move == B and g.item_count(W, ASHTRAY) == 2 and g.item_count(W, HAMMER) == 2, "no item after card in the same turn")
	check(g.history.size() == 1 and not g.history[-1].has_item(), "one record, without item")


func test_items_blocked() -> void:
	# Шах: только обычные ответы.
	var g := igame("4k3/8/8/8/8/8/4r3/R3K3 w - - 0 1", [], [E])
	check(item_code(g, HAMMER) == ChaosGame.ItemBlock.CHECK and item_code(g, ASHTRAY) == ChaosGame.ItemBlock.CHECK, "items blocked in check")
	check(not g.apply_item(HAMMER, at(g, "e2"), at(g, "e1"), at(g, "e2")), "hammer with check reply refused")
	check(ChaosGame.item_block_text(g.item_status(ASHTRAY)).contains("шахом"), "check reason text")
	check(play(g, "e1e2"), "ordinary reply still works")
	# Конец раунда.
	g = igame(START, [], [])
	check(play(g, "f2f3 e7e5 g2g4 d8h4") and g.is_over(), "fool's mate")
	check(item_code(g, HAMMER) == ChaosGame.ItemBlock.GAME_OVER, "items locked after round end")
	# Нет целей для молотка: только король.
	g = igame("4k3/8/8/8/8/8/8/R3K3 w - - 0 1", [], [E])
	check(item_code(g, HAMMER) == ChaosGame.ItemBlock.NO_TARGETS, "hammer without non-king targets")
	check(ChaosGame.item_block_text(g.item_status(HAMMER)).contains("кроме короля"), "no-target reason names king")
	# Нет обычного хода после предмета — действие недоступно (спасает карта).
	g = igame("7k/p7/P5Q1/8/8/8/8/K7 w - - 0 1", [E], [E])
	check(play(g, "g6f7") and g.result == ChessGame.Result.ONGOING and g.legal_moves().is_empty(), "black: no ordinary moves, expand saves")
	check(item_code(g, HAMMER) == ChaosGame.ItemBlock.NO_MOVE_AFTER and item_code(g, ASHTRAY) == ChaosGame.ItemBlock.NO_MOVE_AFTER, "item unavailable without ordinary move")
	check(g.kind_status(E).ok, "card still available")
	check(item_code(igame(START), ASHTRAY) == ChaosGame.ItemBlock.EMPTY_HAND, "ashtray needs opponent cards")


func test_hammer_offer_stable() -> void:
	var g := igame(START, [], [], 42)
	var a := g.hammer_candidates()
	check(a.size() == 3, "three candidates from 15 pieces")
	var distinct := {}
	for s in a:
		distinct[s] = true
		check(ChessGame.color_of(g.piece_at(s)) == B and absi(g.piece_at(s)) != ChessGame.KING, "candidate is enemy non-king")
	check(distinct.size() == 3, "candidates are different pieces")
	for i in 4:
		check(g.hammer_candidates() == a, "reopen shows same set #%d" % i)
	# Копия партии (как после отмены просмотра карты) и другая копия молотка — тот же набор.
	var copy: ChaosGame = g.duplicate_game()
	check(copy.hammer_candidates() == a, "duplicate keeps fixed offer")
	# Тот же seed — тот же набор; разные seed дают разные наборы.
	check(igame(START, [], [], 42).hammer_candidates() == a, "same seed -> same offer")
	var seen := {}
	for s in 12:
		seen[str(names(g, igame(START, [], [], 100 + s).hammer_candidates()))] = true
	check(seen.size() > 3, "offer is random across seeds")
	# Ход сделан — у соперника новый набор, а у нас на следующем ходу тоже новый.
	check(hammer(g, g.square_name(a[0]), "e2e4"), "use hammer")
	var black_offer := g.hammer_candidates()
	for s in black_offer:
		check(g.piece_at(s) > 0 and g.piece_at(s) != ChessGame.KING, "black offer targets white pieces")
	# Явный набор для тестов.
	g = igame(START)
	g.set_hammer_candidates(["d7", "e8", "e2", "b8", "g8", "h7"])
	check(names(g, g.hammer_candidates()) == ["d7", "b8", "g8"], "explicit offer: king and own pieces dropped, max 3")


func test_hammer_offer_excludes_king() -> void:
	var g := igame("4k3/8/8/8/8/8/3n4/R3K3 w - - 0 1")
	check(names(g, g.hammer_candidates()) == ["d2"], "single non-king piece offered alone")
	g = igame("4k3/8/8/8/8/2b5/3n4/R3K3 w - - 0 1")
	check(names(g, g.hammer_candidates()) == ["d2", "c3"], "fewer than three: all offered")
	check(not hammer(g, "e8", "a1a2"), "king cannot be hammered")


func test_frozen_piece_cannot_move() -> void:
	var g := igame("4k3/3p4/2n5/8/8/8/8/R3K3 w - - 0 1")
	check(names(g, g.hammer_candidates()) == ["c6", "d7"], "offer c6, d7")
	check(hammer(g, "c6", "a1a2"), "hammer knight c6")
	check(g.frozen[B] == at(g, "c6") and g.is_frozen(at(g, "c6")), "knight marked")
	check(g.legal_moves_from(at(g, "c6")).is_empty(), "frozen knight has no moves")
	check(not g.legal_moves_from(at(g, "d7")).is_empty(), "other pieces move")
	check(g.find_move(at(g, "c6"), at(g, "a5")) == null, "ordinary move refused")
	# Взятие замороженной фигурой тоже запрещено.
	g = igame("4k3/8/2n5/8/1P6/8/8/R3K3 w - - 0 1")
	check(hammer(g, "c6", "a1a2"), "hammer knight attacking b4")
	check(g.find_move(at(g, "c6"), at(g, "b4")) == null, "frozen knight cannot capture")
	# «Косой шаг» замороженной ладьёй.
	g = igame("r3k3/8/8/8/8/8/8/R3K3 w - - 0 1", [], [R])
	check(hammer(g, "a8", "a1a2"), "hammer black rook")
	check(g.rook_step_targets(at(g, "a8")).is_empty(), "frozen rook cannot rook-step")
	check(g.kind_status(R).code == ChaosGame.Block.NO_ROOK_STEP, "rook step card blocked with reason")


func test_frozen_rook_and_castling() -> void:
	var g := igame("r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R w KQkq - 0 1")
	g.set_hammer_candidates(["h8", "a7", "b7"])
	check(hammer(g, "h8", "a2a3"), "hammer rook h8")
	check(g.find_move(at(g, "e8"), at(g, "g8")) == null, "O-O with frozen rook refused")
	check(g.find_move(at(g, "e8"), at(g, "c8")) != null, "O-O-O with the other rook allowed")
	check(g.castling_rights & ChessGame.CASTLE_BK != 0, "castling right itself kept")
	check(play(g, "a7a6 a3a4"), "black waits, white moves")
	check(g.frozen[B] == ChessMove.NO_SQUARE, "mark gone after owner's turn")
	check(g.find_move(at(g, "e8"), at(g, "g8")) != null, "O-O available again later")
	check(play(g, "e8g8") and piece(g, "f8") == -ChessGame.ROOK, "castles with the formerly frozen rook")


func test_frozen_piece_attacks_and_capture() -> void:
	# Цель молотка сразу держит поля: король белых не встаёт под её удар
	# в том же действии.
	var g := igame("4k3/8/8/8/8/8/6r1/R3K3 w - - 0 1")
	check(names(g, g.hammer_candidates()) == ["g2"], "only rook g2 offered")
	check(not hammer(g, "g2", "e1e2") and g.item_count(W, HAMMER) == 2, "king cannot step into frozen rook's attack")
	check(g.is_square_attacked(at(g, "e2"), B) and g.is_square_attacked(at(g, "g8"), B), "rook attacks along rank and file")
	check(hammer(g, "g2", "e1d1"), "safe king move")
	check(g.is_frozen(at(g, "g2")) and g.is_square_attacked(at(g, "d2"), B), "frozen rook still attacks d2")
	check(g.find_move(at(g, "g2"), at(g, "g1")) == null, "but cannot move itself")
	# Открытый шах замороженной ладьёй.
	g = igame("3rk3/8/8/8/3n4/8/8/R2K4 w - - 0 1")
	g.set_hammer_candidates(["d8"])
	check(hammer(g, "d8", "a1a2"), "hammer rook d8 behind the knight")
	check(play(g, "d4b3"), "knight steps aside")
	check(g.is_in_check(W) and g.history[-1].from_name == "d4", "frozen rook gives discovered check")
	check(g.frozen[B] == ChessMove.NO_SQUARE, "mark cleared after black's turn")
	# Ход после молотка сразу бьёт отмеченную фигуру: предмет израсходован, отметки нет.
	g = igame("4k3/8/8/8/8/2n5/8/2R1K3 w - - 0 1")
	check(hammer(g, "c3", "c1c3"), "hammer + immediate capture of the target")
	check(g.frozen[B] == ChessMove.NO_SQUARE and g.item_count(W, HAMMER) == 1, "mark vanished with the piece, copy spent")
	check(g.history[-1].item_target_name == "c3" and g.history[-1].is_capture(), "history keeps target and capture")
	# Взятие отмеченной фигуры снимает отметку (в т.ч. на проходе).
	g = igame("4k3/8/8/8/8/2n5/8/R3K3 w - - 0 1")
	check(hammer(g, "c3", "a1a3"), "hammer knight c3")
	var probe: ChaosGame = g.duplicate_game()
	var cap := ChessMove.new()
	cap.from = at(g, "a3")
	cap.to = at(g, "c3")
	cap.piece = ChessGame.ROOK
	cap.captured = -ChessGame.KNIGHT
	cap.capture_square = cap.to
	probe._make(cap)
	check(probe.frozen[B] == ChessMove.NO_SQUARE and probe.piece_at(at(g, "c3")) == ChessGame.ROOK, "capture of the frozen piece clears its mark")
	# Замороженная фигура не защищает сама себя от взятия ходом: остаётся на доске.
	check(play(g, "e8d7") and piece(g, "c3") == -ChessGame.KNIGHT, "frozen knight stays on board")
	check(g.find_move(at(g, "a3"), at(g, "c3")) != null, "and can be captured")


func test_mark_lifetime() -> void:
	var g := igame("4k3/pppppppp/8/8/8/8/PPPPPPPP/4K3 w - - 0 1", [], [], 5)
	g.set_hammer_candidates(["a7"])
	check(hammer(g, "a7", "h2h3"), "hammer a7")
	check(g.frozen[B] == at(g, "a7") and g.frozen[W] == ChessMove.NO_SQUARE, "only black restricted")
	check(g.find_move(at(g, "a7"), at(g, "a5")) == null, "a7 pawn cannot double-push")
	# Чёрные отвечают своим молотком: их отметка снимается, белая появляется.
	g.set_hammer_candidates(["b2"])
	check(hammer(g, "b2", "h7h6"), "black hammers b2 and moves")
	check(g.frozen[B] == ChessMove.NO_SQUARE and g.frozen[W] == at(g, "b2"), "black mark cleared, white b2 marked")
	check(g.find_move(at(g, "b2"), at(g, "b4")) == null and g.find_move(at(g, "a7"), at(g, "a5")) == null, "b2 frozen now; a7 waits for black's turn")
	check(play(g, "c2c3"), "white completes turn")
	check(g.frozen[W] == ChessMove.NO_SQUARE, "white mark cleared")
	check(g.find_move(at(g, "a7"), at(g, "a5")) != null, "a7 free again")
	# Карта хаоса тоже завершает ход владельца.
	g = igame("4k3/pppppppp/8/8/8/8/PPPPPPPP/4K3 w - - 0 1", [], [E])
	g.set_hammer_candidates(["c7"])
	check(hammer(g, "c7", "e1d1"), "hammer c7")
	check(resize(g, E, "d7d5"), "black expands with another pawn")
	check(g.frozen[B] == ChessMove.NO_SQUARE, "card turn clears the mark")


func test_mark_follows_width() -> void:
	var g := igame("4k3/2p5/8/8/8/8/8/R3K3 w - - 0 1", [], [E, S])
	check(hammer(g, "c7", "a1a2"), "hammer pawn c7")
	var pv := g.preview_resize(card(g, E))
	check(pv != null and pv.width == 10, "black previews expand")
	check(pv.frozen[B] == pv.square_from_name("c7") and pv.piece_at(pv.frozen[B]) == -ChessGame.PAWN, "mark follows the pawn in 10-wide preview")
	check(pv.legal_moves_from(pv.square_from_name("c7")).is_empty(), "frozen pawn still cannot move in preview")
	check(g.frozen[B] == at(g, "c7"), "game itself untouched by preview")
	check(g.apply_resize_card(card(g, E), pv.square_from_name("c7"), pv.square_from_name("c6")) == false, "expand with the frozen pawn refused")
	check(resize(g, E, "e8d8") and g.width == 10, "expand with king move")
	check(g.frozen[B] == ChessMove.NO_SQUARE, "mark cleared after black's card turn")
	# Отметка, поставленная чёрными, переживает сжатие белыми в просмотре и в применении.
	g = igame("1nb1kb2/8/8/8/8/8/1P6/1N2K3 b - - 0 1", [S], [])
	g.set_hammer_candidates(["b2"])
	check(hammer(g, "b2", "e8d7"), "black hammers b2")
	var pv2 := g.preview_resize(card(g, S, W))
	check(pv2 != null and pv2.width == 6, "white shrink preview")
	check(pv2.frozen[W] == pv2.square_from_name("b2") and pv2.square_from_name("b2") == Vector2i(0, 1), "mark remapped to 6-wide coordinates")
	check(pv2.legal_moves_from(pv2.frozen[W]).is_empty(), "frozen pawn frozen on 6-wide preview")
	check(resize(g, S, "b1c3") and g.width == 6, "shrink + knight move")
	check(g.frozen[W] == ChessMove.NO_SQUARE, "white mark cleared after white's turn")
	# Смена ширины во время действия отметки на чужой фигуре (копия просмотра).
	var probe: ChaosGame = igame("4k3/2p5/8/8/8/8/8/R3K3 w - - 0 1")
	check(hammer(probe, "c7", "a1a2"), "hammer for resize probe")
	probe._resize_board(10)
	check(probe.piece_at(probe.frozen[B]) == -ChessGame.PAWN and probe.square_name(probe.frozen[B]) == "c7", "resize keeps the mark on c7")
	probe._resize_board(8)
	check(probe.square_name(probe.frozen[B]) == "c7", "and back to 8")


func test_hammer_removes_only_answer() -> void:
	# Ладья a8 даёт шах; единственный ответ — конь b6 (взятие a8 или заслон c8).
	var fen := "7k/6pp/1n6/8/8/8/8/R5K1 w - - 0 1"
	var g := igame(fen, [], [E, E])
	check(names(g, g.hammer_candidates()) == ["b6", "g7", "h7"], "three non-king pieces: all offered")
	check(hammer(g, "b6", "a1a8"), "hammer knight + Ra8+")
	check(g.result == ChessGame.Result.CHECKMATE and g.winner == W, "frozen only defender -> mate (cards blocked by check)")
	g = igame(fen, [], [E, E])
	check(play(g, "a1a8"), "same check without hammer")
	check(g.result == ChessGame.Result.ONGOING and g.legal_moves().size() == 2, "knight answers exist without hammer")
	# Пат из-за заморозки: единственная подвижная фигура заморожена, король заперт.
	g = igame("k7/2Q5/8/8/8/8/7p/K7 w - - 0 1")
	check(hammer(g, "h2", "a1b1"), "hammer last mobile pawn")
	check(g.result == ChessGame.Result.STALEMATE, "no ordinary moves with frozen pawn and no cards -> stalemate")
	g = igame("k7/2Q5/8/8/8/8/7p/K7 w - - 0 1", [], [E])
	check(hammer(g, "h2", "a1b1") and g.result == ChessGame.Result.ONGOING, "expand card keeps the round alive")


func test_ashtray_seeded_burn() -> void:
	var a := igame(START, [], [E, S, R], 77)
	var b := igame(START, [], [E, S, R], 77)
	check(ashtray(a, "e2e4") and ashtray(b, "e2e4"), "two identical seeded burns")
	check(a.hand_kinds(B) == b.hand_kinds(B) and a.hand(B).size() == 2, "same seed -> same burned card")
	# Равновероятно среди экземпляров: [E, E, R] — «Расширение» сгорает ~2/3 раз.
	var burned_e := 0
	var kinds_seen := {}
	for s in 300:
		var g := igame(START, [], [E, E, R], 1000 + s)
		ashtray(g, "e2e4")
		var left := g.hand_kinds(B)
		if left.count(E) == 1:
			burned_e += 1
		kinds_seen[str(left)] = true
	check(burned_e > 170 and burned_e < 230, "duplicates count as separate copies (%d/300 burned E)" % burned_e)
	check(kinds_seen.size() == 2, "both outcomes happen")
	# Выбор определяется при подтверждении: отмены и просмотры до него ничего не меняют.
	var c := igame(START, [], [E, S, R], 77)
	for i in 10:
		c.item_status(ASHTRAY)
		c.duplicate_game()
	check(ashtray(c, "e2e4") and c.hand_kinds(B) == a.hand_kinds(B), "previews before confirm do not change the burned card")
	var d := igame(START, [], [E, S, R], 77)
	var burn_state := d.item_rng.state
	d.hammer_candidates()
	check(d.item_rng.state == burn_state, "previewing hammer targets leaves ashtray randomness untouched")
	check(ashtray(d, "e2e4") and d.hand_kinds(B) == a.hand_kinds(B),
		"switching from a hammer preview to ashtray burns the same card")
	var m: ChessMove = a.history[-1]
	check(m.item_kind == ASHTRAY and m.hand_after == 2 and not m.has_card() and m.card_kind == -1, "history records fact and new size only")


func test_ashtray_edge_cases() -> void:
	var g := igame(START, [E], [])
	check(item_code(g, ASHTRAY) == ChaosGame.ItemBlock.EMPTY_HAND, "empty opponent hand -> ashtray unavailable")
	check(ChaosGame.item_block_text(g.item_status(ASHTRAY)).contains("нет карт"), "empty hand reason")
	# Активации соперника исчерпаны — оставшуюся карту всё равно можно сжечь.
	g = igame(START, [], [R])
	g.used = [0, 2]
	g.load_fen(START)
	check(g.activations_left(B) == 0 and g.item_status(ASHTRAY).ok, "ashtray allowed against exhausted hand")
	check(ashtray(g, "d2d4"), "burn the last card")
	check(g.hand(B).is_empty() and g.used == [0, 2], "hand empty, used activations unchanged")
	check(play(g, "d7d5") and item_code(g, ASHTRAY) == ChaosGame.ItemBlock.EMPTY_HAND, "then nothing left to burn")
	# Без добора в этом раунде.
	g = igame(START, [], [E])
	check(ashtray(g, "e2e4") and g.hand(B).is_empty(), "no replacement card")


func test_ashtray_recalculates_results() -> void:
	# Пат: у чёрных нет обычных ходов, но «Расширение» спасало. Сжигание — пат.
	var fen := "7k/8/6Q1/8/8/8/8/K7 w - - 0 1"
	var g := igame(fen, [], [E])
	check(ashtray(g, "g6f7"), "ashtray + Qf7")
	check(g.hand(B).is_empty() and g.result == ChessGame.Result.STALEMATE, "burned last Expand -> stalemate")
	g = igame(fen, [], [E])
	check(play(g, "g6f7") and g.result == ChessGame.Result.ONGOING, "without ashtray round continues")
	# Пешечная крепость: только «Расширение» чёрных держало раунд.
	var wall := "4k3/8/8/p1p1p1p1/P1P1P1P1/8/8/4K3 w - - 0 1"
	g = igame(wall, [], [E])
	check(g.result == ChessGame.Result.ONGOING, "fortress alive while black holds Expand")
	check(ashtray(g, "e1d2"), "ashtray burns the only card")
	check(g.result == ChessGame.Result.DEAD_POSITION, "fortress becomes dead after burning")
	# Остаётся другое «Расширение» — раунд продолжается.
	g = igame(wall, [], [E, E], 3)
	check(ashtray(g, "e1d2") and g.result == ChessGame.Result.ONGOING, "second Expand keeps it alive")
	# Сожжённая карта «Сжатие» не влияет на крепость.
	g = igame(wall, [E], [S])
	check(ashtray(g, "e1d1") and g.result == ChessGame.Result.ONGOING, "white's own Expand still keeps it alive")


func test_item_clocks_and_history() -> void:
	var g := igame("4k3/8/8/8/8/8/P7/R3K3 w - - 10 20", [], [E, S])
	check(ashtray(g, "a1b1") and g.halfmove_clock == 11, "item + rook move: clock +1 once")
	g.set_hammer_candidates([])
	check(play(g, "e8e7"), "black")
	check(item_code(g, HAMMER) == ChaosGame.ItemBlock.NO_TARGETS, "no black non-king pieces")
	check(play(g, "e1e2 e7e6"), "moves")
	g = igame("4k3/3p4/8/8/8/8/P7/R3K3 w - - 10 20", [], [])
	check(hammer(g, "d7", "a2a3") and g.halfmove_clock == 0, "item + pawn move resets clock")
	check(g.history.size() == 1 and g.history[-1].item_kind == HAMMER and g.history[-1].item_target_name == "d7", "one record with item and target")
	check(g.fullmove_number == 20 and g.side_to_move == B, "fullmove and turn")


func test_item_repetition_keys() -> void:
	var a := igame(START)
	var b := ChaosGame.new()
	b.setup(START, [], [], [[1, 2], [2, 2]])
	check(a.position_key() != b.position_key(), "different item stock -> different position")
	var c := ChaosGame.new()
	c.setup(START, [], [], ChaosGame.full_stock())
	check(a.position_key() == c.position_key(), "same stock -> same position")
	# Одна и та же расстановка с действующей отметкой и без неё — разные позиции.
	var g := igame("r3k3/8/8/8/8/8/8/4K1N1 w - - 0 1")
	var h := igame("r3k3/8/8/8/8/8/8/4K1N1 w - - 0 1")
	check(play(h, "g1f3"), "plain move")
	g.set_hammer_candidates(["a8"])
	check(hammer(g, "a8", "g1f3"), "hammer + same move")
	check(g.board == h.board and g.side_to_move == h.side_to_move, "same placement")
	var keys_differ := g.position_key() != h.position_key()
	check(keys_differ, "active hammer mark and stock are part of the key")
	# Повторение: после предмета позиция новая, повторы считаются заново.
	g = igame("r3k3/8/8/8/8/8/8/4K1N1 w - - 0 1")
	check(play(g, "g1f3 e8d8 f3g1 d8e8"), "shuffle once")
	check(g.repetition_count() == 2, "start position seen twice")
	g.set_hammer_candidates(["a8"])
	check(hammer(g, "a8", "g1f3"), "hammer during shuffle")
	check(play(g, "e8d8 f3g1 d8e8"), "back to start placement")
	check(g.result == ChessGame.Result.ONGOING and g.repetition_count() == 1, "different stock: repetition count restarts")
	check(play(g, "g1f3 e8d8 f3g1 d8e8 g1f3 e8d8"), "repeat Nf3/Kd8 twice more")
	check(g.result == ChessGame.Result.THREEFOLD_REPETITION, "threefold with equal stock and no mark")
