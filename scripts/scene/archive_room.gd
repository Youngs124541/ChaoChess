class_name ArchiveRoom
extends Node3D
## Закрытый приморский архив. Рабочий объём над полем и подносами
## свободен даже с раскрытой доской 10×8.

const OAK := preload("res://scripts/scene/archive_oak.gdshader")
const FELT := preload("res://scripts/scene/archive_felt.gdshader")
const GLASS := preload("res://scripts/scene/port_glass.gdshader")
const CHART := preload("res://assets/room/soundings.png")
const Contact := preload("res://scripts/scene/contact_shadow.gd")
const TABLE_TOP := -0.08
var rng := RandomNumberGenerator.new()
## Запасы предметов на краях стола: [игрок, перчатки].
var trays: Array[ItemTray] = []
var deck := ChaosDeck.new()
var bronze := _finish("be8847", false, true)
var ebony := mat(Color("191619"))
var gilt := mat(Color("dca858"), 0.37, 0.48)


func _ready() -> void:
	rng.seed = 6061
	_build_table()
	_build_back_wall()
	_lamp()
	_chart()
	_ledgers()
	deck.name = "ChaosDeck"
	deck.position.y = TABLE_TOP + 0.04
	deck.fit_beside_board(8)
	add_child(deck)
	_shade(deck, Vector2(0.84, 1.16), 0.06, 0.16)
	for seat in 2:
		var tray := ItemTray.new()
		tray.name = "TrayPlayer" if seat == 0 else "TrayGloves"
		tray.seat = seat
		add_child(tray)
		trays.append(tray)
		_shade(tray, Vector2(1.51, 4.05), 0.06, 0.27)


# --- Материалы и текстуры -----------------------------------------------------------

