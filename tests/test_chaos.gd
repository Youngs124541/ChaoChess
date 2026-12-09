extends RefCounted
## Тесты правил карт хаоса (этап 2). Запуск: см. tests/run_tests.gd.

const E := ChaosGame.Card.EXPAND
const S := ChaosGame.Card.SHRINK
const R := ChaosGame.Card.ROOK_STEP
const START := ChessGame.START_FEN

var failures: Array[String] = []
var passed := 0


func check(cond: bool, name: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(name)
		printerr("FAIL: ", name)


func game(fen: String, w: Array = [], b: Array = []) -> ChaosGame:
	var g := ChaosGame.new()
	var ok := g.setup(fen, w, b)
	assert(ok, "bad fen " + fen)
	return g


## Клетка по устойчивому имени на текущей доске партии.
func at(g: ChessGame, n: String) -> Vector2i:
	return g.square_from_name(n)


func piece(g: ChessGame, n: String) -> int:
	var s := at(g, n)
	return ChessGame.EMPTY if s == ChessMove.NO_SQUARE else g.piece_at(s)


## Обычные ходы в устойчивой нотации ("e2e4", "z1z5", "e7e8q").
func play(g: ChessGame, moves: String) -> bool:
	for u in moves.split(" ", false):
		var promo := "pnbrqk".find(u[4]) + 1 if u.length() == 5 else 0
		var m := g.find_move(at(g, u.substr(0, 2)), at(g, u.substr(2, 2)), promo)
		if m == null or not g.apply_move(m):
			check(false, "illegal in sequence: %s fen=%s" % [u, g.to_fen()])
			return false
	return true


## id первой карты вида kind в руке ходящей стороны.
func card(g: ChaosGame, kind: int, color := -1) -> int:
	if color < 0:
		color = g.side_to_move
	for c in g.hand(color):
		if c.kind == kind:
			return c.id
	return -1


## Карта размера + ход в устойчивой нотации (имена клеток доски после изменения).
func resize(g: ChaosGame, kind: int, u: String) -> bool:
	var id := card(g, kind)
	var pv := g.preview_resize(id)
	if pv == null:
		return false
	var promo := "pnbrqk".find(u[4]) + 1 if u.length() == 5 else 0
	return g.apply_resize_card(id, pv.square_from_name(u.substr(0, 2)), pv.square_from_name(u.substr(2, 2)), promo)


func step(g: ChaosGame, u: String) -> bool:
	return g.apply_rook_step(card(g, R), at(g, u.substr(0, 2)), at(g, u.substr(2, 2)))


func status_code(g: ChaosGame, kind: int) -> int:
	return g.kind_status(kind).code


func run() -> void:
	test_deal()
	test_limits()
	test_width_transitions()
	test_round_trip_and_new_edges()
	test_preview_cancel_and_double_confirm()
	test_rook_step()
	test_castling_after_resize()
	test_en_passant_with_cards()
	test_clocks_and_history()
	test_results_with_cards()
	test_repetition_keys()
	test_pawn_fortress_with_cards()
	test_wide_fen()


func test_deal() -> void:
	var g := ChaosGame.new()
	check(g.deal(START, 7), "deal with seed")
	check(g.hand(ChessGame.WHITE).size() == 3 and g.hand(ChessGame.BLACK).size() == 3, "three cards each at start")
	check(g.activations_left(ChessGame.WHITE) == 2 and g.activations_left(ChessGame.BLACK) == 2, "two activations each")
	var ids := {}
	for color in [0, 1]:
		for c in g.hand(color):
			ids[c.id] = true
			check(c.kind in [E, S, R], "card kind valid")
	check(ids.size() == 6, "each copy is a separate card")
	var g2 := ChaosGame.new()
	g2.deal(START, 7)
	check(g.hand_kinds(0) == g2.hand_kinds(0) and g.hand_kinds(1) == g2.hand_kinds(1), "same seed -> same deal")
	# На многих seed встречаются все виды и повторы.
	var seen := {}
	var dup := false
	for s in 40:
		g2.deal(START, s)
		var k := g2.hand_kinds(0)
		for x in k:
			seen[x] = true
		if k[0] == k[1] or k[1] == k[2]:
			dup = true
	check(seen.size() == 3 and dup, "all kinds dealt, duplicates allowed")
	var h := game(START, [S, R, E], [])
	check(h.hand_kinds(0) == [E, S, R] and h.hand(1).is_empty(), "explicit hands")


func test_limits() -> void:
	# Ладьи могут шагать по диагонали у обеих сторон.
	var fen := "r3k3/8/8/8/8/8/8/R3K3 w - - 0 1"
	var g := game(fen, [R, R, R], [R, R, R])
	check(step(g, "a1b2"), "white step 1")
	check(g.side_to_move == ChessGame.BLACK, "turn passes after card")
	check(not g.apply_rook_step(g.hand(ChessGame.WHITE)[0].id, at(g, "b2"), at(g, "c3")), "white cannot play second card in same turn")
	check(g.history.size() == 1, "one record for the turn")
	check(step(g, "a8b7"), "black step 1 (independent limit)")
	check(step(g, "b2c3"), "white step 2")
	check(g.activations_left(ChessGame.WHITE) == 0 and g.activations_left(ChessGame.BLACK) == 1, "independent counters")
	check(play(g, "e8d8"), "black ordinary move, saving card")
	check(status_code(g, R) == ChaosGame.Block.LIMIT, "third activation blocked")
	check(not step(g, "c3d4"), "third rook step refused")
	check(g.hand(ChessGame.WHITE).size() == 1, "third card stays in hand")
	check(play(g, "c3c4"), "white ordinary move after limit")
	check(step(g, "b7c6"), "black still has its second activation")
	check(g.activations_left(ChessGame.BLACK) == 0 and g.hand(ChessGame.BLACK).size() == 1, "black limit reached too")


func test_width_transitions() -> void:
	var open := "4k3/8/8/8/8/8/3P4/4K3 w - - 0 1"
	var g := game(open, [E, E, S], [S, S, E])
	check(resize(g, E, "e1e2") and g.width == 10, "8x8 -> 10x8")
	g = game("5k4/10/10/10/10/10/4P5/5K4 w - - 0 1", [E, S], [])
	check(g.width == 10 and status_code(g, E) == ChaosGame.Block.MAX_WIDTH, "expand refused at width 10")
	check(resize(g, S, "e1e2") and g.width == 8, "10x8 -> 8x8")
	g = game(open, [S], [])
	check(resize(g, S, "e1e2") and g.width == 6, "8x8 -> 6x8")
	g = game("3k2/6/6/6/6/6/2P3/3K2 w - - 0 1", [S, E], [])
	check(g.width == 6 and status_code(g, S) == ChaosGame.Block.MIN_WIDTH, "shrink refused at width 6")
	check(resize(g, E, "e1e2") and g.width == 8, "6x8 -> 8x8")
	# Сжатие блокирует хотя бы одна фигура на любом краю.
	g = game("4k3/8/8/8/8/8/3P4/N3K3 w - - 0 1", [S], [])
	var st := g.kind_status(S)
	check(st.code == ChaosGame.Block.EDGE_OCCUPIED and st.detail == "a1", "left edge piece blocks shrink")
	g = game("4k3/7p/8/8/8/8/8/4K3 w - - 0 1", [S], [])
	check(g.kind_status(S).detail == "h7", "right edge (enemy) piece blocks shrink")
	check(not resize(g, S, "e1e2") and g.width == 8, "blocked shrink not applied")
	g = game(START, [S], [])
	st = g.kind_status(S)
	check(st.code == ChaosGame.Block.EDGE_OCCUPIED and st.detail.begins_with("a1"), "start position shrink blocked with reason")
	check(ChaosGame.block_text(st).begins_with("Край занят: a1"), "reason text names squares")


func test_round_trip_and_new_edges() -> void:
	var g := game(START, [E, S], [])
	var before := {}
	for n in ["a1", "h1", "e1", "a8", "h8", "d2"]:
		before[n] = piece(g, n)
	# Рокировочная ладья a1 → новая клетка z1 в том же действии.
	check(resize(g, E, "a1z1"), "expand + rook to new edge z1")
	check(g.width == 10 and piece(g, "z1") == ChessGame.ROOK and piece(g, "a1") == 0, "rook on z1")
	check(g.history[-1].to_name == "z1" and g.history[-1].from_name == "a1", "stable names in history")
	check(g.castling_rights & ChessGame.CASTLE_WQ == 0, "a1 rook moved: O-O-O right lost")
	check(play(g, "h7h5"), "black reply")
	check(g.find_move(at(g, "z1"), at(g, "z8")) != null and g.find_move(at(g, "z1"), at(g, "z7")) != null, "rook slides along new file")
	check(g.find_move(at(g, "b1"), at(g, "z3")) == null, "b1-z3 is not a knight move")
	check(g.find_move(at(g, "b1"), at(g, "z2")) != null, "Nb1-z2 onto new file")
	check(play(g, "z1z7"), "rook z1-z7 from new edge")
	check(g.is_in_check(ChessGame.BLACK) == false, "no check from z7")
	# Возврат 8 → 10 → 8 без хода с края: позиция совпадает.
	g = game(START, [E], [S])
	check(resize(g, E, "g1f3"), "expand with Nf3")
	check(g.width == 10 and piece(g, "a1") == ChessGame.ROOK and g.square_from_name("a1") == Vector2i(1, 0), "a1 keeps name, internal index shifted")
	check(g.square_name(Vector2i(0, 0)) == "z1" and g.square_name(Vector2i(9, 7)) == "i8", "new edge names z/i")
	check(resize(g, S, "b8c6"), "black shrinks back with Nc6")
	check(g.width == 8, "back to 8")
	var ref := ChessGame.new()
	ref.load_fen(START)
	check(play(ref, "g1f3 b8c6") and ref.board == g.board, "8->10->8 placement equals plain game")
	check(ref.to_fen().split(" ")[0] == g.to_fen().split(" ")[0], "same FEN placement after round trip")
	for n in before:
		check(piece(g, n) == before[n], "piece on %s preserved" % n)
	# Ходы с новых крайних клеток для чёрных (правый край i).
	g = game("4k2r/8/8/8/8/8/8/4K3 b - - 0 1", [], [E])
	check(resize(g, E, "h8i8") and piece(g, "i8") == -ChessGame.ROOK, "black rook to i8")
	check(g.castling_rights == 0, "fen had no rights")
	check(play(g, "e1d1") and g.find_move(at(g, "i8"), at(g, "i1")) != null, "rook i8-i1 available")


func test_preview_cancel_and_double_confirm() -> void:
	var g := game(START, [E, S, R], [E])
	var fen := g.to_fen()
	var key := g.position_key()
	var counts: Dictionary = g.position_counts.duplicate()
	var id := card(g, E)
	var pv := g.preview_resize(id)
	check(pv != null and pv.width == 10 and pv.is_preview, "preview created")
	check(pv.legal_moves().size() == 24, "preview: 20 moves + Ra1-z1, Rh1-i1, Nb1-z2, Ng1-i2")
	check(pv.result == ChessGame.Result.ONGOING, "preview shows no result")
	check(not pv.kind_status(E).ok, "no cards inside preview")
	# Отмена = просто отбросить копию.
	check(g.to_fen() == fen and g.width == 8 and g.position_key() == key, "preview leaves game untouched")
	check(g.position_counts == counts and g.history.is_empty(), "preview does not count positions")
	check(g.hand(0).size() == 3 and g.used == [0, 0], "card kept after cancel")
	var a := pv.square_from_name("e2")
	var b := pv.square_from_name("e4")
	check(g.apply_resize_card(id, a, b), "confirm")
	check(not g.apply_resize_card(id, a, b), "second confirm refused")
	check(g.history.size() == 1 and g.used == [1, 0] and g.hand(0).size() == 2, "recorded once")
	check(g.side_to_move == ChessGame.BLACK and g.width == 10, "state after confirm")
	# Нелегальный ход в просмотре не применяет карту.
	var g2 := game(START, [E], [])
	var pv2 := g2.preview_resize(card(g2, E))
	check(not g2.apply_resize_card(card(g2, E), pv2.square_from_name("e2"), pv2.square_from_name("e5")), "illegal move with card refused")
	check(g2.width == 8 and g2.hand(0).size() == 1 and g2.used == [0, 0], "nothing spent on refusal")
	# Нельзя использовать чужую карту.
	var g3 := game(START, [], [E])
	check(g3.preview_resize(g3.hand(1)[0].id) == null, "cannot preview opponent card")


func test_rook_step() -> void:
	var g := game("4k3/8/8/8/8/8/8/R3K2R w KQ - 0 1", [R, R], [])
	var targets := []
	for m in g.rook_step_targets(at(g, "a1")):
		targets.append(g.square_name(m.to))
	check(targets == ["b2"], "a1 rook: only b2")
	check(step(g, "h1g2"), "h1-g2 rook step")
	check(piece(g, "g2") == ChessGame.ROOK and piece(g, "h1") == 0, "rook moved diagonally")
	check(g.castling_rights & ChessGame.CASTLE_WK == 0 and g.castling_rights & ChessGame.CASTLE_WQ != 0, "O-O right lost, O-O-O kept")
	check(g.side_to_move == ChessGame.BLACK and g.history[-1].flag == ChessMove.Flag.ROOK_STEP, "step is the whole turn")
	check(g.history[-1].has_card() and g.history[-1].card_kind == R, "history marks card")
	# Занятое поле и взятие запрещены, чужую ладью выбрать нельзя.
	g = game("4k2r/8/8/8/8/8/1p6/R3K3 w - - 0 1", [R], [])
	check(g.rook_step_targets(at(g, "a1")).is_empty(), "occupied diagonal (enemy) not allowed")
	check(g.rook_step_targets(at(g, "h8")).is_empty(), "enemy rook not selectable")
	check(status_code(g, R) == ChaosGame.Block.NO_ROOK_STEP, "no step -> blocked")
	g = game("4k3/8/8/8/8/8/1P6/R3K3 w - - 0 1", [R], [])
	check(g.rook_step_targets(at(g, "a1")).is_empty(), "own piece on diagonal blocks")
	check(status_code(game("4k3/8/8/8/8/8/3P4/4K3 w - - 0 1", [R]), R) == ChaosGame.Block.NO_ROOK, "no rook")
	# Связанная ладья.
	g = game("4r1k1/8/8/8/8/8/4R3/4K3 w - - 0 1", [R], [])
	check(g.rook_step_targets(at(g, "e2")).is_empty() and status_code(g, R) == ChaosGame.Block.NO_ROOK_STEP, "pinned rook cannot step")
	# Шах после манёвра и мат.
	g = game("4k3/8/8/8/8/8/8/3RK3 w - - 0 1", [R], [])
	check(step(g, "d1e2") and g.is_in_check(ChessGame.BLACK), "step gives check along file")
	check(g.result == ChessGame.Result.ONGOING, "check, not mate")
	g = game("6k1/5ppp/8/8/8/8/8/1R4K1 w - - 0 1", [R], [])
	check(step(g, "b1a2") and not g.is_in_check(ChessGame.BLACK), "quiet step")
	g = game("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", [R], [])
	check(not step(g, "a1b8"), "only adjacent squares")
	g = game("6k1/R4ppp/8/8/8/8/8/6K1 w - - 0 1", [R], [])
	check(step(g, "a7b8") and g.result == ChessGame.Result.CHECKMATE and g.winner == ChessGame.WHITE, "rook step mates on back rank")
	# Карты блокируются при шахе.
	g = game("4k3/8/8/8/8/8/4r3/R3K3 w - - 0 1", [R, E], [])
	check(status_code(g, R) == ChaosGame.Block.CHECK and status_code(g, E) == ChaosGame.Block.CHECK, "cards blocked in check")
	check(ChaosGame.block_text(g.kind_status(E)).contains("шахом"), "check reason text")


func test_castling_after_resize() -> void:
	var g := game("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1", [E], [E])
	var pv := g.preview_resize(card(g, E))
	check(pv.find_move(pv.square_from_name("e1"), pv.square_from_name("g1")) != null, "O-O offered in 10-wide preview")
	check(pv.find_move(pv.square_from_name("e1"), pv.square_from_name("c1")) != null, "O-O-O offered in 10-wide preview")
	check(resize(g, E, "e1g1"), "expand + castle")
	check(piece(g, "g1") == ChessGame.KING and piece(g, "f1") == ChessGame.ROOK and piece(g, "h1") == 0, "castled with h1 rook onto f1/g1")
	check(play(g, "a8b8"), "black rook move")
	g = game("r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1", [], [E])
	check(resize(g, E, "e8c8"), "black expand + O-O-O")
	check(piece(g, "c8") == -ChessGame.KING and piece(g, "d8") == -ChessGame.ROOK and piece(g, "z8") == 0, "black long castle on 10-wide")
	check(play(g, "e1g1"), "white O-O on 10-wide (no card)")
	check(piece(g, "g1") == ChessGame.KING and piece(g, "f1") == ChessGame.ROOK and piece(g, "i1") == 0, "white castles after opponent's expansion")
	# Ладья ушла и вернулась — расширение право не восстанавливает.
	g = game("4k3/8/8/8/8/8/8/R3K2R w KQ - 0 1", [E], [])
	play(g, "h1h2 e8e7 h2h1 e7e8")
	check(resize(g, E, "a1a2"), "expand later")
	check(play(g, "e8e7") and g.find_move(at(g, "e1"), at(g, "g1")) == null, "returned rook: no O-O after resize")
	# Поле между королём и ладьёй на 10-ширине занято — нет рокировки.
	g = game("5k4/10/10/10/10/10/10/1R1N1K2R1 w KQ - 0 1", [], [])
	check(g.width == 10 and g.castling_rights & ChessGame.CASTLE_WQ != 0, "10-wide FEN castling rights")
	check(g.find_move(at(g, "e1"), at(g, "c1")) == null, "knight on c1 blocks O-O-O")
	check(g.find_move(at(g, "e1"), at(g, "g1")) != null, "O-O fine on 10-wide FEN")


func test_en_passant_with_cards() -> void:
	var fen := "4k3/3p4/8/4P3/8/8/8/4K3 b - - 0 1"
	var g := game(fen, [E, R], [])
	check(play(g, "d7d5"), "double push")
	var ep_before := g.ep_square
	var pv := g.preview_resize(card(g, E))
	check(g.ep_square == ep_before, "preview keeps ep right")
	check(pv.find_move(pv.square_from_name("e5"), pv.square_from_name("d6")) != null, "ep available in preview")
	check(resize(g, E, "e5d6"), "expand + en passant")
	check(piece(g, "d6") == ChessGame.PAWN and piece(g, "d5") == 0, "ep capture removed pawn")
	check(g.history[-1].flag == ChessMove.Flag.EN_PASSANT and g.history[-1].to_name == "d6", "recorded as ep")
	# Шаг ладьи гасит право на взятие на проходе.
	g = game("4k3/3p4/8/4P3/8/8/8/R3K3 b - - 0 1", [R], [])
	play(g, "d7d5")
	check(g.find_move(at(g, "e5"), at(g, "d6")) != null, "ep available")
	check(step(g, "a1b2"), "rook step instead")
	check(g.ep_square == ChessMove.NO_SQUARE, "ep right gone after rook step")
	play(g, "e8e7")
	check(g.find_move(at(g, "e5"), at(g, "d6")) == null, "no ep later")


func test_clocks_and_history() -> void:
	var g := game("4k3/8/8/8/8/8/P7/R3K3 w - - 10 20", [E, S], [])
	check(resize(g, E, "a1b1") and g.halfmove_clock == 11, "resize+rook move: clock +1 once")
	play(g, "e8e7")
	check(resize(g, S, "a2a3") and g.halfmove_clock == 0, "resize+pawn: clock reset")
	check(g.history.size() == 3, "one history entry per turn")
	var last: ChessMove = g.history[-1]
	check(last.card_kind == S and last.width_before == 10 and last.width_after == 8 and last.board_width == 8, "widths recorded")
	check(g.fullmove_number == 21, "fullmove counter")


func test_results_with_cards() -> void:
	# Мат при оставшихся картах.
	var g := game(START, [E, S, R], [E, S, R])
	check(play(g, "f2f3 e7e5 g2g4 d8h4"), "fool's mate")
	check(g.result == ChessGame.Result.CHECKMATE and g.winner == ChessGame.BLACK, "mate despite cards in hand")
	# Пат со спасительным «Расширением»: король h8 уходит на i8.
	var fen := "7k/8/6Q1/8/8/8/8/K7 w - - 0 1"
	g = game(fen, [], [E])
	check(play(g, "g6f7"), "Qf7")
	check(g.result == ChessGame.Result.ONGOING and g.legal_moves().is_empty(), "no ordinary moves, but round continues")
	check(g.kind_status(E).ok, "expand is the saving action")
	check(resize(g, E, "h8i8") and piece(g, "i8") == -ChessGame.KING, "king escapes to new file")
	# Без карт / с исчерпанными активациями / с бесполезной картой — пат как раньше.
	g = game(fen, [], [])
	play(g, "g6f7")
	check(g.result == ChessGame.Result.STALEMATE, "stalemate with empty hands")
	g = game(fen, [], [E])
	g.used = [0, 2]
	g.load_fen(fen)
	play(g, "g6f7")
	check(g.result == ChessGame.Result.STALEMATE, "stalemate with exhausted activations")
	g = game(fen, [], [S, R])
	play(g, "g6f7")
	check(g.result == ChessGame.Result.STALEMATE, "stalemate when cards cannot help (h8 on edge, no rook)")
	# Два голых короля — ничья сразу, даже с картами.
	g = game("4k3/8/8/8/8/8/3r4/4K3 w - - 0 1", [E, S, R], [E, S, R])
	check(play(g, "e1d2") and g.result == ChessGame.Result.DEAD_POSITION, "K vs K dead with cards")
	check(game("8/8/8/4k3/8/8/8/4KN2 w - - 0 1", [E, E, E], [E]).result == ChessGame.Result.DEAD_POSITION, "K+N vs K dead with cards")
	# Мат ходом после «Расширения».
	g = game("6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1", [E], [])
	check(resize(g, E, "a1a8") and g.result == ChessGame.Result.CHECKMATE, "mate in the same action as expand")


func test_repetition_keys() -> void:
	var a := game(START, [E, S, R], [R, R, E])
	var b := game(START, [R, E, S], [E, R, R])
	check(a.position_key() == b.position_key(), "card order does not create a new position")
	var c := game(START, [E, E, R], [R, R, E])
	check(a.position_key() != c.position_key(), "hand composition matters")
	var d := game(START, [E, S, R], [R, R, E])
	d.used = [1, 0]
	check(a.position_key() != d.position_key(), "remaining activations matter")
	var w10 := game("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", [], [])
	check(not w10.position_key().is_empty(), "key exists")
	# Повторение с неиспользованными картами по-прежнему ничья.
	var g := game(START, [E, S, R], [R, R, E])
	check(play(g, "g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8"), "shuffle")
	check(g.result == ChessGame.Result.THREEFOLD_REPETITION, "threefold with cards in hand")
	# Ход с картой меняет руку — прежние повторы не считаются.
	g = game("4k3/8/8/8/8/8/8/R3K1N1 w - - 0 1", [R], [])
	play(g, "g1f3 e8d8 f3g1 d8e8")
	check(step(g, "a1b2"), "card used")
	check(play(g, "e8d8 b2b1 d8d7 b1a1 d7e8"), "back to old placement")
	check(g.result == ChessGame.Result.ONGOING and g.repetition_count() == 1, "position after card is new (hand changed)")


func test_pawn_fortress_with_cards() -> void:
	var wall := "4k3/8/8/p1p1p1p1/P1P1P1P1/8/8/4K3 w - - 0 1"
	check(game(wall).result == ChessGame.Result.DEAD_POSITION, "fortress dead without cards")
	check(game(wall, [S, R], [S]).result == ChessGame.Result.DEAD_POSITION, "shrink/rook step cannot open it")
	check(game(wall, [], [E]).result == ChessGame.Result.ONGOING, "opponent expand keeps round alive")
	var g := game(wall, [E], [])
	check(g.result == ChessGame.Result.ONGOING, "own expand keeps round alive")
	g.used = [2, 0]
	g.load_fen(wall)
	check(g.result == ChessGame.Result.DEAD_POSITION, "expand without activations: dead again")
	# Расширение действительно открывает обход.
	g = game(wall, [E], [])
	check(resize(g, E, "e1d2"), "expand in fortress")
	check(g.result == ChessGame.Result.ONGOING, "after expand fortress is not proven dead")
	var probe := ChessGame.new()
	probe.load_fen(g.to_fen())
	check(probe.result == ChessGame.Result.ONGOING, "10-wide wall with open edges is not dead even without cards")
	var sealed := "4k3/8/8/p1p1p1p1/P1P1P1Pp/7P/8/4K3 w - - 0 1"
	check(game(sealed, [E], [E]).result == ChessGame.Result.DEAD_POSITION,
		"expansion does not prevent a draw when both kings are still blocked")


func test_wide_fen() -> void:
	var g := ChessGame.new()
	var f10 := "1r3k2r1/10/10/10/10/10/10/1R3K2R1 w KQkq - 0 1"
	check(g.load_fen(f10) and g.width == 10 and g.to_fen() == f10, "10-wide FEN round trip with rights")
	check(g.find_move(at(g, "e1"), at(g, "g1")) != null, "O-O on 10-wide position")
	var f6 := "2k3/6/6/6/6/6/6/2K3 w - - 0 1"
	check(g.load_fen(f6) and g.width == 6 and g.to_fen() == f6, "6-wide FEN round trip")
	check(not g.load_fen("4k2/7/7/7/7/7/7/4K2 w - - 0 1"), "odd width rejected")
	check(g.width == 6, "failed load keeps state")
