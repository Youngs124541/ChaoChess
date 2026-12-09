class_name GloveBot
extends RefCounted
## Перчатки как соперник (этап 5), первый уровень сложности.
##
## Перебирает полные действия текущего хода, проигрывает каждое на копии
## партии и оценивает результат:
##   обычный ход (рокировка, взятие на проходе, превращение);
##   «Расширение» / «Сжатие» + ход на новой доске;
##   «Косой шаг» ладьи;
##   «Молоток» на одну из целей штатного набора + обычный ход;
##   «Пепельница» + обычный ход.
## Ограничения правил берутся из ChaosGame (card_status, item_status,
## preview_resize, rook_step_moves, hammer_candidates), поэтому под шахом
## остаются только обычные ответы, а на ход приходится не больше одной карты
## или одного предмета.
##
## Что видит бот: доску, свою руку, число карт соперника, его оставшиеся
## активации и публичные запасы. Все расчёты идут на «публичной копии»
## (public_view): виды карт соперника заменены одинаковой заглушкой, ключи
## повторений содержат только размеры рук и публичное состояние. Решение не
## зависит от скрытой руки игрока.
##
## Случайность партии не трогается: копия получает свои генераторы. Исход
## «Пепельницы» не моделируется: на копии делается обычный ход и из руки
## соперника убирается заглушка, а польза оценивается только по размеру руки.
## Набор «Молотка» берётся с копии — это тот же набор, что выдаст партия.
##
## Порядок оценки: мат в один ход → безопасность короля (ответный мат в один
## ход, атакованные клетки у короля) → материал → угроза потери фигур →
## мелкие позиционные бонусы. Карта или предмет должны дать выигрыш больше
## своей «цены», поэтому при близких оценках выбирается обычный ход.
##
## Вычисления разбиты на шаги (step) с бюджетом времени. Сцена гоняет их в
## отдельном потоке (бот работает только со своими копиями партии), поэтому
## окно остаётся отзывчивым; choose() — синхронный вариант для тестов.
##
## Этап 6А: «Боковой шаг» (каждый шаг пешки), «Раскол поля» + каждый ход на
## копии с расколом, «Барьер» на выборочных клетках (рядом с чужим королём и
## на линиях чужих дальнобойных фигур к своему королю) + каждый ход,
## «Наручники» + обычный ход. Польза «Наручников» — защита своей руки от
## «Пепельницы» соперника. Оценка угроз учитывает преграду и раскол.

enum Kind { MOVE, RESIZE, ROOK_STEP, ITEM, SIDE_STEP, BARRIER, RIFT }

const P := ChessGame.PAWN
const N := ChessGame.KNIGHT
const B := ChessGame.BISHOP
const R := ChessGame.ROOK
const Q := ChessGame.QUEEN
const K := ChessGame.KING

## Стоимость фигур в сотых пешки (индекс — тип фигуры).
const VALUES := [0, 100, 320, 330, 500, 900, 2000]
const MATE_SCORE := 100000
## «Цена» розыгрыша: карта или предмет выбираются, только если дают больше.
const CARD_COST := 60
const ITEM_COST := 45
## «Пепельница»: польза уменьшения руки соперника (вид сгоревшей карты неизвестен).
const ASHTRAY_BASE := 15
const ASHTRAY_ACTIVE := 25
const ASHTRAY_LAST_CARD := 35
## Сколько лучших вариантов проверяются на ответный мат в один ход.
const VERIFY_TOP := 6
## Разброс выбора среди равных ходов (одинаковый для одного и того же хода
## с картой, предметом и без них).
const NOISE := 6
## Заглушка вида скрытой карты соперника на публичной копии.
const HIDDEN_KIND := ChaosGame.Card.EXPAND

