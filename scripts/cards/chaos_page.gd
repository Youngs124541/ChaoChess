class_name ChaosPage
extends Node3D
## XY is the page plane. The front looks along +Z. One unit spans its width.
const C := ChaosGame.Card
const STOCK := preload("res://scripts/cards/page_surface.gdshader")
const STYLES := [
	["e5c494", "694a33", "bd9257", "512e39", "c18575"],
	["d2d7bf", "284955", "bd9d65", "244d52", "d89d84"],
	["3b304b", "b59960", "efcb80", "583449", "e6a99a"],
]
enum Seal { SLAB, PAWN_TRACE, NOTCHED_ROOK, SPLIT_BOARD, EDGES_OUT, EDGES_IN }
# Rarity supplies the stock and frame construction. The die, stone patina,
# corner cut and primary grip are independently editable for each page.
const VARIANTS := {
	C.BARRIER: {"seal": Seal.SLAB, "stone": "758e88", "cut": 0.050, "grip": Vector2i(1, 1)},
	C.SIDE_STEP: {"seal": Seal.PAWN_TRACE, "stone": "85988c", "cut": 0.028, "grip": Vector2i(-1, 1)},
	C.ROOK_STEP: {"seal": Seal.NOTCHED_ROOK, "stone": "768b86", "cut": 0.021, "grip": Vector2i(1, -1)},
	C.RIFT: {"seal": Seal.SPLIT_BOARD, "stone": "758e88", "cut": 0.073, "grip": Vector2i(-1, -1)},
	C.EXPAND: {"seal": Seal.EDGES_OUT, "stone": "809793", "cut": 0.083, "grip": Vector2i(1, 1)},
	C.SHRINK: {"seal": Seal.EDGES_IN, "stone": "798992", "cut": 0.065, "grip": Vector2i(-1, 1)},
}

var surfaces := {}
var materials := {}
var tier: int

static func make(kind: int) -> ChaosPage:
	var page := ChaosPage.new()
	page.build(kind)
	return page

func finish(hex: String, metallic := 0.0, rough := 0.6) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.metallic = metallic
	m.roughness = rough
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func build(kind: int) -> void:
	tier = ChaosGame.rarity_of(kind)
	var variant: Dictionary = VARIANTS[kind]
	var palette: Array = STYLES[tier]
	var paper := ShaderMaterial.new()
	paper.shader = STOCK
	paper.set_shader_parameter("stock", Color(palette[0]))
	materials = {"leaf": paper, "edge": finish("937554"), "hide": finish("403033"),
		"rim": finish(palette[1], 0.42), "gilt": finish(palette[2], 0.48),
		"skin": finish(palette[3], 0.12, 0.36), "cups": finish(palette[4], 0.05),
		"brass": finish("c0975b", 0.45), "ink": finish("312e38"), "stone": finish(variant.stone, 0.15), "light": finish("e8c996", 0.22),
		"fissure": finish("ffae77")}
	materials.fissure.emission_enabled = true
	materials.fissure.emission = Color("e97352")
	sheet()
	frame(variant.cut)
	back_seal()
	var grip: Vector2i = variant.grip
	for side in [1, -1]:
		tendril(side * grip.x, side, 1.0)
	if tier > 0:
		tendril(-grip.x, 1, 0.61 if tier == 1 else 0.80 + 0.08*grip.y)
	if tier == 2:
		tendril(grip.x, -1, 0.77)
	emblem(variant.seal)
	for key in surfaces:
		var part := MeshInstance3D.new()
		part.name = key
		surfaces[key].index()
		part.mesh = surfaces[key].commit()
		add_child(part)

func surface(key: String) -> SurfaceTool:
	if not surfaces.has(key):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool.set_material(materials[key])
		surfaces[key] = tool
	return surfaces[key]

func triangle(key: String, a: Vector3, b: Vector3, c: Vector3) -> void:
	var tool := surface(key)
	var normal := (b-a).cross(c-a).normalized()
	for p in [a, c, b]:
		tool.set_normal(normal)
		tool.add_vertex(p)

func at(p: Vector2, z: float) -> Vector3:
	return Vector3(p.x, p.y, z)

