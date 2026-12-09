class_name CardArt
extends Control
## Рисунок карты поверх фона CardFace: внутренняя рамка, ромбы редкости,
## архивная схема (редкая), текущие чернила (эпическая), символ карты тушью
## и тиснёная рубашка. Всё рисуется линиями и многоугольниками — без
## шрифтов и текстур, поэтому одинаково в руке, на экране выбора и на 3D-карте.
##
## Символы: «Расширение» — доска и стрелки наружу, «Сжатие» — стрелки
## внутрь, «Косой шаг» — ладья и диагональ, «Боковой шаг» — пешка и
## двойная стрелка вбок, «Барьер» — клетка с печатью-глазом, «Раскол поля» —
## доска, разорванная щелью с волнами.

var kind := -1
var rarity := -1
var mini := false
var dim := false
var _t := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Анимируются только чернила эпических лиц; рубашка статична.
	set_process(kind >= 0 and rarity == ChaosGame.Rarity.EPIC)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	if kind < 0:
		_draw_back()
		return
	var st := CardFace.style_of(rarity)
	var r := Rect2(Vector2.ZERO, size)
	# Внутренняя линия рамки.
	draw_rect(r.grow(-1.0), st.inner, false, 1.0 if mini else 1.5)
	var art := _art_rect()
	if rarity == ChaosGame.Rarity.RARE:
		_schematic(art, Color(st.frame, 0.55))
	if rarity == ChaosGame.Rarity.EPIC:
		_flowing_ink(art, Color(st.inner, 0.35))
	_diamonds(st)
	_symbol(art, st.ink)
	if dim:
		draw_rect(r, Color(0.05, 0.04, 0.06, 0.45))
		if mini:
			_lock(r.get_center() + Vector2(0, -size.y * 0.12), Color(0.95, 0.85, 0.7, 0.9))


## Где рисуется символ: в мини-карте — середина, в полной — под названием.
func _art_rect() -> Rect2:
	if mini:
		return Rect2(Vector2(2, 13), Vector2(size.x - 4, size.y * 0.5))
	return Rect2(Vector2(8, 54), Vector2(size.x - 16, 90))


func _diamonds(st: Dictionary) -> void:
	var n := rarity + 1
	var s := 4.0 if mini else 6.0
	var gap := s * 2.6
	var y := 6.0 if mini else size.y - 10.0
	var x0 := size.x / 2.0 - (n - 1) * gap / 2.0
	for i in n:
		var c := Vector2(x0 + i * gap, y)
		var pts := PackedVector2Array([c + Vector2(0, -s), c + Vector2(s * 0.75, 0), c + Vector2(0, s), c + Vector2(-s * 0.75, 0)])
		draw_colored_polygon(pts, st.frame if rarity != ChaosGame.Rarity.EPIC else st.inner)
		draw_polyline(pts + PackedVector2Array([pts[0]]), st.ink, 1.0)


## Архивная схема: сетка, окружность компаса и засечки — фон редкой карты.
func _schematic(r: Rect2, c: Color) -> void:
	var step := r.size.x / 6.0
	for i in 7:
		var x := r.position.x + i * step
		draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(c, c.a * 0.5), 1.0)
	for j in int(r.size.y / step) + 1:
		var y := r.position.y + j * step
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(c, c.a * 0.5), 1.0)
	var o := r.get_center()
	var rad := minf(r.size.x, r.size.y) * 0.46
	draw_arc(o, rad, 0.0, TAU, 40, c, 1.0)
	draw_arc(o, rad * 0.7, 0.0, TAU, 32, Color(c, c.a * 0.6), 1.0)
	for k in 16:
		var a := k * TAU / 16.0
		var d := Vector2(cos(a), sin(a))
		draw_line(o + d * rad * (0.88 if k % 2 else 0.8), o + d * rad, c, 1.0)


