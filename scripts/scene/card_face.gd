class_name CardFace
extends PanelContainer
## Карта хаоса — страница из книги запретных правил (этап 6А).
## Общий шаблон для всех карт; редкость узнаётся по трём признакам сразу:
##   Обычная   — пожелтевшая бумага, бронзовая рамка, один ромб;
##   Редкая    — серебристо-синяя рамка, два ромба, архивная схема на фоне;
##   Эпическая — тёмная бумага, фиолетово-золотая рамка, три ромба,
##               чернила на иллюстрации медленно текут.
## Рубашка у всех карт одна — тиснёная обложка книги: размер, свечение и
## анимация закрытой карты не зависят от её вида и редкости.
##
## Размеры: MINI — карта в компактной руке (символ, название, ромбы),
## FULL — увеличенная карта (название, редкость, правило, причина).

signal pressed(card_id: int)
signal hovered(card: CardFace, inside: bool)

enum Size { MINI, FULL }

const MINI_SIZE := Vector2(72, 104)
const FULL_SIZE := Vector2(210, 294)

## Палитра редкостей: бумага, рамка, вторая линия рамки, тушь, подпись.
const RARITY_STYLE := {
	ChaosGame.Rarity.COMMON: {"paper": Color(0.85, 0.76, 0.55), "frame": Color(0.64, 0.4, 0.18),
		"inner": Color(0.5, 0.3, 0.13), "ink": Color(0.2, 0.12, 0.07), "label": Color(0.42, 0.25, 0.1)},
	ChaosGame.Rarity.RARE: {"paper": Color(0.8, 0.82, 0.8), "frame": Color(0.56, 0.7, 0.88),
		"inner": Color(0.78, 0.82, 0.9), "ink": Color(0.08, 0.15, 0.3), "label": Color(0.16, 0.3, 0.52)},
	ChaosGame.Rarity.EPIC: {"paper": Color(0.13, 0.08, 0.17), "frame": Color(0.56, 0.3, 0.82),
		"inner": Color(0.92, 0.74, 0.32), "ink": Color(0.96, 0.84, 0.55), "label": Color(0.92, 0.74, 0.32)},
}
## Рубашка: тёмная кожа обложки и латунное тиснение.
const BACK_LEATHER := Color(0.2, 0.12, 0.09)
const BACK_BRASS := Color(0.7, 0.53, 0.25)
## Цвет символа карты во вспомогательных местах (лог, 3D-карта).
const COLORS := {
	ChaosGame.Card.EXPAND: Color(0.75, 0.5, 1.0),
	ChaosGame.Card.SHRINK: Color(0.75, 0.5, 1.0),
	ChaosGame.Card.ROOK_STEP: Color(0.66, 0.42, 0.2),
	ChaosGame.Card.SIDE_STEP: Color(0.66, 0.42, 0.2),
	ChaosGame.Card.BARRIER: Color(0.56, 0.7, 0.88),
	ChaosGame.Card.RIFT: Color(0.75, 0.5, 1.0),
}

var card_id := -1
var kind := -1
var face_up := false
var playable := false
var reason := ""
var size_mode := Size.FULL
var rarity := -1

var _art: CardArt
var _name: Label
var _rarity_label: Label
var _text: Label
var _reason: Label


## compact = true — мини-карта для руки (как раньше «компактная»).
static func make(p_id: int, p_kind: int, p_face_up: bool, p_playable := false, p_reason := "", compact := false) -> CardFace:
	var c := CardFace.new()
	c.card_id = p_id
	c.kind = p_kind
	c.face_up = p_face_up
	c.playable = p_playable
	c.reason = p_reason
	c.size_mode = Size.MINI if compact else Size.FULL
	c._build()
	return c


static func style_of(rarity: int) -> Dictionary:
	return RARITY_STYLE.get(rarity, RARITY_STYLE[ChaosGame.Rarity.COMMON])


