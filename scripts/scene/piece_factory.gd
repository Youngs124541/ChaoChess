class_name PieceFactory
extends RefCounted
## Метрические профили заданы парами (радиус, высота) от плоскости клетки.
const HEIGHTS := {1: 0.68, 2: 0.97, 3: 1.04, 4: 0.84, 5: 1.10, 6: 1.25}
const FINISH := preload("res://scripts/scene/archive_piece.gdshader")
enum Layer { BODY, BRASS, GROOVE, INLAY }
static var _models := {}
static var _picking := {}
static var _finishes := {}
var _tools: Array[SurfaceTool] = []

static func height_of(piece_type: int) -> float:
	return HEIGHTS.get(piece_type, 0.8)


static func _material(white: bool, layer: int) -> ShaderMaterial:
	var key := layer + (4 if white else 0)
	if not _finishes.has(key):
		var mat := ShaderMaterial.new()
		mat.shader = FINISH
		var palette := ["f3deb4", "bb843d", "60432c", "267469"] if white else ["243954", "deb36a", "0a1525", "67c0ad"]
		mat.set_shader_parameter("tint", Color(palette[layer]))
		mat.set_shader_parameter("metal", 0.63 if layer == Layer.BRASS else 0.04)
		mat.set_shader_parameter("polish", 0.36 if white else 0.24)
		mat.set_shader_parameter("edge", 0.035 if white else 0.36)
		_finishes[key] = mat
	return _finishes[key]


static func create(piece: int) -> Node3D:
	var kind := absi(piece)
	if not _models.has(kind):
		_models[kind] = PieceFactory.new()._build(kind)
	var root := Node3D.new()
	root.name = "Piece"
	root.set_meta("piece", piece)
	var carving := MeshInstance3D.new()
	carving.name = "Carving"
	carving.mesh = _models[kind]
	for i in carving.mesh.get_surface_count():
		carving.set_surface_override_material(i, _material(piece > 0, i))
	if kind == ChessGame.KNIGHT:
		# Морда вырезана вдоль −X. Белые смотрят к восьмому ряду, чёрные к первому.
		carving.rotation.y = -PI / 2.0 if piece > 0 else PI / 2.0
	root.add_child(carving)
	return root


## Учитываем разворот доски и направление морды коня. Дерево треугольников
## одно на тип, включая обе расцветки и фигуры после превращения.
static func ray_distance(node: Node3D, origin: Vector3, direction: Vector3) -> float:
	var carving: MeshInstance3D = node.get_node("Carving")
	var inverse := carving.global_transform.affine_inverse()
	var local_origin := inverse * origin
	var local_dir := inverse.basis * direction
	if carving.get_aabb().intersects_ray(local_origin, local_dir) == null:
		return INF
	var kind := absi(node.get_meta("piece"))
	if not _picking.has(kind):
		var triangles := TriangleMesh.new()
		triangles.create_from_faces(carving.mesh.get_faces())
		_picking[kind] = triangles
	var hit: Dictionary = _picking[kind].intersect_ray(local_origin, local_dir)
	if hit.is_empty():
		return INF
	return origin.distance_to(carving.to_global(hit.position))


func _build(kind: int) -> ArrayMesh:
	for layer in Layer.size():
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tools.append(tool)
	var foot := 0.31 if kind == ChessGame.PAWN else 0.355
	_turn([0, 0, foot-0.02, 0, foot, 0.024, foot, 0.062, foot-0.018, 0.08,
		foot-0.022, 0.135, foot-0.043, 0.16, 0.246, 0.183, 0, 0.183])
	_band(foot, 0.049, 0.012, Layer.BRASS)
	_band(foot-0.018, 0.088, 0.007, Layer.GROOVE)
	_band(foot-0.022, 0.132, 0.008, Layer.BRASS)
	for i in 12:
		var a := i*TAU/12
		var p := Vector3(cos(a), 0, sin(a))*(foot-0.021) + Vector3.UP*0.11
		_gem(p, Vector3(0.012, 0.018, 0.012), Layer.INLAY)
		for side in [-1, 1]:
			var b: float = a + side*0.18
			_quad(Layer.GROOVE, _polar(foot-0.017, 0.121, a), _polar(foot-0.017, 0.096, b),
				_polar(foot-0.017, 0.104, b), _polar(foot-0.017, 0.129, a))
	match kind:
		ChessGame.PAWN: _pawn()
		ChessGame.KNIGHT: _horse()
		ChessGame.QUEEN: _queen()
		ChessGame.KING: _king()
		ChessGame.ROOK: _rook()
		ChessGame.BISHOP: _bishop()
	var mesh := ArrayMesh.new()
	for tool in _tools:
		tool.index()
		tool.commit(mesh)
	return mesh


