class_name ItemModel
extends Node3D
## Корень сцены объёмного предмета (scenes/items/<имя>.tscn): модель из
## Blender (дочерний узел Model — экспорт assets/items/<имя>.glb) и точки
## Marker3D, по которым игра держит и применяет предмет.
##
## Соглашения о точках (координаты — в сцене предмета):
##  * Grip — хват перчатки. Ось +Y — вдоль рукояти к рабочему концу,
##    ось +X — рабочее направление (куда бьёт боёк, где низ подвешенной чаши).
##    Перчатка совмещает Grip со своей точкой хвата (Glove.hold_transform).
##  * GripRight — необязательный хват для правой перчатки, если предмет
##    не должен зеркалиться вместе с ней (чаша обращена к игроку обеими руками).
##  * Strike — точка контакта (центр ударной грани «Молотка»).
##  * BowlCenter — место действия «Пепельницы» (вершина горки пепла).
##  * CuffWristL / CuffWristR — центры колец «Наручников» (ось кольца — +Y,
##    +X — к цепи),
##    ChainL / ChainR — ушки, к которым крепится цепь.

## Мягкий контур, чтобы тёмный металл и камень читались на тёмном столе.
@export var rim := 0.45
@export var rim_tint := 0.55
## Угол раскрытия поворотных частей (узлы *_Hinge, вращение вокруг Y).
@export var open_angle := -1.75

var kind := -1
var _hinges: Array[Node3D] = []
## Материалы с контуром общие для всех копий предмета.
static var _tuned := {}


## Тлеющие части (узлы с именем на «AshHeap»): свечение мерцает.
var _smoulder: Array[StandardMaterial3D] = []
var _time := 0.0


func _ready() -> void:
	for n in find_children("*_Hinge", "Node3D", true, false):
		_hinges.append(n)
	_tune_materials()
	for n in find_children("AshHeap*", "MeshInstance3D", true, false):
		var m := n as MeshInstance3D
		for i in m.mesh.get_surface_count():
			var mat := m.get_surface_override_material(i) as StandardMaterial3D
			if mat != null:
				mat = mat.duplicate() as StandardMaterial3D
				m.set_surface_override_material(i, mat)
				_smoulder.append(mat)
	_time = randf() * 10.0
	set_process(not _smoulder.is_empty())


func _process(delta: float) -> void:
	_time += delta
	# Медленное неровное дыхание углей.
	var k := 1.0 + 0.35 * sin(_time * 2.3) + 0.2 * sin(_time * 5.7 + 1.3)
	for mat in _smoulder:
		mat.emission_energy_multiplier = k


func marker(marker_name: String) -> Node3D:
	return find_child(marker_name, true, false) as Node3D


func has_marker(marker_name: String) -> bool:
	return marker(marker_name) != null


## Положение точки в координатах сцены предмета.
func marker_transform(marker_name: String) -> Transform3D:
	var m := marker(marker_name)
	if m == null:
		return Transform3D.IDENTITY
	var t := Transform3D.IDENTITY
	var n: Node = m
	while n != null and n != self:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


## Хват для перчатки: правая перчатка берёт GripRight, если он есть.
func grip_transform(right := false) -> Transform3D:
	if right and has_marker("GripRight"):
		return marker_transform("GripRight")
	return marker_transform("Grip")


## 0 — всё закрыто (дужки защёлкнуты), 1 — раскрыто.
func set_open(amount: float) -> void:
	for h in _hinges:
		h.rotation.y = open_angle * amount


func hinge_count() -> int:
	return _hinges.size()


## Прячет части, чьи имена начинаются с любого из префиксов (одна дужка
## «Наручников» на запястье перчатки — без второй и без цепи).
func keep_only(prefixes: Array) -> void:
	var model := get_node_or_null("Model")
	if model == null:
		return
	for c in model.get_children():
		var keep := false
		for p in prefixes:
			if String(c.name).begins_with(p):
				keep = true
		(c as Node3D).visible = keep


## Габарит видимых сеток в координатах узла space (по умолчанию — сцены).
func mesh_aabb(space: Node3D = null) -> AABB:
	var ref := space if space != null else self
	var out := AABB()
	var first := true
	for mi in find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.is_visible_in_tree() and m.is_inside_tree():
			continue
		var xf := _relative(m, ref)
		var b := xf * m.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


func _relative(n: Node3D, ref: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != ref:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	if cur == ref:
		return t
	# ref — не предок: через мировые координаты.
	return ref.global_transform.affine_inverse() * n.global_transform


func _tune_materials() -> void:
	for mi in find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for i in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(i) as StandardMaterial3D
			if src == null:
				continue
			var key := "%d|%.2f|%.2f" % [src.get_instance_id(), rim, rim_tint]
			if not _tuned.has(key):
				var mat := src.duplicate() as StandardMaterial3D
				mat.rim_enabled = true
				mat.rim = rim
				mat.rim_tint = rim_tint
				_tuned[key] = mat
			m.set_surface_override_material(i, _tuned[key])
