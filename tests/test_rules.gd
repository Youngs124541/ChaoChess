extends RefCounted
## Тесты шахматных правил. Запуск: см. tests/run_tests.gd.

var failures: Array[String] = []
var passed := 0


func check(cond: bool, name: String) -> void:
	if cond:
		passed += 1
	else:
		failures.append(name)
		printerr("FAIL: ", name)


func sq(name: String) -> Vector2i:
	return Vector2i(name.unicode_at(0) - 97, name.substr(1).to_int() - 1)


## Играет ходы в нотации UCI ("e2e4", "e7e8q"). Возвращает false на нелегальном.
func play(g: ChessGame, moves: String) -> bool:
	for u in moves.split(" ", false):
		var promo := 0
		if u.length() == 5:
			promo = "pnbrqk".find(u[4]) + 1
		var m := g.find_move(sq(u.substr(0, 2)), sq(u.substr(2, 2)), promo)
		if m == null or not g.apply_move(m):
			check(false, "illegal in sequence: %s fen=%s" % [u, g.to_fen()])
			return false
	return true


func game(fen: String) -> ChessGame:
	var g := ChessGame.new()
	var ok := g.load_fen(fen)
	assert(ok)
	return g


func run() -> void:
	test_perft()
	test_basic_moves()
	test_checkmate()
	test_stalemate()
	test_castling()
	test_en_passant()
	test_promotion()
	test_no_king_capture_and_pins()
	test_dead_position()
	test_threefold()
	test_fifty_move()
	test_mate_before_draw_rules()
	test_fen_validation()
	test_reset()


func test_perft() -> void:
	var cases := [
		[ChessGame.START_FEN, [20, 400, 8902]],
		["r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", [48, 2039]],
		["8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", [14, 191, 2812]],
		["r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", [6, 264, 9467]],
		["rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", [44, 1486]],
	]
	for c in cases:
		var g := game(c[0])
		for d in c[1].size():
			var n := g.perft(d + 1)
			check(n == c[1][d], "perft %s depth %d: %d (expected %d)" % [c[0], d + 1, n, c[1][d]])


func test_basic_moves() -> void:
	var g := ChessGame.new()
	check(g.side_to_move == ChessGame.WHITE, "white moves first")
	check(g.legal_moves_from(sq("e2")).size() == 2, "e2 pawn has 2 moves")
	check(g.legal_moves_from(sq("e7")).is_empty(), "black cannot move on white's turn")
	check(play(g, "e2e4 d7d5"), "opening moves legal")
	var cap := g.find_move(sq("e4"), sq("d5"))
	check(cap != null and cap.is_capture() and cap.captured == -ChessGame.PAWN, "exd5 is a capture")
	g.apply_move(cap)
	check(g.piece_at(sq("d5")) == ChessGame.PAWN and g.piece_at(sq("e4")) == 0, "capture updates board")
	check(g.find_move(sq("e1"), sq("e3")) == null, "illegal king move rejected")


func test_checkmate() -> void:
	var g := ChessGame.new()
	check(play(g, "f2f3 e7e5 g2g4 d8h4"), "fool's mate sequence")
	check(g.result == ChessGame.Result.CHECKMATE and g.winner == ChessGame.BLACK, "fool's mate is checkmate for black")
	check(g.legal_moves().is_empty(), "no moves after mate")
	var g2 := ChessGame.new()
	check(play(g2, "e2e4 e7e5 f1c4 b8c6 d1h5 g8f6 h5f7"), "scholar's mate sequence")
	check(g2.result == ChessGame.Result.CHECKMATE and g2.winner == ChessGame.WHITE, "scholar's mate")
	var g3 := ChessGame.new()
	play(g3, "e2e4 f7f6 d2d4 g7g5")
	check(g3.result == ChessGame.Result.ONGOING, "not over before mate")
	check(play(g3, "d1h5") and g3.result == ChessGame.Result.CHECKMATE, "Qh5# mate")


func test_stalemate() -> void:
	var g := game("7k/8/6Q1/8/8/8/8/K7 w - - 0 1")
	check(play(g, "g6f7"), "Qf7 legal")
	check(g.result == ChessGame.Result.STALEMATE and g.winner == -1, "Qf7 is stalemate")
	check(not g.is_in_check(), "stalemated king not in check")