func sheet() -> void:
	var corners := PackedVector2Array([Vector2(-0.49, -0.65), Vector2(-0.455, -0.69), Vector2(0.44, -0.69),
		Vector2(0.49, -0.64), Vector2(0.49, 0.65), Vector2(0.45, 0.69), Vector2(-0.45, 0.69), Vector2(-0.49, 0.65)])
	var rng := RandomNumberGenerator.new()
	rng.seed = 709
	var edge := PackedVector2Array()
	for i in corners.size():
		var a := corners[i]
		var b := corners[(i+1)%corners.size()]
		var steps := maxi(1, ceili(a.distance_to(b)/0.023))
		for j in steps:
			var p := a.lerp(b, float(j)/steps)
			p += (b-a).orthogonal().normalized()*rng.randf_range(-0.005, 0.006)
			if steps > 30 and j in [9, 28]:
				p += (b-a).orthogonal().normalized()*0.012
			edge.append(p)
	for i in edge.size():
		var a := edge[i]
		var b := edge[(i+1)%edge.size()]
		var center := Vector2(0, 0.146)
		var axes := Vector2(0.242, 0.19)
		var pa := center+((a-center)/axes).normalized()*axes
		var pb := center+((b-center)/axes).normalized()*axes
		var ia := center.lerp(pa, 0.95)
		var ib := center.lerp(pb, 0.95)
		var floor_z := 0.013-tier*0.003
		triangle("leaf", at(a, 0.019), at(b, 0.019), at(pb, 0.019))
		triangle("leaf", at(a, 0.019), at(pb, 0.019), at(pa, 0.019))
		triangle("rim", at(pa, 0.019), at(pb, 0.019), at(ib, floor_z))
		triangle("rim", at(pa, 0.019), at(ib, floor_z), at(ia, floor_z))
		triangle("leaf", at(center, floor_z), at(ia, floor_z), at(ib, floor_z))
		triangle("hide", Vector3(0, 0, -0.024), at(b, -0.024), at(a, -0.024))
		for layer in 4:
			var z := -0.024+layer*0.01075
			var key := "edge" if layer%2 == 0 else "leaf"
			triangle(key, at(a, z), at(b, z), at(b, z+0.01075))
			triangle(key, at(a, z), at(b, z+0.01075), at(a, z+0.01075))

## Swept rings with radial normals keep the curl round at grazing angles.
func tube(key: String, pts: PackedVector3Array, radius: float, taper := false, sides := 8) -> void:
	var tool := surface(key)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var axis := Vector3.BACK
	for i in pts.size():
		var tangent := (pts[mini(i+1, pts.size()-1)]-pts[maxi(0, i-1)]).normalized()
		if absf(tangent.dot(axis)) > 0.98:
			axis = Vector3.RIGHT
		var across := tangent.cross(axis).normalized()
		axis = across.cross(tangent).normalized()
		var t := float(i)/(pts.size()-1)
		var r := radius*(smoothstep(0, 0.13, t) if taper else 1.0)*(lerpf(1.0, 0.045, pow(t, 1.25)) if taper else 1.0)
		for j in sides:
			var angle := TAU*j/sides
			var n := axis*cos(angle)+across*sin(angle)
			verts.append(pts[i]+n*r)
			norms.append(n)
	for i in pts.size()-1:
		for j in sides:
			var a := i*sides+j
			var b := i*sides+(j+1)%sides
			for idx in [a, a+sides, b, b, a+sides, b+sides]:
				tool.set_normal(norms[idx])
				tool.add_vertex(verts[idx])

func line(key: String, points: Array, z: float, r: float) -> void:
	var pts := PackedVector3Array()
	for p: Vector2 in points:
		pts.append(at(p, z))
	tube(key, pts, r)

func ring(key: String, center: Vector3, rx: float, ry: float, r: float, steps := 48) -> void:
	var pts := PackedVector3Array()
	for i in steps+1:
		var angle := TAU*i/steps
		pts.append(center+Vector3(rx*cos(angle), ry*sin(angle), 0))
	tube(key, pts, r)

