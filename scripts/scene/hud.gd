class_name Hud
extends CanvasLayer
## Интерфейс раунда: чей ход, шах, последний ход, итог и выбор превращения.

signal new_round_requested
signal promotion_chosen(piece_type: int)

const PIECE_NAMES := {1: "пешка", 2: "конь", 3: "слон", 4: "ладья", 5: "ферзь", 6: "король"}

var _turn_label: Label
var _check_label: Label
var _last_label: Label
var _info_label: Label
var _result_panel: PanelContainer
var _result_title: Label
var _result_reason: Label
var _promo_panel: PanelContainer
var _promo_buttons: Array[Button] = []


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", _box(Color(0.06, 0.05, 0.1, 0.78), Color(0.85, 0.65, 0.3, 0.6)))
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.position = Vector2(-260, 16)
	top.custom_minimum_size = Vector2(520, 0)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_child(col)
	_turn_label = _make_label(col, 30, Color(1, 0.92, 0.75))
	_check_label = _make_label(col, 26, Color(1, 0.3, 0.25))
	_last_label = _make_label(col, 18, Color(0.85, 0.8, 0.95))

	_info_label = Label.new()
	_info_label.add_theme_font_size_override("font_size", 15)
	_info_label.add_theme_color_override("font_color", Color(0.7, 0.68, 0.8))
	_info_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_info_label.position = Vector2(18, -34)
	_info_label.text = "ЛКМ — выбрать фигуру и клетку   ПКМ / Esc — отмена   R — новый раунд   F2 — тестовые позиции"
	root.add_child(_info_label)

	_result_panel = PanelContainer.new()
	_result_panel.add_theme_stylebox_override("panel", _box(Color(0.05, 0.03, 0.09, 0.9), Color(0.95, 0.75, 0.35, 0.9)))
	_result_panel.set_anchors_preset(Control.PRESET_CENTER)
	_result_panel.custom_minimum_size = Vector2(560, 230)
	_result_panel.position = Vector2(-280, -115)
	root.add_child(_result_panel)
	var rcol := VBoxContainer.new()
	rcol.alignment = BoxContainer.ALIGNMENT_CENTER
	rcol.add_theme_constant_override("separation", 14)
	_result_panel.add_child(rcol)
	_result_title = _make_label(rcol, 40, Color(1, 0.85, 0.5))
	_result_reason = _make_label(rcol, 22, Color(0.92, 0.88, 1.0))
	_result_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var again := Button.new()
	again.name = "NewRoundButton"
	again.text = "Новый раунд"
	again.add_theme_font_size_override("font_size", 24)
	again.custom_minimum_size = Vector2(240, 52)
	again.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	again.pressed.connect(func(): new_round_requested.emit())
	rcol.add_child(again)
	_result_panel.visible = false

	_promo_panel = PanelContainer.new()
	_promo_panel.add_theme_stylebox_override("panel", _box(Color(0.05, 0.03, 0.09, 0.92), Color(0.6, 0.9, 0.7, 0.9)))
	_promo_panel.set_anchors_preset(Control.PRESET_CENTER)
	_promo_panel.custom_minimum_size = Vector2(600, 150)
	_promo_panel.position = Vector2(-300, -75)
	root.add_child(_promo_panel)
	var pcol := VBoxContainer.new()
	pcol.alignment = BoxContainer.ALIGNMENT_CENTER
	_promo_panel.add_child(pcol)
	_make_label(pcol, 24, Color(0.9, 1, 0.9)).text = "Превращение пешки — выберите фигуру"
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	pcol.add_child(row)
	for t in ChessGame.PROMOTION_CHOICES:
		var b := Button.new()
		b.text = PIECE_NAMES[t].capitalize()
		b.name = "Promo%d" % t
		b.add_theme_font_size_override("font_size", 22)
		b.custom_minimum_size = Vector2(130, 56)
		b.pressed.connect(func(): promotion_chosen.emit(t))
		row.add_child(b)
		_promo_buttons.append(b)
	_promo_panel.visible = false


func _make_label(parent: Control, size: int, color: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	parent.add_child(l)
	return l


func _box(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(2)
	s.set_corner_radius_all(14)
	s.content_margin_left = 20
	s.content_margin_right = 20
	s.content_margin_top = 10
	s.content_margin_bottom = 12
	return s


func update_status(game: ChessGame, busy: bool) -> void:
	if game.is_over():
		_turn_label.text = "Раунд окончен"
	elif busy:
		_turn_label.text = "Перчатка делает ход…" if game.side_to_move == ChessGame.WHITE else "Ход белых…"
	else:
		_turn_label.text = "Ход белых" if game.side_to_move == ChessGame.WHITE else "Ход чёрных — перчатки"
	var check := not busy and game.result != ChessGame.Result.CHECKMATE and not game.is_over() and game.is_in_check()
	_check_label.text = "Шах!" if check else ""
	_check_label.visible = check
	_last_label.text = describe_last_move(game)
	_last_label.visible = _last_label.text != ""
	_result_panel.visible = game.is_over() and not busy
	if _result_panel.visible:
		_result_title.text = result_title(game)
		_result_reason.text = result_reason(game)


func set_info(text: String) -> void:
	_info_label.text = text


func show_promotion(show: bool) -> void:
	_promo_panel.visible = show


func is_promotion_open() -> bool:
	return _promo_panel.visible


static func describe_move(m: ChessMove) -> String:
	var who := "Белые" if m.piece > 0 else "Перчатка"
	var name: String = PIECE_NAMES[absi(m.piece)]
	var s := "%s: %s %s → %s" % [who, name, ChessMove.square_name(m.from), ChessMove.square_name(m.to)]
	match m.flag:
		ChessMove.Flag.CASTLE_KING: s = "%s: короткая рокировка" % who
		ChessMove.Flag.CASTLE_QUEEN: s = "%s: длинная рокировка" % who
		ChessMove.Flag.EN_PASSANT: s += ", взятие на проходе"
	if m.is_capture() and m.flag != ChessMove.Flag.EN_PASSANT:
		s += ", бьёт: %s" % PIECE_NAMES[absi(m.captured)]
	if m.is_promotion():
		s += ", превращение в: %s" % PIECE_NAMES[m.promotion]
	return s


static func describe_last_move(game: ChessGame) -> String:
	return "" if game.history.is_empty() else describe_move(game.history[-1])


static func result_title(game: ChessGame) -> String:
	match game.result:
		ChessGame.Result.CHECKMATE:
			return "Мат! Победа белых" if game.winner == ChessGame.WHITE else "Мат! Победа перчаток"
		ChessGame.Result.ONGOING:
			return ""
	return "Ничья"


static func result_reason(game: ChessGame) -> String:
	match game.result:
		ChessGame.Result.CHECKMATE:
			return "Король %s под шахом, и у него нет ни одного легального хода." % ("чёрных" if game.winner == ChessGame.WHITE else "белых")
		ChessGame.Result.STALEMATE:
			return "Пат: у %s нет легальных ходов, но король не под шахом." % ("белых" if game.side_to_move == ChessGame.WHITE else "чёрных")
		ChessGame.Result.DEAD_POSITION:
			return "Мёртвая позиция: ни одна сторона не может поставить мат (недостаточно материала)."
		ChessGame.Result.THREEFOLD_REPETITION:
			return "Троекратное повторение позиции."
		ChessGame.Result.FIFTY_MOVE_RULE:
			return "Правило 50 ходов: 50 ходов каждой стороны без взятий и ходов пешкой."
	return ""
