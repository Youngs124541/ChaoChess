extends "res://tests/test_bot.gd"
## Тесты правил этапа 6А без сцены: редкости карт, «Боковой шаг», «Барьер»,
## «Раскол поля», «Наручники», безопасность короля с учётом наступления и
## истечения эффектов, шах/мат/пат до и после истечения, ключи повторения,
## и самостоятельный выбор каждого нового эффекта перчатками.

const SIDE := ChaosGame.Card.SIDE_STEP
const BAR := ChaosGame.Card.BARRIER
const RIFT := ChaosGame.Card.RIFT
const CUFFS := ChaosGame.Item.CUFFS


## Партия тестовой раздачи F2: предметы с «Наручниками».
func tgame(fen: String, w: Array = [], b: Array = [], seed := 1) -> ChaosGame:
	var g := ChaosGame.new()
	var ok := g.setup(fen, w, b, ChaosGame.test_stock())
	assert(ok, "bad fen " + fen)
	g.seed_items(seed)
	return g


func names_of(g: ChessGame, moves: Array) -> Array:
	var out := []
	for m in moves:
		out.append(g.square_name(m.to))
	out.sort()
	return out


func legal_uci(g: ChessGame) -> Array:
	var out := []
	for m in g.legal_moves():
		out.append(g.square_name(m.from) + g.square_name(m.to))
	return out


func barrier_move(g: ChaosGame, sq: String, u: String) -> bool:
	return g.apply_barrier_card(card(g, BAR), at(g, sq), at(g, u.substr(0, 2)), at(g, u.substr(2, 2)))


func rift_move(g: ChaosGame, u: String) -> bool:
	return g.apply_rift_card(card(g, RIFT), at(g, u.substr(0, 2)), at(g, u.substr(2, 2)))


func cuffs(g: ChaosGame, u: String) -> bool:
	return g.apply_item(CUFFS, ChessMove.NO_SQUARE, at(g, u.substr(0, 2)), at(g, u.substr(2, 2)))


func run() -> void:
	test_rarity_and_pool()
	test_sidestep()
	test_sidestep_king_safety_with_expiry()
	test_barrier_blocks_and_expires()
	test_barrier_preview_and_status()
	test_barrier_check_and_mate_after_expiry()
	test_barrier_stalemate_before_expiry()
	test_barrier_prevents_stalemate()
	test_dead_positions_with_chaos_cards()
	test_rift_blocks_everything()
	test_rift_lifetime_and_king_safety()
	test_rift_mate_after_close()
	test_rift_with_width_change()
	test_effect_repetition_keys()
	test_cuffs()
	test_bot_sidestep()
	test_bot_barrier()
	test_bot_rift()
	test_bot_cuffs()
	test_bot_hidden_new_cards()


func test_rarity_and_pool() -> void:
	check(ChaosGame.rarity_of(R) == ChaosGame.Rarity.COMMON and ChaosGame.rarity_of(SIDE) == ChaosGame.Rarity.COMMON, "rook step and side step are common")
	check(ChaosGame.rarity_of(BAR) == ChaosGame.Rarity.RARE, "barrier is rare")
	for k in [E, S, RIFT]:
		check(ChaosGame.rarity_of(k) == ChaosGame.Rarity.EPIC, "epic: %s" % ChaosGame.CARD_NAMES[k])
	check(ChaosGame.CARD_KINDS == [E, S, R], "standard deal keeps the current pool")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var drawn := ChaosGame.draw_kinds(rng, 300)
	check(not drawn.has(SIDE) and not drawn.has(BAR) and not drawn.has(RIFT), "new cards never dealt in standard rounds")
	var std := ChaosGame.full_stock()
	check(std[0][CUFFS] == 0 and std[1][CUFFS] == 0, "standard stock has no handcuffs")
	var g := igame(START)
	check(g.dealt_items == [HAMMER, ASHTRAY], "standard round shows hammer and ashtray only")
	var t := tgame(START)
	check(t.item_count(W, CUFFS) == 1 and t.item_count(B, CUFFS) == 1 and CUFFS in t.dealt_items, "test stock adds handcuffs")


