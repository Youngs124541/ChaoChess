class_name ChessGame
extends RefCounted
## Состояние партии и шахматные правила. Не зависит от сцен, интерфейса
## и анимаций: сцена только спрашивает легальные ходы и применяет их.
##
## Координаты: Vector2i(вертикаль, горизонталь), (0, 0) = a1, белые внизу.
## Фигуры хранятся числом со знаком: белые > 0, чёрные < 0.
##
## Ширина доски меняется картами хаоса (6, 8 или 10 вертикалей, всегда
## симметрично). Внутренний индекс вертикали x зависит от ширины, а
## устойчивая вертикаль (stable) — нет: stable = x - file_shift().
## Устойчивые вертикали -1..8 называются z, a..h, i. Рокировка привязана
## к устойчивым исходным полям короля (e) и ладей (a, h).

const EMPTY := 0
const PAWN := 1
const KNIGHT := 2
const BISHOP := 3
const ROOK := 4
const QUEEN := 5
const KING := 6

const WHITE := 0
const BLACK := 1

const CASTLE_WK := 1
const CASTLE_WQ := 2
const CASTLE_BK := 4
const CASTLE_BQ := 8

enum Result { ONGOING, CHECKMATE, STALEMATE, DEAD_POSITION, THREEFOLD_REPETITION, FIFTY_MOVE_RULE }

const START_FEN := "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
## Имена устойчивых вертикалей -1..8.
const FILE_LETTERS := "zabcdefghi"
const MIN_WIDTH := 6
const MAX_WIDTH := 10
## Устойчивые вертикали исходных полей рокировки.
const KING_FILE := 4
const ROOK_FILE_Q := 0
const ROOK_FILE_K := 7
const PROMOTION_CHOICES := [QUEEN, ROOK, BISHOP, KNIGHT]

const KNIGHT_STEPS := [Vector2i(1, 2), Vector2i(2, 1), Vector2i(2, -1), Vector2i(1, -2),
	Vector2i(-1, -2), Vector2i(-2, -1), Vector2i(-2, 1), Vector2i(-1, 2)]
const KING_STEPS := [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1),
	Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]
const ROOK_DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const BISHOP_DIRS := [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]

var width := 8
var height := 8
var board := PackedInt32Array()
var side_to_move := WHITE
var castling_rights := 0
var ep_square := ChessMove.NO_SQUARE
var halfmove_clock := 0
var fullmove_number := 1

var result: int = Result.ONGOING
## WHITE / BLACK при мате, -1 при ничьей или незавершённой партии.
var winner := -1
var history: Array[ChessMove] = []
## Ключ позиции -> сколько раз она возникала.
var position_counts := {}

var _legal: Array[ChessMove] = []

## Временная геометрия поля (этап 6А). Счётчики — сколько ещё полуходов
## эффект действует, включая текущий; 0 — эффекта нет. Эффект истекает в
## конце полухода, на котором счётчик доходит до нуля (_tick_effects).
##   barrier — пустая клетка-преграда: на неё нельзя встать, ладья, слон и
##             ферзь не ходят и не бьют сквозь неё (конь перепрыгивает).
##   rift    — раскол между 4-й и 5-й горизонталями: ни одна фигура не
##             пересекает его, атаки через него прекращаются.
var barrier := ChessMove.NO_SQUARE
var barrier_left := 0
var rift_left := 0
## Раскол проходит между горизонталями RIFT_RANK (y = 3) и RIFT_RANK + 1 (y = 4).
const RIFT_RANK := 4
## true — атаки считаются по геометрии, которая останется после текущего
## полухода (проверка безопасности короля с учётом истечения эффектов).
var _probe_after := false
var _gen_bar := ChessMove.NO_SQUARE
var _gen_rift := false


func _init() -> void:
	reset()


# --- Публичный API ------------------------------------------------------------

func reset() -> void:
	load_fen(START_FEN)