func frame(cut: float) -> void:
	for i in tier+1:
		var x := 0.458-i*0.012
		var y := 0.651-i*0.012

		line("rim" if i == 0 else "gilt", [Vector2(-x+cut, y), Vector2(-x, y-cut), Vector2(-x, -y+cut),
			Vector2(-x+cut, -y), Vector2(x-cut, -y), Vector2(x, -y+cut), Vector2(x, y-cut), Vector2(x-cut, y), Vector2(-x+cut, y)], 0.023, 0.0045)
	for side in [-1, 1]:
		line("gilt", [Vector2(side*0.35, -0.07), Vector2(side*0.27, -0.07), Vector2(side*0.24, -0.084), Vector2(side*0.09, -0.084)], 0.023, 0.003)
	for i in tier+1:
		var x := (i-tier*0.5)*0.043
		line("gilt", [Vector2(x, -0.57), Vector2(x+0.013, -0.595), Vector2(x, -0.62), Vector2(x-0.013, -0.595), Vector2(x, -0.57)], 0.024, 0.004)
	if tier == 2:
		for side in [-1, 1]:
			line("fissure", [Vector2(side*0.46, -0.48), Vector2(side*0.414, -0.43), Vector2(side*0.433, -0.40), Vector2(side*0.39, -0.35)], 0.029, 0.005)

	# Engraved corner tools: a blind lozenge on silver, a stepped wing on gold.
	for sx in [-1, 1]:
		for sy in [-1, 1]:
			var corner := Vector2(sx*0.427, sy*0.609)
			var inward := Vector2(-sx, -sy)
			if tier > 0:
				var tooling := PackedVector2Array()
				for off in [Vector2(0, 0), Vector2(0.106, 0), Vector2(0.069, 0.019),
					Vector2(0.043, 0.024), Vector2(0.019, 0.065), Vector2(0, 0.098)]:
					tooling.append(corner+off*inward)
				die(tooling, "rim", 0.038, 0.89)
				line("gilt", [corner+Vector2(0.01, 0.01)*inward, corner+Vector2(0.066, 0.012)*inward,
					corner+Vector2(0.026, 0.028)*inward, corner+Vector2(0.012, 0.065)*inward,
					corner+Vector2(0.01, 0.01)*inward], 0.041, 0.0025)
			if tier == 2:
				for i in 3:
					var root := corner+Vector2(0.106+i*0.025, 0)*inward
					line("gilt", [root, root+Vector2(0.026, 0.024)*inward, root+Vector2(0.048, 0)*inward], 0.026, 0.004)

func back_seal() -> void:
	for s in [1, -1]:
		line("brass", [Vector2(0, 0.61*s), Vector2(s*0.428, 0.55*s), Vector2(s*0.428, 0), Vector2(s*0.428, -0.55*s), Vector2(0, -0.61*s)], -0.028, 0.006)
		line("edge", [Vector2(0, 0.49*s), Vector2(0.31, 0), Vector2(0, -0.49*s), Vector2(-0.31, 0), Vector2(0, 0.49*s)], -0.028, 0.005)
		var lid := PackedVector3Array()
		for i in 25:
			var t := i/24.0
			lid.append(Vector3(lerpf(-0.23, 0.23, t), s*0.098*sin(PI*t), -0.034))
		tube("brass", lid, 0.011)
	ring("brass", Vector3(0, 0, -0.035), 0.066, 0.084, 0.013)
	ring("edge", Vector3(0, 0, -0.038), 0.019, 0.051, 0.009)
	for i in 24:
		var angle := TAU*i/24
		var dir := Vector2.from_angle(angle)
		line("brass", [dir*0.265, dir*(0.299 if i%3==0 else 0.279)], -0.028, 0.003)

