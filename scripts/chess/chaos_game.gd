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
##
## Этап 6А: карты разной редкости и временная геометрия поля.
##   sidestep_moves(), apply_sidestep(id, from, to)        — «Боковой шаг» (весь ход)
##   preview_barrier(id, sq), apply_barrier_card(id, sq, from, to, promo)
##                                                         — «Барьер» + обычный ход
##   preview_rift(id), apply_rift_card(id, from, to, promo) — «Раскол поля» + ход
##   «Наручники» (Item.CUFFS): cuffed[color] — предметы color закрыты на его ход.

enum Card { EXPAND, SHRINK, ROOK_STEP, SIDE_STEP, BARRIER, RIFT }
## Редкость карты: цвет рамки, подпись и число ромбов на лице.
enum Rarity { COMMON, RARE, EPIC }

## Почему карту нельзя сыграть сейчас.
enum Block { NONE, GAME_OVER, NOT_IN_HAND, CHECK, LIMIT, MAX_WIDTH, MIN_WIDTH, EDGE_OCCUPIED,
	NO_ROOK, NO_ROOK_STEP, NO_MOVE_AFTER, PREVIEW, NO_PAWN_STEP, BARRIER_ACTIVE, RIFT_ACTIVE }

## Пул стандартной раздачи (до проверки баланса новых карт — прежний).
const CARD_KINDS := [Card.EXPAND, Card.SHRINK, Card.ROOK_STEP]
## Все играбельные карты (тестовые позиции F2 и явные руки).
const ALL_CARDS := [Card.EXPAND, Card.SHRINK, Card.ROOK_STEP, Card.SIDE_STEP, Card.BARRIER, Card.RIFT]
const CARD_RARITY := {
	Card.EXPAND: Rarity.EPIC,
	Card.SHRINK: Rarity.EPIC,
	Card.ROOK_STEP: Rarity.COMMON,
	Card.SIDE_STEP: Rarity.COMMON,
	Card.BARRIER: Rarity.RARE,
	Card.RIFT: Rarity.EPIC,
}
const RARITY_NAMES := {
	Rarity.COMMON: "Обычная",
	Rarity.RARE: "Редкая",
	Rarity.EPIC: "Эпическая",
}
## Сколько полуходов действуют эффекты карт, включая ход владельца.
const BARRIER_PLIES := 2  # ход владельца + ответ соперника
const RIFT_PLIES := 3     # ход владельца + ответ + следующий ход владельца

enum Item { HAMMER, ASHTRAY, CUFFS }

## Почему предмет нельзя использовать сейчас.
enum ItemBlock { NONE, GAME_OVER, PREVIEW, NONE_LEFT, CHECK, NO_TARGETS, EMPTY_HAND, NO_MOVE_AFTER,
	CUFFED, NO_ENEMY_ITEMS }

const ITEM_KINDS := [Item.HAMMER, Item.ASHTRAY, Item.CUFFS]
## Копий каждого предмета у каждого игрока в начале обычного раунда.
const START_ITEMS := 2
## Сколько разных вражеских фигур предлагает «Молоток».
const HAMMER_OFFER := 3

const ITEM_NAMES := {
	Item.HAMMER: "Молоток",
	Item.ASHTRAY: "Пепельница",
	Item.CUFFS: "Наручники",
}
const ITEM_TEXT := {
	Item.HAMMER: "Фигура врага пропустит его следующий ход. Затем ваш ход.",
	Item.ASHTRAY: "Сжигает случайную карту из руки врага. Затем ваш ход.",
	Item.CUFFS: "Враг не сможет применять предметы в свой следующий ход. Затем ваш ход.",
}

const HAND_SIZE := 3
const MAX_ACTIVATIONS := 2
const PRIVATE_HAND_SEPARATOR := "#"