func load_fen(fen: String) -> bool:
	var parts := fen.strip_edges().split(" ", false)
	if parts.size() < 4:
		return false
	var rows := parts[0].split("/")
	if rows.size() != height:
		return false
	# Ширина берётся из строк FEN (числа могут быть двузначными: «10»).
	var new_width := _fen_row_width(rows[0])
	if new_width < MIN_WIDTH or new_width > MAX_WIDTH or new_width % 2 != 0:
		return false
	var new_board := PackedInt32Array()
	new_board.resize(new_width * height)
	new_board.fill(EMPTY)
	for r in rows.size():
		var rank := height - 1 - r
		var file := 0
		var digits := ""
		for ch in rows[r] + " ":
			if ch.is_valid_int():
				digits += ch
				continue
			if digits != "":
				file += digits.to_int()
				digits = ""
			if ch == " ":
				break
			var t := "pnbrqk".find(ch.to_lower()) + 1
			if t == 0 or file >= new_width:
				return false
			new_board[rank * new_width + file] = t if ch == ch.to_upper() else -t
			file += 1
		if file != new_width:
			return false
	if parts[1] != "w" and parts[1] != "b":
		return false
	if new_board.count(KING) != 1 or new_board.count(-KING) != 1:
		return false
	width = new_width
	board = new_board
	barrier = ChessMove.NO_SQUARE
	barrier_left = 0
	rift_left = 0
	side_to_move = WHITE if parts[1] == "w" else BLACK
	castling_rights = 0
	if parts[2] != "-":
		for ch in parts[2]:
			castling_rights |= {"K": CASTLE_WK, "Q": CASTLE_WQ, "k": CASTLE_BK, "q": CASTLE_BQ}.get(ch, 0)
	# Права без короля/ладьи на исходных полях отбрасываются.
	if piece_at(castle_square(KING_FILE, WHITE)) != KING:
		castling_rights &= ~(CASTLE_WK | CASTLE_WQ)
	if piece_at(castle_square(KING_FILE, BLACK)) != -KING:
		castling_rights &= ~(CASTLE_BK | CASTLE_BQ)
	if piece_at(castle_square(ROOK_FILE_K, WHITE)) != ROOK: castling_rights &= ~CASTLE_WK
	if piece_at(castle_square(ROOK_FILE_Q, WHITE)) != ROOK: castling_rights &= ~CASTLE_WQ
	if piece_at(castle_square(ROOK_FILE_K, BLACK)) != -ROOK: castling_rights &= ~CASTLE_BK
	if piece_at(castle_square(ROOK_FILE_Q, BLACK)) != -ROOK: castling_rights &= ~CASTLE_BQ
	ep_square = ChessMove.NO_SQUARE
	if parts[3] != "-" and parts[3].length() == 2:
		var ep := square_from_name(parts[3])
		# Поле прохода допустимо только на 3-й/6-й горизонтали.
		if in_bounds(ep) and ep.y == (height - 3 if side_to_move == WHITE else 2):
			ep_square = ep
	halfmove_clock = parts[4].to_int() if parts.size() > 4 else 0
	fullmove_number = parts[5].to_int() if parts.size() > 5 else 1
	history.clear()
	position_counts.clear()
	result = Result.ONGOING
	winner = -1
	_after_position_changed()
	return true


static func _fen_row_width(row: String) -> int:
	var n := 0
	var digits := ""
	for ch in row + " ":
		if ch.is_valid_int():
			digits += ch
			continue
		if digits != "":
			n += digits.to_int()
			digits = ""
		if ch != " ":
			n += 1
	return n


func to_fen() -> String:
	var rows: PackedStringArray = []
	for rank in range(height - 1, -1, -1):
		var row := ""
		var empty := 0
		for file in width:
			var p := board[rank * width + file]
			if p == EMPTY:
				empty += 1
				continue
			if empty > 0:
				row += str(empty)
				empty = 0
			var c := "pnbrqk"[absi(p) - 1]
			row += c.to_upper() if p > 0 else c
		if empty > 0:
			row += str(empty)
		rows.append(row)
	var cr := ""
	if castling_rights & CASTLE_WK: cr += "K"
	if castling_rights & CASTLE_WQ: cr += "Q"
	if castling_rights & CASTLE_BK: cr += "k"
	if castling_rights & CASTLE_BQ: cr += "q"
	return "%s %s %s %s %d %d" % ["/".join(rows), "w" if side_to_move == WHITE else "b",
		cr if cr != "" else "-", square_name(ep_square) if ep_square != ChessMove.NO_SQUARE else "-",
		halfmove_clock, fullmove_number]