func tendril(sx: int, sy: int, strength: float) -> void:
	var curve := Curve3D.new()
	# The root lies under the leather, passes the cut edge and rolls onto the face.
	var knots := [Vector3(0.32, 0.44, -0.017), Vector3(0.46, 0.51, -0.059), Vector3(0.5, 0.584, 0.006),
		Vector3(0.465, 0.616, 0.065), Vector3(0.408, 0.552, 0.070), Vector3(0.402, 0.459, 0.058),
		Vector3(0.445, 0.387, 0.054), Vector3(0.449, 0.29, 0.052), Vector3(0.395, 0.247, 0.047),
		Vector3(0.363, 0.279, 0.045), Vector3(0.382, 0.301, 0.044)]
	for i in knots.size():
		var p: Vector3 = knots[i]
		var d: Vector3 = (knots[mini(i+1, knots.size()-1)]-knots[maxi(i-1, 0)])*0.17
		var mirror := Vector3(sx, sy, 1)
		p.x = 0.49+(p.x-0.49)*strength
		p.y = 0.60+(p.y-0.60)*strength
		curve.add_point(p*mirror, -d*mirror*strength, d*mirror*strength)
	curve.bake_interval = 0.008
	var radius := (0.026+tier*0.014)*strength
	var pts := curve.get_baked_points()
	tube("skin", pts, radius, true, 12)
	for i in range(5, pts.size()-5, 4):
		var t := float(i)/(pts.size()-1)
		var r := radius*smoothstep(0, 0.13, t)*(1.-pow(t, 1.25))
		var tangent := (pts[i+1]-pts[i-1]).normalized()
		var outward := Vector3(sx*0.35, sy*0.10, signf(pts[i].z))
		var normal := outward.slide(tangent).normalized()
		var across := tangent.cross(normal).normalized()
		var seat := pts[i]+normal*r*0.92
		var lip := PackedVector3Array()
		for j in 13:
			var angle := TAU*j/12
			var offset := cos(angle)*tangent*r*0.32+sin(angle)*across*r*0.35
			lip.append(seat+offset+normal*r*0.15)
		for j in 12:
			triangle("skin", seat-normal*r*0.025, lip[j], lip[j+1])
		tube("cups", lip, r*0.09, false, 6)

## Raised die with a sloped shoulder catching the light along the stamped edge.
func die(poly: PackedVector2Array, key: String, depth: float, bevel := 0.87) -> void:
	var center := Vector2.ZERO
	for p in poly:
		center += p
	center /= poly.size()
	var top := PackedVector2Array()
	for p in poly:
		top.append(center.lerp(p, bevel))
	var ids := Geometry2D.triangulate_polygon(top)
	for i in range(0, ids.size(), 3):
		triangle(key, at(top[ids[i]], depth), at(top[ids[i+1]], depth), at(top[ids[i+2]], depth))
	for i in poly.size():
		var j := (i+1)%poly.size()
		triangle("rim", at(poly[i], 0.006), at(poly[j], 0.006), at(top[j], depth))
		triangle("rim", at(poly[i], 0.006), at(top[j], depth), at(top[i], depth))

func emblem(seal: Seal) -> void:
	var o := Vector3(0, 0.146, 0.023)
	ring("rim", o, 0.242, 0.19, 0.004)
	for i in 32:
		var a := TAU*i/32
		var d := Vector2(cos(a)*0.25, sin(a)*0.20)
		line("gilt", [Vector2(o.x, o.y)+d, Vector2(o.x, o.y)+d*(1.09 if i%4 == 0 else 1.04)], 0.025, 0.003)
	match seal:
		Seal.SLAB: barrier()
		Seal.NOTCHED_ROOK: rook()
		Seal.PAWN_TRACE: pawn()
		Seal.SPLIT_BOARD: board_mark(true, false)
		Seal.EDGES_OUT, Seal.EDGES_IN: board_mark(false, seal == Seal.EDGES_OUT)

func barrier() -> void:
	# Plinth, split stone face and illuminated crown in axonometric relief.
	die([Vector2(-0.193, 0.046), Vector2(0.096, 0.018), Vector2(0.201, 0.072), Vector2(-0.09, 0.106)], "stone", 0.050)
	die([Vector2(-0.152, 0.069), Vector2(0.087, 0.043), Vector2(0.087, 0.222), Vector2(-0.152, 0.251)], "stone", 0.072)
	die([Vector2(0.089, 0.043), Vector2(0.159, 0.09), Vector2(0.159, 0.262), Vector2(0.089, 0.222)], "rim", 0.074)
	die([Vector2(-0.152, 0.251), Vector2(0.087, 0.222), Vector2(0.159, 0.262), Vector2(-0.077, 0.292)], "light", 0.082)
	line("gilt", [Vector2(-0.072, 0.162), Vector2(-0.036, 0.198), Vector2(0, 0.155), Vector2(-0.038, 0.116), Vector2(-0.072, 0.162)], 0.079, 0.007)

	line("rim", [Vector2(-0.125, 0.225), Vector2(-0.112, 0.201), Vector2(-0.122, 0.186), Vector2(-0.106, 0.162)], 0.075, 0.003)
	line("gilt", [Vector2(-0.134, 0.087), Vector2(0.065, 0.065)], 0.074, 0.004)

