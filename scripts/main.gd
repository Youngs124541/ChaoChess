extends Node3D
## Раунд ChaoChess: связывает ChessGame (правила), BoardView (доска и
## фигуры), две перчатки и HUD. Состояние партии меняется сразу при
## подтверждении хода; анимация лишь догоняет его, а в конце фигуры
## пересобираются по состоянию, поэтому расстановка всегда ему соответствует.

signal move_animation_finished

## Тайминги анимации перчатки, секунды.
@export var glove_fly_time := 0.27
@export var glove_grab_time := 0.08
@export var carry_time := 0.40
@export var glove_return_time := 0.30
@export var white_move_time := 0.4
@export var camera_position := Vector3(0, 10.0, 8.4)
@export var camera_target := Vector3(0, 0, -1.0)

@onready var camera: Camera3D = $Camera3D
@onready var board: BoardView = $Board
@onready var glove_left: Glove = $GloveLeft
@onready var glove_right: Glove = $GloveRight
@onready var hud: Hud = $Hud

var game := ChessGame.new()
var selected := ChessMove.NO_SQUARE
var targets := {}  # Vector2i -> Array[ChessMove]
var busy := false
var pending_promotion: Array[ChessMove] = []
var position_index := 0
## Перчатка, которая делала последний ход чёрных (для тестов и отладки).
var active_glove: Glove

var _tween: Tween
var _shot_path := ""
var _shot_ms := -1
var _shot_after_play := false
var _play_queue: PackedStringArray = []


func _ready() -> void:
	camera.look_at_from_position(camera_position, camera_target)
	board.build(game.width, game.height)
	glove_left.set_rest(Vector3(-3.3, 1.25, -5.1), Vector3(0.3, 0.4, 0))
	glove_right.set_rest(Vector3(3.3, 1.25, -5.1), Vector3(0.3, -0.4, 0))
	hud.new_round_requested.connect(new_round)
	hud.promotion_chosen.connect(_on_promotion_chosen)
	_parse_args()
	new_round()
	if not _play_queue.is_empty():
		move_animation_finished.connect(_play_next_scripted)
		_play_next_scripted.call_deferred()


# --- Раунд ------------------------------------------------------------------------

func new_round() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	busy = false
	pending_promotion.clear()
	hud.show_promotion(false)
	var entry: Dictionary = TestPositions.LIST[position_index]
	game.load_fen(entry.fen)
	for g in [glove_left, glove_right]:
		g.idle = true
		g.set_grip(0.0)
		g.set_glow(false)
		g.position = g.rest_position
		g.rotation = g.rest_rotation
	active_glove = null
	board.sync_from(game)
	_clear_selection()
	_refresh()
	if position_index == 0:
		hud.set_info("ЛКМ — выбрать фигуру и клетку   ПКМ / Esc — отмена   R — новый раунд   F2 — тестовые позиции")
	else:
		hud.set_info("Тестовая позиция %d/%d: %s. %s   (F2 — следующая, F1 — обычная партия, R — заново)" % [
			position_index, TestPositions.LIST.size() - 1, entry.name, entry.hint])


func load_test_position(index: int) -> void:
	position_index = posmod(index, TestPositions.LIST.size())
	new_round()