func is_over() -> bool:
	return result != Result.ONGOING


## Сдвиг внутренних индексов относительно устойчивых вертикалей.
func file_shift() -> int:
	return (width - 8) / 2


func to_stable(sq: Vector2i) -> Vector2i:
	return Vector2i(sq.x - file_shift(), sq.y)


func from_stable(stable: Vector2i) -> Vector2i:
	return Vector2i(stable.x + file_shift(), stable.y)


## Исходное поле рокировки (устойчивая вертикаль) во внутренних координатах.
func castle_square(stable_file: int, color: int) -> Vector2i:
	return Vector2i(stable_file + file_shift(), 0 if color == WHITE else height - 1)


## Буква внутренней вертикали x: z, a..h, i.
func file_letter(x: int) -> String:
	var i := x - file_shift() + 1
	return FILE_LETTERS[i] if i >= 0 and i < FILE_LETTERS.length() else "?"


## Устойчивое имя клетки для игрока и истории: «a1» остаётся «a1» при любой ширине.
func square_name(sq: Vector2i) -> String:
	if sq == ChessMove.NO_SQUARE:
		return "-"
	return "%s%d" % [file_letter(sq.x), sq.y + 1]


## Обратное к square_name; NO_SQUARE, если клетки нет на текущей доске.
func square_from_name(n: String) -> Vector2i:
	if n.length() < 2:
		return ChessMove.NO_SQUARE
	var stable := FILE_LETTERS.find(n[0]) - 1
	if stable < -1:
		return ChessMove.NO_SQUARE
	var s := Vector2i(stable + file_shift(), n.substr(1).to_int() - 1)
	return s if in_bounds(s) else ChessMove.NO_SQUARE


## Перевод клетки из системы координат доски ширины from_width в текущую.
func remap_square(sq: Vector2i, from_width: int) -> Vector2i:
	if sq == ChessMove.NO_SQUARE:
		return sq
	return Vector2i(sq.x + (width - from_width) / 2, sq.y)


## Меняет ширину доски симметрично: фигуры остаются на своих устойчивых
## клетках. Удаляемые вертикали должны быть пусты (проверяет вызывающий).
## Не пересчитывает ходы и не учитывает позицию — это делает действие целиком.
func _resize_board(new_width: int) -> void:
	var delta := (new_width - width) / 2
	var nb := PackedInt32Array()
	nb.resize(new_width * height)
	nb.fill(EMPTY)
	for y in height:
		for x in width:
			var nx := x + delta
			if nx >= 0 and nx < new_width:
				nb[y * new_width + nx] = board[y * width + x]
	if ep_square != ChessMove.NO_SQUARE:
		ep_square = Vector2i(ep_square.x + delta, ep_square.y)
		if ep_square.x < 0 or ep_square.x >= new_width:
			ep_square = ChessMove.NO_SQUARE
	if barrier != ChessMove.NO_SQUARE:
		barrier = Vector2i(barrier.x + delta, barrier.y)
		if barrier.x < 0 or barrier.x >= new_width:
			barrier = ChessMove.NO_SQUARE
			barrier_left = 0
	width = new_width
	board = nb


func in_bounds(sq: Vector2i) -> bool:
	return sq.x >= 0 and sq.y >= 0 and sq.x < width and sq.y < height


func piece_at(sq: Vector2i) -> int:
	return board[sq.y * width + sq.x] if in_bounds(sq) else EMPTY


static func color_of(p: int) -> int:
	return WHITE if p > 0 else BLACK


static func type_of(p: int) -> int:
	return absi(p)


## Все легальные ходы стороны, чья очередь. Пусто, если партия окончена.
func legal_moves() -> Array[ChessMove]:
	if is_over():
		return []
	return _legal