func test_castling() -> void:
	var fen := "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"
	var g := game(fen)
	check(g.find_move(sq("e1"), sq("g1")) != null, "white O-O available")
	check(g.find_move(sq("e1"), sq("c1")) != null, "white O-O-O available")
	play(g, "e1g1")
	check(g.piece_at(sq("g1")) == ChessGame.KING and g.piece_at(sq("f1")) == ChessGame.ROOK and g.piece_at(sq("h1")) == 0, "O-O moves rook")
	play(g, "e8c8")
	check(g.piece_at(sq("c8")) == -ChessGame.KING and g.piece_at(sq("d8")) == -ChessGame.ROOK and g.piece_at(sq("a8")) == 0, "black O-O-O moves rook")
	# Через атакованное поле f1 (чёрная ладья на f8) — нельзя, длинная — можно.
	g = game("4kr2/8/8/8/8/8/8/R3K2R w KQ - 0 1")
	check(g.find_move(sq("e1"), sq("g1")) == null, "cannot castle through attacked f1")
	check(g.find_move(sq("e1"), sq("c1")) != null, "queenside still allowed")
	# Поле назначения под ударом.
	g = game("4k1r1/8/8/8/8/8/8/4K2R w K - 0 1")
	check(g.find_move(sq("e1"), sq("g1")) == null, "cannot castle into attacked g1")
	# Под шахом.
	g = game("4k3/8/8/8/8/8/4r3/R3K2R w KQ - 0 1")
	check(g.find_move(sq("e1"), sq("g1")) == null and g.find_move(sq("e1"), sq("c1")) == null, "cannot castle out of check")
	# b1 под ударом не мешает длинной рокировке.
	g = game("1r2k3/8/8/8/8/8/8/R3K3 w Q - 0 1")
	check(g.find_move(sq("e1"), sq("c1")) != null, "attacked b1 does not block O-O-O")
	# Фигура между.
	g = game("4k3/8/8/8/8/8/8/RN2K2R w KQ - 0 1")
	check(g.find_move(sq("e1"), sq("c1")) == null, "piece on b1 blocks O-O-O")
	# Потеря прав после хода ладьёй и возврата.
	g = game("4k3/8/8/8/8/8/8/R3K2R w KQ - 0 1")
	play(g, "h1h2 e8e7 h2h1 e7e8")
	check(g.find_move(sq("e1"), sq("g1")) == null, "rook move loses O-O right")
	# Взятие ладьи в углу снимает право.
	g = game("r3k3/8/8/8/8/8/8/R3K3 w Qq - 0 1")
	play(g, "a1a8")
	check(g.castling_rights & ChessGame.CASTLE_BQ == 0, "captured rook loses castling right")


func test_en_passant() -> void:
	var g := ChessGame.new()
	play(g, "e2e4 a7a6 e4e5 d7d5")
	var ep := g.find_move(sq("e5"), sq("d6"))
	check(ep != null and ep.flag == ChessMove.Flag.EN_PASSANT, "en passant available")
	check(ep != null and ep.capture_square == sq("d5"), "ep capture square is d5")
	play(g, "e5d6")
	check(g.piece_at(sq("d5")) == 0 and g.piece_at(sq("d6")) == ChessGame.PAWN, "ep removes captured pawn")
	# Только сразу после двойного хода.
	g = ChessGame.new()
	play(g, "e2e4 a7a6 e4e5 d7d5 h2h3 h7h6")
	check(g.find_move(sq("e5"), sq("d6")) == null, "ep expires after one move")
	# Взятие на проходе, вскрывающее горизонталь на короля, нелегально.
	g = game("8/8/8/KPp4r/8/8/8/7k w - c6 0 1")
	check(g.find_move(sq("b5"), sq("c6")) == null, "ep exposing king on rank is illegal")