func test_sidestep() -> void:
	var g := tgame("4k3/8/8/8/2pP4/8/8/4K3 w - - 3 10", [SIDE], [E])
	var id := card(g, SIDE)
	check(g.card_status(id).ok, "side step available")
	check(names_of(g, g.sidestep_targets(at(g, "d4"))) == ["e4"], "only empty neighbours (c4 is occupied)")
	check(not g.apply_sidestep(id, at(g, "d4"), at(g, "c4")), "occupied square refused")
	check(g.history.is_empty() and g.hand(W).size() == 1, "refusal changes nothing")
	check(g.apply_sidestep(id, at(g, "d4"), at(g, "e4")), "side step applied")
	check(piece(g, "e4") == ChessGame.PAWN and piece(g, "d4") == ChessGame.EMPTY, "pawn moved sideways")
	var m: ChessMove = g.history[-1]
	check(g.history.size() == 1 and m.card_kind == SIDE and m.flag == ChessMove.Flag.SIDE_STEP, "one history record with the card")
	check(g.halfmove_clock == 0, "counts as a pawn move (50-move clock reset)")
	check(g.hand(W).is_empty() and g.used[W] == 1 and g.side_to_move == B, "card spent, turn passed")
	check(not g.apply_sidestep(id, at(g, "e4"), at(g, "d4")), "second confirm refused")
	# Нет пешки, которая может шагнуть: причина.
	var n := tgame("4k3/8/8/8/8/8/8/4K2R w - - 0 1", [SIDE], [])
	check(status_code(n, SIDE) == ChaosGame.Block.NO_PAWN_STEP, "no pawn -> NO_PAWN_STEP")
	# Под шахом карты закрыты.
	var c := tgame("4k3/8/8/8/4r3/8/3P4/4K3 w - - 0 1", [SIDE], [])
	check(status_code(c, SIDE) == ChaosGame.Block.CHECK, "check closes side step")
	# Скованная «Молотком» пешка не шагает вбок.
	var f := tgame("4k3/8/8/8/8/1p6/3P4/R3K3 b - - 0 1", [], [SIDE])
	check(hammer(f, "d2", "b3b2") and f.frozen[W] == at(f, "d2"), "white pawn d2 frozen")
	f.hands[W] = [{"id": 900, "kind": SIDE}]
	check(f.sidestep_moves().is_empty() and status_code(f, SIDE) == ChaosGame.Block.NO_PAWN_STEP, "frozen pawn cannot side-step")


func test_sidestep_king_safety_with_expiry() -> void:
	# Белая пешка e2 закрывает короля e1 от ладьи e8. Преграда e5 чёрных
	# сейчас закрывает линию, но истекает в конце хода белых: шаг вбок нелегален.
	var g := tgame("4r1k1/8/8/8/8/8/4P3/4K3 w - - 0 1", [SIDE], [])
	g.barrier = at(g, "e5")
	g.barrier_left = 1
	g._legal = g._generate_legal()
	check(g.sidestep_moves().is_empty(), "side step that relies on an expiring barrier is illegal")
	g.barrier_left = 2
	g._legal = g._generate_legal()
	check(names_of(g, g.sidestep_moves()) == ["d2", "f2"], "the same step is legal while the barrier stays for the reply")


func test_barrier_blocks_and_expires() -> void:
	var g := tgame("r3k3/8/8/8/8/8/8/R3K1N1 w - - 0 1", [BAR], [E])
	var id := card(g, BAR)
	var pv := g.preview_barrier(id, at(g, "a5"))
	check(pv != null and pv.is_barrier(at(pv, "a5")) and g.barrier == ChessMove.NO_SQUARE, "preview places the barrier, game untouched")
	check(names_of(pv, pv.legal_moves_from(at(pv, "a1"))).has("a4") and not names_of(pv, pv.legal_moves_from(at(pv, "a1"))).has("a5")
		and not names_of(pv, pv.legal_moves_from(at(pv, "a1"))).has("a8"), "rook stops before the barrier, cannot take a8 through it")
	check(names_of(g, g.legal_moves_from(at(g, "a1"))).has("a8"), "without the barrier the rook takes a8")
	check(g.preview_barrier(id, at(g, "e1")) == null, "occupied square refused")
	check(barrier_move(g, "a5", "g1f3"), "barrier + knight move applied")
	check(g.is_barrier(at(g, "a5")) and g.barrier_left == 1, "barrier active during the reply")
	var m: ChessMove = g.history[-1]
	check(g.history.size() == 1 and m.card_kind == BAR and m.effect_square_name == "a5", "one record, barrier square named")
	check(not legal_uci(g).has("a8a1") and not legal_uci(g).has("a8a5") and legal_uci(g).has("a8a6"), "black rook blocked too, cannot stand on a5")
	check(not g.is_square_attacked(at(g, "a1"), B), "attacks through the barrier stop")
	check(play(g, "a8b8"), "reply")
	check(not g.has_barrier() and g.barrier == ChessMove.NO_SQUARE, "barrier gone after the reply")
	check(legal_uci(g).has("a1a8") and legal_uci(g).has("a1a5"), "white rook moves freely again")
	# Конь перепрыгивает, рокировка через преграду закрыта.
	var k := tgame("4k3/8/8/8/8/8/8/R3K2R w KQ - 0 1", [BAR], [])
	var pk := k.preview_barrier(card(k, BAR), at(k, "f1"))
	check(not legal_uci(pk).has("e1g1") and legal_uci(pk).has("e1c1"), "castling through the barrier closed")
	var n := tgame("4k3/8/8/8/8/8/1P6/1N2K3 w - - 0 1", [BAR], [])
	var pn := n.preview_barrier(card(n, BAR), at(n, "b3"))
	check(legal_uci(pn).has("b1c3") and legal_uci(pn).has("b1a3") and not legal_uci(pn).has("b2b3") and not legal_uci(pn).has("b2b4"),
		"knight jumps, pawn cannot step or pass through the barrier")