func legal_moves_from(sq: Vector2i) -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	for m in legal_moves():
		if m.from == sq:
			out.append(m)
	return out


## Ходы from->to. Несколько штук — только при превращении (по одному на фигуру).
func find_moves(from: Vector2i, to: Vector2i) -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	for m in legal_moves():
		if m.from == from and m.to == to:
			out.append(m)
	return out


func find_move(from: Vector2i, to: Vector2i, promotion := 0) -> ChessMove:
	for m in find_moves(from, to):
		if m.promotion == promotion:
			return m
	return null


## Применяет ход, если он легален в текущей позиции. Возвращает успех.
func apply_move(move: ChessMove) -> bool:
	if move == null or not _legal.has(move) or is_over():
		# Ход мог быть создан в другой позиции — ищем эквивалентный.
		if move == null or is_over():
			return false
		move = find_move(move.from, move.to, move.promotion)
		if move == null:
			return false
	_make(move)
	_record(move)
	_after_position_changed()
	return true


## Запись завершённого действия в историю (ровно одна запись за ход).
func _record(move: ChessMove) -> void:
	move.board_width = width
	move.from_name = square_name(move.from)
	move.to_name = square_name(move.to)
	history.append(move)


func is_in_check(color := -1) -> bool:
	if color < 0:
		color = side_to_move
	var k := king_square(color)
	return k != ChessMove.NO_SQUARE and _attacked(board, k, 1 - color)


func king_square(color: int, b: PackedInt32Array = PackedInt32Array()) -> Vector2i:
	if b.is_empty():
		b = board
	var target := KING if color == WHITE else -KING
	for i in b.size():
		if b[i] == target:
			return Vector2i(i % width, i / width)
	return ChessMove.NO_SQUARE


func is_square_attacked(sq: Vector2i, by_color: int) -> bool:
	return _attacked(board, sq, by_color)


func repetition_count() -> int:
	return position_counts.get(position_key(), 0)


## Ключ для троекратного повторения: расстановка, сторона хода, права на
## рокировку и поле взятия на проходе — только если такое взятие легально.
func position_key() -> String:
	var ep := "-"
	if ep_square != ChessMove.NO_SQUARE:
		for m in _legal:
			if m.flag == ChessMove.Flag.EN_PASSANT:
				ep = square_name(ep_square)
				break
	return "%d|%s|%d|%d|%s%s%s" % [width, str(board), side_to_move, castling_rights, ep, _geometry_key(), _key_extra()]


## Действующая геометрия входит в ключ повторения: клетка и остаток
## «Барьера», остаток «Раскола». Без эффектов ключ прежний.
func _geometry_key() -> String:
	if barrier_left <= 0 and rift_left <= 0:
		return ""
	return "|g:%s:%d:%d" % [square_name(barrier) if barrier_left > 0 else "-", barrier_left, rift_left]


# --- Временная геометрия (этап 6А) -------------------------------------------------

func has_barrier() -> bool:
	return barrier_left > 0 and barrier != ChessMove.NO_SQUARE


func is_barrier(sq: Vector2i) -> bool:
	return barrier_left > 0 and sq == barrier


func has_rift() -> bool:
	return rift_left > 0


## Пересекает ли путь между соседними (или любыми) клетками линию раскола.
static func crosses_rift(a: Vector2i, b: Vector2i) -> bool:
	return (a.y < RIFT_RANK) != (b.y < RIFT_RANK)


## Преграда по текущей геометрии (или по геометрии после хода при _probe_after).
func _active_barrier() -> Vector2i:
	return barrier if barrier_left > (1 if _probe_after else 0) else ChessMove.NO_SQUARE


func _active_rift() -> bool:
	return rift_left > (1 if _probe_after else 0)


## Конец полухода: истекают эффекты, у которых это был последний полуход.
func _tick_effects() -> void:
	if barrier_left > 0:
		barrier_left -= 1
		if barrier_left == 0:
			barrier = ChessMove.NO_SQUARE
	if rift_left > 0:
		rift_left -= 1


