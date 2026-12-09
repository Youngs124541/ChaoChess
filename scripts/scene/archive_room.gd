class_name ArchiveRoom
extends Node3D
## Тайный архив у моря (этап 6А): всё окружение стола строится в коде из
## простых форм и процедурных текстур, без внешних ассетов.
##   стол    — тёмное дерево с латунной окантовкой, потёртое сукно с пятнами воды;
##   глубина — стеллажи с корешками, морская карта тушью, иллюминатор
##             с холодным светом, лампа на краю стола, стопка книг и
##             раскрытая книга запретных правил;
##   пол     — тёмные доски с разводами воды.
## Детали стоят по краям и в глубине кадра: доска остаётся главным объектом.

const TABLE_TOP := -0.08
var rng := RandomNumberGenerator.new()
## Запасы предметов на краях стола: [игрок, перчатки].
var trays: Array[ItemTray] = []
var deck := ChaosDeck.new()


func _ready() -> void:
	rng.seed = 6061
	_build_table()
	_build_floor()
	_build_back_wall()
	_build_table_dressing()
	deck.name = "ChaosDeck"
	deck.position = Vector3(-5.59, TABLE_TOP + 0.04, 0.3)
	deck.rotation.y = -0.07
	add_child(deck)
	for seat in 2:
		var tray := ItemTray.new()
		tray.name = "TrayPlayer" if seat == 0 else "TrayGloves"
		tray.seat = seat
		add_child(tray)
		trays.append(tray)


# --- Материалы и текстуры -----------------------------------------------------------

static func noise_tex(seed: int, freq: float, w := 256, h := 256, stretch := Vector2.ONE) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.frequency = freq
	n.fractal_octaves = 4
	var t := NoiseTexture2D.new()
	t.width = w
	t.height = h
	t.seamless = true
	t.noise = n
	if stretch != Vector2.ONE:
		n.frequency = freq
		t.width = int(w * stretch.x)
		t.height = int(h * stretch.y)
	return t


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


# --- Стол ----------------------------------------------------------------------------

func _build_table() -> void:
	var top := _mesh(box(Vector3(18, 0.5, 13)), Vector3(0, -0.33, -0.6), wood(Color(0.26, 0.15, 0.09), 11))
	top.name = "Table"
	# Латунная окантовка края стола.
	var trim := brass(true)
	for z in [-7.12, 5.92]:
		_mesh(box(Vector3(18.1, 0.08, 0.08)), Vector3(0, -0.06, z), trim)
	for x in [-9.04, 9.04]:
		_mesh(box(Vector3(0.08, 0.08, 13.1)), Vector3(x, -0.06, -0.6), trim)
	# Потёртое сукно: тёмно-зелёное с вытертыми пятнами.
	var cloth := mat(Color(0.13, 0.24, 0.21), 0.97)
	var ct := noise_tex(23, 0.012)
	cloth.albedo_texture = ct
	cloth.uv1_scale = Vector3(2, 2, 1)
	var c := _mesh(box(Vector3(16.6, 0.02, 11.6)), Vector3(0, -0.07, -0.6), cloth)
	c.name = "Cloth"
	# Следы воды на сукне — тёмные полупрозрачные разводы.
	for spot in [Vector3(-6.3, 0, 3.6), Vector3(5.9, 0, 3.9), Vector3(-5.5, 0, -4.4), Vector3(7.0, 0, -1.2)]:
		_stain(spot + Vector3(0, -0.055, 0), rng.randf_range(0.6, 1.3))


func _stain(at: Vector3, r: float) -> void:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var g := Gradient.new()
	g.set_color(0, Color(0.02, 0.05, 0.06, 0.45))
	g.set_color(1, Color(0.02, 0.05, 0.06, 0.0))
	g.add_point(0.7, Color(0.03, 0.08, 0.09, 0.32))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	m.albedo_texture = gt
	var q := PlaneMesh.new()
	q.size = Vector2(r * 2.0, r * 1.5)
	var mi := _mesh(q, at, m)
	mi.rotation.y = rng.randf_range(0, TAU)
	mi.name = "WaterStain"


func _build_floor() -> void:
	var planks := wood(Color(0.07, 0.06, 0.06), 41)
	planks.uv1_scale = Vector3(10, 30, 1)
	var f := _mesh(box(Vector3(80, 0.1, 80)), Vector3(0, -4.05, 0), planks)
	f.name = "Floor"


# --- Глубина комнаты: стеллажи, карта, иллюминатор ------------------------------------------

