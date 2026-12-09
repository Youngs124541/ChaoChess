class_name ChaosGame
extends ChessGame
## Шахматы с картами хаоса (этап 2). Хранит руки и счётчики активаций и
## применяет полное действие хода с картой атомарно: карта + перемещение
## записываются в историю одной записью, позиция учитывается один раз.
##
## Интерфейс для сцены:
##   card_status(id)            -> {ok, code, detail}: можно ли сыграть карту сейчас
##   preview_resize(id)         -> копия партии с изменённой шириной (без учёта позиции
##                                 и без результата) — для выбора хода в просмотре
##   apply_resize_card(id, from, to, promo) — расширение/сжатие + ход (координаты
##                                 доски просмотра); false, если действие нелегально
##   rook_step_moves()          -> допустимые диагональные шаги ладей
##   apply_rook_step(id, from, to)
## Пока действие не подтверждено, состояние партии не меняется.
##
## Предметы-помощники (этап 3): у каждого публичный запас копий.
##   item_status(kind)          -> {ok, code, detail}
##   hammer_candidates()        -> до трёх вражеских фигур (не король), набор
##                                 фиксируется на текущий ход стороны
##   apply_item(kind, target, from, to, promo) — предмет + обычный ход одной
##                                 записью; «Пепельница» выбирает карту только здесь
##   frozen[color]              -> фигура color под «Молотком» (или NO_SQUARE)

enum Card { EXPAND, SHRINK, ROOK_STEP }

## Почему карту нельзя сыграть сейчас.
enum Block { NONE, GAME_OVER, NOT_IN_HAND, CHECK, LIMIT, MAX_WIDTH, MIN_WIDTH, EDGE_OCCUPIED,
	NO_ROOK, NO_ROOK_STEP, NO_MOVE_AFTER, PREVIEW }

const CARD_KINDS := [Card.EXPAND, Card.SHRINK, Card.ROOK_STEP]
enum Item { HAMMER, ASHTRAY }

## Почему предмет нельзя использовать сейчас.
enum ItemBlock { NONE, GAME_OVER, PREVIEW, NONE_LEFT, CHECK, NO_TARGETS, EMPTY_HAND, NO_MOVE_AFTER }

const ITEM_KINDS := [Item.HAMMER, Item.ASHTRAY]
## Копий каждого предмета у каждого игрока в начале обычного раунда.
const START_ITEMS := 2
## Сколько разных вражеских фигур предлагает «Молоток».
const HAMMER_OFFER := 3

const ITEM_NAMES := {
	Item.HAMMER: "Молоток",
	Item.ASHTRAY: "Пепельница",
}
const ITEM_TEXT := {
	Item.HAMMER: "Фигура врага пропустит его следующий ход. Затем ваш ход.",
	Item.ASHTRAY: "Сжигает случайную карту из руки врага. Затем ваш ход.",
}

const HAND_SIZE := 3
const MAX_ACTIVATIONS := 2
const PRIVATE_HAND_SEPARATOR := "#"

const CARD_NAMES := {
	Card.EXPAND: "Расширение",
	Card.SHRINK: "Сжатие",
	Card.ROOK_STEP: "Косой шаг",
}
const CARD_TEXT := {
	Card.EXPAND: "Добавляет пустую вертикаль слева и справа (6→8→10). Затем обычный ход.",
	Card.SHRINK: "Убирает крайние вертикали, если обе целиком пусты (10→8→6). Затем обычный ход.",
	Card.ROOK_STEP: "Своя ладья шагает на соседнюю пустую клетку по диагонали. Это весь ход.",
}

## Руки: [белые, чёрные], каждая — массив {"id": int, "kind": Card}.
var hands := [[], []]
## Успешные активации за раунд: [белые, чёрные].
var used := [0, 0]
## Копия для предварительного просмотра: позиции не учитываются, результата нет.
var is_preview := false
var _public_repetition_keys := false
var _next_card_id := 1

