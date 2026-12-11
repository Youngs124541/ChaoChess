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
const CURL_FIST := [1.42, 1.5, 1.15]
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
	for i in _joints.size():
		_curl_finger(i, amount)
	_curl_thumb(amount)


func set_pose(p: int) -> void:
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
			pinch(1.0)
		_:
			set_grip(0.0)


const REACH := Vector3(-0.22, 0.18, 0.15)


func pinch(k: float) -> void:
	_curl[0] = 0.72 * k
	_bend(0, CURL_OPEN.lerp(Vector3(1.02, 1.14, 0.6), k))
	_curl_finger(1, 0.55 * k)
	_curl_finger(2, 0.72 * k)
	_opposition(lerpf(0.85, 1.13, k), lerpf(0.32, 0.70, k), lerpf(0.08, 0.55, k))


func index_tip() -> Vector3:
	var index: Node3D = _joints[0][2]
	return index.to_global(Vector3(0, 0, 0.125))


## Точка между кончиками большого и указательного пальцев (координаты
## перчатки) — сюда ложится угол показываемой карты.
func pinch_point() -> Vector3:
	var a := index_tip()
	var b := _thumb[1].to_global(Vector3(0, 0, 0.135))
	return to_local((a + b) * 0.5)


## Сгиб пальца i: k = 0 — раскрыт, 1 — кулак (продолжается за пределы).
func _curl_finger(i: int, k: float) -> void:
	if i >= _joints.size():
		return
	_curl[i] = k
	var j: Array = _joints[i]
	for n in j.size():
		var a := lerpf(CURL_OPEN[n], CURL_FIST[n], k)
		var node: Node3D = j[n]
		node.basis = _rest[node] * Basis(Vector3.RIGHT, a)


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


## Высота средней костяшки, отступ от центра к тылу фигуры,
## сгиб трёх фаланг. Конь оставляет место гриве, ладья — зубцам.
const PIECE_GRIP := {
	ChessGame.PAWN: [0.46, 0.26, Vector3(0.09, 0.84, 0.76)],
	ChessGame.KNIGHT: [0.53, 0.31, Vector3(0.21, 0.81, 0.68)],
	ChessGame.BISHOP: [0.56, 0.26, Vector3(0.10, 0.86, 0.78)],
	ChessGame.ROOK: [0.52, 0.36, Vector3(0.12, 0.60, 0.55)],
	ChessGame.QUEEN: [0.54, 0.29, Vector3(0.14, 0.77, 0.68)],
	ChessGame.KING: [0.60, 0.30, Vector3(0.15, 0.76, 0.68)],
}


func grip_transform(piece_type: int) -> Transform3D:
	var g: Array = PIECE_GRIP[piece_type]
	var side := 1.0 if is_left else -1.0
	var tilt := 0.15
	var d := Vector3(side * cos(tilt), -sin(tilt), 0)
	var b := Basis(Vector3.FORWARD.cross(d), Vector3.FORWARD, d)
	var knuckle: Vector3 = HAND_OFFSET + _joints[1][0].position * MODEL_SCALE
	var pivot := Vector3(-side * 0.065, g[0], -g[1])
	return Transform3D(b, pivot - b * knuckle).rotated(Vector3.UP, -side * 0.28)


func _bend(i: int, angles: Vector3) -> void:
	for k in 3:
		var joint: Node3D = _joints[i][k]
		joint.basis = _rest[joint] * Basis(Vector3.RIGHT, angles[k])


## Углы модели в покое уже включают отведение и наклон большого пальца.
func _opposition(yaw: float, pitch: float, bend: float) -> void:
	_thumb[0].basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	_thumb[1].basis = _rest[_thumb[1]] * Basis(Vector3.RIGHT, bend)


## k = 0 — раскрытая кисть, k = 1 — контакт без пружинного перехлёста.
func wrap_piece(k: float, kind: int) -> void:
	var angles: Vector3 = PIECE_GRIP[kind][2]
	for i in 3:
		var target := angles
		if i == 0:
			target.x -= 0.09 if kind != ChessGame.ROOK else 0.02
			target.y -= 0.20 if kind != ChessGame.ROOK else 0.04
			target.z -= 0.13
		elif i == 2 and kind in [ChessGame.QUEEN, ChessGame.KING]:
			target.x -= 0.16
		_curl[i] = lerpf(-0.2, (target.x + target.y + target.z) / 4.07, k)
		_bend(i, REACH.lerp(target, k))
	var pitch := 1.68 if kind == ChessGame.ROOK else 1.54
	_opposition(lerpf(0.62, 0.04, k), lerpf(0.85, pitch, k), lerpf(0.15, -0.38, k))


## Переход из расслабленной ладони к раскрытому хвату без скачка большого пальца.
func reach(k: float) -> void:
	for i in 3:
		_curl[i] = -0.2 * k
		_bend(i, CURL_OPEN.lerp(REACH, k))
	_opposition(lerpf(0.85, 0.62, k), lerpf(0.32, 0.85, k), lerpf(0.08, 0.15, k))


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
