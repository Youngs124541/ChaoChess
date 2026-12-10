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
const CURL_OPEN := [0.1, 0.08, 0.05]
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
	var bob := sin(_time * bob_speed) * bob_amplitude
	position = rest_position + Vector3(0, bob, 0)
	rotation = rest_rotation + Vector3(sin(_time * bob_speed * 0.5) * 0.05, 0, sin(_time * bob_speed * 0.7) * 0.06)
	if thinking:
		# Раздумье: перчатка склоняется к доске, пальцы коротко перебирают
		# по очереди (от мизинца к указательному), большой палец постукивает.
		position += Vector3(0, 0.25, 0.35)
		rotation.x += 0.25
		for i in _joints.size():
			var k := i if is_left else _joints.size() - 1 - i
			_curl_finger(i, 0.12 + maxf(0.0, sin(_time * 9.0 - k * 0.9)) * 0.55)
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
			# Щепоть: указательный и большой сходятся, остальные поджаты.
			_curl_finger(0, 0.9)
			# Остальные веером: мультяшное «ой, смотрите».
			for i in range(1, _joints.size()):
				_curl_finger(i, 0.3 + 0.12 * i)
			_curl_thumb(0.45)
		_:
			set_grip(0.0)


## Точка между кончиками большого и указательного пальцев (координаты
## перчатки) — сюда ложится угол показываемой карты.
func pinch_point() -> Vector3:
	var tips: Array[Vector3] = []
	for pair in [["Finger0_3", 0.15], ["Thumb_2", 0.16]]:
		var n := _model.find_child(pair[0], true, false) as Node3D
		if n == null:
			return Vector3(0, 0, 0.3)
		tips.append(to_local(n.global_transform * Vector3(0, 0, float(pair[1]))))
	return (tips[0] + tips[1]) / 2.0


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


## Хват фигуры при переносе: кисть за фигурой, ладонь к игроку, пальцы
## идут вбок и чуть вниз и обхватывают шею фигуры спереди (плоскость сгиба
## почти горизонтальна, как у руки, взявшей бутылку). Голова и основание
## фигуры остаются видны со штатной камеры.
## Вид фигуры → [высота хвата над основанием, радиус фигуры на этой высоте].
const PIECE_GRIP := {1: [0.4, 0.15], 2: [0.46, 0.2], 3: [0.54, 0.13], 4: [0.48, 0.22], 5: [0.6, 0.14], 6: [0.64, 0.15]}
## Наклон пальцев вниз от горизонтали (рад).
const GRIP_TILT := 0.6
## Средний палец: костяшка в координатах перчатки и длина пальца (по
## суставам, с кончиком). Согнутый палец лежит примерно по дуге окружности:
## радиус R = длина / суммарный угол сгиба, центр — под костяшкой на R.
const KNUCKLE := Vector3(0, 0.2, -0.25)
const FINGER_LEN := 0.52
## Толщина пальца от оси до поверхности ткани.
const FINGER_R := 0.085


## Радиус оси пальцев, чтобы ткань легла на фигуру радиуса r.
static func _wrap_radius(r: float) -> float:
	return r + FINGER_R


func _grip_basis() -> Basis:
	var side := 1.0 if is_left else -1.0
	var d := Vector3(side * cos(GRIP_TILT), -sin(GRIP_TILT), 0)
	var y := Vector3(0, 0, -1)
	return Basis(y.cross(d), y, d)


## Положение перчатки относительно основания фигуры вида piece_type в
## момент хвата (без поворота фигуры).
func grip_transform(piece_type: int) -> Transform3D:
	var g: Array = PIECE_GRIP.get(piece_type, [0.45, 0.18])
	var b := _grip_basis()
	var c := KNUCKLE + Vector3(0, -_wrap_radius(float(g[1])), 0.03)
	return Transform3D(b, Vector3(0, float(g[0]), 0) - b * c)


## Сгиб пальцев, при котором они ложатся на фигуру вида piece_type.
func grip_curl(piece_type: int) -> float:
	var g: Array = PIECE_GRIP.get(piece_type, [0.45, 0.18])
	var open_sum := 0.0
	var fist_sum := 0.0
	for i in 3:
		open_sum += CURL_OPEN[i]
		fist_sum += CURL_FIST[i]
	var turn := FINGER_LEN / _wrap_radius(float(g[1]))
	return clampf((turn - open_sum) / (fist_sum - open_sum), 0.25, 0.9)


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