## Запас предметов: [белые, чёрные], каждый — [молотков, пепельниц].
var items := [[0, 0], [0, 0]]
## Фигура под «Молотком» по цвету владельца (внутренние координаты).
var frozen: Array[Vector2i] = [ChessMove.NO_SQUARE, ChessMove.NO_SQUARE]
## Выбор карты для «Пепельницы» отделён от просмотра целей «Молотка».
var item_rng := RandomNumberGenerator.new()
var _hammer_rng := RandomNumberGenerator.new()
## Зафиксированный набор «Молотка»: {"color", "ply", "squares"}.
var _hammer_offer := {}


func _init() -> void:
	seed_items()
	super._init()


# --- Раунд и раздача --------------------------------------------------------------

## Начинает раунд с позиции fen и заданными руками (массивы видов карт).
## stock — запас предметов [[молотков, пепельниц] белых, … чёрных]; пустой
## массив — без предметов (позиции этапов 1–2), full_stock() — обычный раунд.
func setup(fen: String, white_kinds: Array, black_kinds: Array, stock: Array = []) -> bool:
	hands = [_make_hand(white_kinds), _make_hand(black_kinds)]
	used = [0, 0]
	items = [[0, 0], [0, 0]]
	for c in mini(stock.size(), 2):
		for k in mini(stock[c].size(), 2):
			items[c][k] = int(stock[c][k])
	return load_fen(fen)


static func full_stock() -> Array:
	return [[START_ITEMS, START_ITEMS], [START_ITEMS, START_ITEMS]]


func load_fen(fen: String) -> bool:
	frozen = [ChessMove.NO_SQUARE, ChessMove.NO_SQUARE]
	_hammer_offer = {}
	return super.load_fen(fen)


## Воспроизводимые предметы для тестов и тестовых позиций.
func seed_items(seed := -1) -> void:
	if seed < 0:
		item_rng.randomize()
		_hammer_rng.randomize()
	else:
		item_rng.seed = seed
		_hammer_rng.seed = hash("hammer:%d" % seed)


## Случайная раздача: HAND_SIZE карт каждому, виды равновероятны, повторы
## допустимы. seed < 0 — непредсказуемая раздача.
static func random_kinds(rng: RandomNumberGenerator) -> Array:
	return draw_kinds(rng, HAND_SIZE)


## n случайных карт из общего пула (этап 4: добор между раундами матча).
static func draw_kinds(rng: RandomNumberGenerator, n: int) -> Array:
	var out := []
	for i in n:
		out.append(CARD_KINDS[rng.randi_range(0, CARD_KINDS.size() - 1)])
	return out


func deal(fen: String, seed := -1) -> bool:
	var rng := RandomNumberGenerator.new()
	if seed >= 0:
		rng.seed = seed
	else:
		rng.randomize()
	var w := random_kinds(rng)
	var b := random_kinds(rng)
	return setup(fen, w, b, full_stock())


func _make_hand(kinds: Array) -> Array:
	var out := []
	for k in kinds:
		out.append({"id": _next_card_id, "kind": int(k)})
		_next_card_id += 1
	return out


func hand(color: int) -> Array:
	return hands[color]


func activations_left(color: int) -> int:
	return MAX_ACTIVATIONS - used[color]


## Вид карты id в руке color, -1 если её там нет.
func card_kind(color: int, id: int) -> int:
	for c in hands[color]:
		if c.id == id:
			return c.kind
	return -1


func hand_kinds(color: int) -> Array:
	var out := []
	for c in hands[color]:
		out.append(c.kind)
	out.sort()
	return out


# --- Доступность карт -----------------------------------------------------------------

func _status(code: int, detail := "") -> Dictionary:
	return {"ok": code == Block.NONE, "code": code, "detail": detail}


## Можно ли стороне, чья очередь, сыграть карту id прямо сейчас.
func card_status(id: int) -> Dictionary:
	var kind := card_kind(side_to_move, id)
	if kind < 0:
		return _status(Block.NOT_IN_HAND)
	return kind_status(kind)