## Полезность карты в новом раунде (выбор между раундами).
const KEEP_UTILITY := {
	ChaosGame.Card.EXPAND: 3.0,
	ChaosGame.Card.ROOK_STEP: 2.2,
	ChaosGame.Card.SHRINK: 0.8,
	ChaosGame.Card.SIDE_STEP: 1.8,
	ChaosGame.Card.BARRIER: 2.4,
	ChaosGame.Card.RIFT: 2.6,
}
## «Наручники»: доля пользы «Пепельницы» соперника, от которой они защищают.
const CUFFS_SHARE := 0.75

var rng := RandomNumberGenerator.new()
## Ограничение времени одного решения, мс (0 — без ограничения, тесты).
## При исчерпании оставшиеся варианты не рассматриваются; обычные ходы
## оцениваются первыми, поэтому решение есть всегда.
var max_ms := 2500
## Решение последнего поиска (пусто, пока поиск не закончен или ходов нет).
var decision := {}
## Статистика последнего поиска.
var evaluated := 0
var candidates_total := 0
var elapsed_ms := 0
## Прервать поиск (новый матч, тестовые позиции): поток быстро завершится.
var abort := false

var _base: ChaosGame = null
var _me := 0
var _queue: Array = []
var _scored: Array = []
var _noise := {}
var _stage := 0  # 0 — нет поиска, 1 — оценка, 2 — проверка ответа, 3 — готово
var _verify_i := 0
var _start_ms := 0
var _game_id := 0
var _ply := 0


func _init(seed := -1) -> void:
	seed_bot(seed)


## Фиксирует случайность выбора бота (тесты, сценарии). seed < 0 — случайно.
func seed_bot(seed := -1) -> void:
	if seed < 0:
		rng.randomize()
	else:
		rng.seed = seed


# --- Публичная копия ---------------------------------------------------------------

## Копия партии без скрытой информации соперника me.
static func public_view(game: ChaosGame, me: int) -> ChaosGame:
	var c: ChaosGame = game.duplicate_game()
	var them := 1 - me
	var masked := []
	for card in game.hands[them]:
		masked.append({"id": card.id, "kind": HIDDEN_KIND})
	c.hands[them] = masked
	c.use_public_repetition_keys()
	# Свои объекты ходов: правила дописывают в ход карту, предмет и имена
	# клеток, и проигрыш вариантов не должен трогать ходы настоящей партии.
	c._legal = c._generate_legal()
	return c


# --- Поиск ----------------------------------------------------------------------------

## Начинает поиск хода за сторону, чья очередь в game.
func begin(game: ChaosGame) -> void:
	decision = {}
	abort = false
	evaluated = 0
	elapsed_ms = 0
	_scored = []
	_queue = []
	_noise = {}
	_verify_i = 0
	_start_ms = Time.get_ticks_msec()
	_game_id = game.get_instance_id()
	_ply = game.history.size()
	_me = game.side_to_move
	if game.is_over() or game.is_preview:
		_stage = 3
		return
	_base = public_view(game, _me)
	_build_candidates()
	candidates_total = _queue.size()
	_stage = 1


func is_done() -> bool:
	return _stage == 3


## Продолжает поиск не дольше budget_usec. true — решение готово.
func step(budget_usec := 4000) -> bool:
	var until := Time.get_ticks_usec() + budget_usec
	while _stage != 3 and not abort:
		if _stage == 1:
			if _queue.is_empty() or _out_of_time():
				_scored.sort_custom(func(a, b): return a.score > b.score)
				_stage = 2
				continue
			var a: Dictionary = _queue.pop_front()
			_evaluate(a)
			_scored.append(a)
		elif _stage == 2:
			if _verify_step():
				_finish()
		if Time.get_ticks_usec() >= until:
			break
	elapsed_ms = Time.get_ticks_msec() - _start_ms
	return _stage == 3


## Синхронный выбор (тесты): возвращает решение или пустой словарь.
func choose(game: ChaosGame) -> Dictionary:
	begin(game)
	while not step(1000000):
		pass
	return decision


func _out_of_time() -> bool:
	return max_ms > 0 and Time.get_ticks_msec() - _start_ms > max_ms and _has_scored_move()


func _has_scored_move() -> bool:
	for a in _scored:
		if a.kind == Kind.MOVE:
			return true
	return false