## Текущие чернила эпической карты: медленные завитки вокруг символа.
func _flowing_ink(r: Rect2, c: Color) -> void:
	var o := r.get_center()
	var rad := minf(r.size.x, r.size.y) * 0.5
	for k in 3:
		var pts := PackedVector2Array()
		for i in 18:
			var t := i / 17.0
			var a := t * PI * 1.4 + k * TAU / 3.0 + _t * 0.35
			var rr := rad * (0.55 + 0.4 * t) + sin(_t * 1.3 + t * 6.0 + k) * rad * 0.05
			pts.append(o + Vector2(cos(a), sin(a) * 0.8) * rr)
		draw_polyline(pts, c, 1.2 if mini else 2.0, true)
	for k in 5:
		var a := k * 1.7 + _t * 0.2
		draw_circle(o + Vector2(cos(a), sin(a) * 0.7) * rad * 0.95, (1.2 if mini else 2.2) + sin(_t + k) * 0.6, c)


func _lock(c: Vector2, col: Color) -> void:
	var u := size.x / 14.0
	draw_arc(c + Vector2(0, -u * 0.8), u * 1.1, PI, TAU, 12, col, u * 0.5)
	draw_rect(Rect2(c + Vector2(-u * 1.6, -u * 0.6), Vector2(u * 3.2, u * 2.4)), col)


# --- Рубашка: тиснёная обложка книги ---------------------------------------------------

func _draw_back() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var brass := CardFace.BACK_BRASS
	var emboss := CardFace.BACK_LEATHER.lightened(0.18)
	var inset := 4.0 if size.x < 100 else 8.0
	draw_rect(r.grow(-inset), Color(brass, 0.85), false, 1.5)
	draw_rect(r.grow(-inset - 3.0), Color(emboss, 0.9), false, 1.0)
	# Латунные уголки.
	var k := inset * 2.2
	for cx in [r.position.x + inset, r.end.x - inset]:
		for cy in [r.position.y + inset, r.end.y - inset]:
			var sx := 1.0 if cx < r.get_center().x else -1.0
			var sy := 1.0 if cy < r.get_center().y else -1.0
			draw_colored_polygon(PackedVector2Array([Vector2(cx, cy), Vector2(cx + sx * k, cy), Vector2(cx, cy + sy * k)]), brass)
	# Тиснёный знак: глаз в круге и восемь волн-лучей.
	var o := r.get_center()
	var u := minf(size.x, size.y) / 10.0
	draw_arc(o, u * 3.2, 0.0, TAU, 36, emboss, maxf(1.0, u * 0.35))
	for i in 8:
		var a := i * TAU / 8.0
		var pts := PackedVector2Array()
		for j in 6:
			var t := j / 5.0
			var rr := u * (3.4 + t * 1.2)
			pts.append(o + Vector2(cos(a + sin(t * 3.0) * 0.18), sin(a + sin(t * 3.0) * 0.18)) * rr)
		draw_polyline(pts, emboss, maxf(1.0, u * 0.25))
	var eye := PackedVector2Array()
	for i in 24:
		var a := i * TAU / 24.0
		eye.append(o + Vector2(cos(a) * u * 1.9, sin(a) * u * 1.0))
	draw_colored_polygon(eye, Color(brass, 0.75))
	draw_circle(o, u * 0.7, CardFace.BACK_LEATHER)
	draw_circle(o, u * 0.3, Color(brass, 0.9))


# --- Символы карт ----------------------------------------------------------------------

