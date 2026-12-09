class_name ItemFace
extends PanelContainer
## Строка предмета в панели запаса: символ, русское название, число копий,
## краткое описание и (для стороны, чья очередь) причина недоступности.
## Вид и количество предметов публичны, поэтому строку видят оба игрока.

signal pressed(kind: int)

const COLORS := {
	ChaosGame.Item.HAMMER: Color(1.0, 0.55, 0.2),
	ChaosGame.Item.ASHTRAY: Color(0.72, 0.74, 0.82),
}

var kind := -1
var count := 0
var playable := false
var selected := false
var reason := ""

var _name: Label
var _text: Label
var _reason: Label


static func make(p_kind: int, p_count: int, p_playable := false, p_reason := "", p_selected := false) -> ItemFace:
	var f := ItemFace.new()
	f.kind = p_kind
	f.count = p_count
	f.playable = p_playable
	f.reason = p_reason
	f.selected = p_selected
	f._build()
	return f


func _build() -> void:
	name = "Item%d" % kind
	var col: Color = COLORS.get(kind, Color.WHITE)
	var dim := count <= 0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.2, 0.12, 0.06, 0.95) if selected else Color(0.08, 0.06, 0.12, 0.92)
	sb.border_color = Color(1, 0.9, 0.5) if selected else (col.darkened(0.55) if dim or not playable else col)
	sb.set_border_width_all(3 if selected or playable else 2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	add_theme_stylebox_override("panel", sb)
	custom_minimum_size = Vector2(212, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP if playable else Control.MOUSE_FILTER_IGNORE
	if playable:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Использовать: %s" % ChaosGame.ITEM_NAMES[kind]

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	var sym := ItemSymbol.new()
	sym.kind = kind
	sym.color = col.darkened(0.45) if dim else col
	sym.custom_minimum_size = Vector2(40, 40)
	sym.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sym.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sym)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(box)
	_name = _label(box, "%s  %s" % [ChaosGame.ITEM_NAMES[kind], _pips()], 16, Color(1, 0.95, 0.85).darkened(0.4 if dim else 0.0))
	_name.name = "Name"
	_text = _label(box, ChaosGame.ITEM_TEXT[kind], 11, Color(0.82, 0.8, 0.92).darkened(0.3 if dim else 0.0))
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(150, 0)
	_text.name = "Text"
	if reason != "":
		_reason = _label(box, reason, 11, Color(0.6, 1, 0.7) if playable or selected else Color(1, 0.55, 0.45))
		_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_reason.custom_minimum_size = Vector2(150, 0)
		_reason.name = "Reason"


## Копии: ● — осталась, ○ — использована.
func _pips() -> String:
	var s := ""
	for i in ChaosGame.START_ITEMS:
		s += "●" if i < count else "○"
	if count > ChaosGame.START_ITEMS:
		s += "+%d" % (count - ChaosGame.START_ITEMS)
	return "%s ×%d" % [s, count]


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
		if playable:
			accept_event()
			# Отложенно: обработчик перестраивает панель и удаляет эту строку.
			pressed.emit.call_deferred(kind)


func texts() -> PackedStringArray:
	var out: PackedStringArray = []
	for l in [_name, _text, _reason]:
		if l != null:
			out.append(l.text)
	return out