## Атакована ли клетка после завершения текущего полухода (эффекты,
## истекающие этим полуходом, уже не действуют).
func _attacked_after(b: PackedInt32Array, sq: Vector2i, by: int) -> bool:
	_probe_after = true
	var r := _attacked(b, sq, by)
	_probe_after = false
	return r


## Дополнение ключа позиции в подклассах (руки и активации карт).
func _key_extra() -> String:
	return ""


func duplicate_game() -> ChessGame:
	var g: ChessGame = get_script().new()
	g.width = width
	g.height = height
	g.board = board.duplicate()
	g.side_to_move = side_to_move
	g.castling_rights = castling_rights
	g.ep_square = ep_square
	g.halfmove_clock = halfmove_clock
	g.fullmove_number = fullmove_number
	g.result = result
	g.winner = winner
	g.history = history.duplicate()
	g.position_counts = position_counts.duplicate()
	g._legal = _legal.duplicate()
	g.barrier = barrier
	g.barrier_left = barrier_left
	g.rift_left = rift_left
	_copy_extra(g)
	return g


## Копирование полей подкласса в duplicate_game.
func _copy_extra(_g: ChessGame) -> void:
	pass


## Количество позиций на глубине depth (для проверки генератора ходов).
func perft(depth: int) -> int:
	if depth == 0:
		return 1
	if depth == 1:
		return _legal.size()
	var n := 0
	for m in _legal:
		var g := _clone_light()
		g._make(m)
		g._legal = g._generate_legal()
		n += g.perft(depth - 1)
	return n


# --- Внутреннее ---------------------------------------------------------------

func _clone_light() -> ChessGame:
	var g := ChessGame.new()
	g.width = width
	g.board = board.duplicate()
	g.side_to_move = side_to_move
	g.castling_rights = castling_rights
	g.ep_square = ep_square
	g.barrier = barrier
	g.barrier_left = barrier_left
	g.rift_left = rift_left
	return g


func _after_position_changed() -> void:
	_legal = _generate_legal()
	var key := position_key()
	position_counts[key] = position_counts.get(key, 0) + 1
	_evaluate_result()


## Порядок важен: мат и пат проверяются до автоматических ничьих.
func _evaluate_result() -> void:
	result = Result.ONGOING
	winner = -1
	if _legal.is_empty():
		if is_in_check(side_to_move):
			result = Result.CHECKMATE
			winner = 1 - side_to_move
		elif not _has_extra_action(side_to_move):
			result = Result.STALEMATE
	if result != Result.ONGOING:
		return
	if _is_dead_position():
		result = Result.DEAD_POSITION
	elif position_counts.get(position_key(), 0) >= 3:
		result = Result.THREEFOLD_REPETITION
	elif halfmove_clock >= 100:
		result = Result.FIFTY_MOVE_RULE


## Недостаточный материал: K–K, K+лёгкая–K, только слоны одного цвета полей.
func _is_dead_position() -> bool:
	var minors: Array[Vector2i] = []  # x = тип, y = цвет поля
	for i in board.size():
		var t := absi(board[i])
		if t == EMPTY or t == KING:
			continue
		if t == PAWN:
			return _has_locked_pawn_position()
		if t == ROOK or t == QUEEN:
			return false
		minors.append(Vector2i(t, posmod((i % width) - file_shift() + (i / width), 2)))
	if minors.is_empty():
		return true
	if minors.size() == 1:
		return not _terrain_can_enable_mate()
	var shade := minors[0].y
	for m in minors:
		if m.x != BISHOP or m.y != shade:
			return false
	return not _terrain_can_enable_mate()


## Преграда и раскол могут отнять поля отступления у короля.
func _terrain_can_enable_mate() -> bool:
	return has_barrier() or has_rift()


## Доказываем неподвижность всех пешек даже при содействии обоих королей.
func _has_locked_pawn_position() -> bool:
	if ep_square != ChessMove.NO_SQUARE:
		return false
	for i in board.size():
		var piece := board[i]
		if piece == EMPTY or absi(piece) == KING:
			continue
		if absi(piece) != PAWN:
			return false
		var square := Vector2i(i % width, i / width)
		var ahead := square + Vector2i(0, signi(piece))
		if absi(piece_at(ahead)) != PAWN:
			return false
		for dx in [-1, 1]:
			if piece_at(ahead + Vector2i(dx, 0)) == -piece:
				return false
	return not _king_can_reach_enemy_pawn(WHITE) and not _king_can_reach_enemy_pawn(BLACK) \
		and not _wall_can_be_opened()