func _symbol(r: Rect2, ink: Color) -> void:
	var c := r.get_center()
	var u := minf(r.size.x, r.size.y) / 10.0
	var w := maxf(1.2, u * 0.45)
	match kind:
		ChaosGame.Card.EXPAND:
			_board(c, Vector2(u * 2.6, u * 3.6), ink, w)
			_arrow(c + Vector2(-u * 2.9, 0), c + Vector2(-u * 4.8, 0), u, ink, w)
			_arrow(c + Vector2(u * 2.9, 0), c + Vector2(u * 4.8, 0), u, ink, w)
		ChaosGame.Card.SHRINK:
			_board(c, Vector2(u * 1.7, u * 3.6), ink, w)
			_arrow(c + Vector2(-u * 4.8, 0), c + Vector2(-u * 2.2, 0), u, ink, w)
			_arrow(c + Vector2(u * 4.8, 0), c + Vector2(u * 2.2, 0), u, ink, w)
		ChaosGame.Card.ROOK_STEP:
			_rook(c + Vector2(-u * 1.6, u * 1.4), u, ink)
			_arrow(c + Vector2(u * 0.0, -u * 0.6), c + Vector2(u * 3.4, -u * 3.8), u, ink, w)
		ChaosGame.Card.SIDE_STEP:
			_pawn(c + Vector2(0, u * 0.6), u, ink)
			_arrow(c + Vector2(-u * 1.6, u * 3.4), c + Vector2(-u * 4.6, u * 3.4), u, ink, w)
			_arrow(c + Vector2(u * 1.6, u * 3.4), c + Vector2(u * 4.6, u * 3.4), u, ink, w)
		ChaosGame.Card.BARRIER:
			_board(c, Vector2(u * 4.0, u * 3.8), Color(ink, 0.6), w * 0.7)
			var cell := Rect2(c - Vector2(u * 1.4, u * 1.4), Vector2(u * 2.8, u * 2.8))
			draw_rect(cell, Color(ink, 0.85))
			_seal_eye(c, u, ink)
			for d in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				draw_line(c + d * u * 1.7, c + d * u * 3.3, ink, w)
		ChaosGame.Card.RIFT:
			var top := Rect2(c + Vector2(-u * 4.2, -u * 4.0), Vector2(u * 8.4, u * 3.0))
			var bottom := Rect2(c + Vector2(-u * 4.2, u * 1.0), Vector2(u * 8.4, u * 3.0))
			for b in [top, bottom]:
				draw_rect(b, Color(ink, 0.15))
				draw_rect(b, ink, false, w)
				for i in range(1, 4):
					var x: float = b.position.x + b.size.x * i / 4.0
					draw_line(Vector2(x, b.position.y), Vector2(x, b.end.y), Color(ink, 0.5), 1.0)
			# Волны тёмной воды в щели.
			for row in 2:
				var pts := PackedVector2Array()
				for i in 13:
					var t := i / 12.0
					pts.append(Vector2(c.x - u * 4.0 + t * u * 8.0, c.y - u * 0.3 + row * u * 0.7 + sin(t * TAU * 2.0 + row) * u * 0.25))
				draw_polyline(pts, ink, w * 0.8)


func _board(c: Vector2, half: Vector2, ink: Color, w: float) -> void:
	var r := Rect2(c - half, half * 2.0)
	draw_rect(r, Color(ink, 0.12))
	draw_rect(r, ink, false, w)
	for i in range(1, 4):
		var y := r.position.y + r.size.y * i / 4.0
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(ink, 0.45), 1.0)


func _arrow(from: Vector2, to: Vector2, u: float, ink: Color, w: float) -> void:
	draw_line(from, to, ink, w)
	var d := (to - from).normalized()
	var n := Vector2(-d.y, d.x)
	draw_colored_polygon(PackedVector2Array([to + d * u * 0.6, to - d * u * 1.0 + n * u * 0.9, to - d * u * 1.0 - n * u * 0.9]), ink)


func _rook(base: Vector2, u: float, ink: Color) -> void:
	var w := u * 2.2
	draw_rect(Rect2(base + Vector2(-w * 0.5, -u * 1.5), Vector2(w, u * 3.0)), ink)
	draw_rect(Rect2(base + Vector2(-w * 0.75, u * 1.3), Vector2(w * 1.5, u * 0.9)), ink)
	for i in 3:
		draw_rect(Rect2(base + Vector2(-w * 0.6 + i * w * 0.45, -u * 2.4), Vector2(w * 0.32, u * 1.0)), ink)


func _pawn(base: Vector2, u: float, ink: Color) -> void:
	draw_circle(base + Vector2(0, -u * 2.0), u * 1.2, ink)
	draw_colored_polygon(PackedVector2Array([base + Vector2(-u * 0.7, -u * 1.0), base + Vector2(u * 0.7, -u * 1.0),
		base + Vector2(u * 1.5, u * 1.6), base + Vector2(-u * 1.5, u * 1.6)]), ink)
	draw_rect(Rect2(base + Vector2(-u * 2.0, u * 1.5), Vector2(u * 4.0, u * 0.8)), ink)


func _seal_eye(c: Vector2, u: float, ink: Color) -> void:
	var paper: Color = CardFace.style_of(rarity).paper
	var eye := PackedVector2Array()
	for i in 20:
		var a := i * TAU / 20.0
		eye.append(c + Vector2(cos(a) * u * 1.1, sin(a) * u * 0.6))
	draw_colored_polygon(eye, paper)
	draw_circle(c, u * 0.4, ink)