## То же по виду карты (карта считается находящейся в руке ходящей стороны).
func kind_status(kind: int) -> Dictionary:
	if is_preview:
		return _status(Block.PREVIEW)
	if is_over():
		return _status(Block.GAME_OVER)
	if is_in_check(side_to_move):
		return _status(Block.CHECK)
	if activations_left(side_to_move) <= 0:
		return _status(Block.LIMIT)
	match kind:
		Card.EXPAND:
			if width >= MAX_WIDTH:
				return _status(Block.MAX_WIDTH)
			if _make_preview(width + 2)._legal.is_empty():
				return _status(Block.NO_MOVE_AFTER)
		Card.SHRINK:
			if width <= MIN_WIDTH:
				return _status(Block.MIN_WIDTH)
			var occupied := edge_occupied_squares()
			if not occupied.is_empty():
				var names: PackedStringArray = []
				for s in occupied:
					names.append(square_name(s))
				return _status(Block.EDGE_OCCUPIED, ", ".join(names))
			if _make_preview(width - 2)._legal.is_empty():
				return _status(Block.NO_MOVE_AFTER)
		Card.ROOK_STEP:
			var rook := ROOK if side_to_move == WHITE else -ROOK
			if not board.has(rook):
				return _status(Block.NO_ROOK)
			if rook_step_moves().is_empty():
				return _status(Block.NO_ROOK_STEP)
	return _status(Block.NONE)


## Короткое объяснение для интерфейса.
static func block_text(st: Dictionary) -> String:
	match st.code:
		Block.NONE: return "Можно сыграть"
		Block.GAME_OVER: return "Раунд окончен"
		Block.NOT_IN_HAND: return "Карты нет в руке"
		Block.CHECK: return "Король под шахом: отвечайте обычным ходом"
		Block.LIMIT: return "Лимит исчерпан: уже сыграно 2 карты"
		Block.MAX_WIDTH: return "Доска уже максимальной ширины 10"
		Block.MIN_WIDTH: return "Доска уже минимальной ширины 6"
		Block.EDGE_OCCUPIED: return "Край занят: %s" % st.detail
		Block.NO_ROOK: return "Нет своей ладьи"
		Block.NO_ROOK_STEP: return "Ни одна ладья не может шагнуть по диагонали"
		Block.NO_MOVE_AFTER: return "После изменения поля нет легального хода"
		Block.PREVIEW: return "Идёт просмотр"
	return ""


## Фигуры на двух крайних вертикалях (блокируют «Сжатие»).
func edge_occupied_squares() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in height:
		for x in [0, width - 1]:
			if board[y * width + x] != EMPTY:
				out.append(Vector2i(x, y))
	return out


func resized_width(kind: int) -> int:
	return width + 2 if kind == Card.EXPAND else width - 2


# --- Предварительный просмотр и применение размера ---------------------------------------

func _make_preview(new_width: int) -> ChaosGame:
	var g: ChaosGame = duplicate_game()
	g.is_preview = true
	g.history = history.duplicate()
	g._resize_board(new_width)
	g.result = Result.ONGOING
	g.winner = -1
	g._legal = g._generate_legal()
	return g


## Копия партии после изменения ширины картой id, или null, если карта
## недоступна. Ходы копии — это ходы, из которых игрок выбирает продолжение.
func preview_resize(id: int) -> ChaosGame:
	var kind := card_kind(side_to_move, id)
	if kind != Card.EXPAND and kind != Card.SHRINK:
		return null
	if not card_status(id).ok:
		return null
	return _make_preview(resized_width(kind))


## Применяет карту размера и ход from→to (координаты доски после изменения).
func apply_resize_card(id: int, from: Vector2i, to: Vector2i, promotion := 0) -> bool:
	var pv := preview_resize(id)
	if pv == null:
		return false
	var m := pv.find_move(from, to, promotion)
	if m == null:
		return false
	var mover := side_to_move
	var before := width
	_resize_board(pv.width)
	_make(m)
	m.card_kind = card_kind(mover, id)
	m.card_id = id
	m.width_before = before
	m.width_after = width
	_spend(mover, id)
	_record(m)
	_after_position_changed()
	return true