func _action(kind: int, m: ChessMove) -> Dictionary:
	return {"kind": kind, "from": m.from, "to": m.to, "promotion": m.promotion,
		"card_id": -1, "card_kind": -1, "item_kind": -1, "target": ChessMove.NO_SQUARE,
		"color": _me, "game_id": _game_id, "ply": _ply, "score": 0, "mate": false}


func _build_candidates() -> void:
	var g := _base
	# 1. Обычные ходы — первыми, у каждого свой постоянный разброс.
	for m in g.legal_moves():
		var a := _action(Kind.MOVE, m)
		_noise[_move_key(m.from, m.to, m.promotion)] = rng.randi_range(0, NOISE)
		_queue.append(a)
	# 2. Карты: по одному экземпляру каждого вида.
	var seen := {}
	for card in g.hand(_me):
		if seen.has(card.kind) or not g.card_status(card.id).ok:
			continue
		seen[card.kind] = true
		if card.kind == ChaosGame.Card.ROOK_STEP or card.kind == ChaosGame.Card.SIDE_STEP:
			var steps := g.rook_step_moves() if card.kind == ChaosGame.Card.ROOK_STEP else g.sidestep_moves()
			for m in steps:
				var a := _action(Kind.ROOK_STEP if card.kind == ChaosGame.Card.ROOK_STEP else Kind.SIDE_STEP, m)
				a.card_id = card.id
				a.card_kind = card.kind
				_queue.append(a)
		elif card.kind == ChaosGame.Card.RIFT:
			var pr := g.preview_rift(card.id)
			if pr == null:
				continue
			for m in pr.legal_moves():
				var a := _action(Kind.RIFT, m)
				a.card_id = card.id
				a.card_kind = card.kind
				_queue.append(a)
		elif card.kind == ChaosGame.Card.BARRIER:
			for sq in barrier_candidates(g, _me):
				var pb := g.preview_barrier(card.id, sq)
				if pb == null:
					continue
				for m in pb.legal_moves():
					var a := _action(Kind.BARRIER, m)
					a.card_id = card.id
					a.card_kind = card.kind
					a.target = sq
					_queue.append(a)
		else:
			var pv := g.preview_resize(card.id)
			if pv == null:
				continue
			for m in pv.legal_moves():
				var a := _action(Kind.RESIZE, m)
				a.card_id = card.id
				a.card_kind = card.kind
				_queue.append(a)
	# 3. Предметы: «Молоток» на каждую цель штатного набора, «Пепельница».
	if g.item_status(ChaosGame.Item.HAMMER).ok:
		var offer := g.hammer_candidates()
		for t in offer:
			for m in g.legal_moves():
				var a := _action(Kind.ITEM, m)
				a.item_kind = ChaosGame.Item.HAMMER
				a.target = t
				_queue.append(a)
	for kind in [ChaosGame.Item.ASHTRAY, ChaosGame.Item.CUFFS]:
		if not g.item_status(kind).ok:
			continue
		for m in g.legal_moves():
			var a := _action(Kind.ITEM, m)
			a.item_kind = kind
			_queue.append(a)


## Клетки, которые бот рассматривает для «Барьера»: пустые клетки рядом с
## чужим королём (отнять поле) и на лучах от чужих дальнобойных фигур к
## своему королю (закрыть линию). Полный перебор всех клеток слишком дорог.
static func barrier_candidates(g: ChaosGame, me: int) -> Array[Vector2i]:
	if g.legal_moves().is_empty():
		return g.barrier_squares()
	var out: Array[Vector2i] = []
	var them := 1 - me
	var ek := g.king_square(them)
	if ek != ChessMove.NO_SQUARE:
		for d in ChessGame.KING_STEPS:
			var s: Vector2i = ek + d
			if g.in_bounds(s) and g.piece_at(s) == ChessGame.EMPTY and s not in out:
				out.append(s)
	var mk := g.king_square(me)
	if mk != ChessMove.NO_SQUARE:
		for d in ChessGame.ROOK_DIRS + ChessGame.BISHOP_DIRS:
			var ray: Array[Vector2i] = []
			var s: Vector2i = mk + d
			while g.in_bounds(s):
				var p := g.piece_at(s)
				if p == ChessGame.EMPTY:
					ray.append(s)
				else:
					var t := absi(p)
					var diag: bool = d.x != 0 and d.y != 0
					if ChessGame.color_of(p) == them and (t == Q or (t == R and not diag) or (t == B and diag)):
						for r in ray:
							if r not in out:
								out.append(r)
					break
				s += d
	return out