func _build() -> void:
	name = "Card%d" % card_id if face_up else "CardBack"
	var mini := size_mode == Size.MINI
	custom_minimum_size = MINI_SIZE if mini else FULL_SIZE
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(6 if mini else 10)
	sb.set_border_width_all(3 if mini else 5)
	sb.content_margin_left = 5 if mini else 12
	sb.content_margin_right = 5 if mini else 12
	sb.content_margin_top = 4 if mini else 10
	sb.content_margin_bottom = 4 if mini else 10
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 3 if mini else 6
	sb.shadow_offset = Vector2(1, 2)
	var dim := face_up and not playable
	if face_up:
		rarity = ChaosGame.rarity_of(kind)
		var st := style_of(rarity)
		sb.bg_color = st.paper
		sb.border_color = st.frame
	else:
		sb.bg_color = BACK_LEATHER
		sb.border_color = BACK_BRASS
	add_theme_stylebox_override("panel", sb)
	mouse_filter = Control.MOUSE_FILTER_STOP if face_up and playable else (Control.MOUSE_FILTER_PASS if face_up else Control.MOUSE_FILTER_IGNORE)
	if face_up and playable:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Сыграть карту"
	mouse_entered.connect(func(): hovered.emit(self, true))
	mouse_exited.connect(func(): hovered.emit(self, false))

	# Рисунок (рамки, ромбы, схема, символ, рубашка) — под надписями.
	_art = CardArt.new()
	_art.name = "Art"
	_art.kind = kind if face_up else -1
	_art.rarity = rarity
	_art.mini = mini
	_art.dim = dim
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art)
	if not face_up:
		return
	var st := style_of(rarity)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 1 if mini else 4)
	add_child(col)
	if mini:
		# Ромбы сверху рисует CardArt; название — внизу, мелко.
		var spacer := Control.new()
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(spacer)
		_name = _label(col, ChaosGame.CARD_NAMES[kind], 9, st.ink)
		_name.name = "Name"
		_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_name.custom_minimum_size = Vector2(MINI_SIZE.x - 14, 0)
		_name.add_theme_constant_override("line_spacing", -3)
		if reason != "" and not playable:
			_reason = _label(col, reason, 1, st.ink)
			_reason.name = "Reason"
			_reason.visible = false
		return
	_rarity_label = _label(col, "%s  %s" % [ChaosGame.RARITY_NAMES[rarity], "◆".repeat(rarity + 1)], 12, st.label)
	_rarity_label.name = "Rarity"
	_rarity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name = _label(col, ChaosGame.CARD_NAMES[kind], 21, st.ink)
	_name.name = "Name"
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 92)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(spacer)
	_text = _label(col, ChaosGame.CARD_TEXT[kind], 12, st.ink)
	_text.name = "Text"
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.custom_minimum_size = Vector2(180, 0)
	if reason != "":
		var ok_col := Color(0.1, 0.45, 0.2) if rarity != ChaosGame.Rarity.EPIC else Color(0.55, 0.95, 0.6)
		var bad_col := Color(0.6, 0.12, 0.08) if rarity != ChaosGame.Rarity.EPIC else Color(1.0, 0.55, 0.45)
		_reason = _label(col, reason, 12, ok_col if playable else bad_col)
		_reason.name = "Reason"
		_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_reason.custom_minimum_size = Vector2(180, 0)
	# Нижнее поле под ромбы редкости: текст их не перекрывает.
	var foot := Control.new()
	foot.custom_minimum_size = Vector2(0, 12)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(foot)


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
	for l in [_name, _rarity_label, _text, _reason]:
		if l != null and l.is_visible_in_tree():
			out.append(l.text)
	return out


## Внешний вид закрытой карты (проверка, что рубашка не выдаёт редкость):
## размер, цвета рамки и фона, видимость и наличие подсказки.
func back_signature() -> String:
	var sb: StyleBoxFlat = get_theme_stylebox("panel")
	return "%s|%s|%s|%s|%s|%s|%d" % [custom_minimum_size, sb.bg_color, sb.border_color, modulate, self_modulate,
		tooltip_text, get_child_count()]
