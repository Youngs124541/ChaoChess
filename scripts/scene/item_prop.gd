class_name ItemProp
extends Node3D
## Объёмный предмет-помощник в игре: обёртка вокруг модели из каталога
## (ItemCatalog → scenes/items/*.tscn → assets/items/*.glb).
##
## Два вида привязки:
##  * make(kind) — начало координат совпадает с началом модели (дно чаши,
##    торец рукояти, центр цепи); так предмет лежит на подносе;
##  * make_held(kind) — начало координат в точке хвата Grip с её осями:
##    +Y вдоль рукояти к рабочему концу, +X — рабочее направление.
##    Перчатка ставит такой предмет прямо в свою точку хвата.

var kind := -1
var model: ItemModel
var held := false


static func make(p_kind: int) -> ItemProp:
	var p := ItemProp.new()
	p.kind = p_kind
	p.name = ItemCatalog.entry(p_kind)["name"]
	p.model = ItemCatalog.instantiate(p_kind)
	p.model.name = "Model"
	p.add_child(p.model)
	return p


## Предмет, взятый за хват. right — для правой перчатки (GripRight).
static func make_held(p_kind: int, right := false) -> ItemProp:
	var p := make(p_kind)
	p.held = true
	p.model.transform = p.model.grip_transform(right).affine_inverse()
	return p


## Точка модели в координатах этого узла (с учётом привязки).
func local_marker(marker_name: String) -> Vector3:
	return (model.transform * model.marker_transform(marker_name)).origin


static var _held_markers := {}


## Точка модели вида kind в координатах предмета, взятого за хват
## (без создания узлов на каждый вызов).
static func held_marker(p_kind: int, marker_name: String, right := false) -> Vector3:
	var key := "%d|%s|%s" % [p_kind, marker_name, right]
	if not _held_markers.has(key):
		var m := ItemCatalog.instantiate(p_kind)
		_held_markers[key] = (m.grip_transform(right).affine_inverse() * m.marker_transform(marker_name)).origin
		m.free()
	return _held_markers[key]


func global_marker(marker_name: String) -> Vector3:
	return to_global(local_marker(marker_name))


## Кладёт модель на плоскость y = 0 этого узла: поворот rot, по центру XZ.
func rest_on_plane(rot: Vector3) -> void:
	model.transform = Transform3D(Basis.from_euler(rot), Vector3.ZERO)
	var box := model.mesh_aabb(self)
	var c := box.get_center()
	model.position -= Vector3(c.x, box.position.y, c.z)


func set_open(amount: float) -> void:
	model.set_open(amount)


## «Наручники»: защёлкнуть дужки (раскрыты → закрыты) за time секунд.
func snap_shut(time := 0.16) -> void:
	set_open(0.85)
	var t := create_tween()
	t.tween_method(set_open, 0.85, 0.0, time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)


static var _link_mesh: Mesh = null
static var _link_material: Material = null


## Звено из модели «Наручников» (для цепи между перчатками).
static func _link_proto() -> void:
	if _link_mesh != null:
		return
	var m := ItemCatalog.instantiate(ChaosGame.Item.CUFFS)
	var link := m.find_child("Link0", true, false) as MeshInstance3D
	if link != null:
		_link_mesh = link.mesh
		var src := link.mesh.surface_get_material(0) as StandardMaterial3D
		if src != null:
			var mat := src.duplicate() as StandardMaterial3D
			mat.rim_enabled = true
			mat.rim = 0.35
			mat.rim_tint = 0.55
			_link_material = mat
	m.free()
	if _link_mesh == null:
		var tm := TorusMesh.new()
		tm.inner_radius = 0.035
		tm.outer_radius = 0.066
		_link_mesh = tm


## Длина звена модели вдоль цепи (м) и шаг сцепления.
const LINK_LENGTH := 0.177
const LINK_PITCH := 0.108


## Цепь между запястьями перчаток. Звенья раскладывает stretch_chain.
static func make_chain() -> Node3D:
	_link_proto()
	var root := Node3D.new()
	root.name = "GloveChain"
	for i in 26:
		var l := MeshInstance3D.new()
		l.mesh = _link_mesh
		if _link_material != null:
			l.material_override = _link_material
		l.name = "Link%d" % i
		root.add_child(l)
	return root


## Раскладывает звенья цепи между точками a и b с провисом. Звенья
## чередуют плоскость и масштабируются так, чтобы соседние сцеплялись.
static func stretch_chain(chain: Node3D, a: Vector3, b: Vector3) -> void:
	var n := chain.get_child_count()
	var d := b - a
	# Длинная цепь между перчатками провисает ниже их запястий — её видно
	# над дальним краем доски, а не за верхней панелью.
	var sag := clampf(d.length() * 0.24, 0.3, 1.6)
	var pts: Array[Vector3] = []
	for i in n + 1:
		var t := float(i) / n
		pts.append(a.lerp(b, t) - Vector3(0, sin(t * PI) * sag, 0))
	for i in n:
		var p0 := pts[i]
		var p1 := pts[i + 1]
		var seg := p1 - p0
		var seg_len := seg.length()
		var link := chain.get_child(i) as Node3D
		var x := seg.normalized() if seg_len > 0.001 else Vector3.RIGHT
		var up := Vector3.UP if absf(x.dot(Vector3.UP)) < 0.95 else Vector3.FORWARD
		var z := x.cross(up).normalized()
		var y := z.cross(x).normalized()
		var lb := Basis(x, y, z)
		# Звено модели лежит в плоскости XZ (ось кольца — Y); каждое второе
		# поворачиваем на 90° вокруг оси цепи.
		if i % 2 == 1:
			lb = lb * Basis(Vector3.RIGHT, PI / 2.0)
		var s := clampf(seg_len / LINK_PITCH, 0.8, 4.0)
		link.transform = Transform3D(lb * Basis.from_scale(Vector3.ONE * s), (p0 + p1) / 2.0)