static func mat(c: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func brass(dark := false) -> StandardMaterial3D:
	var m := mat(Color(0.5, 0.36, 0.17) if dark else Color(0.66, 0.48, 0.22), 0.38, 0.85)
	m.rim_enabled = true
	m.rim = 0.25
	return m


## Тёмное дерево: цвет, умноженный на вытянутый шум (волокна).
static func wood(c: Color, seed: int) -> StandardMaterial3D:
	var m := mat(c, 0.62)
	var n := FastNoiseLite.new()
	n.seed = seed
	n.frequency = 0.02
	n.fractal_octaves = 3
	n.domain_warp_enabled = true
	var t := NoiseTexture2D.new()
	t.width = 512
	t.height = 64
	t.seamless = true
	t.noise = n
	m.albedo_texture = t
	m.uv1_scale = Vector3(2, 6, 1)
	return m


func _mesh(mesh: Mesh, pos: Vector3, m: Material, parent: Node3D = self) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = m
	parent.add_child(mi)
	return mi


static func box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b


static func cyl(top: float, bottom: float, h: float, seg := 24) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = seg
	return c


func _group(label: String, at: Vector3, yaw := 0.0, parent: Node3D = self) -> Node3D:
	var node := Node3D.new()
	node.name = label
	node.position = at
	node.rotation.y = yaw
	parent.add_child(node)
	return node


func _finish(color: String, vertical := false, metal := false, salt := false) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = OAK
	material.set_shader_parameter("tint", Color(color))
	material.set_shader_parameter("wall", vertical)
	material.set_shader_parameter("metal", metal)
	material.set_shader_parameter("salt", salt)
	return material


func _light(parent: Node3D, at: Vector3, color: String, energy: float, reach: float) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = Color(color)
	light.light_energy = energy
	light.light_specular = 0.46
	light.omni_range = reach
	parent.add_child(light)


func _ring(parent: Node3D, pos: Vector3, r: float, tube: float, m: Material) -> MeshInstance3D:
	var ring := TorusMesh.new()
	ring.inner_radius = r - tube
	ring.outer_radius = r + tube
	ring.rings = 48
	ring.ring_segments = 8
	return _mesh(ring, pos, m, parent)


func _shade(prop: Node3D, size: Vector2, radius: float, softness: float) -> void:
	var shadow := Contact.make(size, radius, softness)
	shadow.position = Vector3(prop.position.x, TABLE_TOP + 0.013, prop.position.z)
	shadow.rotation.y = prop.rotation.y
	add_child(shadow)


func _halo(parent: Node3D, pos: Vector3, size: float, color: Color) -> void:
	var stops := Gradient.new()
	stops.offsets = PackedFloat32Array([0.0, 0.33, 0.66, 1.0])
	stops.colors = PackedColorArray([Color(color, 0.36), Color(color, 0.19), Color(color, 0.045), Color(color, 0.0)])
	var texture := GradientTexture2D.new()
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.gradient = stops
	var haze := mat(Color.WHITE)
	haze.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	haze.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	haze.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	haze.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	haze.albedo_texture = texture
	var plane := QuadMesh.new()
	plane.size = Vector2.ONE * size
	_mesh(plane, pos, haze, parent).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_table() -> void:
	var center := Vector3(0, TABLE_TOP - 0.26, -0.94)
	_mesh(box(Vector3(17.08, 0.52, 11.72)), center, _finish("603520")).name = "Table"
	for side in [-1, 1]:
		var x: float = side * 8.31
		_mesh(box(Vector3(0.054, 0.025, 11.4)), Vector3(x, TABLE_TOP, -0.94), bronze)
		_mesh(box(Vector3(16.66, 0.025, 0.054)), Vector3(0, TABLE_TOP, -0.94 + side * 5.67), bronze)
		for i in 12:
			_mesh(cyl(0.038, 0.065, 0.033, 8), Vector3(x, TABLE_TOP + 0.02, -6.44 + i), gilt)
	var cloth := PlaneMesh.new()
	cloth.size = Vector2(11.92, 9.94)
	cloth.subdivide_width = 116
	cloth.subdivide_depth = 108
	var felt := ShaderMaterial.new()
	felt.shader = FELT
	_mesh(cloth, Vector3(0, TABLE_TOP + 0.02, -0.40), felt).name = "Cloth"


func _build_back_wall() -> void:
	var floorboards := _finish("352c2a")
	floorboards.set_shader_parameter("floorboards", true)
	_mesh(box(Vector3(48, 0.2, 42)), Vector3(0, -4.1, 0), floorboards).name = "Floor"
	var boarding := _finish("37312f", true)
	_mesh(box(Vector3(40, 13, 0.3)), Vector3(0, 2.4, -15.4), boarding).name = "Recess"
	# Боковые простенки оставляют в середине проход в тёмную нишу.
	for side in [-1, 1]:
		var pier := _group("Pier", Vector3(3.55 * side, 0, -10.6), -0.18 * side)
		_mesh(box(Vector3(3.05, 12, 0.4)), Vector3(0, 2, 0), boarding, pier)
		_mesh(box(Vector3(0.42, 12, 4.8)), Vector3(-1.51 * side, 2, -2.0), boarding, pier)
		_mesh(box(Vector3(0.53, 12, 0.51)), Vector3(-1.52 * side, 2, 0.19), boarding, pier)
		_mesh(box(Vector3(3.3, 0.18, 0.48)), Vector3(0, -1.12, 0.1), boarding, pier)
		_mesh(box(Vector3(0.4, 12, 19)), Vector3(14.5 * side, 2, -2), boarding)
	var steps := _finish("2b2220")
	for i in 5:
		_mesh(box(Vector3(3.55, 0.37, 0.69)), Vector3(0, -3.78 + i * 0.36, -11.5 - i * 0.68), steps)
	_porthole()
	_bookcase()


func _porthole() -> void:
	# Обод выше столешницы, луна справа от рубашек карт соперника.
	var port := _group("Porthole", Vector3(9.86, 2.16, -8.28), -0.37)
	_mesh(box(Vector3(10, 13, 0.37)), Vector3(0, 0, -0.2), _finish("433634", true, false, true), port)
	_mesh(box(Vector3(4, 13, 0.37)), Vector3(7, 0, -0.2), _finish("392e26", true), port)
	for x in [-4.86, 2.86]:
		_mesh(box(Vector3(0.29, 13, 0.39)), Vector3(x, 0, 0.1), bronze, port)
	# Старая труба с муфтами в темноте за иллюминатором.
	for x in [3.65, 4.21]:
		var pipe := _finish("815031", true, true)
		_mesh(cyl(0.19, 0.19, 13.0), Vector3(x, 0, 0.22), pipe, port)
		for y in [-2.7, -2.52, 0.35, 0.53, 2.8]:
			_mesh(cyl(0.25, 0.25, 0.109), Vector3(x, y, 0.22), pipe, port)
	var flange := _finish("d49751", true, true)
	for part in [[1.49, 0.09, ebony], [1.43, 0.16, flange], [1.17, 0.22, ebony]]:
		_mesh(cyl(part[0], part[0], 0.14, 64), Vector3(0, 0, part[1]), part[2], port).rotation.x = PI / 2
	for r in [1.41, 1.13, 1.025]:
		_ring(port, Vector3(0, 0, 0.29), r, 0.064 if r == 1.13 else 0.032, flange).rotation.x = PI / 2
	for i in 12:
		var a := i * TAU / 12
		var point := Vector3(cos(a), sin(a), 0) * 1.28
		_mesh(cyl(0.099, 0.105, 0.06, 12), point + Vector3.BACK * 0.244, ebony, port).rotation.x = PI / 2
		_mesh(cyl(0.065, 0.081, 0.09, 6), point + Vector3.BACK * 0.29, gilt, port).rotation.x = PI / 2
	for side in [-1, 1]:
		_mesh(box(Vector3(0.48, 0.24, 0.18)), Vector3(1.38 * side, 0, 0.32), flange, port)
		_mesh(cyl(0.091, 0.091, 0.55), Vector3(1.47 * side, 0, 0.45), gilt, port)
	var pane := QuadMesh.new()
	pane.size = Vector2(2.08, 2.08)
	var glass := ShaderMaterial.new()
	glass.shader = GLASS
	_mesh(pane, Vector3(0, 0, 0.301), glass, port).name = "MoonlitSea"
	_halo(port, Vector3(-0.24, 0.28, 0.76), 5.2, Color("49acdd"))
	_light(port, Vector3(-0.3, 0.6, 1.85), "73dfff", 1.54, 6.4)
	# Отражённый свет остаётся у дальнего края стола.
	_light(port, Vector3(-2.37, -0.76, 4.73), "7dd6ff", 0.73, 5.8)


func _bookcase() -> void:
	var shelf := _group("Expeditions", Vector3(-10.15, 0, -10.45), 0.32)
	var oak := _finish("733e28", true)
	var label := mat(Color("be985f"))
	var covers := [mat(Color("813637")), mat(Color("315753")), mat(Color("76482b")),
		mat(Color("4a3032")), mat(Color("283d48"))]
	_mesh(box(Vector3(6.6, 9.0, 0.22)), Vector3(0, 0.5, -0.46), ebony, shelf)
	for x in [-3.3, 0.0, 3.3]:
		_mesh(box(Vector3(0.23, 9, 1.31)), Vector3(x, 0.5, 0), oak, shelf)
		_mesh(box(Vector3(0.08, 9, 0.04)), Vector3(x, 0.5, 0.67), bronze, shelf)
	for y in [-2.4, -0.64, 1.12]:
		_mesh(box(Vector3(6.6, 0.17, 1.26)), Vector3(0, y, 0), oak, shelf)
		_mesh(box(Vector3(6.6, 0.042, 0.045)), Vector3(0, y, 0.64), bronze, shelf)
		for index in range(-7, 7):
			var x := (index + 0.5) * 0.43 + signi(index * 2 + 1) * 0.14
			if y == -2.4 and index in [0, 1, 2]:
				continue
			var h := rng.randf_range(0.98, 1.54)
			var book := _group("Log", Vector3(x, y + 0.085, rng.randf_range(0.0, 0.12)), 0, shelf)
			if index == 6 or index == -1:
				book.rotation.z = -0.052
			var cover: Material = covers[rng.randi_range(0, covers.size() - 1)]
			_mesh(box(Vector3(0.385, h, 0.79)), Vector3(0, h / 2, 0.05), cover, book)
			if index % 4 == 2:
				_mesh(box(Vector3(0.33, 0.13, 0.038)), Vector3(0, h - 0.31, 0.45), gilt, book)
				continue
			_mesh(box(Vector3(0.31, 0.36, 0.026)), Vector3(0, h - 0.47, 0.45), label, book)
			for offset in [-0.06, 0.035]:
				_mesh(box(Vector3(0.19, 0.032, 0.01)), Vector3(0, h - 0.47 + offset, 0.47), cover, book)
			for height in [0.14, 0.26, h - 0.17]:
				_mesh(box(Vector3(0.39, 0.044, 0.056)), Vector3(0, height, 0.45), gilt, book)
	for pos in [Vector3(0.5, -2.05, 0.14), Vector3(1.06, -2.05, 0.12), Vector3(0.78, -1.59, 0.2)]:
		_mesh(cyl(0.26, 0.26, 1.02), pos, label, shelf).rotation.x = PI / 2
		_mesh(cyl(0.155, 0.155, 0.02), pos + Vector3.BACK * 0.51, ebony, shelf).rotation.x = PI / 2
	_light(shelf, Vector3(1.4, 0.3, 2.45), "ffbc83", 0.67, 5.3)


func _lamp() -> void:
	var lamp := _group("DeskLamp", Vector3(-6.42, TABLE_TOP + 0.024, -5.15))
	for part in [[0.59, 0.65, 0.11, 0.055], [0.46, 0.53, 0.095, 0.15],
			[0.17, 0.41, 0.17, 0.28], [0.082, 0.11, 1.27, 0.96],
			[0.15, 0.2, 0.2, 0.44], [0.25, 0.12, 0.26, 1.44],
			[0.44, 0.78, 0.48, 1.96], [0.12, 0.35, 0.14, 2.27]]:
		_mesh(cyl(part[0], part[1], part[2], 36), Vector3.UP * part[3], bronze, lamp)
	var milk := mat(Color("ffc76c"))
	milk.emission_enabled = true
	milk.emission = Color("ffac49")
	milk.emission_energy_multiplier = 1.6
	_mesh(cyl(0.748, 0.71, 0.135, 36), Vector3.UP * 1.67, milk, lamp)
	_mesh(cyl(0.51, 0.763, 0.352, 36), Vector3.UP * 1.93, milk, lamp)
	for i in 12:
		var a := i * TAU / 12
		var rib := _mesh(cyl(0.016, 0.026, 0.45, 6), Vector3(sin(a) * 0.642, 1.93, cos(a) * 0.642), bronze, lamp)
		rib.rotation = Vector3(-0.61, a, 0)
	for part in [[0.54, 0.115], [0.174, 0.55], [0.115, 1.24], [0.73, 1.61],
			[0.775, 1.75], [0.525, 2.11], [0.39, 2.216]]:
		_ring(lamp, Vector3.UP * part[1], part[0], 0.031, gilt)
	_mesh(SphereMesh.new(), Vector3.UP * 2.39, gilt, lamp).scale = Vector3(0.178, 0.148, 0.178)
	_mesh(cyl(0.014, 0.014, 0.69, 8), Vector3(-0.39, 1.28, 0.28), gilt, lamp)
	_mesh(SphereMesh.new(), Vector3(-0.39, 0.94, 0.28), gilt, lamp).scale = Vector3(0.105, 0.094, 0.105)
	_shade(lamp, Vector2(1.44, 1.44), 0.72, 0.38)
	_halo(lamp, Vector3(0.12, 2.38, 0.77), 3.84, Color("ff922c"))
	_light(lamp, Vector3(0.24, 1.36, 0.14), "ffb35a", 2.85, 6.8)


func _chart() -> void:
	var chart := _group("SeaChart", Vector3(7.16, TABLE_TOP + 0.043, -3.79), -0.035)
	_shade(chart, Vector2(2.58, 2.10), 0.03, 0.19)
	chart.scale.x = 0.875
	var paper := mat(Color("bd8f53"))
	var ink := mat(Color("dfc5a5"))
	ink.albedo_texture = CHART
	var leaf := PlaneMesh.new()
	leaf.size = Vector2(2.84, 2.08)
	_mesh(leaf, Vector3.ZERO, ink, chart)
	for side in [-1, 1]:
		var pos := Vector3(side * 1.375, 0.094, 0)
		_mesh(cyl(0.116, 0.112, 2.12), pos, paper, chart).rotation.x = PI / 2
		_mesh(cyl(0.064, 0.064, 0.016), pos + Vector3.BACK * 1.065, ebony, chart).rotation.x = PI / 2
	# Латунный компас прижимает край пергамента.
	var compass := _group("Compass", Vector3(0.93, 0, 0.69), -0.62, chart)
	_mesh(cyl(0.375, 0.38, 0.13, 36), Vector3.UP * 0.07, bronze, compass)
	_mesh(cyl(0.308, 0.308, 0.025, 36), Vector3.UP * 0.14, ebony, compass)
	_ring(compass, Vector3.UP * 0.165, 0.345, 0.037, gilt)
	_ring(compass, Vector3(0, 0.1, -0.46), 0.11, 0.024, bronze)
	for i in 12:
		var a := TAU * i/12
		_mesh(box(Vector3(0.02, 0.012, 0.063)), Vector3(sin(a) * 0.26, 0.16, cos(a) * 0.26), gilt, compass).rotation.y = a
	for side in [-1, 1]:
		var needle := _mesh(cyl(0.0, 0.066, 0.26, 4), Vector3(0, 0.184, side * 0.13),
			mat(Color("bf3724")) if side < 0 else paper, compass)
		needle.rotation.x = side * PI / 2
	_light(chart, Vector3(-0.6, 2.14, 0.53), "ffda9a", 0.67, 4.65)


func _ledgers() -> void:
	var paper := mat(Color("ae8654"))
	for i in 2:
		var ledger := _group("Ledger", Vector3(-6.98, TABLE_TOP + 0.31 * i, -2.96), 0.14 if i else -0.09)
		if i == 0:
			_shade(ledger, Vector2(1.63, 1.04), 0.09, 0.28)
		var cover := mat(Color("703328") if i else Color("273e3c"))
		_mesh(box(Vector3(1.48, 0.21, 0.83)), Vector3(0, 0.15, 0), paper, ledger)
		_mesh(box(Vector3(1.55, 0.31, 0.12)), Vector3(0, 0.155, 0.433), cover, ledger)
		for y in [0.024, 0.284]:
			_mesh(box(Vector3(1.57, 0.052, 0.94)), Vector3(0, y, 0), cover, ledger)
		for side in [-1, 1]:
			_mesh(box(Vector3(0.056, 0.32, 0.15)), Vector3(side * 0.54, 0.155, 0.433), bronze, ledger)
			_mesh(box(Vector3(0.018, 0.012, 0.75)), Vector3(side * 0.67, 0.313, 0), gilt, ledger)
			_mesh(box(Vector3(1.35, 0.012, 0.018)), Vector3(0, 0.313, side * 0.37), gilt, ledger)
		if i:
			_mesh(box(Vector3(0.62, 0.01, 0.325)), Vector3(0, 0.318, -0.035), paper, ledger)
			for j in 3:
				_mesh(box(Vector3(0.41 - j * 0.06, 0.01, 0.026)), Vector3(0, 0.33, -0.12 + j * 0.08), ebony, ledger)
			_mesh(cyl(0.144, 0.163, 0.058, 11), Vector3(0.42, 0.34, 0.151), mat(Color("ab2018")), ledger)