func rook() -> void:
	var shape := PackedVector2Array([Vector2(-0.15, 0.016), Vector2(0.14, 0.016), Vector2(0.128, 0.057), Vector2(0.092, 0.077),
		Vector2(0.068, 0.185), Vector2(0.117, 0.204), Vector2(0.117, 0.298), Vector2(0.068, 0.298), Vector2(0.068, 0.26),
		Vector2(0.022, 0.26), Vector2(0.022, 0.299), Vector2(-0.025, 0.299), Vector2(-0.025, 0.26), Vector2(-0.071, 0.26),
		Vector2(-0.071, 0.298), Vector2(-0.12, 0.298), Vector2(-0.12, 0.201), Vector2(-0.077, 0.182), Vector2(-0.096, 0.077), Vector2(-0.14, 0.058)])
	die(shape, "stone", 0.064)
	line("ink", [Vector2(-0.077, 0.084), Vector2(0.069, 0.191)], 0.068, 0.012)
	line("light", [Vector2(-0.084, 0.097), Vector2(0.061, 0.204)], 0.070, 0.004)
	line("gilt", [Vector2(-0.123, 0.046), Vector2(0.117, 0.046)], 0.07, 0.006)

func pawn() -> void:
	var base := PackedVector2Array([Vector2(-0.105, 0.018), Vector2(0.105, 0.018), Vector2(0.099, 0.052), Vector2(0.072, 0.074),
		Vector2(0.035, 0.157), Vector2(0.062, 0.169), Vector2(0.06, 0.189), Vector2(-0.06, 0.189), Vector2(-0.062, 0.169),
		Vector2(-0.035, 0.157), Vector2(-0.072, 0.074), Vector2(-0.101, 0.054)])
	for ghost in [true, false]:
		var shift := Vector2(-0.089, 0.018) if ghost else Vector2(0.051, 0)
		var body := PackedVector2Array()
		for p in base:
			body.append(p+shift)
		var head := PackedVector2Array()
		for i in 28:
			head.append(shift+Vector2(0, 0.239)+Vector2.from_angle(TAU*i/28)*0.062)
		var key := "rim" if ghost else "stone"
		var height := 0.034 if ghost else 0.071
		die(body, key, height)
		die(head, key, height+0.006)

func board_xy(x: float, y: float) -> Vector2:
	return Vector2((x-y*0.40)*0.066, 0.15+(y+x*0.21)*0.053)

func board_mark(split: bool, expand: bool) -> void:
	var scale_x := 1.0 if split else 0.70
	for x in 4:
		for y in 4:
			var tile := PackedVector2Array()
			for corner in [Vector2(0, 0), Vector2(0.96, 0), Vector2(0.96, 0.96), Vector2(0, 0.96)]:
				var p := board_xy(x-2+corner.x, y-2+corner.y)
				p.x *= scale_x
				if split:
					p += Vector2(-0.021, -0.032) if y < 2 else Vector2(0.021, 0.032)
				tile.append(p)
			die(tile, "light" if (x+y)%2==0 else "stone", 0.053 if y<2 and split else 0.042, 0.94)
	if split:
		line("fissure", [Vector2(-0.148, 0.12), Vector2(-0.084, 0.144), Vector2(-0.05, 0.134),
			Vector2(0.033, 0.168), Vector2(0.057, 0.157), Vector2(0.15, 0.182)], 0.056, 0.006)
	else:
		for side in [-1, 1]:
			var tip := 0.232 if expand else 0.111
			var base := 0.118 if expand else 0.228
			var shoulder := tip+(base-tip)*0.54
			var poly := PackedVector2Array()
			for p in [Vector2(tip, 0.15), Vector2(shoulder, 0.21), Vector2(shoulder, 0.171), Vector2(base, 0.171),
				Vector2(base, 0.129), Vector2(shoulder, 0.129), Vector2(shoulder, 0.09)]:
				poly.append(Vector2(side*p.x, p.y))
			die(poly, "light", 0.083)
