class_name ChessGame
extends RefCounted
## Состояние партии и шахматные правила. Не зависит от сцен, интерфейса
## и анимаций: сцена только спрашивает легальные ходы и применяет их.
##
## Координаты: Vector2i(вертикаль, горизонталь), (0, 0) = a1, белые внизу.
## Фигуры хранятся числом со знаком: белые > 0, чёрные < 0.
##
## Размер доски задаётся width/height, но классическая расстановка,
## рокировка (король на e-вертикали, ладьи в углах) и FEN рассчитаны
## на 8×8. Что адаптировать для других размеров — см. docs/ARCHITECTURE.md.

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
	var new_board := PackedInt32Array()
	new_board.resize(width * height)
	new_board.fill(EMPTY)
	for r in rows.size():
		var rank := height - 1 - r
		var file := 0
		for ch in rows[r]:
			if ch.is_valid_int():
				file += ch.to_int()
				continue
			var t := "pnbrqk".find(ch.to_lower()) + 1
			if t == 0 or file >= width:
				return false
			new_board[rank * width + file] = t if ch == ch.to_upper() else -t
			file += 1
		if file != width:
			return false
	if parts[1] != "w" and parts[1] != "b":
		return false
	if new_board.count(KING) != 1 or new_board.count(-KING) != 1:
		return false
	board = new_board
	side_to_move = WHITE if parts[1] == "w" else BLACK
	castling_rights = 0
	if parts[2] != "-":
		for ch in parts[2]:
			castling_rights |= {"K": CASTLE_WK, "Q": CASTLE_WQ, "k": CASTLE_BK, "q": CASTLE_BQ}.get(ch, 0)
	# Права без короля/ладьи на исходных полях отбрасываются.
	if piece_at(Vector2i(4, 0)) != KING:
		castling_rights &= ~(CASTLE_WK | CASTLE_WQ)
	if piece_at(Vector2i(4, height - 1)) != -KING:
		castling_rights &= ~(CASTLE_BK | CASTLE_BQ)
	if piece_at(Vector2i(width - 1, 0)) != ROOK: castling_rights &= ~CASTLE_WK
	if piece_at(Vector2i(0, 0)) != ROOK: castling_rights &= ~CASTLE_WQ
	if piece_at(Vector2i(width - 1, height - 1)) != -ROOK: castling_rights &= ~CASTLE_BK
	if piece_at(Vector2i(0, height - 1)) != -ROOK: castling_rights &= ~CASTLE_BQ
	ep_square = ChessMove.NO_SQUARE
	if parts[3] != "-" and parts[3].length() == 2:
		var ep := Vector2i(parts[3].unicode_at(0) - 97, parts[3].substr(1).to_int() - 1)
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
		cr if cr != "" else "-", ChessMove.square_name(ep_square) if ep_square != ChessMove.NO_SQUARE else "-",
		halfmove_clock, fullmove_number]


func is_over() -> bool:
	return result != Result.ONGOING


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
	history.append(move)
	_after_position_changed()
	return true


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
				ep = ChessMove.square_name(ep_square)
				break
	return "%s|%d|%d|%s" % [str(board), side_to_move, castling_rights, ep]


func duplicate_game() -> ChessGame:
	var g := ChessGame.new()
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
	return g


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
	g.board = board.duplicate()
	g.side_to_move = side_to_move
	g.castling_rights = castling_rights
	g.ep_square = ep_square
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
		else:
			result = Result.STALEMATE
	elif _is_dead_position():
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
		minors.append(Vector2i(t, ((i % width) + (i / width)) % 2))
	if minors.size() <= 1:
		return true
	var shade := minors[0].y
	for m in minors:
		if m.x != BISHOP or m.y != shade:
			return false
	return true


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
	return not _king_can_reach_enemy_pawn(WHITE) and not _king_can_reach_enemy_pawn(BLACK)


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
		if sq == Vector2i(0, 0): castling_rights &= ~CASTLE_WQ
		elif sq == Vector2i(w - 1, 0): castling_rights &= ~CASTLE_WK
		elif sq == Vector2i(0, height - 1): castling_rights &= ~CASTLE_BQ
		elif sq == Vector2i(w - 1, height - 1): castling_rights &= ~CASTLE_BK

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


