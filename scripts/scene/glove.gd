class_name Glove
extends Node3D
## Мультяшная парящая перчатка — модель из Blender (assets/gloves/gloves.glb,
## исходник art/gloves/gloves.blend, скрипт tools/blender/props/gloves.py).
## Модель одна (левая); правая перчатка — её зеркало (scale.x = -1), поэтому
## у обеих большой палец смотрит к середине стола.
##
## В покое перчатка покачивается у дальнего края стола и живёт своей жизнью:
## левая лениво перебирает и раскрывает пальцы, правая поворачивается к
## доске. Во время хода ею управляет Tween из main.gd. Начало координат —
## точка хвата между пальцами.

## Позы пальцев: OPEN — раскрытая ладонь, FIST — кулак (удар), POINT —
## указательный палец к цели, SHOW — ладонь вверх с предметом, PINCH —
## большой и указательный зажимают угол карты.
enum Pose { OPEN, FIST, POINT, SHOW, PINCH }

const MODEL := preload("res://assets/gloves/gloves.glb")
## Где центр ладони модели в координатах перчатки (под ним точка хвата).
const HAND_OFFSET := Vector3(0, 0.2, -0.52)
## Масштаб модели: перчатка не должна закрывать фигуру и клетку при ходе.
const MODEL_SCALE := 1.1
## Углы сгиба фаланг (рад): раскрытая ладонь и сжатый кулак.
const CURL_OPEN := Vector3(0.1, 0.08, 0.05)
const CURL_FIST := Vector3(1.42, 1.5, 1.15)
## Большой палец: поворот к ладони (вокруг вертикали руки) и сгиб.
const THUMB_SWING_OPEN := -0.1
const THUMB_SWING_FIST := 0.78
const THUMB_CURL_OPEN := [0.0, 0.08]
const THUMB_CURL_FIST := [0.45, 0.9]

@export var is_left := false
@export var bob_amplitude := 0.08  ## м
@export var bob_speed := 1.7       ## рад/с

var rest_position := Vector3.ZERO
var rest_rotation := Vector3.ZERO
## Пока true, перчатка покачивается сама. Анимация хода выключает это.
var idle := true
## Перчатки выбирают ход (этап 5): пальцы барабанят, перчатка наклоняется к доске.
var thinking := false

var _time := 0.0
var _think_time := 0.0
var reaction := 0.0
## Шарниры пальцев: _joints[i] = [фаланга 1, 2, 3]; 0 — указательный.
var _joints: Array = []
var _thumb: Array[Node3D] = []
var _rest := {}  # Node3D -> Basis
var _hand: Node3D
var _model: Node3D
var _glow: OmniLight3D
var _glow_mat: StandardMaterial3D
var _shackle: Node3D
var pose := Pose.OPEN
## Текущий сгиб каждого пальца (0 — раскрыт, 1 — кулак, < 0 — растопырен).
var _curl: Array[float] = [0.0, 0.0, 0.0]
var _thumb_curl := 0.0


func _ready() -> void:
	_time = 1.3 if is_left else 0.0
	_build()
	_measure_grips()


func set_rest(pos: Vector3, rot: Vector3) -> void:
	rest_position = pos
	rest_rotation = rot
	position = pos
	rotation = rot