func test_barrier_preview_and_status() -> void:
	var g := tgame("4k3/8/8/8/8/8/8/R3K3 w - - 0 1", [BAR, BAR], [BAR])
	check(g.card_status(card(g, BAR)).ok, "barrier available")
	check(g.barrier_square_ok(at(g, "d5")) and not g.barrier_square_ok(at(g, "e1")), "empty square ok, occupied not")
	check(barrier_move(g, "d5", "a1a2"), "first barrier")
	check(status_code(g, BAR) == ChaosGame.Block.BARRIER_ACTIVE, "second barrier refused while one stands")
	var c := tgame("4k3/8/8/8/8/8/4r3/4K3 w - - 0 1", [BAR], [])
	check(status_code(c, BAR) == ChaosGame.Block.CHECK, "check closes the barrier")


func test_barrier_check_and_mate_after_expiry() -> void:
	# Белые ставят преграду e1? Нет: преграда f1 и обычный ход. Чёрная ладья b8 → b1:
	# во время хода чёрных преграда ещё стоит, после хода истекает — мат h1.
	var g := tgame("1r5k/8/8/8/8/8/P5PP/7K w - - 0 1", [BAR], [])
	check(barrier_move(g, "f1", "a2a3"), "white barrier f1 + a3")
	check(not g.is_in_check(W), "white not in check")
	check(play(g, "b8b1"), "black rook to b1 (barrier still up)")
	check(not g.has_barrier(), "barrier expired at the end of black's move")
	check(g.is_in_check(W), "check appears after expiry")
	check(g.result == ChessGame.Result.CHECKMATE and g.winner == B, "mate counted after the barrier disappears")
	# Шах есть только без преграды: ход, оставляющий короля под ударом после
	# истечения, нелегален, хотя сейчас линия закрыта.
	var h := tgame("3r2k1/8/8/8/8/8/P7/4K3 b - - 0 1", [], [BAR])
	check(h.apply_barrier_card(card(h, BAR, B), at(h, "e4"), at(h, "d8"), at(h, "e8")), "black barrier e4 + Re8")
	check(not h.is_in_check(W), "barrier blocks the rook during white's move")
	check(not legal_uci(h).has("a2a3"), "a move ignoring the coming check is illegal")
	check(legal_uci(h).has("e1d1") and legal_uci(h).has("e1f2"), "king can step off the file")


func test_barrier_stalemate_before_expiry() -> void:
	# Преграда h7 отнимает последнее поле: у чёрных нет ходов и шаха — пат сразу.
	var g := tgame("7k/5K2/8/8/8/8/P7/8 w - - 0 1", [BAR], [])
	check(barrier_move(g, "h7", "a2a3"), "barrier h7 + a3")
	check(g.result == ChessGame.Result.STALEMATE, "stalemate while the barrier stands")
	var o := tgame("7k/5K2/8/8/8/8/P7/8 w - - 0 1", [BAR], [])
	check(play(o, "a2a3") and o.result == ChessGame.Result.ONGOING, "without the barrier black still has h7")