static func _move_key(from: Vector2i, to: Vector2i, promo: int) -> String:
	return "%d,%d>%d,%d=%d" % [from.x, from.y, to.x, to.y, promo]


## Проигрывает действие на копии публичной партии. null — нелегально.
func _simulate(a: Dictionary) -> ChaosGame:
	var c: ChaosGame = _base.duplicate_game()
	var ok := false
	match a.kind:
		Kind.MOVE:
			ok = c.apply_move(c.find_move(a.from, a.to, a.promotion))
		Kind.RESIZE:
			ok = c.apply_resize_card(a.card_id, a.from, a.to, a.promotion)
		Kind.ROOK_STEP:
			ok = c.apply_rook_step(a.card_id, a.from, a.to)
		Kind.SIDE_STEP:
			ok = c.apply_sidestep(a.card_id, a.from, a.to)
		Kind.BARRIER:
			ok = c.apply_barrier_card(a.card_id, a.target, a.from, a.to, a.promotion)
		Kind.RIFT:
			ok = c.apply_rift_card(a.card_id, a.from, a.to, a.promotion)
		Kind.ITEM:
			if a.item_kind == ChaosGame.Item.HAMMER:
				ok = c.apply_item(ChaosGame.Item.HAMMER, a.target, a.from, a.to, a.promotion)
			elif a.item_kind == ChaosGame.Item.CUFFS:
				ok = c.apply_item(ChaosGame.Item.CUFFS, ChessMove.NO_SQUARE, a.from, a.to, a.promotion)
			else:
				# Исход «Пепельницы» не подбирается: обычный ход, минус одна
				# заглушка из руки соперника, минус копия предмета.
				c.hands[1 - _me].pop_back()
				c.items[_me][ChaosGame.Item.ASHTRAY] -= 1
				ok = c.apply_move(c.find_move(a.from, a.to, a.promotion))
	return c if ok else null


func _evaluate(a: Dictionary) -> void:
	evaluated += 1
	var c := _simulate(a)
	if c == null:
		a.score = -MATE_SCORE * 2
		a["sim"] = null
		return
	a["sim"] = c
	var s := evaluate_position(c, _me)
	if c.result == ChessGame.Result.CHECKMATE and c.winner == _me:
		a.mate = true
	s += int(_noise.get(_move_key(a.from, a.to, a.promotion), 0)) if a.kind != Kind.RESIZE else 0
	match a.kind:
		Kind.RESIZE, Kind.ROOK_STEP, Kind.SIDE_STEP, Kind.BARRIER, Kind.RIFT:
			s -= CARD_COST
		Kind.ITEM:
			s -= ITEM_COST
			if a.item_kind == ChaosGame.Item.ASHTRAY:
				s += ashtray_value(_base, _me)
			elif a.item_kind == ChaosGame.Item.CUFFS:
				s += cuffs_value(_base, _me)
	a.score = s


## Польза «Пепельницы» по публичным данным: размер руки и активации соперника.
static func ashtray_value(g: ChaosGame, me: int) -> int:
	var them := 1 - me
	var n: int = g.hand(them).size()
	if n == 0:
		return 0
	var active := g.activations_left(them) > 0
	var v := ASHTRAY_BASE + (ASHTRAY_ACTIVE if active else 0)
	if n == 1 and active:
		v += ASHTRAY_LAST_CARD
	return v