## Ограничение ходов подклассом (фигура под «Молотком»). Атаки фигуры
## при этом не меняются: _attacked() смотрит только на доску.
func _move_allowed(_m: ChessMove) -> bool:
	return true


## Есть ли у стороны полное действие помимо обычного хода (карты в подклассе).
## Пока оно есть, отсутствие обычных ходов не пат.
func _has_extra_action(_color: int) -> bool:
	return false


## Могут ли карты или геометрия открыть пешечную крепость.
func _wall_can_be_opened() -> bool:
	return false


func _king_can_reach_enemy_pawn(color: int) -> bool:
	var forward := 1 if color == WHITE else -1
	var pending: Array[Vector2i] = [king_square(color)]
	var seen := {}
	while not pending.is_empty():
		var square: Vector2i = pending.pop_back()
		if seen.has(square):
			continue
		seen[square] = true
		for step: Vector2i in KING_STEPS:
			var dest := square + step
			if not in_bounds(dest) or piece_at(dest) == forward * PAWN:
				continue
			if piece_at(dest + Vector2i(-1, forward)) == -forward * PAWN or piece_at(dest + Vector2i(1, forward)) == -forward * PAWN:
				continue
			if piece_at(dest) == -forward * PAWN:
				return true
			# Игнорируем второго короля, чтобы охватить все возможные маршруты.
			if not seen.has(dest):
				pending.append(dest)
	return false


func _make(m: ChessMove) -> void:
	var w := width
	board[m.from.y * w + m.from.x] = EMPTY
	if m.flag == ChessMove.Flag.EN_PASSANT:
		board[m.capture_square.y * w + m.capture_square.x] = EMPTY
	var placed := m.piece
	if m.promotion != 0:
		placed = m.promotion if m.piece > 0 else -m.promotion
	board[m.to.y * w + m.to.x] = placed
	if m.is_castle():
		var rook := board[m.rook_from.y * w + m.rook_from.x]
		board[m.rook_from.y * w + m.rook_from.x] = EMPTY
		board[m.rook_to.y * w + m.rook_to.x] = rook

	# Права на рокировку: ход короля/ладьи или взятие ладьи в углу.
	if absi(m.piece) == KING:
		castling_rights &= ~(CASTLE_WK | CASTLE_WQ) if m.piece > 0 else ~(CASTLE_BK | CASTLE_BQ)
	for sq in [m.from, m.to]:
		if sq == castle_square(ROOK_FILE_Q, WHITE): castling_rights &= ~CASTLE_WQ
		elif sq == castle_square(ROOK_FILE_K, WHITE): castling_rights &= ~CASTLE_WK
		elif sq == castle_square(ROOK_FILE_Q, BLACK): castling_rights &= ~CASTLE_BQ
		elif sq == castle_square(ROOK_FILE_K, BLACK): castling_rights &= ~CASTLE_BK

	ep_square = ChessMove.NO_SQUARE
	if m.flag == ChessMove.Flag.DOUBLE_PUSH:
		ep_square = Vector2i(m.from.x, (m.from.y + m.to.y) / 2)

	if absi(m.piece) == PAWN or m.captured != 0:
		halfmove_clock = 0
	else:
		halfmove_clock += 1
	if side_to_move == BLACK:
		fullmove_number += 1
	side_to_move = 1 - side_to_move
	_tick_effects()


func _generate_legal() -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	var us := side_to_move
	for m in _generate_pseudo(us):
		if not _move_allowed(m):
			continue
		var b := board.duplicate()
		b[m.from.y * width + m.from.x] = EMPTY
		if m.flag == ChessMove.Flag.EN_PASSANT:
			b[m.capture_square.y * width + m.capture_square.x] = EMPTY
		b[m.to.y * width + m.to.x] = m.piece
		var k: Vector2i = m.to if absi(m.piece) == KING else king_square(us, b)
		# Безопасность короля — по геометрии, которая будет в ход соперника.
		if k == ChessMove.NO_SQUARE or not _attacked_after(b, k, 1 - us):
			out.append(m)
	return out