func test_promotion() -> void:
	var g := game("1n5k/P7/8/8/8/8/8/K7 w - - 0 1")
	var straight := g.find_moves(sq("a7"), sq("a8"))
	check(straight.size() == 4, "4 promotion choices forward")
	var takes := g.find_moves(sq("a7"), sq("b8"))
	check(takes.size() == 4 and takes[0].is_capture(), "4 promotion choices on capture")
	play(g, "a7b8n")
	check(g.piece_at(sq("b8")) == ChessGame.KNIGHT, "underpromotion to knight")
	g = game("7k/P7/8/8/8/8/8/K7 w - - 0 1")
	play(g, "a7a8q")
	check(g.piece_at(sq("a8")) == ChessGame.QUEEN and g.is_in_check(ChessGame.BLACK), "promote to queen gives check")
	g = game("k7/8/8/8/8/8/p7/7K b - - 0 1")
	play(g, "a2a1r")
	check(g.piece_at(sq("a1")) == -ChessGame.ROOK, "black promotes to rook")


func test_no_king_capture_and_pins() -> void:
	var g := game("4k3/8/8/8/8/8/4r3/4K3 w - - 0 1")
	for m in g.legal_moves():
		check(m.captured != ChessGame.KING and m.captured != -ChessGame.KING, "no king capture")
	# Связанная фигура не может уйти с линии.
	g = game("4r1k1/8/8/8/8/8/4B3/4K3 w - - 0 1")
	check(g.legal_moves_from(sq("e2")).is_empty(), "pinned bishop has no moves")
	# Король не может встать под удар.
	g = game("4k3/8/8/8/8/8/3r4/4K3 w - - 0 1")
	check(g.find_move(sq("e1"), sq("d2")) != null, "king may capture undefended rook")
	check(g.find_move(sq("e1"), sq("e2")) == null and g.find_move(sq("e1"), sq("d1")) == null, "king cannot step into attack")
	g = game("4k3/8/8/8/8/8/8/r3K3 w - - 0 1")
	check(g.find_move(sq("e1"), sq("d1")) == null and g.find_move(sq("e1"), sq("f1")) == null, "king cannot stay on attacked rank")
	var kinds := {}
	for m in g.legal_moves():
		kinds[ChessMove.square_name(m.to)] = true
	check(kinds.size() == 3, "only 3 escapes from rank check (d2 e2 f2)")


func test_dead_position() -> void:
	check(game("4k3/8/8/p1p1p1p1/P1P1P1P1/8/8/4K3 w - - 0 1").result == ChessGame.Result.DEAD_POSITION, "sealed pawn wall is dead")
	check(game("4k3/8/8/p1p1p3/P1P1P3/8/8/4K3 w - - 0 1").result == ChessGame.Result.ONGOING, "king can walk around incomplete wall")
	check(game("4k3/8/8/ppp1p1p1/PPP1P1P1/8/8/4K3 w - - 0 1").result == ChessGame.Result.ONGOING, "pawn capture opens wall")
	check(game("8/8/8/4k3/8/8/8/4K3 w - - 0 1").result == ChessGame.Result.DEAD_POSITION, "K vs K dead")
	check(game("8/8/8/4k3/8/8/8/4KB2 w - - 0 1").result == ChessGame.Result.DEAD_POSITION, "K+B vs K dead")
	check(game("8/8/8/4k3/8/8/8/4KN2 w - - 0 1").result == ChessGame.Result.DEAD_POSITION, "K+N vs K dead")
	check(game("5b2/8/8/4k3/8/8/8/2B1K3 w - - 0 1").result == ChessGame.Result.DEAD_POSITION, "same-color bishops dead")
	check(game("4k1b1/8/8/8/8/8/8/2B1K3 w - - 0 1").result == ChessGame.Result.ONGOING, "opposite bishops not dead")
	check(game("8/8/8/4k3/8/8/8/3NKN2 w - - 0 1").result == ChessGame.Result.ONGOING, "two knights not auto-dead")
	check(game("8/8/8/4k3/8/8/8/4KR2 w - - 0 1").result == ChessGame.Result.ONGOING, "K+R vs K not dead")
	# Через взятие.
	var g := game("4k3/8/8/8/8/8/3r4/4K3 w - - 0 1")
	check(g.result == ChessGame.Result.ONGOING, "K vs K+R ongoing")
	check(play(g, "e1d2"), "Kxd2 legal")
	check(g.result == ChessGame.Result.DEAD_POSITION, "capturing last piece -> dead position")