# --- «Косой шаг» -------------------------------------------------------------------------

## Все допустимые диагональные шаги ладей стороны, чья очередь: соседняя
## пустая клетка, после шага свой король не под ударом.
func rook_step_moves() -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	var us := side_to_move
	var rook := ROOK if us == WHITE else -ROOK
	for i in board.size():
		if board[i] != rook:
			continue
		var from := Vector2i(i % width, i / width)
		if from == frozen[us]:
			continue
		for d in BISHOP_DIRS:
			var to: Vector2i = from + d
			if not in_bounds(to) or piece_at(to) != EMPTY:
				continue
			var b := board.duplicate()
			b[from.y * width + from.x] = EMPTY
			b[to.y * width + to.x] = rook
			var k := king_square(us, b)
			if k != ChessMove.NO_SQUARE and _attacked(b, k, 1 - us):
				continue
			var m := _new_move(from, to, rook)
			m.flag = ChessMove.Flag.ROOK_STEP
			out.append(m)
	return out


func rook_step_targets(from: Vector2i) -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	for m in rook_step_moves():
		if m.from == from:
			out.append(m)
	return out


func apply_rook_step(id: int, from: Vector2i, to: Vector2i) -> bool:
	if card_kind(side_to_move, id) != Card.ROOK_STEP or not card_status(id).ok:
		return false
	for m in rook_step_moves():
		if m.from == from and m.to == to:
			var mover := side_to_move
			_make(m)
			m.card_kind = Card.ROOK_STEP
			m.card_id = id
			m.width_before = width
			m.width_after = width
			_spend(mover, id)
			_record(m)
			_after_position_changed()
			return true
	return false


func _spend(color: int, id: int) -> void:
	for i in hands[color].size():
		if hands[color][i].id == id:
			hands[color].remove_at(i)
			break
	used[color] += 1


# --- Предметы-помощники (этап 3) ----------------------------------------------------------

func item_count(color: int, kind: int) -> int:
	return items[color][kind]


func _item_status(code: int, detail := "") -> Dictionary:
	return {"ok": code == ItemBlock.NONE, "code": code, "detail": detail}


## Можно ли стороне, чья очередь, использовать предмет kind прямо сейчас.
## Предмет всегда сопровождается обычным ходом, поэтому без легальных
## ходов он недоступен; под шахом доступны только обычные ответы.
func item_status(kind: int) -> Dictionary:
	if is_preview:
		return _item_status(ItemBlock.PREVIEW)
	if is_over():
		return _item_status(ItemBlock.GAME_OVER)
	if items[side_to_move][kind] <= 0:
		return _item_status(ItemBlock.NONE_LEFT)
	if is_in_check(side_to_move):
		return _item_status(ItemBlock.CHECK)
	match kind:
		Item.HAMMER:
			if hammer_pool().is_empty():
				return _item_status(ItemBlock.NO_TARGETS)
		Item.ASHTRAY:
			if hands[1 - side_to_move].is_empty():
				return _item_status(ItemBlock.EMPTY_HAND)
	if _legal.is_empty():
		return _item_status(ItemBlock.NO_MOVE_AFTER)
	return _item_status(ItemBlock.NONE)


static func item_block_text(st: Dictionary) -> String:
	match st.code:
		ItemBlock.NONE: return "Можно использовать"
		ItemBlock.GAME_OVER: return "Раунд окончен"
		ItemBlock.PREVIEW: return "Идёт просмотр"
		ItemBlock.NONE_LEFT: return "Копии закончились"
		ItemBlock.CHECK: return "Король под шахом: отвечайте обычным ходом"
		ItemBlock.NO_TARGETS: return "У врага нет фигур, кроме короля"
		ItemBlock.EMPTY_HAND: return "У врага нет карт в руке"
		ItemBlock.NO_MOVE_AFTER: return "После предмета нечем сделать обычный ход"
	return ""