func _generate_pseudo(us: int) -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	var sign := 1 if us == WHITE else -1
	_gen_bar = _active_barrier()
	_gen_rift = _active_rift()
	for i in board.size():
		var p := board[i]
		if p == EMPTY or color_of(p) != us:
			continue
		var from := Vector2i(i % width, i / width)
		match absi(p):
			PAWN:
				_pawn_moves(from, p, sign, out)
			KNIGHT:
				for d in KNIGHT_STEPS:
					_add_step(from, from + d, p, out)
			BISHOP:
				_slide(from, p, BISHOP_DIRS, out)
			ROOK:
				_slide(from, p, ROOK_DIRS, out)
			QUEEN:
				_slide(from, p, ROOK_DIRS, out)
				_slide(from, p, BISHOP_DIRS, out)
			KING:
				for d in KING_STEPS:
					_add_step(from, from + d, p, out)
				_castle_moves(from, p, us, out)
	return out


func _new_move(from: Vector2i, to: Vector2i, p: int, captured := 0) -> ChessMove:
	var m := ChessMove.new()
	m.from = from
	m.to = to
	m.piece = p
	m.captured = captured
	if captured != 0:
		m.capture_square = to
	return m


## Ход from→to запрещён геометрией: клетка-преграда или пересечение раскола.
func _geo_blocked(from: Vector2i, to: Vector2i) -> bool:
	return to == _gen_bar or (_gen_rift and crosses_rift(from, to))


func _add_step(from: Vector2i, to: Vector2i, p: int, out: Array[ChessMove]) -> void:
	if not in_bounds(to) or _geo_blocked(from, to):
		return
	var t := piece_at(to)
	if t == EMPTY:
		out.append(_new_move(from, to, p))
	elif color_of(t) != color_of(p) and absi(t) != KING:
		out.append(_new_move(from, to, p, t))


func _slide(from: Vector2i, p: int, dirs: Array, out: Array[ChessMove]) -> void:
	for d in dirs:
		var to: Vector2i = from + d
		while in_bounds(to):
			if _geo_blocked(to - d, to):
				break
			var t := piece_at(to)
			if t == EMPTY:
				out.append(_new_move(from, to, p))
			else:
				if color_of(t) != color_of(p) and absi(t) != KING:
					out.append(_new_move(from, to, p, t))
				break
			to += d


func _pawn_moves(from: Vector2i, p: int, sign: int, out: Array[ChessMove]) -> void:
	var start_rank := 1 if sign > 0 else height - 2
	var last_rank := height - 1 if sign > 0 else 0
	var one := from + Vector2i(0, sign)
	if in_bounds(one) and piece_at(one) == EMPTY and not _geo_blocked(from, one):
		_add_pawn_move(_new_move(from, one, p), last_rank, out)
		var two := from + Vector2i(0, 2 * sign)
		if from.y == start_rank and piece_at(two) == EMPTY and not _geo_blocked(one, two):
			var m := _new_move(from, two, p)
			m.flag = ChessMove.Flag.DOUBLE_PUSH
			out.append(m)
	for dx in [-1, 1]:
		var to := from + Vector2i(dx, sign)
		if not in_bounds(to) or _geo_blocked(from, to):
			continue
		var t := piece_at(to)
		if t != EMPTY and color_of(t) != color_of(p) and absi(t) != KING:
			_add_pawn_move(_new_move(from, to, p, t), last_rank, out)
		elif t == EMPTY and to == ep_square:
			var cap_sq := Vector2i(to.x, from.y)
			var victim := piece_at(cap_sq)
			if victim == -p:
				var m := _new_move(from, to, p, victim)
				m.capture_square = cap_sq
				m.flag = ChessMove.Flag.EN_PASSANT
				out.append(m)