func _build_back_wall() -> void:
	var wall := _mesh(box(Vector3(40, 14, 0.3)), Vector3(0, 2.5, -14.5), wood(Color(0.1, 0.08, 0.08), 77))
	wall.name = "BackWall"
	# Три стеллажа с книгами и свитками.
	for i in 3:
		_bookcase(Vector3(-8.0 + i * 8.0, -4.0, -13.6))
	# Морская карта тушью на стене между стеллажами.
	var chart := mat(Color(1, 1, 1), 0.9)
	chart.albedo_texture = _chart_texture()
	var q := QuadMesh.new()
	q.size = Vector2(3.0, 2.0)
	var mi := _mesh(q, Vector3(-4.0, 1.4, -14.3), chart)
	mi.name = "SeaChart"
	# Иллюминатор с холодным светом моря.
	var port := Node3D.new()
	port.name = "Porthole"
	port.position = Vector3(4.0, 1.6, -14.3)
	add_child(port)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.15
	ring.mesh = tm
	ring.material_override = brass(true)
	ring.rotation.x = PI / 2.0
	port.add_child(ring)
	var glass := mat(Color(0.15, 0.35, 0.5), 0.1)
	glass.emission_enabled = true
	glass.emission = Color(0.25, 0.55, 0.75)
	glass.emission_energy_multiplier = 1.2
	var disc := _mesh(cyl(0.92, 0.92, 0.05, 32), Vector3.ZERO, glass, port)
	disc.rotation.x = PI / 2.0
	var sea := OmniLight3D.new()
	sea.light_color = Color(0.4, 0.65, 0.9)
	sea.light_energy = 1.5
	sea.omni_range = 9.0
	sea.position = Vector3(0, 0, 1.2)
	port.add_child(sea)


func _bookcase(at: Vector3) -> void:
	var frame := wood(Color(0.15, 0.09, 0.06), int(at.x * 10) + 5)
	_mesh(box(Vector3(6.4, 9.0, 0.9)), at + Vector3(0, 4.5, -0.1), mat(Color(0.05, 0.04, 0.04), 0.9))
	for side in [-1.0, 1.0]:
		_mesh(box(Vector3(0.25, 9.0, 1.0)), at + Vector3(side * 3.2, 4.5, 0.1), frame)
	var spine_cols := [Color(0.32, 0.12, 0.1), Color(0.14, 0.22, 0.2), Color(0.3, 0.24, 0.12), Color(0.16, 0.14, 0.25),
		Color(0.36, 0.3, 0.22), Color(0.1, 0.12, 0.16)]
	for shelf in 4:
		var y := 0.9 + shelf * 2.0
		_mesh(box(Vector3(6.4, 0.14, 1.0)), at + Vector3(0, y, 0.1), frame)
		var x := -3.0
		while x < 2.9:
			var w := rng.randf_range(0.12, 0.3)
			var h := rng.randf_range(1.0, 1.65)
			if rng.randf() < 0.12:
				# Свёрнутая карта, лежащая на полке.
				var scroll := _mesh(cyl(0.12, 0.12, 0.9, 12), at + Vector3(x + 0.45, y + 0.19, 0.25), mat(Color(0.7, 0.62, 0.45), 0.9))
				scroll.rotation.z = PI / 2.0
				x += 0.95
				continue
			var book := _mesh(box(Vector3(w, h, 0.7)), at + Vector3(x + w / 2.0, y + 0.07 + h / 2.0, 0.15),
				mat(spine_cols[rng.randi_range(0, spine_cols.size() - 1)].darkened(rng.randf_range(0.0, 0.35)), 0.85))
			if rng.randf() < 0.15:
				book.rotation.z = rng.randf_range(-0.25, 0.25)
			x += w + 0.02


## Морская карта: пожелтевшая бумага, румбы, береговая линия и пятно воды.
func _chart_texture() -> ImageTexture:
	var w := 192
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var n := FastNoiseLite.new()
	n.seed = 9
	n.frequency = 0.05
	for y in h:
		for x in w:
			var v := n.get_noise_2d(x, y) * 0.08
			img.set_pixel(x, y, Color(0.66 + v, 0.58 + v, 0.42 + v))
	var ink := Color(0.16, 0.12, 0.1)
	var c := Vector2(70, 64)
	for k in 16:
		var a := k * TAU / 16.0
		_line(img, c, c + Vector2(cos(a), sin(a)) * 120.0, Color(ink, 0.5) if k % 2 else ink)
	# Береговая линия.
	var prev := Vector2(120, 0)
	for i in range(1, 27):
		var p := Vector2(120 + sin(i * 0.7) * 14 + cos(i * 1.9) * 6, i * 5)
		_line(img, prev, p, ink)
		prev = p
	# Пятно воды.
	for y in h:
		for x in w:
			var d := Vector2(x, y).distance_to(Vector2(150, 95))
			if d < 22 + n.get_noise_2d(x * 3, y * 3) * 6:
				img.set_pixel(x, y, img.get_pixel(x, y).darkened(0.18))
	return ImageTexture.create_from_image(img)