func _quad(layer: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var tool := _tools[layer]
	var n := (c-a).cross(b-d).normalized()
	if n.is_zero_approx():
		return
	for p in [a, b, c, a, c, d]:
		tool.set_normal(n)
		tool.add_vertex(p)


func _polar(r: float, y: float, angle: float) -> Vector3:
	return Vector3(r*cos(angle), y, r*sin(angle))


func _turn(profile: Array, layer := Layer.BODY, flutes := 0.0) -> void:
	var prev := PackedVector3Array()
	for j in range(0, profile.size(), 2):
		var row := PackedVector3Array()
		for i in 65:
			var a := TAU*i/64
			var r: float = profile[j] * (1.0 + flutes*cos(16*a) + 0.004*sin(5*a+profile[j+1]*12))
			row.append(_polar(r, profile[j+1], a))
			if j > 0 and i > 0:
				_quad(layer, prev[i-1], prev[i], row[i], row[i-1])
		prev = row


func _band(r: float, y: float, width: float, layer := Layer.BRASS) -> void:
	_turn([r-width, y-width, r+width*0.6, y-width, r+width, y, r+width*0.6, y+width, r-width, y+width], layer)


func _gem(center: Vector3, radii: Vector3, layer: int, sides := 12) -> void:
	var prev := PackedVector3Array()
	var rings := 16 if sides >= 24 else 6
	for j in rings + 1:
		var a := PI*(float(j)/rings-0.5)
		var row := PackedVector3Array()
		for i in sides+1:
			row.append(center + _polar(cos(a), sin(a), i*TAU/sides)*radii)
			if i > 0 and j > 0:
				for point: Vector3 in [prev[i-1], prev[i], row[i], prev[i-1], row[i], row[i-1]]:
					_tools[layer].set_normal(((point-center)/(radii*radii)).normalized())
					_tools[layer].add_vertex(point)
		prev = row


func _pawn() -> void:
	_turn([0.245, 0.16, 0.224, 0.21, 0.17, 0.25, 0.136, 0.31, 0.116, 0.375,
		0.184, 0.397, 0.185, 0.42, 0.14, 0.443, 0, 0.443])
	_band(0.181, 0.409, 0.009)
	_gem(Vector3(0, 0.517, 0), Vector3.ONE*0.163, Layer.BODY, 32)


func _royal(stout: bool) -> void:
	var waist := 0.148 if stout else 0.112
	_turn([0.27, 0.16, 0.264, 0.209, 0.23, 0.241, 0.19, 0.34, waist, 0.52,
		waist, 0.657, 0.207, 0.693, 0.222, 0.716, 0.215, 0.747, 0.15, 0.768], Layer.BODY, 0.027)
	_band(0.257, 0.205, 0.015)
	_band(0.218, 0.722, 0.012)
	_band(0.157, 0.763, 0.009, Layer.GROOVE)


func _queen() -> void:
	_royal(false)
	_turn([0.149, 0.758, 0.222, 0.842, 0.246, 0.9, 0.207, 0.9, 0.134, 0.82, 0, 0.82])
	_band(0.229, 0.868, 0.013)
	for i in 8:
		var a := i*TAU/8
		for j in 8:
			var b := a + (j-4)*PI/32
			var c := b+PI/32
			var h := 0.896 + 0.159*pow(cos((b-a)*4), 2)
			var k := 0.896 + 0.159*pow(cos((c-a)*4), 2)
			var u := _polar(0.246+(h-0.896)*0.22, h, b)
			var v := _polar(0.246+(k-0.896)*0.22, k, c)
			_quad(Layer.BODY, _polar(0.246, 0.896, b), _polar(0.246, 0.896, c), v, u)
			var inner_u := u*Vector3(0.83, 1, 0.83)
			var inner_v := v*Vector3(0.83, 1, 0.83)
			_quad(Layer.BRASS, u, v, inner_v, inner_u)
			_quad(Layer.GROOVE, inner_u, inner_v, _polar(0.207, 0.896, c), _polar(0.207, 0.896, b))
		_gem(_polar(0.263, 1.055, a), Vector3.ONE*0.045, Layer.BRASS)


func _king() -> void:
	_royal(true)
	_turn([0.151, 0.76, 0.206, 0.815, 0.222, 0.88, 0.21, 0.918, 0.145, 0.955, 0.079, 0.965, 0, 0.965])
	_band(0.218, 0.871, 0.012)
	_band(0.113, 0.959, 0.015)
	_slab([Vector2(-0.049, 0.95), Vector2(0.049, 0.95), Vector2(0.041, 1.056),
		Vector2(0.174, 1.045), Vector2(0.174, 1.146), Vector2(0.041, 1.134),
		Vector2(0.064, 1.25), Vector2(-0.064, 1.25), Vector2(-0.041, 1.134),
		Vector2(-0.174, 1.146), Vector2(-0.174, 1.045), Vector2(-0.041, 1.056)], 0.063, Layer.BODY)
	_slab([Vector2(-0.15, 1.081), Vector2(0.15, 1.081), Vector2(0.15, 1.109),
		Vector2(-0.15, 1.109)], 0.065, Layer.BRASS)
	_slab([Vector2(-0.014, 0.98), Vector2(0.014, 0.98), Vector2(0.014, 1.23),
		Vector2(-0.014, 1.23)], 0.066, Layer.BRASS)
	_gem(Vector3(0, 1.095, 0), Vector3(0.056, 0.056, 0.078), Layer.BRASS)
	_gem(Vector3(0, 1.095, 0), Vector3(0.031, 0.031, 0.085), Layer.INLAY)


func _slab(points: PackedVector2Array, half: float, layer: int) -> void:
	var ids := Geometry2D.triangulate_polygon(points)
	for side in [-1, 1]:
		var tool := _tools[layer]
		for i in range(0, ids.size(), 3):
			for offset in ([2, 1, 0] if side == 1 else [0, 1, 2]):
				var p := points[ids[i+offset]]
				tool.set_normal(Vector3.BACK*side)
				tool.add_vertex(Vector3(p.x, p.y, half*side))
	for i in points.size():
		var a := points[i]
		var b := points[(i+1)%points.size()]
		_quad(layer, Vector3(a.x, a.y, half), Vector3(b.x, b.y, half), Vector3(b.x, b.y, -half), Vector3(a.x, a.y, -half))


func _horse() -> void:
	_turn([0.26, 0.17, 0.254, 0.226, 0.207, 0.265, 0, 0.265])
	_band(0.251, 0.218, 0.013)
	# Сечения шеи идут от постамента к затылку, затем поворачивают к носу.
	var path := [Vector4(0, 0.24, 0.22, 0.183), Vector4(0.035, 0.33, 0.19, 0.158),
		Vector4(0.09, 0.48, 0.143, 0.119), Vector4(0.092, 0.62, 0.131, 0.112),
		Vector4(0.048, 0.747, 0.137, 0.126), Vector4(-0.066, 0.766, 0.126, 0.117),
		Vector4(-0.157, 0.708, 0.102, 0.092), Vector4(-0.25, 0.627, 0.077, 0.078),
		Vector4(-0.295, 0.596, 0.086, 0.089), Vector4(-0.342, 0.568, 0.069, 0.067),
		Vector4(-0.364, 0.548, 0.001, 0.001)]
	var prev := PackedVector3Array()
	for i in path.size():
		var p: Vector4 = path[i]
		var delta: Vector4 = path[mini(i+1, path.size()-1)]-path[maxi(0, i-1)]
		var axis := Vector3(delta.y, -delta.x, 0).normalized()
		var row := PackedVector3Array()
		for j in 25:
			var a := TAU*j/24
			row.append(Vector3(p.x, p.y, 0)+axis*p.z*cos(a)+Vector3.BACK*p.w*sin(a))
			if j > 0 and i > 0:
				_quad(Layer.BODY, prev[j-1], prev[j], row[j], row[j-1])
		prev = row
	_slab([Vector2(0.17, 0.3), Vector2(0.296, 0.364), Vector2(0.25, 0.41),
		Vector2(0.313, 0.492), Vector2(0.26, 0.53), Vector2(0.297, 0.63), Vector2(0.249, 0.64),
		Vector2(0.24, 0.757), Vector2(0.138, 0.854), Vector2(0.061, 0.886), Vector2(0.117, 0.665)], 0.054, Layer.BRASS)
	for sign_z in [-1, 1]:
		_gem(Vector3(0.022, 0.878, sign_z*0.071), Vector3(0.041, 0.092, 0.031), Layer.BODY)
		_gem(Vector3(-0.114, 0.764, sign_z*0.103), Vector3(0.037, 0.034, 0.023), Layer.BRASS)
		_gem(Vector3(-0.12, 0.768, sign_z*0.119), Vector3(0.019, 0.019, 0.013), Layer.GROOVE)
		_gem(Vector3(-0.314, 0.611, sign_z*0.075), Vector3(0.023, 0.014, 0.011), Layer.GROOVE)


func _rook() -> void:
	_turn([0.27, 0.17, 0.278, 0.23, 0.244, 0.269, 0.208, 0.538, 0.252, 0.576,
		0.29, 0.61, 0.29, 0.699, 0.207, 0.699, 0.201, 0.647, 0, 0.647])
	_band(0.274, 0.217, 0.013)
	_band(0.276, 0.602, 0.017)
	_band(0.288, 0.676, 0.009)
	for i in 8:
		var a := i*TAU/8
		_quad(Layer.GROOVE, _polar(0.246, 0.269, a-0.025), _polar(0.246, 0.269, a+0.025),
			_polar(0.21, 0.538, a+0.025), _polar(0.21, 0.538, a-0.025))
	for i in 6:
		var start := i*TAU/6 - 0.31
		for j in 6:
			var a := start + j*0.103
			var b := a+0.103
			for r in [0.202, 0.29]:
				var lo := _polar(r, 0.698, a)
				var hi := _polar(r, 0.84, a)
				if r > 0.25:
					_quad(Layer.BODY, lo, _polar(r, 0.698, b), _polar(r, 0.84, b), hi)
				else:
					_quad(Layer.BODY, hi, _polar(r, 0.84, b), _polar(r, 0.698, b), lo)
			_quad(Layer.BODY, _polar(0.29, 0.84, a), _polar(0.29, 0.84, b), _polar(0.202, 0.84, b), _polar(0.202, 0.84, a))
		for a in [start, start+0.618]:
			_quad(Layer.BODY, _polar(0.202, 0.698, a), _polar(0.29, 0.698, a), _polar(0.29, 0.84, a), _polar(0.202, 0.84, a))


func _bishop() -> void:
	_turn([0.26, 0.164, 0.224, 0.228, 0.154, 0.329, 0.115, 0.483, 0.102, 0.577,
		0.195, 0.612, 0.193, 0.639, 0.119, 0.661, 0.088, 0.674, 0, 0.674], Layer.BODY, 0.024)
	_band(0.192, 0.622, 0.012)
	_band(0.227, 0.219, 0.011)
	# Две части митры по сторонам наклонной щели. Внутренние грани образуют срез.
	var profile := [Vector2(0.085, 0.657), Vector2(0.14, 0.707), Vector2(0.166, 0.777),
		Vector2(0.159, 0.837), Vector2(0.126, 0.892), Vector2(0.072, 0.962), Vector2(0.028, 1.004)]
	for side in [-1, 1]:
		var prev := PackedVector3Array()
		for section: Vector2 in profile:
			var r := section.x
			var y := section.y
			var boundary := clampf((y-0.819)*0.98+side*0.026, -r, r)
			var arc := acos(boundary/r)
			var row := PackedVector3Array()
			for i in 33:
				var angle := lerpf(-arc, arc, i/32.0) if side > 0 else lerpf(arc, TAU-arc, i/32.0)
				row.append(_polar(r, y, angle))
				if i and not prev.is_empty():
					_quad(Layer.BODY, prev[i-1], prev[i], row[i], row[i-1])
			if not prev.is_empty():
				_quad(Layer.GROOVE, prev[-1], prev[0], row[0], row[-1])
			prev = row
	_gem(Vector3(0, 1.0, 0), Vector3.ONE*0.04, Layer.BRASS)
