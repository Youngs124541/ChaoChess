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

enum Card { EXPAND, SHRINK, ROOK_STEP }

## Почему карту нельзя сыграть сейчас.
enum Block { NONE, GAME_OVER, NOT_IN_HAND, CHECK, LIMIT, MAX_WIDTH, MIN_WIDTH, EDGE_OCCUPIED,
	NO_ROOK, NO_ROOK_STEP, NO_MOVE_AFTER, PREVIEW }

const CARD_KINDS := [Card.EXPAND, Card.SHRINK, Card.ROOK_STEP]
const HAND_SIZE := 3
const MAX_ACTIVATIONS := 2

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

var _next_card_id := 1


# --- Раунд и раздача --------------------------------------------------------------

## Начинает раунд с позиции fen и заданными руками (массивы видов карт).
func setup(fen: String, white_kinds: Array, black_kinds: Array) -> bool:
	hands = [_make_hand(white_kinds), _make_hand(black_kinds)]
	used = [0, 0]
	return load_fen(fen)


## Случайная раздача: HAND_SIZE карт каждому, виды равновероятны, повторы
## допустимы. seed < 0 — непредсказуемая раздача.
static func random_kinds(rng: RandomNumberGenerator) -> Array:
	var out := []
	for i in HAND_SIZE:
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
	return setup(fen, w, b)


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


# --- Переопределения ChessGame ------------------------------------------------------------

## Руки входят в позицию как мультимножество видов: порядок и id карт не важны.
func _key_extra() -> String:
	return "|%s/%s|%d/%d" % [str(hand_kinds(WHITE)), str(hand_kinds(BLACK)), used[WHITE], used[BLACK]]


func _copy_extra(g: ChessGame) -> void:
	var c: ChaosGame = g
	c.hands = [hands[0].duplicate(true), hands[1].duplicate(true)]
	c.used = used.duplicate()
	c.is_preview = is_preview
	c._next_card_id = _next_card_id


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