func test_barrier_prevents_stalemate() -> void:
	var fen := "7k/5Q2/8/8/8/8/8/K7 b - - 0 1"
	check(tgame(fen).result == ChessGame.Result.STALEMATE, "no card: black is stalemated")
	var g := tgame(fen, [], [BAR])
	check(g.result == ChessGame.Result.ONGOING and g.legal_moves().is_empty(),
		"barrier prevents stalemate even without an ordinary move")
	check(barrier_move(g, "g7", "h8h7") and g.result == ChessGame.Result.ONGOING,
		"barrier cuts the queen's attack and opens h7 for the black king")
	var opponent := tgame(fen, [], [BAR])
	var decision := bot().choose(opponent)
	check(decision.get("kind") == GloveBot.Kind.BARRIER and GloveBot.apply_action(decision, opponent),
		"the gloves find and play a barrier when it is the only way out")


func test_dead_positions_with_chaos_cards() -> void:
	var wall := "4k3/8/8/p1p1p1p1/P1P1P1P1/8/8/4K3 w - - 0 1"
	check(tgame(wall).result == ChessGame.Result.DEAD_POSITION, "pawn wall stays closed without cards")
	var pawn := tgame(wall, [SIDE])
	check(pawn.result == ChessGame.Result.ONGOING, "side step prevents a premature draw in a pawn wall")
	check(pawn.apply_sidestep(card(pawn, SIDE), at(pawn, "a4"), at(pawn, "b4"))
		and pawn.result == ChessGame.Result.ONGOING, "a4b4 opens the pawn wall")
	var fen := "7k/5K2/8/4N3/8/8/8/8 w - - 0 1"
	check(tgame(fen).result == ChessGame.Result.DEAD_POSITION, "a lone knight is insufficient without terrain")
	var mate := tgame(fen, [BAR])
	check(mate.result == ChessGame.Result.ONGOING and barrier_move(mate, "h7", "e5g6")
		and mate.result == ChessGame.Result.CHECKMATE and mate.winner == W,
		"barrier removes the retreat square and the lone knight can mate")
	var exhausted := tgame(fen, [BAR])
	exhausted.used[W] = ChaosGame.MAX_ACTIVATIONS
	check(exhausted.load_fen(fen) and exhausted.result == ChessGame.Result.DEAD_POSITION,
		"a terrain card with no activations left cannot prevent the draw")
	check(tgame("4k3/8/8/8/8/8/8/4K3 w - - 0 1", [BAR], [RIFT]).result == ChessGame.Result.DEAD_POSITION,
		"two kings cannot mate even with terrain cards")


func test_rift_blocks_everything() -> void:
	var g := tgame("r3k3/8/8/8/3N4/8/8/R3K3 w - - 0 1", [RIFT], [E])
	var pv := g.preview_rift(card(g, RIFT))
	check(pv != null and pv.has_rift() and not g.has_rift(), "preview opens the rift, game untouched")
	check(names_of(pv, pv.legal_moves_from(at(pv, "d4"))) == ["b3", "c2", "e2", "f3"], "knight cannot jump over the rift")
	check(names_of(pv, pv.legal_moves_from(at(pv, "a1"))).has("a4") and not names_of(pv, pv.legal_moves_from(at(pv, "a1"))).has("a5"),
		"rook stops at rank 4")
	check(rift_move(g, "d4b3"), "rift + knight move")
	check(g.has_rift() and g.rift_left == 2 and g.history[-1].card_kind == RIFT, "rift active for the reply")
	check(not g.is_square_attacked(at(g, "a1"), B) and not g.is_square_attacked(at(g, "a4"), B), "no attacks across the rift")
	check(not legal_uci(g).has("a8a4") and legal_uci(g).has("a8a5"), "black rook cannot cross either")


func test_rift_lifetime_and_king_safety() -> void:
	# Белые: король e1, чёрный ферзь e8. Раскол закрывает линию на 3 полухода.
	var g := tgame("4q1k1/8/8/8/8/8/P6P/4K3 w - - 0 1", [RIFT, RIFT], [])
	check(g.is_in_check(W) and status_code(g, RIFT) == ChaosGame.Block.CHECK, "white in check: rift closed")
	var h := tgame("6k1/8/8/4q3/8/8/P6P/3K4 w - - 0 1", [RIFT, RIFT], [])
	check(rift_move(h, "d1e1"), "rift + Ke1 (legal only because the rift stays for the reply)")
	check(h.rift_left == 2 and not h.is_in_check(W), "rift protects e1 from the queen")
	check(play(h, "g8h8"), "black reply")
	check(h.rift_left == 1 and not h.is_in_check(W), "rift still open on the owner's next move")
	check(status_code(h, RIFT) == ChaosGame.Block.RIFT_ACTIVE, "second rift refused while open")
	check(not legal_uci(h).has("a2a3") and not legal_uci(h).has("h2h3"), "moves ignoring the closing rift are illegal")
	check(legal_uci(h).has("e1d1") and legal_uci(h).has("e1f1"), "king steps off the file")
	check(play(h, "e1d1"), "owner's next move")
	check(not h.has_rift() and h.rift_left == 0, "rift closed at the end of the owner's next move")
	# Шах после закрытия: тот же ход ферзём через бывший раскол даёт шах.
	check(play(h, "e5e1") and h.is_in_check(W), "queen checks across the closed rift")