func _generate_legal() -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	var us := side_to_move
	for m in _generate_pseudo(us):
		var b := board.duplicate()
		b[m.from.y * width + m.from.x] = EMPTY
		if m.flag == ChessMove.Flag.EN_PASSANT:
			b[m.capture_square.y * width + m.capture_square.x] = EMPTY
		b[m.to.y * width + m.to.x] = m.piece
		var k: Vector2i = m.to if absi(m.piece) == KING else king_square(us, b)
		if k == ChessMove.NO_SQUARE or not _attacked(b, k, 1 - us):
			out.append(m)
	return out


func _generate_pseudo(us: int) -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	var sign := 1 if us == WHITE else -1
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


func _add_step(from: Vector2i, to: Vector2i, p: int, out: Array[ChessMove]) -> void:
	if not in_bounds(to):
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
	if in_bounds(one) and piece_at(one) == EMPTY:
		_add_pawn_move(_new_move(from, one, p), last_rank, out)
		var two := from + Vector2i(0, 2 * sign)
		if from.y == start_rank and piece_at(two) == EMPTY:
			var m := _new_move(from, two, p)
			m.flag = ChessMove.Flag.DOUBLE_PUSH
			out.append(m)
	for dx in [-1, 1]:
		var to := from + Vector2i(dx, sign)
		if not in_bounds(to):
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
	var rank := 0 if us == WHITE else height - 1
	if from != Vector2i(4, rank):
		return
	var them := 1 - us
	var rook := ROOK if us == WHITE else -ROOK
	var king_flag := CASTLE_WK if us == WHITE else CASTLE_BK
	var queen_flag := CASTLE_WQ if us == WHITE else CASTLE_BQ
	var can_k := castling_rights & king_flag and piece_at(Vector2i(width - 1, rank)) == rook
	var can_q := castling_rights & queen_flag and piece_at(Vector2i(0, rank)) == rook
	if not (can_k or can_q) or _attacked(board, from, them):
		return
	if can_k:
		var ok := true
		for x in range(from.x + 1, width - 1):
			if piece_at(Vector2i(x, rank)) != EMPTY:
				ok = false
		# Король не может проходить через атакованное поле или вставать на него.
		for x in [from.x + 1, from.x + 2]:
			if _attacked(board, Vector2i(x, rank), them):
				ok = false
		if ok:
			var m := _new_move(from, Vector2i(from.x + 2, rank), p)
			m.flag = ChessMove.Flag.CASTLE_KING
			m.rook_from = Vector2i(width - 1, rank)
			m.rook_to = Vector2i(from.x + 1, rank)
			out.append(m)
	if can_q:
		var ok := true
		for x in range(1, from.x):
			if piece_at(Vector2i(x, rank)) != EMPTY:
				ok = false
		for x in [from.x - 1, from.x - 2]:
			if _attacked(board, Vector2i(x, rank), them):
				ok = false
		if ok:
			var m := _new_move(from, Vector2i(from.x - 2, rank), p)
			m.flag = ChessMove.Flag.CASTLE_QUEEN
			m.rook_from = Vector2i(0, rank)
			m.rook_to = Vector2i(from.x - 1, rank)
			out.append(m)


func _attacked(b: PackedInt32Array, sq: Vector2i, by: int) -> bool:
	var w := width
	var sign := 1 if by == WHITE else -1
	# Пешки: белая пешка бьёт вверх, значит стоит на ряд ниже клетки.
	for dx in [-1, 1]:
		var s := sq + Vector2i(dx, -sign)
		if in_bounds(s) and b[s.y * w + s.x] == PAWN * sign:
			return true
	for d in KNIGHT_STEPS:
		var s: Vector2i = sq + d
		if in_bounds(s) and b[s.y * w + s.x] == KNIGHT * sign:
			return true
	for d in KING_STEPS:
		var s: Vector2i = sq + d
		if in_bounds(s) and b[s.y * w + s.x] == KING * sign:
			return true
	for d in ROOK_DIRS:
		var s: Vector2i = sq + d
		while in_bounds(s):
			var t := b[s.y * w + s.x]
			if t != EMPTY:
				if t == ROOK * sign or t == QUEEN * sign:
					return true
				break
			s += d
	for d in BISHOP_DIRS:
		var s: Vector2i = sq + d
		while in_bounds(s):
			var t := b[s.y * w + s.x]
			if t != EMPTY:
				if t == BISHOP * sign or t == QUEEN * sign:
					return true
				break
			s += d
	return false