## Все вражеские фигуры, кроме короля, в порядке клеток.
func hammer_pool() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var them := 1 - side_to_move
	for i in board.size():
		var p := board[i]
		if p != EMPTY and color_of(p) == them and absi(p) != KING:
			out.append(Vector2i(i % width, i / width))
	return out


## Набор целей «Молотка» на этот ход: до HAMMER_OFFER разных вражеских фигур.
## Выбирается случайно один раз; отмена, повторное открытие и другая копия
## показывают тот же набор, пока сторона не завершит ход.
func hammer_candidates() -> Array[Vector2i]:
	if _offer_is_current():
		var keep: Array[Vector2i] = []
		keep.assign(_hammer_offer.squares)
		return keep
	var pool := hammer_pool()
	var pick: Array[Vector2i] = []
	if pool.size() <= HAMMER_OFFER:
		pick = pool
	else:
		for i in range(pool.size() - 1, 0, -1):
			var j := _hammer_rng.randi_range(0, i)
			var tmp := pool[i]
			pool[i] = pool[j]
			pool[j] = tmp
		pick.assign(pool.slice(0, HAMMER_OFFER))
		pick.sort_custom(func(a: Vector2i, b: Vector2i): return a.y * width + a.x < b.y * width + b.x)
	_hammer_offer = {"color": side_to_move, "ply": history.size(), "squares": pick.duplicate()}
	return pick


## Явный набор «Молотка» на текущий ход (тесты и тестовые позиции).
## Принимает устойчивые имена клеток; чужие и неподходящие клетки отбрасываются.
func set_hammer_candidates(names: Array) -> void:
	var pool := hammer_pool()
	var pick: Array[Vector2i] = []
	for n in names:
		var s := square_from_name(str(n))
		if s in pool and s not in pick and pick.size() < HAMMER_OFFER:
			pick.append(s)
	_hammer_offer = {"color": side_to_move, "ply": history.size(), "squares": pick}


func _offer_is_current() -> bool:
	return not _hammer_offer.is_empty() and _hammer_offer.color == side_to_move \
		and _hammer_offer.ply == history.size()


## Применяет предмет и обычный ход одной записью. target — цель «Молотка»
## (для «Пепельницы» игнорируется). Возвращает false и ничего не меняет,
## если предмет недоступен, цель не из набора или ход нелегален.
func apply_item(kind: int, target: Vector2i, from: Vector2i, to: Vector2i, promotion := 0) -> bool:
	if kind not in ITEM_KINDS or not item_status(kind).ok:
		return false
	if kind == Item.HAMMER and target not in hammer_candidates():
		return false
	var m := find_move(from, to, promotion)
	if m == null:
		return false
	var mover := side_to_move
	var them := 1 - mover
	var target_piece := piece_at(target) if kind == Item.HAMMER else EMPTY
	_make(m)
	items[mover][kind] -= 1
	m.item_kind = kind
	if kind == Item.HAMMER:
		m.item_target = target
		m.item_target_name = square_name(target)
		m.item_target_piece = target_piece
		# Взятая этим же ходом фигура уносит отметку с собой.
		if m.capture_square != target:
			frozen[them] = target
	else:
		# Карта определяется только сейчас: равновероятно среди экземпляров.
		var hand_now: Array = hands[them]
		hand_now.remove_at(item_rng.randi_range(0, hand_now.size() - 1))
		m.hand_after = hand_now.size()
	_record(m)
	_after_position_changed()
	return true


## Ход стороны завершён: её отметка «Молотка» снимается; взятая фигура
## уносит отметку соперника.
func _make(m: ChessMove) -> void:
	var mover := color_of(m.piece)
	super._make(m)
	frozen[mover] = ChessMove.NO_SQUARE
	if m.captured != 0 and m.capture_square == frozen[1 - mover]:
		frozen[1 - mover] = ChessMove.NO_SQUARE