static func _line(img: Image, a: Vector2, b: Vector2, c: Color) -> void:
	var steps := int(a.distance_to(b))
	for i in steps:
		var p := a.lerp(b, float(i) / maxf(steps, 1))
		if p.x >= 0 and p.y >= 0 and p.x < img.get_width() and p.y < img.get_height():
			img.set_pixelv(Vector2i(p), img.get_pixelv(Vector2i(p)).lerp(c, c.a))


# --- Предметы на столе: лампа, книги, раскрытая книга правил -----------------------------------

func _build_table_dressing() -> void:
	# Латунная лампа у дальнего левого угла: тёплый свет.
	var lamp := Node3D.new()
	lamp.name = "DeskLamp"
	lamp.position = Vector3(-7.2, TABLE_TOP, -5.4)
	add_child(lamp)
	var b := brass()
	_mesh(cyl(0.45, 0.55, 0.12), Vector3(0, 0.06, 0), b, lamp)
	_mesh(cyl(0.06, 0.06, 1.6), Vector3(0, 0.9, 0), b, lamp)
	var shade := mat(Color(0.3, 0.45, 0.25), 0.5)
	shade.emission_enabled = true
	shade.emission = Color(1.0, 0.75, 0.4)
	shade.emission_energy_multiplier = 0.25
	_mesh(cyl(0.3, 0.7, 0.55), Vector3(0, 1.75, 0), shade, lamp)
	var bulb := mat(Color(1, 0.9, 0.7))
	bulb.emission_enabled = true
	bulb.emission = Color(1.0, 0.78, 0.45)
	bulb.emission_energy_multiplier = 3.0
	_mesh(SphereMesh.new(), Vector3(0, 1.45, 0), bulb, lamp).scale = Vector3.ONE * 0.25
	var warm := OmniLight3D.new()
	warm.light_color = Color(1.0, 0.72, 0.4)
	warm.light_energy = 1.6
	warm.omni_range = 6.0
	warm.position = Vector3(0.3, 1.3, 0.3)
	lamp.add_child(warm)
	# Стопка старых книг у дальнего правого угла.
	var y := TABLE_TOP
	for i in 4:
		var h := rng.randf_range(0.18, 0.3)
		var book := _mesh(box(Vector3(rng.randf_range(1.1, 1.5), h, rng.randf_range(0.8, 1.0))),
			Vector3(7.3, y + h / 2.0, -5.3), mat(Color(0.25, 0.12, 0.1).lightened(i * 0.05), 0.8))
		book.rotation.y = rng.randf_range(-0.35, 0.35)
		y += h
	# Раскрытая книга запретных правил у дальнего края слева.
	_open_book(Vector3(-4.6, TABLE_TOP, -5.6))
	# Чернильница с пером.
	var ink := _mesh(cyl(0.18, 0.22, 0.28, 12), Vector3(5.2, TABLE_TOP + 0.14, -5.7), mat(Color(0.05, 0.06, 0.09), 0.1, 0.2))
	ink.name = "Inkwell"
	var quill := _mesh(cyl(0.015, 0.05, 1.2, 6), Vector3(5.3, TABLE_TOP + 0.6, -5.75), mat(Color(0.85, 0.82, 0.75), 0.9))
	quill.rotation = Vector3(0.3, 0, -0.45)


func _open_book(at: Vector3) -> void:
	var book := Node3D.new()
	book.name = "ForbiddenBook"
	book.position = at
	book.rotation.y = 0.15
	add_child(book)
	_mesh(box(Vector3(2.3, 0.06, 1.5)), Vector3(0, 0.03, 0), mat(Color(0.2, 0.1, 0.08), 0.7), book)
	var paper := mat(Color(0.72, 0.64, 0.47), 0.95)
	paper.albedo_texture = _page_texture()
	for side in [-1.0, 1.0]:
		var page := _mesh(box(Vector3(1.05, 0.1, 1.35)), Vector3(side * 0.55, 0.1, 0), paper, book)
		page.rotation.z = -side * 0.06


## Страница книги: строки тушью и печать-глаз.
func _page_texture() -> ImageTexture:
	var img := Image.create(96, 128, false, Image.FORMAT_RGB8)
	img.fill(Color(0.74, 0.66, 0.48))
	var ink := Color(0.15, 0.1, 0.1)
	for row in range(14, 120, 8):
		var len := rng.randi_range(40, 80)
		for x in range(8, 8 + len):
			if rng.randf() < 0.8:
				img.set_pixel(x, row, ink)
	for a in 40:
		var t := a * TAU / 40.0
		img.set_pixelv(Vector2i(Vector2(70, 26) + Vector2(cos(t) * 10, sin(t) * 6)), Color(0.45, 0.1, 0.12))
	return ImageTexture.create_from_image(img)
