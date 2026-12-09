class_name ItemSymbol
extends Control
## Символ предмета-помощника, нарисованный фигурами (без шрифтов):
## «Молоток» — киянка с ударными полосками, «Пепельница» — чаша с сигаретой
## и дымком. Силуэты заметно отличаются от символов карт хаоса.

var kind := -1
var color := Color.WHITE


func _draw() -> void:
	var c := size / 2.0
	var u := minf(size.x, size.y) / 10.0
	draw_circle(c, u * 4.9, Color(color, 0.12))
	match kind:
		ChaosGame.Item.HAMMER:
			_hammer(c, u)
		ChaosGame.Item.ASHTRAY:
			_ashtray(c, u)
		ChaosGame.Item.CUFFS:
			_cuffs(c, u)


## «Наручники»: два браслета и звено между ними.
func _cuffs(c: Vector2, u: float) -> void:
	for side in [-1.0, 1.0]:
		var o := c + Vector2(side * u * 2.2, u * 0.6)
		draw_arc(o, u * 1.9, 0.0, TAU, 28, color, u * 0.8)
		draw_rect(Rect2(o + Vector2(-side * u * 1.9 - u * 0.5, -u * 0.6), Vector2(u * 1.0, u * 1.2)), color)
	draw_arc(c + Vector2(0, -u * 0.2), u * 0.7, 0.0, TAU, 16, color.lightened(0.3), u * 0.45)


func _hammer(c: Vector2, u: float) -> void:
	# Рукоять по диагонали, головка поперёк неё.
	var grip := c + Vector2(u * 2.6, u * 3.0)
	var top := c + Vector2(-u * 0.9, -u * 1.1)
	draw_line(grip, top, color.darkened(0.25), u * 1.0)
	var d := (top - grip).normalized()
	var n := Vector2(-d.y, d.x)
	var head := PackedVector2Array([
		top + n * u * 2.6 + d * u * 1.2, top - n * u * 2.6 + d * u * 1.2,
		top - n * u * 2.6 - d * u * 0.6, top + n * u * 2.6 - d * u * 0.6])
	draw_colored_polygon(head, color)
	draw_polyline(head + PackedVector2Array([head[0]]), color.lightened(0.4), 1.5)
	# Мультяшные «бум»-штрихи у бойка.
	var tip := top + n * u * 3.2
	for a in [-0.5, 0.0, 0.5]:
		var r := n.rotated(a)
		draw_line(tip + r * u * 0.5, tip + r * u * 1.6, color.lightened(0.3), u * 0.35)


func _ashtray(c: Vector2, u: float) -> void:
	var base := c + Vector2(0, u * 1.6)
	# Чаша: эллипс с тёмной серединой (пепел).
	var pts := PackedVector2Array()
	for i in 24:
		var a := i * TAU / 24.0
		pts.append(base + Vector2(cos(a) * u * 4.0, sin(a) * u * 1.5))
	draw_colored_polygon(pts, color)
	var inner := PackedVector2Array()
	for i in 24:
		var a := i * TAU / 24.0
		inner.append(base + Vector2(cos(a) * u * 2.8, sin(a) * u * 0.9 - u * 0.2))
	draw_colored_polygon(inner, Color(0.35, 0.33, 0.38))
	# Сигарета с тлеющим кончиком.
	var a0 := base + Vector2(u * 1.0, -u * 0.6)
	var a1 := base + Vector2(u * 3.8, -u * 2.0)
	draw_line(a0, a1, Color(0.95, 0.93, 0.88), u * 0.7)
	draw_circle(a0, u * 0.45, Color(1.0, 0.45, 0.15))
	# Дымок.
	var smoke := PackedVector2Array()
	for i in 9:
		var t := i / 8.0
		smoke.append(a0 + Vector2(sin(t * 5.0) * u * 0.8, -t * u * 4.6))
	draw_polyline(smoke, Color(0.85, 0.85, 0.9, 0.8), u * 0.35)