# --- Ввод --------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_R: new_round()
			KEY_ESCAPE: _deselect()
			KEY_F1: load_test_position(0)
			KEY_F2: load_test_position(position_index + 1)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			click_screen(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_deselect()


func screen_to_square(screen_pos: Vector2) -> Vector2i:
	return board.pick_square(camera.project_ray_origin(screen_pos), camera.project_ray_normal(screen_pos))


func click_screen(screen_pos: Vector2) -> void:
	click_square(screen_to_square(screen_pos))


func can_accept_input() -> bool:
	return not busy and not game.is_over() and not hud.is_promotion_open()


func click_square(s: Vector2i) -> void:
	if not can_accept_input():
		return
	if s == ChessMove.NO_SQUARE:
		_deselect()
		return
	if targets.has(s):
		_commit(targets[s])
		return
	var p := game.piece_at(s)
	if p != ChessGame.EMPTY and ChessGame.color_of(p) == game.side_to_move and s != selected:
		_select(s)
	else:
		_deselect()


func _select(s: Vector2i) -> void:
	selected = s
	targets.clear()
	for m in game.legal_moves_from(s):
		if not targets.has(m.to):
			targets[m.to] = []
		targets[m.to].append(m)
	_refresh_marks()


func _deselect() -> void:
	if busy:
		return
	# Esc / ПКМ также отменяют выбор фигуры превращения.
	if hud.is_promotion_open():
		hud.show_promotion(false)
		pending_promotion.clear()
	_clear_selection()
	_refresh_marks()


func _clear_selection() -> void:
	selected = ChessMove.NO_SQUARE
	targets.clear()


func _commit(moves: Array) -> void:
	if moves.size() > 1:
		pending_promotion.assign(moves)
		hud.show_promotion(true)
		return
	execute_move(moves[0])


func _on_promotion_chosen(piece_type: int) -> void:
	for m in pending_promotion:
		if m.promotion == piece_type:
			hud.show_promotion(false)
			pending_promotion.clear()
			execute_move(m)
			return


## Применяет легальный ход и запускает анимацию. Ввод заблокирован до конца.
func execute_move(m: ChessMove) -> bool:
	if busy or game.is_over():
		return false
	if not game.apply_move(m):
		return false
	m = game.history[-1]
	busy = true
	_clear_selection()
	board.clear_marks()
	board.set_mark(m.from, BoardView.Mark.LAST_BLACK if m.piece < 0 else BoardView.Mark.LAST_WHITE)
	hud.update_status(game, busy)
	if m.piece < 0:
		_animate_glove_move(m)
	else:
		_animate_white_move(m)
	return true


# --- Анимация -----------------------------------------------------------------------

func _new_tween() -> Tween:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	return _tween


static func _arc(a: Vector3, b: Vector3, k: float, lift: float) -> Vector3:
	return a.lerp(b, k) + Vector3(0, sin(k * PI) * lift, 0)


func _animate_white_move(m: ChessMove) -> void:
	var t := _new_tween()
	_add_slide(t, m.from, m.to, white_move_time, 0.5)
	if m.is_castle():
		_add_slide(t, m.rook_from, m.rook_to, white_move_time, 0.3, true)
	_add_capture(t, m, white_move_time * 0.7)
	if m.is_promotion():
		t.tween_callback(_promote_visual.bind(m))
		t.tween_interval(0.25)
	t.tween_callback(_finish_move)


func _add_slide(t: Tween, from: Vector2i, to: Vector2i, time: float, lift: float, parallel := false) -> void:
	var node := board.piece_node(from)
	if node == null:
		return
	var a := board.square_to_world(from)
	var b := board.square_to_world(to)
	var tw := t.parallel() if parallel else t
	tw.tween_method(func(k: float): node.position = _arc(a, b, k, lift), 0.0, 1.0, time) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Взятая фигура подпрыгивает и исчезает, когда атакующая почти на месте.
func _add_capture(t: Tween, m: ChessMove, delay: float) -> void:
	if not m.is_capture():
		return
	var victim := board.piece_node(m.capture_square)
	if victim == null:
		return
	t.parallel().tween_callback(_knock_out.bind(victim)).set_delay(delay)


func _knock_out(victim: Node3D) -> void:
	if not is_instance_valid(victim):
		return
	var vt := victim.create_tween().set_parallel()
	vt.tween_property(victim, "position", victim.position + Vector3(0, 0.6, 0), 0.25).set_ease(Tween.EASE_OUT)
	vt.tween_property(victim, "rotation", Vector3(0.6, 3.0, 0.4), 0.3)
	vt.tween_property(victim, "scale", Vector3.ONE * 0.01, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	vt.chain().tween_callback(victim.hide)


func _promote_visual(m: ChessMove) -> void:
	var node := board.piece_node(m.from)
	if node == null:
		return
	var at := node.position
	node.hide()
	var piece := m.promotion if m.piece > 0 else -m.promotion
	var fresh := board.spawn_loose(piece, at)
	fresh.scale = Vector3.ONE * 0.2
	fresh.create_tween().tween_property(fresh, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _pick_glove(from: Vector2i) -> Glove:
	return glove_left if from.x < game.width / 2 else glove_right


## Перчатка подлетает к фигуре, переносит её и возвращается на место.
func _animate_glove_move(m: ChessMove) -> void:
	# При рокировке берёт перчатка со стороны ладьи.
	var glove := _pick_glove(m.rook_from if m.is_castle() else m.from)
	active_glove = glove
	glove.idle = false
	glove.set_glow(true)
	var t := _new_tween()
	_add_glove_carry(t, glove, m.from, m.to, m)
	if m.is_castle():
		_add_glove_carry(t, glove, m.rook_from, m.rook_to, null)
	# Возврат на место.
	t.tween_property(glove, "position", glove.rest_position, glove_return_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	t.parallel().tween_property(glove, "rotation", glove.rest_rotation, glove_return_time)
	t.tween_callback(func():
		glove.idle = true
		glove.set_glow(false))
	t.tween_callback(_finish_move)


func _add_glove_carry(t: Tween, glove: Glove, from: Vector2i, to: Vector2i, m: ChessMove) -> void:
	var node := board.piece_node(from)
	if node == null:
		return
	var h := PieceFactory.height_of(absi(node.get_meta("piece")))
	var grip := Vector3(0, h + 0.02, 0.05)
	var a := board.square_to_world(from)
	var b := board.square_to_world(to)
	var carry_rot := Vector3(0.75, 0.0, 0.0)
	# 1. Подлёт и зависание над фигурой.
	t.tween_property(glove, "position", a + grip + Vector3(0, 0.55, 0), glove_fly_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(glove, "rotation", carry_rot, glove_fly_time)
	# 2. Опускается и сжимает пальцы.
	t.tween_property(glove, "position", a + grip, glove_grab_time).set_ease(Tween.EASE_IN)
	t.tween_method(glove.set_grip, 0.0, 1.0, glove_grab_time)
	# 3. Переносит фигуру по дуге.
	t.tween_method(func(k: float):
		var p := _arc(a, b, k, 0.9)
		node.position = p
		glove.position = p + grip, 0.0, 1.0, carry_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if m != null:
		_add_capture(t, m, carry_time * 0.65)
	# 4. Отпускает; при превращении фигура меняется под перчаткой.
	t.tween_method(glove.set_grip, 1.0, 0.0, glove_grab_time)
	if m != null and m.is_promotion():
		t.tween_callback(_promote_visual.bind(m))
		t.tween_interval(0.3)
	t.tween_property(glove, "position", b + grip + Vector3(0, 0.6, 0), glove_grab_time * 1.5).set_ease(Tween.EASE_OUT)


func _finish_move() -> void:
	busy = false
	board.sync_from(game)
	_refresh()
	move_animation_finished.emit()


# --- Отображение ---------------------------------------------------------------------

func _refresh() -> void:
	_refresh_marks()
	hud.update_status(game, busy)


func _refresh_marks() -> void:
	board.clear_marks()
	if not game.history.is_empty():
		var last: ChessMove = game.history[-1]
		var kind := BoardView.Mark.LAST_BLACK if last.piece < 0 else BoardView.Mark.LAST_WHITE
		board.set_mark(last.from, kind)
		board.set_mark(last.to, kind)
	if game.is_in_check() and (not game.is_over() or game.result == ChessGame.Result.CHECKMATE):
		board.set_mark(game.king_square(game.side_to_move), BoardView.Mark.CHECK)
	if selected != ChessMove.NO_SQUARE:
		board.set_mark(selected, BoardView.Mark.SELECTED)
		for s in targets:
			board.set_mark(s, BoardView.Mark.CAPTURE if targets[s][0].is_capture() else BoardView.Mark.MOVE)


# --- Аргументы командной строки (проверка и скриншоты) ---------------------------------
# godot --path . -- --position=3 --moves="e2e4 e7e5" --play="g1f3 b8c6" --screenshot=shot.png

func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--position="):
			position_index = posmod(arg.get_slice("=", 1).to_int(), TestPositions.LIST.size())
		elif arg.begins_with("--play="):
			_play_queue = arg.get_slice("=", 1).split(" ", false)
		elif arg.begins_with("--screenshot="):
			_shot_path = arg.get_slice("=", 1)
		elif arg.begins_with("--shot-ms="):
			_shot_ms = arg.get_slice("=", 1).to_int()
	if _shot_path != "" and _shot_ms < 0:
		_shot_after_play = true
		_shot_ms = 1500


func _play_next_scripted() -> void:
	if _play_queue.is_empty():
		return
	var u := _play_queue[0]
	_play_queue.remove_at(0)
	var from := Vector2i(u.unicode_at(0) - 97, u.substr(1, 1).to_int() - 1)
	var to := Vector2i(u.unicode_at(2) - 97, u.substr(3, 1).to_int() - 1)
	var promo := "pnbrqk".find(u[4]) + 1 if u.length() > 4 else 0
	var m := game.find_move(from, to, promo)
	if m == null:
		push_error("Scripted move is illegal: " + u)
		return
	execute_move(m)


var _elapsed_ms := 0.0


func _process(delta: float) -> void:
	if _shot_path == "":
		return
	if _shot_after_play and (busy or not _play_queue.is_empty()):
		return
	_elapsed_ms += delta * 1000.0
	if _elapsed_ms >= _shot_ms:
		var img := get_viewport().get_texture().get_image()
		img.save_png(_shot_path)
		print("Screenshot saved: ", _shot_path)
		_shot_path = ""
		get_tree().quit()