const CARD_NAMES := {
	Card.EXPAND: "Расширение",
	Card.SHRINK: "Сжатие",
	Card.ROOK_STEP: "Косой шаг",
	Card.SIDE_STEP: "Боковой шаг",
	Card.BARRIER: "Барьер",
	Card.RIFT: "Раскол поля",
}
const CARD_TEXT := {
	Card.EXPAND: "Добавляет пустую вертикаль слева и справа (6→8→10). Затем обычный ход.",
	Card.SHRINK: "Убирает крайние вертикали, если обе целиком пусты (10→8→6). Затем обычный ход.",
	Card.ROOK_STEP: "Своя ладья шагает на соседнюю пустую клетку по диагонали. Это весь ход.",
	Card.SIDE_STEP: "Своя пешка сдвигается на пустую клетку влево или вправо. Это весь ход.",
	Card.BARRIER: "Пустая клетка становится преградой до конца ответа врага. Затем обычный ход.",
	Card.RIFT: "Щель между 4-й и 5-й горизонталями: её не пересечь и не пробить. Затем обычный ход.",
}
## Короткое правило для увеличенной карты и подсказок (одна строка).
const CARD_SHORT := {
	Card.EXPAND: "+1 вертикаль с каждой стороны, затем ход",
	Card.SHRINK: "−1 пустая вертикаль с каждой стороны, затем ход",
	Card.ROOK_STEP: "ладья — шаг по диагонали",
	Card.SIDE_STEP: "пешка — шаг вбок",
	Card.BARRIER: "преграда на клетке, затем ход",
	Card.RIFT: "щель посреди доски, затем ход",
}

## Руки: [белые, чёрные], каждая — массив {"id": int, "kind": Card}.
var hands := [[], []]
## Успешные активации за раунд: [белые, чёрные].
var used := [0, 0]
## Копия для предварительного просмотра: позиции не учитываются, результата нет.
var is_preview := false
var _public_repetition_keys := false
var _next_card_id := 1

## Запас предметов: [белые, чёрные], каждый — [молотков, пепельниц, наручников].
var items := [[0, 0, 0], [0, 0, 0]]
## Виды предметов, выданные в этом раунде (панель показывает только их).
var dealt_items := [Item.HAMMER, Item.ASHTRAY]
## «Наручники»: сколько ещё ходов стороны её предметы закрыты (0 или 1).
var cuffed := [0, 0]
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
	items = [[0, 0, 0], [0, 0, 0]]
	for c in mini(stock.size(), 2):
		for k in mini(stock[c].size(), ITEM_KINDS.size()):
			items[c][k] = int(stock[c][k])
	dealt_items = [Item.HAMMER, Item.ASHTRAY]
	if items[WHITE][Item.CUFFS] > 0 or items[BLACK][Item.CUFFS] > 0:
		dealt_items.append(Item.CUFFS)
	return load_fen(fen)


## Обычный раунд: 2 «Молотка» и 2 «Пепельницы» (пул предметов прежний).
static func full_stock() -> Array:
	return [[START_ITEMS, START_ITEMS, 0], [START_ITEMS, START_ITEMS, 0]]


## Тестовая раздача (F2, этап 6А): плюс одни «Наручники» у каждого.
const TEST_STOCK := [[START_ITEMS, START_ITEMS, 1], [START_ITEMS, START_ITEMS, 1]]


static func test_stock() -> Array:
	return TEST_STOCK.duplicate(true)


func load_fen(fen: String) -> bool:
	frozen = [ChessMove.NO_SQUARE, ChessMove.NO_SQUARE]
	cuffed = [0, 0]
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
		Card.SIDE_STEP:
			if sidestep_moves().is_empty():
				return _status(Block.NO_PAWN_STEP)
		Card.BARRIER:
			if has_barrier():
				return _status(Block.BARRIER_ACTIVE)
			if not _barrier_possible():
				return _status(Block.NO_MOVE_AFTER)
		Card.RIFT:
			if has_rift():
				return _status(Block.RIFT_ACTIVE)
			if _make_effect_preview(ChessMove.NO_SQUARE, true)._legal.is_empty():
				return _status(Block.NO_MOVE_AFTER)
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
		Block.NO_PAWN_STEP: return "Ни одна пешка не может шагнуть вбок"
		Block.BARRIER_ACTIVE: return "Барьер уже стоит на поле"
		Block.RIFT_ACTIVE: return "Раскол уже открыт"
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
			if not in_bounds(to) or piece_at(to) != EMPTY or is_barrier(to) or (has_rift() and crosses_rift(from, to)):
				continue
			var b := board.duplicate()
			b[from.y * width + from.x] = EMPTY
			b[to.y * width + to.x] = rook
			var k := king_square(us, b)
			if k != ChessMove.NO_SQUARE and _attacked_after(b, k, 1 - us):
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


# --- «Боковой шаг», «Барьер», «Раскол поля» (этап 6А) --------------------------------