func _process(delta: float) -> void:
	_time += delta
	if not idle:
		return
	var bob := sin(_time * bob_speed * (1.0 if is_left else 0.78)) * bob_amplitude
	position = rest_position + Vector3(0, bob, 0)
	rotation = rest_rotation + Vector3(sin(_time * bob_speed * 0.5) * 0.05, 0, sin(_time * bob_speed * 0.7) * 0.06)
	rotation.z += reaction * (0.18 if is_left else -0.18)
	if thinking:
		_think_time += delta
		# Раздумье: перчатка склоняется к доске, пальцы коротко перебирают
		# по очереди (от мизинца к указательному), большой палец постукивает.
		position += Vector3(0, 0.25, 0.35)
		rotation.x += 0.25
		for i in _joints.size():
			var k := i if is_left else _joints.size() - 1 - i
			_curl_finger(i, 0.12 + maxf(0.0, 1.0 - absf(fmod(_think_time, 1.15) - 0.14 - k * 0.085) / 0.14) * 0.55)
		_curl_thumb(0.15 + maxf(0.0, sin(_time * 4.5 + 1.0)) * 0.3)
	elif is_left:
		# Левая лениво раскрывает пальцы волной и снова их расслабляет.
		var wave := 0.5 + 0.5 * sin(_time * 0.8)
		for i in _joints.size():
			_curl_finger(i, lerpf(-0.25, 0.42, clampf(wave + 0.18 * sin(_time * 1.9 - i * 0.8), 0.0, 1.0)))
		_curl_thumb(lerpf(-0.1, 0.25, wave))
	else:
		# Правая поворачивается к доске, будто приглядывается к позиции, и
		# изредка постукивает указательным пальцем.
		var look := 0.5 + 0.5 * sin(_time * 0.45)
		rotation.y += lerpf(0.0, 0.32, look)
		rotation.x += 0.1 * look
		for i in _joints.size():
			_curl_finger(i, 0.28 + 0.06 * i)
		var tap := maxf(0.0, sin(_time * 5.0)) * maxf(0.0, sin(_time * 0.7))
		_curl_finger(0, 0.15 + tap * 0.6)
		_curl_thumb(0.2)


## 0 — раскрытая ладонь, 1 — пальцы сжаты вокруг фигуры, меньше 0 —
## пальцы растопырены (замах перед захватом).
func set_grip(amount: float) -> void:
	_stretch(0.0)
	for i in _joints.size():
		_curl_finger(i, amount)
	_curl_thumb(amount)


func set_pose(p: int) -> void:
	_stretch(0.0)
	pose = p
	match p:
		Pose.FIST:
			set_grip(1.0)
		Pose.POINT:
			# Кулак, указательный (у большого пальца) выпрямлен к цели,
			# большой палец прижат.
			set_grip(1.0)
			_curl_finger(0, -0.08)
			_curl_thumb(0.85)
		Pose.SHOW:
			# Ладонь полураскрыта, пальцы веером, будто придерживают вещь.
			for i in _joints.size():
				_curl_finger(i, 0.5 + 0.06 * i)
			_curl_thumb(0.25)
		Pose.PINCH:
			close_card(1.0)
		_:
			set_grip(0.0)


const REACH := Vector3(0.06, 0.65, 0.78)
## Кисть относительно зажатого угла в локальных координатах карты.
var card_grip: Transform3D


## Указательный (Finger0, сосед большого) идёт за лист, большой — перед ним.
## Два свободных пальца остаются согнутыми у ладони.
func prepare_card(k: float) -> void:
	_card_fingers(k, k)


func _card_fingers(k: float, opening: float) -> void:
	var index := Vector3(0.48, 1.05, 0.72).lerp(Vector3(0.28, 0.72, 0.59), opening)
	_bend(0, CURL_OPEN.lerp(index, k))
	_opposition(lerpf(0.85, 0.60, k), lerpf(0.32, 0.68 + opening * 0.23, k), lerpf(0.08, 0.26, k))
	_tuck_fingers(k)


func close_card(k: float) -> void:
	_card_fingers(1.0, 1.0 - k)
	pose = Pose.PINCH if k >= 1.0 else Pose.OPEN


func index_tip() -> Vector3:
	var index: Node3D = _joints[0][2]
	return index.to_global(Vector3(0, 0, 0.125))


func thumb_tip() -> Vector3:
	return _thumb[1].to_global(Vector3(0, 0, 0.135))


## Точка между кончиками большого и указательного пальцев (координаты
## перчатки) — сюда ложится угол показываемой карты.
func pinch_point() -> Vector3:
	return to_local((index_tip() + thumb_tip()) * 0.5)


## Сгиб пальца i: k = 0 — раскрыт, 1 — кулак (продолжается за пределы).
func _curl_finger(i: int, k: float) -> void:
	if i >= _joints.size():
		return
	_bend(i, CURL_OPEN.lerp(CURL_FIST, k))