func test_rift_mate_after_close() -> void:
	# Конь a5 уходит, открывая вертикаль a, но раскол закрывает атаку ладьи a8.
	# В конце следующего хода чёрных раскол закрывается — мат королю a1.
	var g := tgame("r5k1/8/8/n7/8/8/1P5P/KR6 b - - 0 1", [], [RIFT])
	check(g.apply_rift_card(card(g, RIFT, B), at(g, "a5"), at(g, "c6"), 0), "black rift + Nc6")
	check(not g.is_in_check(W) and g.result == ChessGame.Result.ONGOING, "no check while the rift is open")
	check(not legal_uci(g).has("a5c6"), "sanity")
	check(play(g, "h2h3"), "white reply")
	check(not g.is_in_check(W), "still no check before black's next move")
	check(not legal_uci(g).has("a8a2"), "black rook cannot cross the open rift")
	check(play(g, "g8h8"), "black's next move closes the rift")
	check(not g.has_rift() and g.is_in_check(W), "check appears when the rift closes")
	check(g.result == ChessGame.Result.CHECKMATE and g.winner == B, "mate counted after the rift closes")


func test_rift_with_width_change() -> void:
	var g := tgame("4k3/8/8/8/8/8/8/R3K3 w - - 0 1", [RIFT], [E])
	check(rift_move(g, "a1a2"), "rift")
	var pe := g.preview_resize(card(g, E, B))
	check(pe != null and pe.has_rift() and pe.width == 10, "rift spans the wider board in preview")
	check(g.apply_resize_card(card(g, E, B), at(pe, "e8"), at(pe, "e7")), "black expands during the rift")
	check(g.width == 10 and g.has_rift(), "rift still open on 10×8")
	var z1 := at(g, "a2")
	check(not legal_uci(g).has("a2a6") and legal_uci(g).has("a2a4"), "rift blocks on the wide board too")
	check(z1 != ChessMove.NO_SQUARE, "a2 still on the board")


func test_effect_repetition_keys() -> void:
	var a := tgame("4k3/8/8/8/8/8/8/R3K3 w - - 0 1", [BAR], [])
	var b := tgame("4k3/8/8/8/8/8/8/R3K3 w - - 0 1", [BAR], [])
	var base := a.position_key()
	a.barrier = at(a, "d5")
	a.barrier_left = 1
	var k1 := a.position_key()
	a.barrier_left = 2
	var k2 := a.position_key()
	a.barrier = at(a, "d6")
	var k3 := a.position_key()
	check(k1 != base and k1 != k2 and k2 != k3, "barrier square and remaining duration are in the key")
	b.rift_left = 1
	var r1 := b.position_key()
	b.rift_left = 2
	check(r1 != base and r1 != b.position_key(), "rift duration is in the key")
	var c := tgame("4k3/8/8/8/8/8/8/R3K3 w - - 0 1", [], [])
	var plain := c.position_key()
	c.cuffed[B] = 1
	check(c.position_key() != plain, "active handcuffs are in the key")
	c.cuffed[B] = 0
	check(c.position_key() == plain, "no effects -> previous key format")