## Все допустимые боковые шаги пешек стороны, чья очередь: соседняя пустая
## клетка слева или справа (не преграда), после шага свой король в
## безопасности с учётом истечения эффектов. Скованная «Молотком» пешка не ходит.
func sidestep_moves() -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	var us := side_to_move
	var pawn := PAWN if us == WHITE else -PAWN
	for i in board.size():
		if board[i] != pawn:
			continue
		var from := Vector2i(i % width, i / width)
		if from == frozen[us]:
			continue
		for dx in [-1, 1]:
			var to := from + Vector2i(dx, 0)
			if not in_bounds(to) or piece_at(to) != EMPTY or is_barrier(to):
				continue
			var b := board.duplicate()
			b[from.y * width + from.x] = EMPTY
			b[to.y * width + to.x] = pawn
			var k := king_square(us, b)
			if k != ChessMove.NO_SQUARE and _attacked_after(b, k, 1 - us):
				continue
			var m := _new_move(from, to, pawn)
			m.flag = ChessMove.Flag.SIDE_STEP
			out.append(m)
	return out


func sidestep_targets(from: Vector2i) -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	for m in sidestep_moves():
		if m.from == from:
			out.append(m)
	return out


## «Боковой шаг» — весь ход: обычный _make (ход пешкой: счётчик 50 ходов
## сбрасывается, поле прохода исчезает).
func apply_sidestep(id: int, from: Vector2i, to: Vector2i) -> bool:
	if card_kind(side_to_move, id) != Card.SIDE_STEP or not card_status(id).ok:
		return false
	for m in sidestep_moves():
		if m.from == from and m.to == to:
			_apply_card_move(id, m)
			return true
	return false


## Копия партии с новым эффектом (преграда на bar и/или раскол), без учёта
## позиции и без результата. Её ходы — продолжения, из которых выбирает игрок.
func _make_effect_preview(bar: Vector2i, rift: bool) -> ChaosGame:
	var g: ChaosGame = duplicate_game()
	g.is_preview = true
	g.history = history.duplicate()
	if bar != ChessMove.NO_SQUARE:
		g.barrier = bar
		g.barrier_left = BARRIER_PLIES
	if rift:
		g.rift_left = RIFT_PLIES
	g.result = Result.ONGOING
	g.winner = -1
	g._legal = g._generate_legal()
	return g


## Пустые клетки, на которые можно поставить преграду (без проверки ходов).
func barrier_squares() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for i in board.size():
		if board[i] == EMPTY:
			out.append(Vector2i(i % width, i / width))
	return out


## Клетка подходит для «Барьера»: пустая и после постановки есть обычный ход.
func barrier_square_ok(sq: Vector2i) -> bool:
	if not in_bounds(sq) or piece_at(sq) != EMPTY:
		return false
	return not _make_effect_preview(sq, false)._legal.is_empty()


## Сначала ищем место вне пути уже легального хода. При отсутствии
## такого места преграда всё ещё может открыть ход, прервав линию атаки.
func _barrier_possible() -> bool:
	var squares := barrier_squares()
	for m in _legal:
		var path := _move_path(m)
		for square in squares:
			if square not in path:
				return true
	for square in squares:
		if barrier_square_ok(square):
			return true
	return false


## Клетки, через которые проходит ход (включая конечную; для рокировки —
## путь короля и ладьи). Конь перепрыгивает: только конечная клетка.
func _move_path(m: ChessMove) -> Array[Vector2i]:
	var out: Array[Vector2i] = [m.to]
	if absi(m.piece) != KNIGHT:
		var d := Vector2i(signi(m.to.x - m.from.x), signi(m.to.y - m.from.y))
		var s := m.from + d
		while s != m.to and in_bounds(s):
			out.append(s)
			s += d
	if m.is_castle():
		var d2 := Vector2i(signi(m.rook_to.x - m.rook_from.x), 0)
		var s2 := m.rook_from + d2
		while s2 != m.rook_to + d2 and in_bounds(s2):
			out.append(s2)
			s2 += d2
	return out


func preview_barrier(id: int, sq: Vector2i) -> ChaosGame:
	if card_kind(side_to_move, id) != Card.BARRIER or not card_status(id).ok:
		return null
	if not in_bounds(sq) or piece_at(sq) != EMPTY:
		return null
	return _make_effect_preview(sq, false)


func preview_rift(id: int) -> ChaosGame:
	if card_kind(side_to_move, id) != Card.RIFT or not card_status(id).ok:
		return null
	return _make_effect_preview(ChessMove.NO_SQUARE, true)


## «Барьер» на sq и обычный ход from→to (ход выбран на копии с преградой).
func apply_barrier_card(id: int, sq: Vector2i, from: Vector2i, to: Vector2i, promotion := 0) -> bool:
	var pv := preview_barrier(id, sq)
	if pv == null:
		return false
	var m := pv.find_move(from, to, promotion)
	if m == null:
		return false
	barrier = sq
	barrier_left = BARRIER_PLIES
	m.effect_square = sq
	m.effect_square_name = square_name(sq)
	_apply_card_move(id, m)
	return true