## Польза «Наручников»: соперник не сожжёт карту «Пепельницей» в ответ.
## Оценивается тем, что «Пепельница» дала бы ему против моей руки.
static func cuffs_value(g: ChaosGame, me: int) -> int:
	var them := 1 - me
	if g.item_count(them, ChaosGame.Item.ASHTRAY) <= 0:
		return 0
	return int(ashtray_value(g, them) * CUFFS_SHARE)


## Проверка лучших вариантов: нет ли у соперника мата в один ход.
## true — проверка закончена.
func _verify_step() -> bool:
	if _scored.is_empty():
		return true
	if _verify_i >= _scored.size() or _verify_i >= VERIFY_TOP and _scored[0].score > -MATE_SCORE / 4:
		return true
	var a: Dictionary = _scored[_verify_i]
	_verify_i += 1
	if a.mate or a.sim == null:
		a["verified"] = true
		return false
	a["verified"] = true
	if opponent_mates_in_one(a.sim, _me):
		a.score -= MATE_SCORE / 2
		# Пересортировать и начать проверку заново с первого непроверенного.
		_scored.sort_custom(func(x, y): return x.score > y.score)
		_verify_i = 0
		for i in _scored.size():
			if not _scored[i].has("verified"):
				break
			_verify_i = i + 1
		return false
	return false


func _finish() -> void:
	_stage = 3
	elapsed_ms = Time.get_ticks_msec() - _start_ms
	if _scored.is_empty():
		decision = {}
		return
	# Мат в один ход — всегда, обычным ходом, если такой есть.
	var best: Dictionary = _scored[0]
	for a in _scored:
		if a.mate and a.kind == Kind.MOVE:
			best = a
			break
	if not best.mate:
		for a in _scored:
			if a.mate:
				best = a
				break
	decision = best.duplicate()
	decision.erase("sim")
	decision.erase("verified")
	_scored = []
	_base = null


## Есть ли у стороны, чья очередь в g (соперник me), мат в один обычный ход.
static func opponent_mates_in_one(g: ChaosGame, me: int) -> bool:
	if g.is_over():
		return false
	for r in g.legal_moves():
		var light := g._clone_light()
		light._make(r)
		if not light.is_in_check(me):
			continue
		light._legal = light._generate_legal()
		if light._legal.is_empty():
			return true
	return false


# --- Оценка позиции -----------------------------------------------------------------

## Оценка позиции g с точки зрения me (больше — лучше). Ход у соперника.
static func evaluate_position(g: ChaosGame, me: int) -> int:
	var them := 1 - me
	if g.result == ChessGame.Result.CHECKMATE:
		return MATE_SCORE if g.winner == me else -MATE_SCORE
	if g.is_over():
		return 0
	var w := g.width
	var shift := g.file_shift()
	var s := 0
	var my_worst := 0
	var their_gains: Array[int] = []
	var frozen_gain := 0
	for i in g.board.size():
		var p := g.board[i]
		if p == ChessGame.EMPTY:
			continue
		var t := absi(p)
		var owner := ChessGame.color_of(p)
		var sign := 1 if owner == me else -1
		var sq := Vector2i(i % w, i / w)
		var v: int = VALUES[t] if t != K else 0
		s += sign * (v + _positional(t, owner, sq, shift))
		if t == K:
			continue
		# Угроза потери: ход соперника, поэтому мои фигуры под настоящей угрозой.
		var attacker_color := 1 - owner
		var att := min_attacker(g, sq, attacker_color, g.frozen[attacker_color])
		if att == 0:
			continue
		var def := min_attacker(g, sq, owner, ChessMove.NO_SQUARE)
		var loss: int = v if def == 0 else maxi(0, v - att)
		if loss <= 0:
			continue
		if owner == me:
			my_worst = maxi(my_worst, loss)
		else:
			their_gains.append(loss)
			if sq == g.frozen[them]:
				frozen_gain = maxi(frozen_gain, loss)
	s -= my_worst
	# Соперник спасёт одну фигуру; под шахом или со скованной фигурой — хуже.
	their_gains.sort()
	their_gains.reverse()
	if not their_gains.is_empty():
		if g.is_in_check(them):
			s += int(their_gains[0] * 0.6)
		elif their_gains.size() > 1:
			s += int(their_gains[1] * 0.5)
		s += int(frozen_gain * 0.4)
	if g.is_in_check(them):
		s += 15
	s -= 6 * _king_pressure(g, me)
	s += _mop_up(g, me)
	return s


