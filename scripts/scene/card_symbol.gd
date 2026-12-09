class_name CardSymbol
extends Control
## Символ карты, нарисованный линиями:
## «Расширение» — стрелки наружу от доски, «Сжатие» — стрелки внутрь,
## «Косой шаг» — ладья и диагональная стрелка, рубашка — звезда.

var kind := -1
var color := Color.WHITE


func _draw() -> void:
	var s := size
	var c := s / 2.0
	var u := minf(s.x, s.y) / 10.0
	draw_circle(c, u * 4.9, Color(color, 0.12))
	match kind:
		ChaosGame.Card.EXPAND:
			_board(c, Vector2(u * 3.0, u * 4.0))
			_arrow(c + Vector2(-u * 1.9, 0), c + Vector2(-u * 4.6, 0), u)
			_arrow(c + Vector2(u * 1.9, 0), c + Vector2(u * 4.6, 0), u)
		ChaosGame.Card.SHRINK:
			_board(c, Vector2(u * 1.8, u * 4.0))
			_arrow(c + Vector2(-u * 4.6, 0), c + Vector2(-u * 1.6, 0), u)
			_arrow(c + Vector2(u * 4.6, 0), c + Vector2(u * 1.6, 0), u)
		ChaosGame.Card.ROOK_STEP:
			_rook(c + Vector2(-u * 1.4, u * 1.2), u)
			_arrow(c + Vector2(u * 0.2, -u * 0.6), c + Vector2(u * 3.6, -u * 4.0), u)
		_:
			var pts := PackedVector2Array()
			for i in 8:
				var r := u * (4.2 if i % 2 == 0 else 1.5)
				var a := i * PI / 4.0 - PI / 2.0
				pts.append(c + Vector2(cos(a), sin(a)) * r)
			draw_colored_polygon(pts, Color(color, 0.85))
			draw_circle(c, u * 0.9, Color(0.1, 0.05, 0.2))


func _board(c: Vector2, half: Vector2) -> void:
	var r := Rect2(c - half, half * 2.0)
	draw_rect(r, Color(color, 0.25))
	draw_rect(r, color, false, 2.0)
	var n := 4
	for i in range(1, n):
		var y := r.position.y + r.size.y * i / n
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(color, 0.5), 1.0)


func _arrow(from: Vector2, to: Vector2, u: float) -> void:
	draw_line(from, to, color, u * 0.8)
	var d := (to - from).normalized()
	var n := Vector2(-d.y, d.x)
	draw_colored_polygon(PackedVector2Array([to + d * u * 0.6, to - d * u * 1.2 + n * u * 1.1, to - d * u * 1.2 - n * u * 1.1]), color)


func _rook(base: Vector2, u: float) -> void:
	var w := u * 2.2
	draw_rect(Rect2(base + Vector2(-w * 0.5, -u * 1.5), Vector2(w, u * 3.0)), color)
	draw_rect(Rect2(base + Vector2(-w * 0.75, u * 1.3), Vector2(w * 1.5, u * 0.9)), color)
	for i in 3:
		draw_rect(Rect2(base + Vector2(-w * 0.6 + i * w * 0.45, -u * 2.4), Vector2(w * 0.32, u * 1.0)), color)
