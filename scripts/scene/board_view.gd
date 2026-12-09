class_name BoardView
extends Node3D
## Доска: клетки, рамка, подписи, подсветка, фигуры и выбор клетки лучом.
## Клетка (x, y) = (вертикаль, горизонталь). Доска центрирована, а ближняя
## горизонталь зависит от цвета игрока. При изменении ширины в течение
## раунда сохранившиеся клетки остаются на тех же местах.

const SQUARE := 1.0
const TOP_Y := 0.1  # высота поверхности клеток
## Радиус цилиндра попадания по фигуре: уже основания (0.36), чтобы клик по
## видимой части клетки за фигурой попадал в клетку, а не в фигуру.
const PICK_RADIUS := 0.22

enum Mark { NONE, SELECTED, MOVE, CAPTURE, LAST_WHITE, LAST_BLACK, CHECK, PREVIEW_ADD, CANDIDATE, PENDING,
	HAMMER_OFFER, HAMMER_TARGET, FROZEN }

var files := 8
var view_from_black := false
var ranks := 8
var pieces := {}  # Vector2i -> Node3D

var _marks := {}  # Vector2i -> MeshInstance3D
var _dots := {}   # Vector2i -> MeshInstance3D
var _mark_mats := {}
var _pieces_root: Node3D
var _ghosts: Array[Node3D] = []
## Буквы вертикалей текущей доски (z, a..h, i).
var letters: PackedStringArray = []


## Строит доску. p_letters — подписи вертикалей (по умолчанию a, b, c...).
func build(p_files: int, p_ranks: int, p_letters: PackedStringArray = PackedStringArray()) -> void:
	files = p_files
	ranks = p_ranks
	letters = p_letters
	_ghosts.clear()
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_marks.clear()
	_dots.clear()
	pieces.clear()

	var light_mat := StandardMaterial3D.new()
	light_mat.albedo_color = Color(0.86, 0.74, 0.55)
	light_mat.roughness = 0.6
	var dark_mat := StandardMaterial3D.new()
	dark_mat.albedo_color = Color(0.36, 0.22, 0.30)
	dark_mat.roughness = 0.55
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.17, 0.09, 0.07)
	frame_mat.roughness = 0.4

	var w := files * SQUARE
	var d := ranks * SQUARE
	var frame := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(w + 0.7, 0.16, d + 0.7)
	frame.mesh = fm
	frame.material_override = frame_mat
	frame.position.y = 0.0
	frame.name = "Frame"
	add_child(frame)

	var sq_mesh := BoxMesh.new()
	sq_mesh.size = Vector3(SQUARE, 0.04, SQUARE)
	var mark_mesh := PlaneMesh.new()
	mark_mesh.size = Vector2(SQUARE * 0.96, SQUARE * 0.96)
	var dot_mesh := CylinderMesh.new()
	dot_mesh.top_radius = 0.13
	dot_mesh.bottom_radius = 0.13
	dot_mesh.height = 0.02
	for x in files:
		for y in ranks:
			var s := Vector2i(x, y)
			var mi := MeshInstance3D.new()
			mi.mesh = sq_mesh
			mi.material_override = light_mat if (x + y) % 2 == 1 else dark_mat
			mi.position = square_to_world(s) + Vector3(0, -0.02, 0)
			add_child(mi)
			var mark := MeshInstance3D.new()
			mark.mesh = mark_mesh
			mark.position = square_to_world(s) + Vector3(0, 0.004, 0)
			mark.visible = false
			add_child(mark)
			_marks[s] = mark
			var dot := MeshInstance3D.new()
			dot.mesh = dot_mesh
			dot.position = square_to_world(s) + Vector3(0, 0.012, 0)
			dot.visible = false
			add_child(dot)
			_dots[s] = dot

	# Подписи a–h и 1–8 на рамке.
	var near_rank := ranks - 1 if view_from_black else 0
	var left_file := files - 1 if view_from_black else 0
	for x in files:
		_label(letters[x] if x < letters.size() else char(97 + x), square_to_world(Vector2i(x, near_rank)) + Vector3(0, 0.09, 0.6))
	for y in ranks:
		_label(str(y + 1), square_to_world(Vector2i(left_file, y)) + Vector3(-0.6, 0.09, 0))

	_pieces_root = Node3D.new()
	_pieces_root.name = "Pieces"
	add_child(_pieces_root)


## Строит доску по партии (ширина и устойчивые буквы вертикалей).
func build_for(game: ChessGame) -> void:
	var l: PackedStringArray = []
	for x in game.width:
		l.append(game.file_letter(x))
	build(game.width, game.height, l)