## Эндшпиль с большим перевесом: оттеснить чужого короля к краю и
## приблизить своего — иначе одного полухода не хватает, чтобы довести до мата.
static func _mop_up(g: ChaosGame, me: int) -> int:
	var mine := 0
	var theirs := 0
	var their_pieces := 0
	for p in g.board:
		if p == ChessGame.EMPTY or absi(p) == K:
			continue
		if ChessGame.color_of(p) == me:
			mine += VALUES[absi(p)]
		else:
			theirs += VALUES[absi(p)]
			if absi(p) != P:
				their_pieces += VALUES[absi(p)]
	if their_pieces > 500 or mine - theirs < 400:
		return 0
	var k1 := g.king_square(me)
	var k2 := g.king_square(1 - me)
	if k1 == ChessMove.NO_SQUARE or k2 == ChessMove.NO_SQUARE:
		return 0
	var cx := absf(float(k2.x) - (g.width - 1) / 2.0)
	var cy := absf(float(k2.y) - 3.5)
	var dist := absi(k1.x - k2.x) + absi(k1.y - k2.y)
	return int((cx + cy) * 10.0) + (14 - dist) * 4


## Мелкие позиционные бонусы: продвижение пешек, централизация, развитие.
static func _positional(t: int, owner: int, sq: Vector2i, shift: int) -> int:
	var rank := sq.y if owner == ChessGame.WHITE else 7 - sq.y
	var fx := absf(float(sq.x - shift) - 3.5)
	var fy := absf(float(sq.y) - 3.5)
	match t:
		P:
			return (rank - 1) * 6 + (4 if fx < 1.0 and rank >= 3 else 0)
		N, B:
			return int((3.5 - maxf(fx, fy)) * 6.0) - (10 if rank == 0 else 0)
		Q:
			return int((3.5 - maxf(fx, fy)) * 2.0)
		K:
			return 12 if rank == 0 and fx >= 2.0 else 0
	return 0


## Сколько клеток вокруг короля me бьёт соперник.
static func _king_pressure(g: ChaosGame, me: int) -> int:
	var k := g.king_square(me)
	if k == ChessMove.NO_SQUARE:
		return 0
	var n := 0
	for d in ChessGame.KING_STEPS:
		var s: Vector2i = k + d
		if g.in_bounds(s) and g.is_square_attacked(s, 1 - me):
			n += 1
	return n


## Самая дешёвая фигура цвета by, бьющая клетку sq (0 — никто).
## skip — фигура, которая не может бить (под «Молотком»).
static func min_attacker(g: ChessGame, sq: Vector2i, by: int, skip: Vector2i) -> int:
	var w := g.width
	var b := g.board
	var sign := 1 if by == ChessGame.WHITE else -1
	var rift := g.has_rift()
	for dx in [-1, 1]:
		var s := Vector2i(sq.x + dx, sq.y - sign)
		if g.in_bounds(s) and s != skip and b[s.y * w + s.x] == sign * P and not (rift and ChessGame.crosses_rift(s, sq)):
			return VALUES[P]
	for d in ChessGame.KNIGHT_STEPS:
		var s: Vector2i = sq + d
		if g.in_bounds(s) and s != skip and b[s.y * w + s.x] == sign * N and not (rift and ChessGame.crosses_rift(s, sq)):
			return VALUES[N]
	var best := 0
	for d in ChessGame.BISHOP_DIRS:
		var p := _first_on_ray(g, sq, d, skip)
		if p == sign * B:
			return VALUES[B]
		if p == sign * Q:
			best = VALUES[Q]
	for d in ChessGame.ROOK_DIRS:
		var p := _first_on_ray(g, sq, d, skip)
		if p == sign * R:
			return VALUES[R]
		if p == sign * Q:
			best = VALUES[Q]
	if best != 0:
		return best
	for d in ChessGame.KING_STEPS:
		var s: Vector2i = sq + d
		if g.in_bounds(s) and s != skip and b[s.y * w + s.x] == sign * K and not (rift and ChessGame.crosses_rift(s, sq)):
			return VALUES[K]
	return 0


