class_name CardFace
extends PanelContainer
## Карта хаоса в интерфейсе: лицо (символ, русское название, описание,
## причина недоступности) или рубашка. Символы рисуются вручную, чтобы
## не зависеть от шрифтов.

signal pressed(card_id: int)

const COLORS := {
	ChaosGame.Card.EXPAND: Color(0.25, 0.85, 0.8),
	ChaosGame.Card.SHRINK: Color(1.0, 0.45, 0.4),
	ChaosGame.Card.ROOK_STEP: Color(1.0, 0.8, 0.3),
}
const BACK_COLOR := Color(0.62, 0.45, 1.0)

var card_id := -1
var kind := -1
var face_up := false
var playable := false
var reason := ""

var _symbol: CardSymbol
var _name: Label
var _text: Label
var _reason: Label


static func make(p_id: int, p_kind: int, p_face_up: bool, p_playable := false, p_reason := "", compact := false) -> CardFace:
	var c := CardFace.new()
	c.card_id = p_id
	c.kind = p_kind
	c.face_up = p_face_up
	c.playable = p_playable
	c.reason = p_reason
	c._build(compact)
	return c


func _build(compact: bool) -> void:
	name = "Card%d" % card_id if face_up else "CardBack"
	var col: Color = COLORS.get(kind, BACK_COLOR) if face_up else BACK_COLOR
	var dim := face_up and not playable
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.06, 0.14, 0.95) if face_up else Color(0.16, 0.08, 0.26, 0.95)
	sb.border_color = col.darkened(0.45) if dim else col
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	add_theme_stylebox_override("panel", sb)
	custom_minimum_size = Vector2(236, 64 if compact else 112)
	mouse_filter = Control.MOUSE_FILTER_STOP if face_up and playable else Control.MOUSE_FILTER_IGNORE
	if face_up and playable:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Сыграть карту"

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	_symbol = CardSymbol.new()
	_symbol.kind = kind if face_up else -1
	_symbol.color = col.darkened(0.4) if dim else col
	_symbol.custom_minimum_size = Vector2(52, 52)
	_symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_symbol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_symbol)
	if not face_up:
		var back := Label.new()
		back.text = "Карта хаоса"
		back.add_theme_font_size_override("font_size", 17)
		back.add_theme_color_override("font_color", Color(0.8, 0.72, 1.0))
		back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(back)
		return
	var col_box := VBoxContainer.new()
	col_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_box.add_theme_constant_override("separation", 2)
	col_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col_box)
	_name = _label(col_box, ChaosGame.CARD_NAMES[kind], 19, Color(1, 0.95, 0.85).darkened(0.35 if dim else 0.0))
	_name.name = "Name"
	if not compact:
		_text = _label(col_box, ChaosGame.CARD_TEXT[kind], 12, Color(0.85, 0.82, 0.95).darkened(0.3 if dim else 0.0))
		_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_text.custom_minimum_size = Vector2(150, 0)
		_text.name = "Text"
	if reason != "":
		_reason = _label(col_box, reason, 12, Color(1, 0.55, 0.45) if not playable else Color(0.6, 1, 0.7))
		_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_reason.custom_minimum_size = Vector2(150, 0)
		_reason.name = "Reason"


func _label(parent: Control, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if face_up and playable:
			accept_event()
			# Отложенно: обработчик перестраивает руку и удаляет эту карту.
			pressed.emit.call_deferred(card_id)


## Все тексты карты (для проверки, что чужая рука не видна).
func visible_texts() -> PackedStringArray:
	var out: PackedStringArray = []
	for l in [_name, _text, _reason]:
		if l != null and l.is_visible_in_tree():
			out.append(l.text)
	return out