func _curl_thumb(k: float) -> void:
	if _thumb.size() < 2:
		return
	_thumb_curl = k
	var swing := lerpf(THUMB_SWING_OPEN, THUMB_SWING_FIST, k)
	_thumb[0].basis = Basis(Vector3.UP, swing) * _rest[_thumb[0]] * Basis(Vector3.RIGHT, lerpf(THUMB_CURL_OPEN[0], THUMB_CURL_FIST[0], k))
	_thumb[1].basis = _rest[_thumb[1]] * Basis(Vector3.RIGHT, lerpf(THUMB_CURL_OPEN[1], THUMB_CURL_FIST[1], k))


## Текущий сгиб пальцев (для тестов и отладки).
func finger_curl(i: int) -> float:
	return _curl[i] if i < _curl.size() else 0.0


## Высота щипка, углы указательного и большого пальцев. Захватываем
## шарик пешки, голову коня, обод ладьи, корону ферзя или крест короля.
const PIECE_GRIP := {
	ChessGame.PAWN: [0.52, Vector3(0.12, 0.96, 1.12), Vector2(1.70, -0.78)],
	ChessGame.KNIGHT: [0.72, Vector3(0.23, 0.99, 1.14), Vector2(1.71, -0.78)],
	ChessGame.BISHOP: [0.78, Vector3(0.12, 0.96, 1.12), Vector2(1.70, -0.78)],
	ChessGame.ROOK: [0.646, Vector3(-0.04, 0.78, 0.88), Vector2(1.91, -0.72)],
	ChessGame.QUEEN: [0.85, Vector3(0, 0.88, 1.05), Vector2(1.83, -0.76)],
	ChessGame.KING: [1.095, Vector3(0.25, 1.03, 1.15), Vector2(1.71, -0.78)],
}
var _piece_grips := {}


## Удлиняем ткань вдоль фаланги и сдвигаем следующий сустав на ту же
## длину. Толщина пальца, подушечка, ладонь и манжета остаются прежними.
class FingerLink:
	var mesh: Node3D
	var joint: Node3D
	var length: float
	var extension: float

	func _init(next: Node3D, factor: float) -> void:
		joint = next
		length = joint.position.z
		extension = factor
		var parent := joint.get_parent()
		mesh = parent.get_node(str(parent.name) + "M")

	func stretch(k: float) -> void:
		var factor := lerpf(1.0, extension, k)
		mesh.scale.z = factor
		joint.position.z = length * factor


var _stretch_links: Array[FingerLink] = []
var _extension := 0.0


func _stretch(k: float) -> void:
	if is_equal_approx(k, _extension):
		return
	_extension = k
	for link in _stretch_links:
		link.stretch(k)


## По реальным подушечкам модели строим ось щипка. Кисть поворачиваем
## так, чтобы обе точки касания были на одной высоте по сторонам фигуры.
func _measure_grips() -> void:
	_stretch_links = [
		FingerLink.new(_joints[0][1], 1.2),
		FingerLink.new(_joints[0][2], 1.43),
		FingerLink.new(_thumb[1], 1.7),
	]
	var side := -1.0 if is_left else 1.0
	_card_fingers(1.0, 0.0)
	var pinch := pinch_point()
	var pinch_axis := (to_local(thumb_tip()) - pinch).normalized()
	var palm := Basis(-side * Vector3.BACK, Vector3.DOWN, -side * Vector3.RIGHT)
	var align := Basis(Quaternion(pinch_axis, -side * Vector3.RIGHT))
	var card_basis := Basis(Vector3.BACK, side * 0.86) * palm * align
	card_grip = Transform3D(card_basis, -(card_basis * pinch))

	var forward := Vector3(0, 0.32, 0.95).normalized()
	var x := Vector3.RIGHT * side
	var target := Basis(Vector3.UP, -side * 0.13) * Basis(x, forward.cross(x), forward)
	for kind in PIECE_GRIP:
		wrap_piece(1.0, kind)
		var center := pinch_point()
		var axis := (to_local(index_tip()) - center).normalized()
		var normal := axis.cross(Vector3.UP).normalized() * side
		var frame := Basis(axis, normal.cross(axis), normal)
		var b := target * frame.transposed()
		_piece_grips[kind] = Transform3D(b, Vector3.UP * PIECE_GRIP[kind][0] - b * center)
	set_grip(0.0)