func test_cuffs() -> void:
	var g := tgame("4k3/pppp4/8/8/8/8/PPPP4/4K3 w - - 0 1", [E], [E, R])
	check(g.item_status(CUFFS).ok, "handcuffs usable")
	check(cuffs(g, "a2a3"), "handcuffs + move")
	var m: ChessMove = g.history[-1]
	check(g.history.size() == 1 and m.item_kind == CUFFS and g.item_count(W, CUFFS) == 0, "one record, copy spent")
	check(g.cuffed[B] == 1, "black cuffed for one turn")
	for k in [HAMMER, ASHTRAY, CUFFS]:
		check(item_code(g, k) == ChaosGame.ItemBlock.CUFFED, "black item %d blocked" % k)
	check(ChaosGame.item_block_text(g.item_status(HAMMER)).contains("Наручники"), "reason names the handcuffs")
	check(g.card_status(card(g, E, B)).ok and not g.legal_moves().is_empty(), "cards and normal moves stay available")
	check(play(g, "a7a6"), "black moves")
	check(g.cuffed[B] == 0, "handcuffs gone after black's turn")
	check(g.item_status(HAMMER).ok, "white items unaffected")
	check(play(g, "b2b3") and g.item_status(HAMMER).ok, "black items free again")
	# У врага нет предметов — «Наручники» бесполезны.
	var e := tgame("4k3/8/8/8/8/8/P7/4K3 w - - 0 1", [], [])
	e.items[B] = [0, 0, 0]
	check(item_code(e, CUFFS) == ChaosGame.ItemBlock.NO_ENEMY_ITEMS, "no enemy items -> refused")
	# Отмена/двойное подтверждение: повтор не проходит.
	var d := tgame(START, [], [])
	check(cuffs(d, "e2e4") and not cuffs(d, "d2d4"), "second confirm refused")


func test_bot_sidestep() -> void:
	# Пешка a4 уходит вбок — ладья a1 открывает мат королю a8.
	var g := tgame("k7/1p6/2N5/8/P7/8/8/R6K w - - 0 1", [SIDE], [E])
	var a := bot(3).choose(g)
	check(a.kind == KIND.SIDE_STEP and uci(g, a) == "a4b4" and a.mate, "gloves find the discovered mate with Side step")
	check(GloveBot.apply_action(a, g) and g.result == ChessGame.Result.CHECKMATE, "side-step mate applied through the rules")


func test_bot_barrier() -> void:
	# Ra8+ даёт королю поле h7; преграда на h7 превращает шах в мат.
	var g := tgame("7k/6p1/8/8/8/8/8/R5K1 w - - 0 1", [BAR], [E])
	var a := bot(3).choose(g)
	check(a.kind == KIND.BARRIER and g.square_name(a.target) == "h7" and uci(g, a) == "a1a8" and a.mate,
		"gloves place the barrier on h7 and mate with Ra8")
	check(GloveBot.apply_action(a, g) and g.result == ChessGame.Result.CHECKMATE and g.history[-1].effect_square_name == "h7",
		"barrier mate applied once")
	check(not GloveBot.apply_action(a, g), "stale decision refused")


func test_bot_rift() -> void:
	# Конь d4 вилкой бьёт ладью c6 и ферзя e6 через линию раскола.
	var g := tgame("4k3/8/2r1q3/8/3N4/2P5/8/4K3 b - - 0 1", [], [RIFT])
	g.items[B] = [0, 0, 0]  # иначе перчатки находят «Молоток» на коня
	var a := bot(3).choose(g)
	check(a.kind == KIND.RIFT, "gloves open the rift against the fork (got %s)" % GloveBot.describe(a))
	check(GloveBot.apply_action(a, g) and g.has_rift() and g.history.size() == 1, "rift applied through the rules")


func test_bot_cuffs() -> void:
	# У перчаток последняя карта, у игрока есть «Пепельница»: наручники её спасают.
	var g := tgame("4k3/pppp4/8/8/8/8/PPPP4/4K3 b - - 0 1", [E, E], [R])
	var a := bot(3).choose(g)
	check(a.kind == KIND.ITEM and a.item_kind == CUFFS, "gloves cuff the player to protect the last card (got %s)" % GloveBot.describe(a))
	check(GloveBot.apply_action(a, g) and g.cuffed[W] == 1, "handcuffs applied")
	# Без «Пепельницы» у игрока наручники не нужны.
	var h := tgame("4k3/pppp4/8/8/8/8/PPPP4/4K3 b - - 0 1", [E, E], [R])
	h.items[W][ASHTRAY] = 0
	var b2 := bot(3).choose(h)
	check(not (b2.kind == KIND.ITEM and b2.item_kind == CUFFS), "no ashtray on the other side -> no handcuffs")


func test_bot_hidden_new_cards() -> void:
	# Решение не зависит от того, какие новые карты лежат в скрытой руке игрока.
	var seen := {}
	for hand in [[BAR, RIFT, SIDE], [E, E, E], [SIDE, SIDE, R]]:
		var g := tgame("r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 2 3", hand, [BAR, RIFT])
		var a := bot(11).choose(g)
		seen[GloveBot.describe(a)] = true
	check(seen.size() == 1, "gloves' choice independent of the player's hidden new cards: %s" % str(seen.keys()))