## Замороженная фигура не ходит, не бьёт и не участвует в рокировке
## (король сохраняет право на будущее).
func _move_allowed(m: ChessMove) -> bool:
	var f := frozen[color_of(m.piece)]
	if f == ChessMove.NO_SQUARE:
		return true
	return m.from != f and not (m.is_castle() and m.rook_from == f)


## Отметка «Молотка» следует за фигурой при смене ширины.
func _resize_board(new_width: int) -> void:
	var delta := (new_width - width) / 2
	super._resize_board(new_width)
	for c in [WHITE, BLACK]:
		if frozen[c] != ChessMove.NO_SQUARE:
			frozen[c] = Vector2i(frozen[c].x + delta, frozen[c].y)
	if not _hammer_offer.is_empty():
		var moved: Array[Vector2i] = []
		for s: Vector2i in _hammer_offer.squares:
			moved.append(Vector2i(s.x + delta, s.y))
		_hammer_offer.squares = moved


func is_frozen(sq: Vector2i) -> bool:
	return sq != ChessMove.NO_SQUARE and (sq == frozen[WHITE] or sq == frozen[BLACK])


# --- Переопределения ChessGame ------------------------------------------------------------

## Виды карт хранятся отдельно в конце ключа. В течение раунда карта может
## лишь исчезнуть из руки, поэтому при равном размере руки состав тот же.
func _key_extra() -> String:
	var public_key := "|%d/%d|%d/%d|%s/%s|%s/%s" % [hands[WHITE].size(), hands[BLACK].size(), used[WHITE], used[BLACK],
		str(items[WHITE]), str(items[BLACK]), square_name(frozen[WHITE]), square_name(frozen[BLACK])]
	if _public_repetition_keys:
		return public_key
	return public_key + PRIVATE_HAND_SEPARATOR + ("%s/%s" % [str(hand_kinds(WHITE)), str(hand_kinds(BLACK))])


## Вызывается на копии для поиска. Счётчики остаются доступны без видов
## карт игрока, а новые позиции копии записываются с тем же форматом ключа.
func use_public_repetition_keys() -> void:
	var public_counts := {}
	for key: String in position_counts:
		var public_key := key.get_slice(PRIVATE_HAND_SEPARATOR, 0)
		public_counts[public_key] = public_counts.get(public_key, 0) + position_counts[key]
	position_counts = public_counts
	_public_repetition_keys = true


func _copy_extra(g: ChessGame) -> void:
	var c: ChaosGame = g
	c.hands = [hands[0].duplicate(true), hands[1].duplicate(true)]
	c.used = used.duplicate()
	c.is_preview = is_preview
	c._public_repetition_keys = _public_repetition_keys
	c._next_card_id = _next_card_id
	c.items = [items[0].duplicate(), items[1].duplicate()]
	c.frozen = frozen.duplicate()
	c._hammer_offer = _hammer_offer.duplicate(true)
	c.item_rng.seed = item_rng.seed
	c.item_rng.state = item_rng.state
	c._hammer_rng.seed = _hammer_rng.seed
	c._hammer_rng.state = _hammer_rng.state


func _has_extra_action(color: int) -> bool:
	if is_preview or color != side_to_move or activations_left(color) <= 0:
		return false
	var seen := {}
	for c in hands[color]:
		if seen.has(c.kind):
			continue
		seen[c.kind] = true
		if kind_status(c.kind).ok:
			return true
	return false


## Проверяем обход на самой широкой доске, которую позволяют оставшиеся
## карты. Сжатие убирает пустые клетки и не создаёт новых маршрутов.
func _wall_can_be_opened() -> bool:
	if width >= MAX_WIDTH:
		return false
	var expansions := 0
	for color in [WHITE, BLACK]:
		expansions += mini(hand_kinds(color).count(Card.EXPAND), activations_left(color))
	if expansions == 0:
		return false
	var wider := _clone_light()
	wider._resize_board(mini(width + 2 * expansions, MAX_WIDTH))
	return wider._king_can_reach_enemy_pawn(WHITE) or wider._king_can_reach_enemy_pawn(BLACK)
