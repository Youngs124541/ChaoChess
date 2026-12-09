class_name ItemProp
extends Node3D
## Объёмный предмет-помощник: мультяшная киянка или пепельница с сигаретой.
## Начало координат «Молотка» — низ рукояти (точка хвата), удар — поворот
## вокруг X. Пепельница стоит на своём дне.

var kind := -1


static func make(p_kind: int) -> ItemProp:
	var p := ItemProp.new()
	p.kind = p_kind
	p.name = {ChaosGame.Item.HAMMER: "Hammer", ChaosGame.Item.ASHTRAY: "Ashtray", ChaosGame.Item.CUFFS: "Cuffs"}.get(p_kind, "Item")
	p._build()
	return p


func _build() -> void:
	match kind:
		ChaosGame.Item.HAMMER: _build_hammer()
		ChaosGame.Item.CUFFS: _build_cuffs()
		_: _build_ashtray()


static func _iron() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.78, 0.64, 0.4)
	m.metallic = 0.35
	m.roughness = 0.3
	m.rim_enabled = true
	m.rim = 0.4
	m.emission_enabled = true
	m.emission = Color(0.5, 0.36, 0.16)
	m.emission_energy_multiplier = 0.25
	return m


static func _link(r: float, t: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = r - t
	tm.outer_radius = r
	tm.rings = 16
	tm.ring_segments = 8
	mi.mesh = tm
	return mi


## «Наручники»: два потемневших латунных браслета на короткой цепи.
func _build_cuffs() -> void:
	var iron := _iron()
	for side in [-1.0, 1.0]:
		var cuff := _link(0.24, 0.07)
		cuff.material_override = iron
		cuff.position = Vector3(side * 0.36, 0.0, 0)
		cuff.rotation.x = PI / 2.0
		add_child(cuff)
		var lock := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.12, 0.1, 0.14)
		lock.mesh = lm
		lock.material_override = iron
		lock.position = Vector3(side * 0.13, 0.0, 0)
		add_child(lock)
	for i in 2:
		var l := _link(0.06, 0.022)
		l.material_override = iron
		l.position = Vector3(-0.035 + i * 0.07, 0.0, 0)
		l.rotation = Vector3(PI / 2.0 if i % 2 == 0 else 0.0, 0, 0)
		add_child(l)


## Цепь между запястьями перчаток. Звенья раскладываются stretch_chain.
static func make_chain() -> Node3D:
	var root := Node3D.new()
	root.name = "GloveChain"
	var iron := _iron()
	for i in 26:
		var l := _link(0.12, 0.035)
		l.material_override = iron
		l.name = "Link%d" % i
		root.add_child(l)
	return root


## Раскладывает звенья цепи между точками a и b с провисом.
static func stretch_chain(chain: Node3D, a: Vector3, b: Vector3) -> void:
	var n := chain.get_child_count()
	var d := (b - a)
	# Длинная цепь между перчатками провисает ниже их запястий — её видно
	# над дальним краем доски, а не за верхней панелью.
	var sag := clampf(d.length() * 0.24, 0.3, 1.6)
	for i in n:
		var t := (i + 0.5) / n
		var link := chain.get_child(i) as Node3D
		link.position = a.lerp(b, t) - Vector3(0, sin(t * PI) * sag, 0)
		var tangent := (b - a).normalized()
		link.basis = Basis.looking_at(tangent if tangent.length() > 0.01 else Vector3.FORWARD, Vector3.UP)
		link.rotate_object_local(Vector3.FORWARD, PI / 2.0 if i % 2 == 0 else 0.0)
		link.rotate_object_local(Vector3.RIGHT, PI / 2.0)


func _build_hammer() -> void:
	var wood := _mat(Color(0.62, 0.38, 0.2), 0.7)
	var head_mat := _mat(Color(0.95, 0.42, 0.16), 0.45)
	head_mat.emission_enabled = true
	head_mat.emission = Color(1.0, 0.45, 0.15)
	head_mat.emission_energy_multiplier = 0.25
	var cap := _mat(Color(1.0, 0.88, 0.6), 0.4)
	var handle := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.055
	hm.bottom_radius = 0.07
	hm.height = 0.85
	handle.mesh = hm
	handle.material_override = wood
	handle.position = Vector3(0, 0.425, 0)
	add_child(handle)
	var head := MeshInstance3D.new()
	head.name = "Head"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.19
	cm.bottom_radius = 0.19
	cm.height = 0.52
	head.mesh = cm
	head.material_override = head_mat
	head.position = Vector3(0, 0.92, 0)
	head.rotation.z = PI / 2.0
	add_child(head)
	for side in [-1.0, 1.0]:
		var ring := MeshInstance3D.new()
		var rm := CylinderMesh.new()
		rm.top_radius = 0.2
		rm.bottom_radius = 0.2
		rm.height = 0.06
		ring.mesh = rm
		ring.material_override = cap
		ring.position = Vector3(side * 0.25, 0.92, 0)
		ring.rotation.z = PI / 2.0
		add_child(ring)


func _build_ashtray() -> void:
	var glass := _mat(Color(0.45, 0.38, 0.62), 0.2)
	glass.metallic = 0.3
	var dish := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 0.42
	dm.bottom_radius = 0.34
	dm.height = 0.16
	dish.mesh = dm
	dish.material_override = glass
	dish.position = Vector3(0, 0.08, 0)
	add_child(dish)
	var ash := MeshInstance3D.new()
	var am := CylinderMesh.new()
	am.top_radius = 0.32
	am.bottom_radius = 0.32
	am.height = 0.02
	ash.mesh = am
	ash.material_override = _mat(Color(0.38, 0.36, 0.4), 0.95)
	ash.position = Vector3(0, 0.165, 0)
	add_child(ash)
	var cig := MeshInstance3D.new()
	var cgm := CylinderMesh.new()
	cgm.top_radius = 0.035
	cgm.bottom_radius = 0.035
	cgm.height = 0.5
	cig.mesh = cgm
	cig.material_override = _mat(Color(0.96, 0.95, 0.9), 0.8)
	cig.position = Vector3(0.18, 0.24, 0.05)
	cig.rotation = Vector3(0, 0.4, PI / 2.0 - 0.25)
	add_child(cig)
	var ember := MeshInstance3D.new()
	ember.name = "Ember"
	var em := SphereMesh.new()
	em.radius = 0.045
	em.height = 0.09
	ember.mesh = em
	var em_mat := _mat(Color(1.0, 0.4, 0.1), 0.5)
	em_mat.emission_enabled = true
	em_mat.emission = Color(1.0, 0.35, 0.05)
	em_mat.emission_energy_multiplier = 2.5
	ember.material_override = em_mat
	ember.position = Vector3(-0.05, 0.18, -0.05)
	add_child(ember)


func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m