## Полупрозрачные «исчезающие» вертикали за краем доски (просмотр «Сжатия»).
## xs — индексы в координатах текущей доски (-1 и files).
func show_ghost_columns(xs: Array) -> void:
	clear_ghost_columns()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.25, 0.2, 0.38)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(SQUARE * 0.94, 0.03, ranks * SQUARE - 0.06)
	for x in xs:
		var g := MeshInstance3D.new()
		g.name = "Ghost%d" % x
		g.mesh = mesh
		g.material_override = mat
		g.position = Vector3(square_to_world(Vector2i(x, 0)).x, TOP_Y + 0.01, 0)
		add_child(g)
		var cross := Label3D.new()
		cross.text = "×"
		cross.font_size = 160
		cross.pixel_size = 0.005
		cross.modulate = Color(1, 0.5, 0.45)
		cross.rotation.x = -PI / 2.0
		cross.position = Vector3(0, 0.03, 0)
		g.add_child(cross)
		_ghosts.append(g)


func clear_ghost_columns() -> void:
	for g in _ghosts:
		if is_instance_valid(g):
			g.free()
	_ghosts.clear()


func ghost_count() -> int:
	return _ghosts.size()


func _label(text: String, pos: Vector3) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 48
	l.pixel_size = 0.005
	l.modulate = Color(0.95, 0.82, 0.55)
	l.outline_size = 0
	l.position = pos
	l.rotation.x = -PI / 2.0
	add_child(l)


func square_to_world(s: Vector2i) -> Vector3:
	var facing := -1.0 if view_from_black else 1.0
	return Vector3((s.x - (files - 1) / 2.0) * SQUARE * facing, TOP_Y,
		((ranks - 1) / 2.0 - s.y) * SQUARE * facing)


func world_to_square(p: Vector3) -> Vector2i:
	if view_from_black:
		p = Vector3(-p.x, p.y, -p.z)
	var x := floori(p.x / SQUARE + files / 2.0)
	var y := floori(ranks / 2.0 - p.z / SQUARE)
	if x < 0 or y < 0 or x >= files or y >= ranks:
		return ChessMove.NO_SQUARE
	return Vector2i(x, y)


## Клетка под лучом камеры. Сначала проверяем попадание в фигуры (они
## высокие и на дальних рядах закрывают клетку позади), затем плоскость доски.
func pick_square(origin: Vector3, dir: Vector3) -> Vector2i:
	var best_t := INF
	var best := ChessMove.NO_SQUARE
	for s in pieces:
		var node: Node3D = pieces[s]
		if not is_instance_valid(node) or not node.visible:
			continue
		var t := _ray_cylinder(origin, dir, node.global_position, PICK_RADIUS, PieceFactory.height_of(absi(node.get_meta("piece"))) * 0.95)
		if t < best_t:
			best_t = t
			best = s
	if best != ChessMove.NO_SQUARE:
		return best
	if absf(dir.y) < 1e-5:
		return ChessMove.NO_SQUARE
	var t_plane := (global_position.y + TOP_Y - origin.y) / dir.y
	if t_plane < 0:
		return ChessMove.NO_SQUARE
	return world_to_square(to_local(origin + dir * t_plane))


static func _ray_cylinder(o: Vector3, d: Vector3, base: Vector3, r: float, h: float) -> float:
	# Вертикальный цилиндр: пересечение в плоскости XZ + проверка высоты.
	var ox := o.x - base.x
	var oz := o.z - base.z
	var a := d.x * d.x + d.z * d.z
	if a < 1e-8:
		return INF
	var b := 2.0 * (ox * d.x + oz * d.z)
	var c := ox * ox + oz * oz - r * r
	var disc := b * b - 4.0 * a * c
	if disc < 0:
		return INF
	var sq := sqrt(disc)
	for t in [(-b - sq) / (2.0 * a), (-b + sq) / (2.0 * a)]:
		if t > 0:
			var y: float = o.y + d.y * t - base.y
			if y >= 0.0 and y <= h:
				return t
	# Луч может войти через верхнюю крышку.
	if absf(d.y) > 1e-6:
		var tc := (base.y + h - o.y) / d.y
		if tc > 0:
			var px := ox + d.x * tc
			var pz := oz + d.z * tc
			if px * px + pz * pz <= r * r:
				return tc
	return INF


# --- Подсветка ------------------------------------------------------------------