func grip_transform(piece_type: int) -> Transform3D:
	return _piece_grips[piece_type]


func _bend(i: int, angles: Vector3) -> void:
	var delta := angles - CURL_OPEN
	_curl[i] = delta.dot(Vector3.ONE) / (CURL_FIST - CURL_OPEN).dot(Vector3.ONE)
	for k in 3:
		var joint: Node3D = _joints[i][k]
		joint.basis = _rest[joint] * Basis(Vector3.RIGHT, angles[k])


## Углы модели в покое уже включают отведение и наклон большого пальца.
func _opposition(yaw: float, pitch: float, bend: float) -> void:
	_thumb[0].basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	_thumb[1].basis = _rest[_thumb[1]] * Basis(Vector3.RIGHT, bend)


func _tuck_fingers(k: float) -> void:
	_curl_finger(1, 0.86 * k)
	_curl_finger(2, 0.95 * k)


## Только указательный и большой движутся к фигуре.
func wrap_piece(k: float, kind: int) -> void:
	_stretch(1.0)
	var grip: Array = PIECE_GRIP[kind]
	_bend(0, REACH.lerp(grip[1], k))
	_tuck_fingers(1.0)
	var thumb := Vector2(2.1, -0.64).lerp(grip[2], k)
	_opposition(-0.2 * k, thumb.x, thumb.y)


func reach(k: float) -> void:
	_stretch(k)
	_bend(0, CURL_OPEN.lerp(REACH, k))
	_tuck_fingers(k)
	_opposition(lerpf(0.85, 0.0, k), lerpf(0.32, 2.1, k), lerpf(0.08, -0.64, k))


## Масштаб дужки «Наручников» на запястье: кольцо модели (внутренний
## радиус 0,2) — по толщине манжеты в точке Wrist.
const CUFF_SCALE := 1.12


func _local_in_model(n: Node3D) -> Vector3:
	var t := Transform3D.IDENTITY
	var x: Node = n
	while x != null and x != _model:
		t = (x as Node3D).transform * t
		x = x.get_parent()
	return t.origin


## Точка хвата предмета в координатах перчатки: центр рукояти в сжатом
## кулаке (точка Hold модели). Оси: +Y — к большому пальцу (вдоль рукояти
## к рабочему концу), +X — вниз от ладони (рабочее направление предмета),
## Z = X × Y.
func hold_transform() -> Transform3D:
	var side := 1.0 if is_left else -1.0
	return Transform3D(Basis(Vector3(0, -1, 0), Vector3(side, 0, 0), Vector3(0, 0, side)), _hold_origin)


## Точка запястья для дужки «Наручников»: середина раструба манжеты, ось
## кольца — вдоль руки (+Z), +X — к другой перчатке (туда смотрит замок с
## ушком для цепи).
func wrist_transform() -> Transform3D:
	var inward := 1.0 if is_left else -1.0
	var x := Vector3(inward, 0, 0)
	var y := Vector3(0, 0, 1)
	return Transform3D(Basis(x, y, x.cross(y)), _wrist_origin)


var _hold_origin := Vector3(0, 0.0, -0.32)
var _wrist_origin := Vector3(0, 0.2, -1.01)


## Дужка «Наручников» на запястье (цепь между перчатками рисует main).
## snap — защёлкнуть с анимацией челюсти.
func set_cuffed(on: bool, snap := false) -> void:
	if on and _shackle == null:
		var cuff := ItemProp.make(ChaosGame.Item.CUFFS)
		cuff.name = "Shackle"
		cuff.model.keep_only(["CuffL"])
		var wrist := cuff.model.marker_transform("CuffWristL")
		cuff.transform = wrist_transform() * Transform3D(Basis.from_scale(Vector3.ONE * CUFF_SCALE * MODEL_SCALE), Vector3.ZERO) * wrist.affine_inverse()
		add_child(cuff)
		_shackle = cuff
		if snap:
			cuff.snap_shut()
	elif not on and _shackle != null:
		_shackle.queue_free()
		_shackle = null


