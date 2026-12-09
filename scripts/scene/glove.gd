class_name Glove
extends Node3D
## Мультяшная парящая перчатка из простых форм. В покое покачивается у
## дальнего края стола; во время хода ею управляет Tween из main.gd.
## Начало координат — точка хвата между пальцами.

## Позы пальцев: OPEN — раскрытая ладонь, FIST — кулак (удар), POINT —
## указательный палец к цели, SHOW — ладонь вверх с предметом.
enum Pose { OPEN, FIST, POINT, SHOW }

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
var _fingers: Array[Node3D] = []
var _thumb: Node3D
var _hand: Node3D
var _glow: OmniLight3D
var _shackle: Node3D
var pose := Pose.OPEN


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
	if idle:
		var bob := sin(_time * bob_speed) * bob_amplitude
		position = rest_position + Vector3(0, bob, 0)
		rotation = rest_rotation + Vector3(sin(_time * bob_speed * 0.5) * 0.05, 0, sin(_time * bob_speed * 0.7) * 0.06)
		if thinking:
			position += Vector3(0, 0.25, 0.35)
			rotation.x += 0.25
			for i in _fingers.size():
				_fingers[i].rotation.x = 0.15 + maxf(0.0, sin(_time * 9.0 - i * 0.9)) * 0.7


## 0 — раскрытая ладонь, 1 — пальцы сжаты вокруг фигуры.
func set_grip(amount: float) -> void:
	for i in _fingers.size():
		_fingers[i].rotation.x = lerpf(0.15, 1.25, amount)
	if _thumb:
		_thumb.rotation.y = lerpf(0.9, 0.25, amount) * (1.0 if is_left else -1.0)


func set_pose(p: int) -> void:
	pose = p
	match p:
		Pose.FIST:
			set_grip(1.0)
		Pose.POINT:
			set_grip(1.0)
			# Внешний палец выпрямлен и указывает вперёд.
			var tip := _fingers[0] if is_left else _fingers[_fingers.size() - 1]
			tip.rotation.x = -0.05
		Pose.SHOW:
			set_grip(0.35)
		_:
			set_grip(0.0)


## Масштаб дужки «Наручников» на запястье: кольцо модели (0,2 м) — по
## толщине запястья перчатки.
const CUFF_SCALE := 1.5


## Точка хвата предмета в координатах перчатки: внутри сжатого кулака, под
## ладонью. Оси: +Y — к большому пальцу (вдоль рукояти к рабочему концу),
## +X — вниз от ладони (рабочее направление предмета), Z = X × Y.
func hold_transform() -> Transform3D:
	var side := 1.0 if is_left else -1.0
	return Transform3D(Basis(Vector3(0, -1, 0), Vector3(side, 0, 0), Vector3(0, 0, side)), Vector3(0, 0.01, -0.33))


## Точка запястья для дужки «Наручников»: ось кольца — вдоль руки (+Z),
## +X — к другой перчатке (туда смотрит замок с ушком для цепи).
func wrist_transform() -> Transform3D:
	var inward := 1.0 if is_left else -1.0
	var x := Vector3(inward, 0, 0)
	var y := Vector3(0, 0, 1)
	return Transform3D(Basis(x, y, x.cross(y)), Vector3(0, 0.24, -0.85))


## Дужка «Наручников» на запястье (цепь между перчатками рисует main).
## snap — защёлкнуть с анимацией челюсти.
func set_cuffed(on: bool, snap := false) -> void:
	if on and _shackle == null:
		var cuff := ItemProp.make(ChaosGame.Item.CUFFS)
		cuff.name = "Shackle"
		cuff.model.keep_only(["CuffL"])
		var wrist := cuff.model.marker_transform("CuffWristL")
		cuff.transform = wrist_transform() * Transform3D(Basis.from_scale(Vector3.ONE * CUFF_SCALE), Vector3.ZERO) * wrist.affine_inverse()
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
	if _hand == null:
		return global_position
	return _hand.to_global(Vector3(0, -0.15, -0.5))


func set_thinking(on: bool) -> void:
	thinking = on
	if not on:
		set_grip(0.0)


func set_glow(on: bool) -> void:
	if _glow:
		_glow.light_energy = 1.4 if on else 0.6


func _build() -> void:
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.98, 0.97, 0.93)
	white.roughness = 0.6
	white.rim_enabled = true
	white.rim = 0.4
	white.emission_enabled = true
	white.emission = Color(0.9, 0.88, 1.0)
	white.emission_energy_multiplier = 0.18
	var ink := StandardMaterial3D.new()
	ink.albedo_color = Color(0.08, 0.06, 0.1)

	# Рука смотрит пальцами к игроку (+Z) и ладонью вниз.
	_hand = Node3D.new()
	_hand.name = "Hand"
	_hand.position = Vector3(0, 0.22, -0.55)
	add_child(_hand)

	var palm := _mesh(_hand, _sphere(0.5), Vector3.ZERO, white)
	palm.scale = Vector3(0.62, 0.34, 0.7)
	# Три тёмные полосы на тыльной стороне — классика старой анимации.
	for i in 3:
		var line := _mesh(_hand, _box(Vector3(0.035, 0.02, 0.32)), Vector3((i - 1) * 0.1, 0.165, -0.02), ink)
		line.rotation.x = 0.08

	for i in 3:
		var pivot := Node3D.new()
		pivot.position = Vector3((i - 1) * 0.15, -0.02, 0.28)
		_hand.add_child(pivot)
		var f := _mesh(pivot, _capsule(0.085, 0.46), Vector3(0, 0, 0.2), white)
		f.rotation.x = PI / 2.0
		_fingers.append(pivot)

	_thumb = Node3D.new()
	var side := 1.0 if is_left else -1.0
	_thumb.position = Vector3(0.27 * side, -0.04, 0.05)
	_hand.add_child(_thumb)
	var th := _mesh(_thumb, _capsule(0.085, 0.36), Vector3(0.14 * side, 0, 0.06), white)
	th.rotation = Vector3(PI / 2.0, 0, -0.9 * side)

	# Раструб манжеты.
	var cuff := _mesh(_hand, _cyl(0.27, 0.38, 0.32), Vector3(0, 0.02, -0.42), white)
	cuff.rotation.x = PI / 2.0
	var rim := _mesh(_hand, _torus(0.33, 0.42), Vector3(0, 0.02, -0.58), white)
	rim.rotation.x = PI / 2.0

	_glow = OmniLight3D.new()
	_glow.light_color = Color(0.6, 0.45, 1.0)
	_glow.light_energy = 0.6
	_glow.omni_range = 2.2
	_glow.position = Vector3(0, -0.3, -0.4)
	_hand.add_child(_glow)
	set_grip(0.0)


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	return m


func _capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	return m


func _box(s: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = s
	return m


func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	return m


func _torus(inner: float, outer: float) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	return m