func _mark_material(kind: int) -> StandardMaterial3D:
	if _mark_mats.has(kind):
		return _mark_mats[kind]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = {
		Mark.SELECTED: Color(1.0, 0.85, 0.3, 0.55),
		Mark.MOVE: Color(0.45, 1.0, 0.6, 0.85),
		Mark.CAPTURE: Color(1.0, 0.35, 0.25, 0.55),
		Mark.LAST_WHITE: Color(1.0, 0.75, 0.35, 0.3),
		Mark.LAST_BLACK: Color(0.7, 0.4, 1.0, 0.45),
		Mark.CHECK: Color(1.0, 0.1, 0.1, 0.6),
		Mark.PREVIEW_ADD: Color(0.3, 1.0, 0.95, 0.28),
		Mark.CANDIDATE: Color(1.0, 0.8, 0.3, 0.35),
		Mark.PENDING: Color(0.3, 1.0, 0.95, 0.7),
		# «Молоток»: возможные цели — оранжевые, выбранная — алая,
		# действующее ограничение — ледяное (плюс кольца льда на фигуре).
		Mark.HAMMER_OFFER: Color(1.0, 0.5, 0.1, 0.5),
		Mark.HAMMER_TARGET: Color(1.0, 0.15, 0.35, 0.75),
		Mark.FROZEN: Color(0.62, 0.85, 1.0, 0.6),
	}.get(kind, Color.WHITE)
	_mark_mats[kind] = m
	return m


func clear_marks() -> void:
	for s in _marks:
		_marks[s].visible = false
		_dots[s].visible = false


func mark_of(s: Vector2i) -> int:
	if _dots.has(s) and _dots[s].visible:
		return Mark.MOVE
	if not _marks.has(s) or not _marks[s].visible:
		return Mark.NONE
	for k in _mark_mats:
		if _mark_mats[k] == _marks[s].material_override:
			return k
	return Mark.NONE


func set_mark(s: Vector2i, kind: int) -> void:
	if not _marks.has(s):
		return
	if kind == Mark.MOVE:
		_dots[s].material_override = _mark_material(kind)
		_dots[s].visible = true
		return
	_marks[s].material_override = _mark_material(kind)
	_marks[s].visible = kind != Mark.NONE


# --- Фигуры ---------------------------------------------------------------------

## Полностью пересобирает фигуры по состоянию партии.
func sync_from(game: ChessGame) -> void:
	# Удаляем всё, включая временные фигуры анимации (превращение).
	for c in _pieces_root.get_children():
		c.free()
	pieces.clear()
	for y in game.height:
		for x in game.width:
			var p := game.piece_at(Vector2i(x, y))
			if p != ChessGame.EMPTY:
				var node := spawn_loose(p, square_to_world(Vector2i(x, y)))
				pieces[Vector2i(x, y)] = node


## Ледяные кольца на фигурах под «Молотком». squares — клетки текущей доски.
func set_frozen_squares(squares: Array) -> void:
	for s in pieces:
		var node: Node3D = pieces[s]
		if not is_instance_valid(node):
			continue
		var old := node.get_node_or_null("Frost")
		if old != null and s not in squares:
			node.remove_child(old)
			old.queue_free()
		elif old == null and s in squares:
			node.add_child(_make_frost(absi(node.get_meta("piece"))))


func frozen_marker_count() -> int:
	var n := 0
	for s in pieces:
		if is_instance_valid(pieces[s]) and pieces[s].get_node_or_null("Frost") != null:
			n += 1
	return n


func _make_frost(piece_type: int) -> Node3D:
	var root := Node3D.new()
	root.name = "Frost"
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.7, 0.9, 1.0, 0.75)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(0.45, 0.8, 1.0)
	mat.emission_energy_multiplier = 0.9
	mat.roughness = 0.1
	var h := PieceFactory.height_of(piece_type)
	for i in 2:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.3 - i * 0.08
		tm.outer_radius = 0.38 - i * 0.08
		ring.mesh = tm
		ring.material_override = mat
		ring.position = Vector3(0, 0.08 + i * h * 0.45, 0)
		ring.rotation.z = 0.12 * (1 - 2 * i)
		root.add_child(ring)
	# Кристаллы льда вокруг основания.
	var cm := PrismMesh.new()
	cm.size = Vector3(0.09, 0.22, 0.09)
	for k in 5:
		var a := k * TAU / 5.0
		var shard := MeshInstance3D.new()
		shard.mesh = cm
		shard.material_override = mat
		shard.position = Vector3(cos(a) * 0.36, 0.14, sin(a) * 0.36)
		shard.rotation = Vector3(sin(a) * 0.4, a, cos(a) * 0.4)
		root.add_child(shard)
	return root


func piece_node(s: Vector2i) -> Node3D:
	return pieces.get(s)


## Создаёт фигуру вне словаря (для превращения во время анимации).
func spawn_loose(piece: int, at: Vector3) -> Node3D:
	var node := PieceFactory.create(piece)
	if view_from_black:
		node.rotation.y = PI
	node.position = at
	_pieces_root.add_child(node)
	return node