## Первая фигура на луче (0 — пусто до края). Пропускаемая фигура
## всё равно закрывает луч, но сама не считается.
static func _first_on_ray(g: ChessGame, sq: Vector2i, d: Vector2i, skip: Vector2i) -> int:
	var s: Vector2i = sq + d
	var rift := g.has_rift()
	while g.in_bounds(s):
		if g.is_barrier(s) or (rift and ChessGame.crosses_rift(s - d, s)):
			return 0
		var p := g.board[s.y * g.width + s.x]
		if p != ChessGame.EMPTY:
			return 0 if s == skip else p
		s += d
	return 0


# --- Применение решения ---------------------------------------------------------------

## Решение относится именно к этой партии и этому ходу.
static func is_current(action: Dictionary, game: ChaosGame) -> bool:
	return not action.is_empty() and game != null and not game.is_over() \
		and action.game_id == game.get_instance_id() and action.ply == game.history.size() \
		and action.color == game.side_to_move


## Применяет решение через правила партии (один раз). false — ничего не изменилось.
static func apply_action(action: Dictionary, game: ChaosGame) -> bool:
	if not is_current(action, game):
		return false
	match int(action.kind):
		Kind.MOVE:
			return game.apply_move(game.find_move(action.from, action.to, action.promotion))
		Kind.RESIZE:
			return game.apply_resize_card(action.card_id, action.from, action.to, action.promotion)
		Kind.ROOK_STEP:
			return game.apply_rook_step(action.card_id, action.from, action.to)
		Kind.SIDE_STEP:
			return game.apply_sidestep(action.card_id, action.from, action.to)
		Kind.BARRIER:
			return game.apply_barrier_card(action.card_id, action.target, action.from, action.to, action.promotion)
		Kind.RIFT:
			return game.apply_rift_card(action.card_id, action.from, action.to, action.promotion)
		Kind.ITEM:
			return game.apply_item(action.item_kind, action.target, action.from, action.to, action.promotion)
	return false


## Короткое описание решения (лог, отладка).
static func describe(action: Dictionary) -> String:
	if action.is_empty():
		return "нет хода"
	var mv := "%s→%s" % [ChessMove.square_name(action.from), ChessMove.square_name(action.to)]
	match int(action.kind):
		Kind.BARRIER:
			return "«%s» на %s + %s" % [ChaosGame.CARD_NAMES[action.card_kind], ChessMove.square_name(action.target), mv]
		Kind.RESIZE, Kind.ROOK_STEP, Kind.SIDE_STEP, Kind.RIFT:
			return "«%s» + %s" % [ChaosGame.CARD_NAMES[action.card_kind], mv]
		Kind.ITEM:
			return "«%s» + %s" % [ChaosGame.ITEM_NAMES[action.item_kind], mv]
	return mv


# --- Выбор карт между раундами ----------------------------------------------------------

## Что оставить из остатка руки: id карты или -1 (сбросить всё и взять три).
## Оставленная карта + 2 случайные против 3 случайных: карта стоит того,
## если полезнее средней случайной. Из одинаковых видов берётся первая.
static func choose_keep(cards: Array) -> int:
	if cards.is_empty():
		return -1
	var avg := 0.0
	for k in KEEP_UTILITY:
		avg += KEEP_UTILITY[k]
	avg /= KEEP_UTILITY.size()
	var best_id := -1
	var best_u := avg
	for c in cards:
		var u: float = KEEP_UTILITY.get(int(c.kind), 0.0)
		if u > best_u:
			best_u = u
			best_id = c.id
	return best_id
