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
	HAMMER_OFFER, HAMMER_TARGET, FROZEN, BARRIER }

## «Раскол поля»: на сколько расходятся половины доски (мировые единицы).
## Половины сдвигаются вдоль Z от линии между горизонталями 4 и 5; клетки,
## подсветка, подписи, фигуры и выбор клетки лучом используют один и тот же
## сдвиг (square_to_world / world_to_square), поэтому клик всегда совпадает
## с видимой клеткой.
const RIFT_GAP := 0.62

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
## Текущий зазор раскола (0 — доска целая).
var rift_gap := 0.0
## Узлы, привязанные к горизонтали: [узел, базовая позиция без зазора, y].
var _rank_nodes: Array = []
var _water: MeshInstance3D
var _barrier_node: Node3D
var _barrier_sq := ChessMove.NO_SQUARE
## Открытые торцы на линии раскола (видны, пока половины разошлись).
var _rift_parts: Array[Node3D] = []
var _rift_light: OmniLight3D
var _vein: MeshInstance3D

## Детали корпуса из Blender: имя объекта → меш (общие для всех досок).
const KIT_PATH := "res://assets/board/board.glb"
## Подписи лежат на верхней грани планки (верх планки 0.135, клетки 0.1).
const LABEL_LIFT := 0.04
const LABEL_OFFSET := 0.66
## Знак архива на передней планке (модель 0.62 × 0.3) — между подписями d и e.
const EMBLEM_SCALE := 0.92
const RAIL_TOP := 0.135
static var _kit := {}
static var _bed_mat: StandardMaterial3D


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
	_rank_nodes.clear()
	rift_gap = 0.0
	_barrier_node = null
	_barrier_sq = ChessMove.NO_SQUARE
	_rift_light = null

	# Корпус — ритуальный артефакт архива: детали из Blender
	# (tools/blender/props/board.py → assets/board/board.glb).
	var w := files * SQUARE
	var d := ranks * SQUARE
	var near_y := ranks - 1 if view_from_black else 0  # горизонталь у камеры
	var far_y := 0 if view_from_black else ranks - 1
	_rift_parts.clear()
	# Тёмное ложе под плитками: видно в стыках. Две половины — для раскола.
	for half in 2:
		var bed := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w, 0.13, d / 2.0)
		bed.mesh = bm
		bed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bed.material_override = _bed_material()
		bed.name = "Bed" if half == 0 else "BedFar"
		add_child(bed)
		var zb := d / 4.0 * (1.0 if half == 0 else -1.0)
		_track(bed, Vector3(0, 0.005, zb), near_y if half == 0 else far_y)
	# Планки вдоль вертикалей (ближняя и дальняя) — по отрезку на клетку.
	for x in files:
		var px := (x - (files - 1) / 2.0) * SQUARE
		for far in [false, true]:
			var seg := _kit_instance(_rail_variant(x, far))
			seg.name = "Rail%s%d" % ["Far" if far else "Near", x]
			seg.rotation.y = PI if far else 0.0
			_track(seg, Vector3(px, 0, -d / 2.0 if far else d / 2.0), far_y if far else near_y)
	# Боковые планки — по отрезку на горизонталь, уходят со своей половиной.
	for y in ranks:
		var pz := square_to_world(Vector2i(0, y)).z
		for right in [false, true]:
			var seg := _kit_instance(_rail_variant(y + 3, right))
			seg.name = "Rail%s%d" % ["Right" if right else "Left", y]
			seg.rotation.y = PI / 2.0 if right else -PI / 2.0
			_track(seg, Vector3(w / 2.0 if right else -w / 2.0, 0, pz), y)
	# Углы с латунными накладками.
	for c in 4:
		var corner := _kit_instance("Corner")
		corner.name = "Corner%d" % c
		var right := c == 1 or c == 2
		var far := c >= 2
		corner.rotation.y = [0.0, PI / 2.0, PI, -PI / 2.0][c]
		_track(corner, Vector3(w / 2.0 if right else -w / 2.0, 0, -d / 2.0 if far else d / 2.0), far_y if far else near_y)
	# Знак архива — на передней планке, в центре между подписями вертикалей.
	var emblem := _kit_instance("Emblem")
	emblem.name = "Emblem"
	emblem.scale = Vector3.ONE * EMBLEM_SCALE
	_track(emblem, Vector3(0, RAIL_TOP * (1.0 - EMBLEM_SCALE), d / 2.0 + LABEL_OFFSET - 0.5), near_y)
	# Открытые торцы на линии раскола: видны, только пока половины разошлись.
	var white_last := ChessGame.RIFT_RANK - 1
	var line_z := (square_to_world(Vector2i(0, white_last)).z + square_to_world(Vector2i(0, ChessGame.RIFT_RANK)).z) / 2.0
	for white_half in [true, false]:
		var ref := white_last if white_half else ChessGame.RIFT_RANK
		# Сторона половины относительно линии (к камере +1).
		var side := signf(square_to_world(Vector2i(0, ref)).z - line_z)
		for x in files:
			var face := _kit_instance("RiftFace%d" % (x % 3))
			face.name = "RiftFace%s%d" % ["W" if white_half else "B", x]
			# Лицо торца смотрит в щель (от своей половины).
			face.rotation.y = PI if side > 0 else 0.0
			_track(face, Vector3((x - (files - 1) / 2.0) * SQUARE, 0, line_z + side * 0.016), ref)
			_rift_parts.append(face)
		for right in [false, true]:
			var cap := _kit_instance("RailEnd")
			cap.name = "RailEnd%s%s" % ["W" if white_half else "B", "R" if right else "L"]
			# Профиль наружу, плоскость торца — поперёк планки, лицо в щель.
			var b := Basis(Vector3.UP, PI / 2.0 if right else -PI / 2.0)
			# Без отражения лицо левого торца смотрит от камеры, правого — к ней.
			if (1.0 if right else -1.0) != -side:
				b = b * Basis.from_scale(Vector3(-1, 1, 1))
			cap.basis = b
			_track(cap, Vector3(w / 2.0 if right else -w / 2.0, 0, line_z + side * 0.011), ref)
			_rift_parts.append(cap)
	# Слабое свечение из щели.
	_rift_light = OmniLight3D.new()
	_rift_light.name = "RiftGlow"
	_rift_light.light_color = Color(0.35, 0.9, 0.95)
	_rift_light.light_energy = 0.0
	_rift_light.omni_range = 2.6
	_rift_light.visible = false
	add_child(_rift_light)
	# Глубина щели: почти чёрная вода, над ней — тусклая дымка света.
	_water = MeshInstance3D.new()
	_water.name = "RiftWater"
	var wm := BoxMesh.new()
	wm.size = Vector3(w + 0.8, 0.02, 1.0)
	_water.mesh = wm
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.008, 0.02, 0.026)
	water_mat.metallic = 0.5
	water_mat.roughness = 0.1
	water_mat.emission_enabled = true
	water_mat.emission = Color(0.02, 0.08, 0.09)
	water_mat.emission_energy_multiplier = 0.5
	_water.material_override = water_mat
	_water.position = Vector3(0, -0.05, 0)
	_water.visible = false
	add_child(_water)
	# Свет из глубины: не ровная полоса, а мягкая дымка, ярче к середине
	# щели и неровная по длине (шум), складывается со светом поверх воды.
	var haze := MeshInstance3D.new()
	haze.name = "RiftHaze"
	var hm := PlaneMesh.new()
	hm.size = Vector2(w + 0.4, 1.0)
	haze.mesh = hm
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray([Color.BLACK, Color.WHITE, Color.BLACK])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 8
	gt.height = 64
	var noise := FastNoiseLite.new()
	noise.frequency = 0.02
	noise.seed = 7
	var nt := NoiseTexture2D.new()
	nt.noise = noise
	nt.width = 256
	nt.height = 32
	nt.seamless = true
	var haze_mat := StandardMaterial3D.new()
	haze_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	haze_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	haze_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	haze_mat.albedo_color = Color(0.16, 0.5, 0.55)
	haze_mat.albedo_texture = gt
	haze_mat.detail_enabled = true
	haze_mat.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MUL
	haze_mat.detail_albedo = nt
	haze_mat.uv2_scale = Vector3(1, 1, 1)
	haze.material_override = haze_mat
	# Дымка — дочерний узел воды и растягивается вместе с ней по ширине щели.
	haze.position = Vector3(0, 0.011, 0)
	_water.add_child(haze)
	_vein = haze
	for p in _rift_parts:
		p.visible = false

	for x in files:
		for y in ranks:
			var s := Vector2i(x, y)
			var light := (x + y) % 2 == 1
			var tile := _kit_instance(("TileBone%d" if light else "TileStone%d") % _tile_variant(x, y))
			tile.name = "Tile%d_%d" % [x, y]
			tile.rotation.y = PI / 2.0 * ((x * 5 + y * 3) % 4)
			_track(tile, square_to_world(s), y)

	var mark_mesh := PlaneMesh.new()
	mark_mesh.size = Vector2(SQUARE * 0.96, SQUARE * 0.96)
	var dot_mesh := CylinderMesh.new()
	dot_mesh.top_radius = 0.13
	dot_mesh.bottom_radius = 0.13
	dot_mesh.height = 0.02
	for x in files:
		for y in ranks:
			var s := Vector2i(x, y)
			var mark := MeshInstance3D.new()
			mark.mesh = mark_mesh
			mark.visible = false
			add_child(mark)
			_track(mark, square_to_world(s) + Vector3(0, 0.004, 0), y)
			_marks[s] = mark
			var dot := MeshInstance3D.new()
			dot.mesh = dot_mesh
			dot.visible = false
			add_child(dot)
			_track(dot, square_to_world(s) + Vector3(0, 0.012, 0), y)
			_dots[s] = dot

	# Подписи a–h и 1–8 на рамке.
	var near_rank := ranks - 1 if view_from_black else 0
	var left_file := files - 1 if view_from_black else 0
	for x in files:
		_track(_label(letters[x] if x < letters.size() else char(97 + x), Vector3.ZERO), square_to_world(Vector2i(x, near_rank)) + Vector3(0, LABEL_LIFT, LABEL_OFFSET), near_rank)
	for y in ranks:
		_track(_label(str(y + 1), Vector3.ZERO), square_to_world(Vector2i(left_file, y)) + Vector3(-LABEL_OFFSET, LABEL_LIFT, 0), y)

	_pieces_root = Node3D.new()
	_pieces_root.name = "Pieces"
	add_child(_pieces_root)