func test_threefold() -> void:
	var g := ChessGame.new()
	check(play(g, "g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1"), "repetition moves")
	check(g.result == ChessGame.Result.ONGOING, "only twice before last move")
	play(g, "f6g8")
	check(g.result == ChessGame.Result.THREEFOLD_REPETITION, "threefold after third occurrence")
	check(g.legal_moves().is_empty(), "moves locked after draw")
	# Права на рокировку различают позиции.
	g = game("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
	play(g, "e1e2 e8e7 e2e1 e7e8 e1e2 e8e7 e2e1 e7e8")
	check(g.result == ChessGame.Result.ONGOING, "start position (with rights) not repeated")
	check(play(g, "e1e2 e8e7"), "continue repetition")
	check(g.result == ChessGame.Result.THREEFOLD_REPETITION, "position without rights repeated 3 times")
	# Поле взятия на проходе учитывается только если взятие легально.
	g = ChessGame.new()
	play(g, "e2e4 g8f6 g1f3 f6g8 f3g1 g8f6 g1f3 f6g8 f3g1")
	# Начальная позиция с пешкой e4 и ходом чёрных: после e2e4 ep=e3, но взятия нет,
	# поэтому позиция совпадает с последующими повторами.
	check(g.result == ChessGame.Result.THREEFOLD_REPETITION, "ep square ignored when no legal ep")
	g = game("4k3/8/8/8/4p3/8/3P4/4K1N1 w - - 0 1")
	play(g, "d2d4 e8d8 g1f3 d8e8 f3g1 e8d8 g1f3 d8e8 f3g1")
	# После d2d4 у чёрных есть взятие e4xd3 e.p., значит та позиция другая.
	check(g.result == ChessGame.Result.ONGOING, "ep-available position differs (2 repeats only)")
	check(play(g, "e8d8"), "continue repetition")
	check(g.result == ChessGame.Result.THREEFOLD_REPETITION, "then third repeat of another position")


func test_fifty_move() -> void:
	var g := game("4k3/8/8/8/8/8/8/R3K3 w - - 98 80")
	play(g, "a1a2")
	check(g.result == ChessGame.Result.ONGOING and g.halfmove_clock == 99, "99 halfmoves ongoing")
	play(g, "e8d8")
	check(g.result == ChessGame.Result.FIFTY_MOVE_RULE, "100 halfmoves -> draw")
	g = game("4k3/8/8/8/8/8/P7/R3K3 w - - 99 80")
	play(g, "a2a3")
	check(g.result == ChessGame.Result.ONGOING and g.halfmove_clock == 0, "pawn move resets clock")


func test_mate_before_draw_rules() -> void:
	# Матующий ход на 100-м полуходе — это мат, а не ничья.
	var g := game("6k1/5ppp/8/8/8/8/8/R5K1 w - - 99 80")
	play(g, "a1a8")
	check(g.result == ChessGame.Result.CHECKMATE and g.winner == ChessGame.WHITE, "mate beats fifty-move rule")


func test_fen_validation() -> void:
	var g := ChessGame.new()
	check(not g.load_fen("4k3/8/8/8/8/8/8/4K3 x - - 0 1"), "reject bad side to move")
	check(not g.load_fen("8/8/8/8/8/8/8/4K3 w - - 0 1"), "reject missing king")
	check(g.load_fen("4k3/8/8/8/8/8/8/4K3 w KQkq z9 0 1") and g.castling_rights == 0 and g.ep_square == ChessMove.NO_SQUARE, "drop impossible rights and ep")
	check(g.to_fen() == "4k3/8/8/8/8/8/8/4K3 w - - 0 1", "clean FEN after load")


func test_reset() -> void:
	var g := ChessGame.new()
	play(g, "f2f3 e7e5 g2g4 d8h4")
	g.reset()
	check(g.result == ChessGame.Result.ONGOING and g.history.is_empty(), "reset clears result/history")
	check(g.to_fen() == ChessGame.START_FEN, "reset restores start FEN")
	check(g.legal_moves().size() == 20 and g.position_counts.size() == 1, "reset restores moves & repetition table")