func _add_pawn_move(m: ChessMove, last_rank: int, out: Array[ChessMove]) -> void:
	if m.to.y != last_rank:
		out.append(m)
		return
	for t in PROMOTION_CHOICES:
		var pm := _new_move(m.from, m.to, m.piece, m.captured)
		pm.promotion = t
		out.append(pm)


func _castle_moves(from: Vector2i, p: int, us: int, out: Array[ChessMove]) -> void:
	if from != castle_square(KING_FILE, us):
		return
	var rank := from.y
	var them := 1 - us
	var rook := ROOK if us == WHITE else -ROOK
	var king_flag := CASTLE_WK if us == WHITE else CASTLE_BK
	var queen_flag := CASTLE_WQ if us == WHITE else CASTLE_BQ
	var rook_k := castle_square(ROOK_FILE_K, us)
	var rook_q := castle_square(ROOK_FILE_Q, us)
	var can_k := castling_rights & king_flag and piece_at(rook_k) == rook
	var can_q := castling_rights & queen_flag and piece_at(rook_q) == rook
	if not (can_k or can_q) or _attacked(board, from, them):
		return
	if can_k:
		var ok := true
		for x in range(from.x + 1, rook_k.x):
			if piece_at(Vector2i(x, rank)) != EMPTY or Vector2i(x, rank) == _gen_bar:
				ok = false
		# Король не может проходить через атакованное поле или вставать на него.
		for x in [from.x + 1, from.x + 2]:
			if _attacked(board, Vector2i(x, rank), them):
				ok = false
		if ok:
			var m := _new_move(from, Vector2i(from.x + 2, rank), p)
			m.flag = ChessMove.Flag.CASTLE_KING
			m.rook_from = rook_k
			m.rook_to = Vector2i(from.x + 1, rank)
			out.append(m)
	if can_q:
		var ok := true
		for x in range(rook_q.x + 1, from.x):
			if piece_at(Vector2i(x, rank)) != EMPTY or Vector2i(x, rank) == _gen_bar:
				ok = false
		for x in [from.x - 1, from.x - 2]:
			if _attacked(board, Vector2i(x, rank), them):
				ok = false
		if ok:
			var m := _new_move(from, Vector2i(from.x - 2, rank), p)
			m.flag = ChessMove.Flag.CASTLE_QUEEN
			m.rook_from = rook_q
			m.rook_to = Vector2i(from.x - 1, rank)
			out.append(m)


func _attacked(b: PackedInt32Array, sq: Vector2i, by: int) -> bool:
	var w := width
	var sign := 1 if by == WHITE else -1
	var bar := _active_barrier()
	var rift := _active_rift()
	# Пешки: белая пешка бьёт вверх, значит стоит на ряд ниже клетки.
	for dx in [-1, 1]:
		var s := sq + Vector2i(dx, -sign)
		if in_bounds(s) and b[s.y * w + s.x] == PAWN * sign and not (rift and crosses_rift(s, sq)):
			return true
	for d in KNIGHT_STEPS:
		var s: Vector2i = sq + d
		if in_bounds(s) and b[s.y * w + s.x] == KNIGHT * sign and not (rift and crosses_rift(s, sq)):
			return true
	for d in KING_STEPS:
		var s: Vector2i = sq + d
		if in_bounds(s) and b[s.y * w + s.x] == KING * sign and not (rift and crosses_rift(s, sq)):
			return true
	for d in ROOK_DIRS:
		var s: Vector2i = sq + d
		while in_bounds(s):
			if s == bar or (rift and crosses_rift(s - d, s)):
				break
			var t := b[s.y * w + s.x]
			if t != EMPTY:
				if t == ROOK * sign or t == QUEEN * sign:
					return true
				break
			s += d
	for d in BISHOP_DIRS:
		var s: Vector2i = sq + d
		while in_bounds(s):
			if s == bar or (rift and crosses_rift(s - d, s)):
				break
			var t := b[s.y * w + s.x]
			if t != EMPTY:
				if t == BISHOP * sign or t == QUEEN * sign:
					return true
				break
			s += d
	return false