## «Раскол поля» и обычный ход from→to (ход выбран на копии с расколом).
func apply_rift_card(id: int, from: Vector2i, to: Vector2i, promotion := 0) -> bool:
	var pv := preview_rift(id)
	if pv == null:
		return false
	var m := pv.find_move(from, to, promotion)
	if m == null:
		return false
	rift_left = RIFT_PLIES
	_apply_card_move(id, m)
	return true


## Общий хвост действия с картой без смены ширины: ход, списание карты,
## одна запись в историю, один пересчёт позиции и результата.
func _apply_card_move(id: int, m: ChessMove) -> void:
	var mover := side_to_move
	var kind := card_kind(mover, id)
	_make(m)
	m.card_kind = kind
	m.card_id = id
	m.width_before = width
	m.width_after = width
	_spend(mover, id)
	_record(m)
	_after_position_changed()


## Эффекты, действующие сейчас (для интерфейса и проверок).
func active_effects() -> Array:
	var out := []
	if has_barrier():
		out.append({"kind": Card.BARRIER, "square": barrier, "left": barrier_left})
	if has_rift():
		out.append({"kind": Card.RIFT, "left": rift_left})
	for c in [WHITE, BLACK]:
		if cuffed[c] > 0:
			out.append({"kind": -1, "item": Item.CUFFS, "color": c, "left": cuffed[c]})
	return out


static func rarity_of(kind: int) -> int:
	return CARD_RARITY.get(kind, Rarity.COMMON)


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
	if cuffed[side_to_move] > 0:
		return _item_status(ItemBlock.CUFFED)
	if items[side_to_move][kind] <= 0:
		return _item_status(ItemBlock.NONE_LEFT)
	if is_in_check(side_to_move):
		return _item_status(ItemBlock.CHECK)
	match kind:
		Item.CUFFS:
			var them: Array = items[1 - side_to_move]
			if them[Item.HAMMER] + them[Item.ASHTRAY] + them[Item.CUFFS] <= 0:
				return _item_status(ItemBlock.NO_ENEMY_ITEMS)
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
		ItemBlock.CUFFED: return "Наручники: предметы закрыты на этот ход"
		ItemBlock.NO_ENEMY_ITEMS: return "У врага не осталось предметов"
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
	if kind == Item.CUFFS:
		# Предметы соперника закрыты на его следующий ход.
		cuffed[them] = 1
	elif kind == Item.HAMMER:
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
	# Ход скованной стороны завершён — наручники снимаются.
	cuffed[mover] = 0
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
	if cuffed[WHITE] > 0 or cuffed[BLACK] > 0:
		public_key += "|c%d/%d" % [cuffed[WHITE], cuffed[BLACK]]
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
	c.dealt_items = dealt_items.duplicate()
	c.cuffed = cuffed.duplicate()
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


func _terrain_can_enable_mate() -> bool:
	if super._terrain_can_enable_mate():
		return true
	for color in [WHITE, BLACK]:
		if activations_left(color) <= 0:
			continue
		for card in hands[color]:
			if card.kind == Card.BARRIER or card.kind == Card.RIFT:
				return true
	return false


## Боковой шаг может открыть крепость изнутри, а расширение даёт обход.
func _wall_can_be_opened() -> bool:
	if _terrain_can_enable_mate():
		return true
	var expansions := 0
	for color in [WHITE, BLACK]:
		var remaining := activations_left(color)
		if remaining <= 0:
			continue
		var kinds := hand_kinds(color)
		if kinds.has(Card.SIDE_STEP) and _pawn_wall_has_side_exit(color):
			return true
		expansions += mini(kinds.count(Card.EXPAND), remaining)
	if expansions == 0 or width >= MAX_WIDTH:
		return false
	var wider := _clone_light()
	wider._resize_board(mini(width + 2 * expansions, MAX_WIDTH))
	return wider._king_can_reach_enemy_pawn(WHITE) or wider._king_can_reach_enemy_pawn(BLACK)


## В крепости пешки неподвижны до первого бокового шага. Король на
## соседней клетке может освободить её одним из будущих ходов.
func _pawn_wall_has_side_exit(color: int) -> bool:
	var pawn := PAWN if color == WHITE else -PAWN
	for i in board.size():
		if board[i] != pawn:
			continue
		var from := Vector2i(i % width, i / width)
		for dx in [-1, 1]:
			var dest := from + Vector2i(dx, 0)
			if in_bounds(dest) and absi(piece_at(dest)) != PAWN:
				return true
	return false