func is_cuffed() -> bool:
	return _shackle != null


## Мировая точка, к которой крепится цепь «Наручников»: ушко замка дужки
## (без дужки — запястье).
func wrist_position() -> Vector3:
	if _shackle != null:
		return (_shackle as ItemProp).global_marker("ChainL")
	return to_global(_wrist_origin)


func set_thinking(on: bool) -> void:
	thinking = on
	_think_time = 0.0
	if not on:
		set_grip(0.0)


## Свечение в глубине полой манжеты: ярче, когда перчатка действует.
func set_glow(on: bool) -> void:
	if _glow:
		_glow.light_energy = 0.35 if on else 0.12
	if _glow_mat:
		_glow_mat.emission_energy_multiplier = 1.1 if on else 0.55


func _build() -> void:
	_hand = Node3D.new()
	_hand.name = "Hand"
	_hand.position = HAND_OFFSET
	add_child(_hand)
	_model = MODEL.instantiate() as Node3D
	_model.name = "Model"
	_model.scale = Vector3(-MODEL_SCALE if not is_left else MODEL_SCALE, MODEL_SCALE, MODEL_SCALE)
	_hand.add_child(_model)
	_joints.clear()
	for i in 3:
		var j: Array[Node3D] = []
		for k in 3:
			var n := _model.find_child("Finger%d_%d" % [i, k + 1], true, false) as Node3D
			if n != null:
				j.append(n)
				_rest[n] = n.basis
		_joints.append(j)
	_thumb.clear()
	for k in 2:
		var n := _model.find_child("Thumb_%d" % (k + 1), true, false) as Node3D
		if n != null:
			_thumb.append(n)
			_rest[n] = n.basis
	_tune_materials()
	var hand_tf := Transform3D(Basis.IDENTITY, HAND_OFFSET) * _model.transform
	_hold_origin = hand_tf * _local_in_model(_model.find_child("Hold", true, false) as Node3D)
	_wrist_origin = hand_tf * _local_in_model(_model.find_child("Wrist", true, false) as Node3D)

	_glow = OmniLight3D.new()
	_glow.name = "CuffGlowLight"
	_glow.light_color = Color(0.45, 0.8, 0.95)
	_glow.light_energy = 0.12
	_glow.omni_range = 0.8
	_glow.omni_attenuation = 1.6
	var g := _model.find_child("Glow", true, false) as Node3D
	_glow.position = hand_tf * _local_in_model(g) if g else Vector3(0, 0.2, -0.9)
	add_child(_glow)
	set_glow(false)
	set_grip(0.0)


## Материалы glb: мягкий контур, чтобы светлая ткань и тёмная манжета
## читались на тёмном столе; свечение в манжете — без теней и тумана.
func _tune_materials() -> void:
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null:
				continue
			if m.name.begins_with("CuffGlow"):
				if _glow_mat == null:
					_glow_mat = mat.duplicate() as StandardMaterial3D
					_glow_mat.albedo_color = Color(0.02, 0.05, 0.07)
					_glow_mat.emission_enabled = true
					_glow_mat.emission = Color(0.25, 0.7, 0.85)
				m.set_surface_override_material(s, _glow_mat)
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				continue
			# Ткань: тёплое «присутствие» (запечённое свечение цветом
			# поверхности), чтобы перчатка оставалась кремовой и вдали от лампы.
			# Холодный свет архива и фиолетовая аура делают ткань серой: тёплый
			# оттенок ткани и чуть сильнее её «присутствие».
			if not String(mat.resource_name).begins_with("Cuff"):
				mat.albedo_color = Color(1.0, 0.9, 0.74)
				mat.emission_energy_multiplier = 2.6
			if not mat.rim_enabled:
				mat.rim_enabled = true
				mat.rim = 0.35
				mat.rim_tint = 0.6
