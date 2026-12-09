class_name PieceFactory
extends RefCounted
## Стилизованные фигуры из примитивов. Высоты подобраны так, чтобы фигуры
## различались силуэтом с камеры белых.

const HEIGHTS := {1: 0.62, 2: 0.82, 3: 0.92, 4: 0.74, 5: 1.02, 6: 1.12}

static var _mats := {}


## Белые — тёплая слоновая кость. Чёрные — эбеновое дерево с латунным
## контуром (второй проход: раздутая оболочка, видимая только по краю
## силуэта), чтобы читаться на тёмных клетках и в тени.
static func material(white: bool) -> StandardMaterial3D:
	if not _mats.has(white):
		var m := StandardMaterial3D.new()
		if white:
			m.albedo_color = Color(0.95, 0.89, 0.75)
			m.roughness = 0.42
			m.rim_enabled = true
			m.rim = 0.25
		else:
			m.albedo_color = Color(0.12, 0.1, 0.13)
			m.roughness = 0.3
			m.metallic = 0.15
			m.rim_enabled = true
			m.rim = 0.7
			m.rim_tint = 0.5
			var outline := StandardMaterial3D.new()
			outline.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			outline.albedo_color = Color(0.93, 0.72, 0.38)
			outline.cull_mode = BaseMaterial3D.CULL_FRONT
			outline.grow = true
			outline.grow_amount = 0.022
			m.next_pass = outline
		_mats[white] = m
	return _mats[white]


static func height_of(piece_type: int) -> float:
	return HEIGHTS.get(piece_type, 0.8)


## Возвращает Node3D с началом координат в центре основания фигуры.
static func create(piece: int) -> Node3D:
	var white := piece > 0
	var t := absi(piece)
	var root := Node3D.new()
	root.name = "Piece"
	root.set_meta("piece", piece)
	var mat := material(white)
	var accent := material(not white)
	# Общее основание: широкий диск и «юбка».
	_add(root, _cyl(0.34, 0.36, 0.08), Vector3(0, 0.04, 0), mat)
	_add(root, _cyl(0.28, 0.33, 0.08), Vector3(0, 0.12, 0), mat)
	match t:
		ChessGame.PAWN:
			_add(root, _cyl(0.11, 0.22, 0.26), Vector3(0, 0.29, 0), mat)
			_add(root, _cyl(0.17, 0.17, 0.04), Vector3(0, 0.42, 0), mat)
			_add(root, _sphere(0.15), Vector3(0, 0.53, 0), mat)
		ChessGame.ROOK:
			_add(root, _cyl(0.2, 0.25, 0.4), Vector3(0, 0.36, 0), mat)
			_add(root, _cyl(0.27, 0.24, 0.14), Vector3(0, 0.62, 0), mat)
			for i in 4:
				var a := i * PI / 2.0 + PI / 4.0
				_add(root, _box(Vector3(0.12, 0.1, 0.12)), Vector3(cos(a) * 0.19, 0.74, sin(a) * 0.19), mat)
		ChessGame.KNIGHT:
			_add(root, _cyl(0.17, 0.25, 0.3), Vector3(0, 0.31, 0), mat)
			var head := Node3D.new()
			head.position = Vector3(0, 0.5, 0)
			# Морда смотрит на соперника: у белых к -Z, у чёрных к +Z.
			head.rotation.y = 0.0 if white else PI
			root.add_child(head)
			var neck := _add(head, _box(Vector3(0.24, 0.42, 0.24)), Vector3(0, 0.1, 0.03), mat)
			neck.rotation.x = -0.25
			var muzzle := _add(head, _box(Vector3(0.2, 0.17, 0.36)), Vector3(0, 0.22, -0.14), mat)
			muzzle.rotation.x = 0.35
			for sx in [-0.07, 0.07]:
				_add(head, _prism(Vector3(0.07, 0.12, 0.07)), Vector3(sx, 0.38, 0.05), mat)
			# Грива — контрастная полоса.
			_add(head, _box(Vector3(0.06, 0.34, 0.08)), Vector3(0, 0.14, 0.16), accent).rotation.x = -0.25
			for sx in [-0.105, 0.105]:
				_add(head, _sphere(0.03), Vector3(sx, 0.27, -0.1), accent)
		ChessGame.BISHOP:
			_add(root, _cyl(0.1, 0.22, 0.42), Vector3(0, 0.37, 0), mat)
			_add(root, _cyl(0.16, 0.16, 0.04), Vector3(0, 0.6, 0), mat)
			var mitre := _add(root, _sphere(0.15), Vector3(0, 0.74, 0), mat)
			mitre.scale = Vector3(1, 1.35, 1)
			var slit := _add(root, _box(Vector3(0.035, 0.18, 0.32)), Vector3(0.0, 0.79, 0), accent)
			slit.rotation.x = 0.6
			_add(root, _sphere(0.05), Vector3(0, 0.95, 0), mat)
		ChessGame.QUEEN:
			_add(root, _cyl(0.11, 0.24, 0.55), Vector3(0, 0.43, 0), mat)
			_add(root, _torus(0.11, 0.18), Vector3(0, 0.7, 0), mat)
			_add(root, _cyl(0.24, 0.13, 0.18), Vector3(0, 0.8, 0), mat)
			for i in 6:
				var a := i * TAU / 6.0
				_add(root, _sphere(0.045), Vector3(cos(a) * 0.22, 0.9, sin(a) * 0.22), accent)
			_add(root, _sphere(0.09), Vector3(0, 0.95, 0), mat)
		ChessGame.KING:
			_add(root, _cyl(0.12, 0.25, 0.6), Vector3(0, 0.46, 0), mat)
			_add(root, _torus(0.12, 0.19), Vector3(0, 0.76, 0), mat)
			_add(root, _cyl(0.22, 0.14, 0.18), Vector3(0, 0.86, 0), mat)
			_add(root, _box(Vector3(0.07, 0.24, 0.07)), Vector3(0, 1.05, 0), accent)
			_add(root, _box(Vector3(0.2, 0.07, 0.07)), Vector3(0, 1.07, 0), accent)
	return root


static func _add(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 24
	m.rings = 1
	return m


static func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 20
	m.rings = 10
	return m


static func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func _prism(size: Vector3) -> PrismMesh:
	var m := PrismMesh.new()
	m.size = size
	return m


static func _torus(inner: float, outer: float) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	m.rings = 24
	m.ring_segments = 10
	return m