static func _kit_mesh(part: String) -> Mesh:
	if _kit.is_empty():
		var scene := load(KIT_PATH) as PackedScene
		var inst := scene.instantiate()
		for n in inst.find_children("*", "MeshInstance3D", true, false):
			_kit[String(n.name)] = (n as MeshInstance3D).mesh
		inst.free()
	return _kit.get(part)


func _kit_instance(part: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _kit_mesh(part)
	# Корпус и плитки тени не отбрасывают: свет лампы падает сверху, а
	# самозатенение плоского поля на части видеокарт давало резкий
	# многоугольный контур через клетки. Тени дают только фигуры.
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Вариант отрезка планки: два рисунка дерева вперемешку.
static func _rail_variant(i: int, far: bool) -> String:
	return "RailA" if (i * 7 + (3 if far else 0)) % 5 < 3 else "RailB"


## Вариант плитки: по устойчивой букве вертикали, чтобы при смене ширины
## узор клеток не перескакивал.
func _tile_variant(x: int, y: int) -> int:
	var k := x
	if x < letters.size() and letters[x].length() > 0:
		k = letters[x].unicode_at(0)
	return (k * 5 + y * 3 + (k * y) % 7) % 3


static func _bed_material() -> StandardMaterial3D:
	if _bed_mat == null:
		_bed_mat = StandardMaterial3D.new()
		_bed_mat.albedo_color = Color(0.035, 0.025, 0.02)
		_bed_mat.roughness = 0.9
	return _bed_mat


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


func _label(text: String, pos: Vector3) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 46
	l.pixel_size = 0.005
	# Костяная инкрустация на тёмном дереве планки.
	l.modulate = Color(0.97, 0.88, 0.66)
	l.outline_size = 9
	l.outline_modulate = Color(0.06, 0.035, 0.02)
	l.position = pos
	l.rotation.x = -PI / 2.0
	add_child(l)
	return l


func _facing() -> float:
	return -1.0 if view_from_black else 1.0


## Узел, который двигается вместе со своей половиной доски при расколе.
## base — позиция без зазора (координаты родителя), y — горизонталь.
func _track(node: Node3D, base: Vector3, y: int) -> void:
	_rank_nodes.append([node, base - Vector3(0, 0, _gap_offset(y)), y])
	node.position = base


## Сдвиг горизонтали y вдоль мировой Z при текущем зазоре раскола.
func _gap_offset(y: int) -> float:
	return _side_offset(y < ChessGame.RIFT_RANK, rift_gap)


## Сдвиг половины доски (white_half — горизонтали 1–4) при зазоре gap.
## Ближняя к камере половина стоит на месте, дальняя уходит на весь зазор:
## нижний край доски и подписи не наезжают на нижнюю панель окна.
func _side_offset(white_half: bool, gap: float) -> float:
	return (gap / 2.0 if white_half else -gap / 2.0) * _facing() - gap / 2.0


## Мировая Z середины половины доски (far — дальняя от белых, y ≥ 4) у линии раскола.
func rift_side_z(far: bool) -> float:
	var g := maxf(rift_gap, RIFT_GAP)
	return (-1.0 if far else 1.0) * _facing() * g - g / 2.0


## При планировании хода с «Расколом» зазор откроется до захвата фигуры.
func square_to_world(s: Vector2i, gap: float = rift_gap) -> Vector3:
	var facing := _facing()
	return Vector3((s.x - (files - 1) / 2.0) * SQUARE * facing, TOP_Y,
		((ranks - 1) / 2.0 - s.y) * SQUARE * facing + _side_offset(s.y < ChessGame.RIFT_RANK, gap))


func world_to_square(p: Vector3) -> Vector2i:
	if view_from_black:
		p = Vector3(-p.x, p.y, -p.z)
	# Щель раскола: клеток нет, половины сдвинуты на зазор / 2.
	var zz := p.z
	if rift_gap > 0.0:
		# Вся доска при расколе смещена от камеры на зазор / 2 (см. _side_offset).
		zz += rift_gap / 2.0 * _facing()
		var g := rift_gap / 2.0
		var line := (ranks / 2.0 - ChessGame.RIFT_RANK) * SQUARE
		if absf(zz - line) < g:
			return ChessMove.NO_SQUARE
		zz += -g if zz > line else g
	var x := floori(p.x / SQUARE + files / 2.0)
	var y := floori(ranks / 2.0 - zz / SQUARE)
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


# --- Раскол и преграда (этап 6А) ---------------------------------------------------

## Разводит половины доски на зазор gap: клетки, подсветка, подписи, рамка,
## преграда и фигуры (в том числе в полёте) сдвигаются вместе со своей половиной.
func set_rift_gap(gap: float) -> void:
	var old := rift_gap
	rift_gap = maxf(gap, 0.0)
	for e in _rank_nodes:
		var node: Node3D = e[0]
		if is_instance_valid(node):
			node.position = e[1] + Vector3(0, 0, _gap_offset(e[2]))
	# Фигуры: по фактической стороне от линии (фигура могла быть в полёте).
	if _pieces_root != null and absf(rift_gap - old) > 0.0:
		var line := ((ranks / 2.0 - ChessGame.RIFT_RANK) * SQUARE) * _facing() + _side_offset(true, old) / 2.0 + _side_offset(false, old) / 2.0
		for c in _pieces_root.get_children():
			var n := c as Node3D
			var white_half := (n.position.z - line) * _facing() > 0.0
			n.position.z += _side_offset(white_half, rift_gap) - _side_offset(white_half, old)
	if _barrier_node != null and is_instance_valid(_barrier_node):
		_barrier_node.position = square_to_world(_barrier_sq)
	for p in _rift_parts:
		if is_instance_valid(p):
			p.visible = rift_gap > 0.01
	if _rift_light != null:
		_rift_light.visible = rift_gap > 0.01
		_rift_light.light_energy = clampf(rift_gap / RIFT_GAP, 0.0, 1.0) * 2.0
		_rift_light.position = Vector3(0, -0.02, ((ranks / 2.0 - ChessGame.RIFT_RANK) * SQUARE) * _facing() - rift_gap / 2.0)
	if _water != null:
		_water.visible = rift_gap > 0.01
		_water.scale = Vector3(1, 1, maxf(rift_gap, 0.001))
		_water.position.z = ((ranks / 2.0 - ChessGame.RIFT_RANK) * SQUARE) * _facing() - rift_gap / 2.0


func is_rift_open() -> bool:
	return rift_gap > 0.01


## Преграда «Барьера» на клетке sq (NO_SQUARE — убрать). instant — сразу
## в полный рост (иначе подъём анимирует set_barrier_rise).
func set_barrier(sq: Vector2i, instant: bool) -> void:
	if sq == _barrier_sq and _barrier_node != null and is_instance_valid(_barrier_node):
		if instant:
			set_barrier_rise(1.0)
		return
	if _barrier_node != null and is_instance_valid(_barrier_node):
		_barrier_node.queue_free()
	_barrier_node = null
	_barrier_sq = sq
	if sq == ChessMove.NO_SQUARE or not _marks.has(sq):
		_barrier_sq = ChessMove.NO_SQUARE
		return
	_barrier_node = EffectProps.make_barrier()
	_barrier_node.name = "Barrier"
	add_child(_barrier_node)
	_barrier_node.position = square_to_world(sq)
	set_barrier_rise(1.0 if instant else 0.0)


func set_barrier_rise(k: float) -> void:
	if _barrier_node == null or not is_instance_valid(_barrier_node):
		return
	_barrier_node.scale = Vector3(lerpf(0.6, 1.0, k), maxf(k, 0.01), lerpf(0.6, 1.0, k))
	_barrier_node.visible = k > 0.01


func has_barrier_visual() -> bool:
	return _barrier_node != null and is_instance_valid(_barrier_node) and _barrier_node.visible


func barrier_square() -> Vector2i:
	return _barrier_sq if has_barrier_visual() else ChessMove.NO_SQUARE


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
		Mark.BARRIER: Color(0.45, 0.2, 0.75, 0.6),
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
