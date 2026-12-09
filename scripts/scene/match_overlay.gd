class_name MatchOverlay
extends CanvasLayer
## Экраны матча между раундами (этап 4): итог раунда, закрытая передача
## управления, выбор карт, итог матча и подтверждение нового матча.
## Слой выше HUD; пока любой экран открыт, клики не доходят до доски.
## Экран передачи и выбор карт закрывают стол целиком непрозрачной шторкой.
## Экран только показывает состояние ChaosMatch и отправляет сигналы —
## переходы делает main.gd через методы матча.

signal continue_requested
signal ready_confirmed
signal keep_chosen(card_id: int)
signal redraw_chosen
signal new_match_requested
signal new_match_confirmed
signal new_match_cancelled
## Этап 5: выбран режим на экране выбора режима.
signal mode_chosen(mode: int)

const GOLD := Color(1, 0.85, 0.5)
const TEXT := Color(0.92, 0.88, 1.0)
const DIM_TEXT := Color(0.72, 0.68, 0.85)

var _root: Control
## Полупрозрачное затемнение (итоги): доска видна, клики не проходят.
var _dim: ColorRect
## Непрозрачная шторка (передача и выбор): стол и руки не видны.
var _cover: ColorRect
var _panel: PanelContainer
var _content: VBoxContainer
var _confirm_root: Control
var _confirm_label: Label
## Основная кнопка текущего экрана (Enter нажимает её).
var primary_button: Button
## Фаза, для которой построен экран (-1 — экран скрыт).
var shown_phase := -1
## Кнопки «Оставить» по id карт текущего экрана выбора.
var keep_buttons := {}
var redraw_button: Button
var _pulse: Tween
var _last_press_msec := -1000
var _last_press_position := Vector2.ZERO
var _last_press_phase := -1
## Режим следующего матча (экран выбора, подтверждение, итог матча).
var selected_mode: int = ChaosMatch.Mode.VS_GLOVES
var _mode_root: Control
## Переключатели режима на подтверждении и итоге матча.
var _mode_toggles: Array[Button] = []


func _ready() -> void:
	layer = 20
	_root = Control.new()
	_root.name = "MatchRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_dim = ColorRect.new()
	_dim.name = "Dim"
	_dim.color = Color(0.0, 0.0, 0.02, 0.42)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_dim)

	_cover = ColorRect.new()
	_cover.name = "Cover"
	_cover.color = Color(0.035, 0.022, 0.06, 1.0)
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_cover)

	_panel = PanelContainer.new()
	_panel.name = "MatchPanel"
	_panel.add_theme_stylebox_override("panel", _box(Color(0.05, 0.03, 0.09, 0.94), Color(0.95, 0.75, 0.35, 0.9)))
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.custom_minimum_size = Vector2(640, 0)
	_root.add_child(_panel)
	_content = VBoxContainer.new()
	_content.alignment = BoxContainer.ALIGNMENT_CENTER
	_content.add_theme_constant_override("separation", 14)
	_panel.add_child(_content)

	_build_confirm()
	_build_mode_select()
	hide_all()


## Второй клик в том же месте может попасть на новую кнопку после перехода.
func _input(event: InputEvent) -> void:
	if shown_phase < 0 or is_confirm_open() or is_mode_select_open():
		return
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var now := Time.get_ticks_msec()
	if shown_phase != _last_press_phase and now - _last_press_msec < 350 \
		and event.position.distance_to(_last_press_position) <= 8.0:
		get_viewport().set_input_as_handled()
		return
	_last_press_msec = now
	_last_press_position = event.position
	_last_press_phase = shown_phase


func _build_confirm() -> void:
	_confirm_root = Control.new()
	_confirm_root.name = "ConfirmNewMatch"
	_confirm_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_confirm_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_confirm_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0.02, 0.5)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_confirm_root.add_child(dim)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(Color(0.06, 0.03, 0.08, 0.97), Color(1.0, 0.45, 0.35, 0.95)))
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.custom_minimum_size = Vector2(560, 0)
	_confirm_root.add_child(p)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 14)
	p.add_child(col)
	_make_label(col, 32, GOLD).text = "Начать новый матч?"
	_confirm_label = _make_label(col, 20, TEXT)
	_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_label.custom_minimum_size = Vector2(500, 0)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	col.add_child(row)
	_mode_toggle_row(col)
	col.move_child(row, -1)
	var yes := _make_button(row, "Да, новый матч", "ConfirmYes", 220)
	yes.pressed.connect(func(): new_match_confirmed.emit())
	var no := _make_button(row, "Отмена (Esc)", "ConfirmNo", 200)
	no.pressed.connect(func(): new_match_cancelled.emit())


## Экран выбора режима (первый запуск матча).
func _build_mode_select() -> void:
	_mode_root = Control.new()
	_mode_root.name = "ModeSelect"
	_mode_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mode_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_mode_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.01, 0.04, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mode_root.add_child(dim)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _box(Color(0.05, 0.03, 0.09, 0.96), Color(0.95, 0.75, 0.35, 0.9)))
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	p.custom_minimum_size = Vector2(720, 0)
	_mode_root.add_child(p)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 14)
	p.add_child(col)
	_make_label(col, 46, GOLD).text = "ChaoChess"
	_make_label(col, 20, TEXT).text = "Матч до трёх матов. Выберите режим:"
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 22)
	col.add_child(row)
	var options := [
		[ChaosMatch.Mode.VS_GLOVES, "Против перчаток (1)", "ModeVsGloves",
			"Вы играете ближней стороной. Перчатки сами ходят, играют карты и предметы и выбирают свои карты между раундами."],
		[ChaosMatch.Mode.TWO_PLAYERS, "Два игрока (2)", "ModeTwoPlayers",
			"Оба человека за одним устройством, по очереди, с закрытой передачей управления между раундами."],
	]
	for o in options:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		row.add_child(box)
		var b := _make_button(box, o[1], o[2], 320)
		b.add_theme_font_size_override("font_size", 24)
		b.custom_minimum_size.y = 60
		var mode: int = o[0]
		b.pressed.connect(func(): mode_chosen.emit(mode))
		var hint := _make_label(box, 16, DIM_TEXT)
		hint.text = o[3]
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.custom_minimum_size = Vector2(320, 0)
	_make_label(col, 15, DIM_TEXT).text = "Первый раунд: вы — белые, перчатки — чёрные. Дальше цвета чередуются."
	_mode_root.visible = false


func open_mode_select(current: int) -> void:
	selected_mode = current
	_mode_root.visible = true
	_mode_root.move_to_front()
	var b: Button = _mode_root.find_child("ModeVsGloves" if current == ChaosMatch.Mode.VS_GLOVES else "ModeTwoPlayers", true, false)
	_focus_later.call_deferred(b.get_instance_id())


func close_mode_select() -> void:
	_mode_root.visible = false


func is_mode_select_open() -> bool:
	return _mode_root != null and _mode_root.visible


## Строка «Режим: [Против перчаток] [Два игрока]» для нового матча.
func _mode_toggle_row(parent: Control) -> void:
	var row := HBoxContainer.new()
	row.name = "ModeRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var l := _make_label(row, 18, DIM_TEXT)
	l.text = "Режим нового матча:"
	for o in [[ChaosMatch.Mode.VS_GLOVES, "Против перчаток (G)", "ToggleVsGloves"], [ChaosMatch.Mode.TWO_PLAYERS, "Два игрока (T)", "ToggleTwoPlayers"]]:
		var b := _make_button(row, o[1], o[2], 210)
		b.add_theme_font_size_override("font_size", 17)
		b.custom_minimum_size.y = 40
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.set_meta("mode", o[0])
		var mode: int = o[0]
		b.pressed.connect(func(): select_mode(mode))
		_mode_toggles.append(b)
	_sync_toggles()


func select_mode(mode: int) -> void:
	selected_mode = mode
	_sync_toggles()


func _sync_toggles() -> void:
	var alive: Array[Button] = []
	for b in _mode_toggles:
		if is_instance_valid(b) and not b.is_queued_for_deletion():
			b.set_pressed_no_signal(int(b.get_meta("mode")) == selected_mode)
			alive.append(b)
	_mode_toggles = alive


# --- Показ ----------------------------------------------------------------------------

func hide_all() -> void:
	_stop_pulse()
	_dim.visible = false
	_cover.visible = false
	_panel.visible = false
	_clear_content()
	shown_phase = -1
	primary_button = null
	keep_buttons.clear()
	redraw_button = null
	_confirm_root.visible = false


## Перестраивает экран под фазу матча. PLAYING — экран скрыт.
func show_for(ms: ChaosMatch, reason := "") -> void:
	if ms != null and ms.phase == ChaosMatch.Phase.MATCH_OVER and shown_phase != ChaosMatch.Phase.MATCH_OVER:
		selected_mode = ms.mode
	var confirm_open := is_confirm_open()
	var confirm_text := _confirm_label.text
	hide_all()
	if confirm_open:
		_confirm_root.visible = true
		_confirm_label.text = confirm_text
	if ms == null or ms.phase == ChaosMatch.Phase.PLAYING:
		return
	shown_phase = ms.phase
	_panel.visible = true
	match ms.phase:
		ChaosMatch.Phase.ROUND_RESULT:
			_dim.visible = true
			_build_round_result(ms, reason)
		ChaosMatch.Phase.HANDOFF:
			_cover.visible = true
			_build_handoff(ms)
		ChaosMatch.Phase.CHOOSING:
			_cover.visible = true
			_build_choice(ms)
		ChaosMatch.Phase.MATCH_OVER:
			_dim.visible = true
			_build_match_over(ms, reason)
	_confirm_root.move_to_front()
	if primary_button != null and not confirm_open:
		_focus_later.call_deferred(primary_button.get_instance_id())


func is_open() -> bool:
	return shown_phase >= 0 or is_confirm_open() or is_mode_select_open()


func open_confirm(ms: ChaosMatch) -> void:
	_confirm_label.text = "Текущий счёт %d : %d (раунд %d) будет сброшен, карты раздадут заново." % [
		ms.score[0], ms.score[1], ms.round_number]
	select_mode(ms.mode)
	_confirm_root.visible = true
	_confirm_root.move_to_front()
	var no_btn: Button = _confirm_root.find_child("ConfirmNo", true, false)
	_focus_later.call_deferred(no_btn.get_instance_id())


func close_confirm() -> void:
	_confirm_root.visible = false
	if primary_button != null:
		_focus_later.call_deferred(primary_button.get_instance_id())


func is_confirm_open() -> bool:
	return _confirm_root.visible


static func result_line(ms: ChaosMatch) -> String:
	if ms.last_result.is_empty():
		return ""
	var w: int = ms.last_result.winner
	if w < 0:
		return "Ничья — очков никто не получает."
	return "+1 очко: %s." % ("игроку" if w == ChaosMatch.Participant.PLAYER else "перчаткам")


func _build_round_result(ms: ChaosMatch, reason: String) -> void:
	var w: int = ms.last_result.get("winner", -1)
	var title := "Ничья" if w < 0 else ("Мат! Раунд за игроком" if w == ChaosMatch.Participant.PLAYER else "Мат! Раунд за перчатками")
	_make_label(_content, 20, DIM_TEXT).text = "Раунд %d окончен" % ms.last_result.get("round", ms.round_number)
	_make_label(_content, 40, GOLD).text = title
	if reason != "":
		var r := _make_label(_content, 19, TEXT)
		r.text = reason
		r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		r.custom_minimum_size = Vector2(580, 0)
	_make_label(_content, 20, Color(0.7, 1.0, 0.8) if w >= 0 else DIM_TEXT).text = result_line(ms)
	_score_row(ms, 34)
	_make_label(_content, 16, DIM_TEXT).text = ("Матч до %d матов. Дальше вы решаете, что сделать со своими оставшимися картами; перчатки выбирают свои сами." if ms.vs_gloves() \
		else "Матч до %d матов. Дальше оба игрока по очереди решают, что сделать с оставшимися картами.") % ChaosMatch.TARGET_SCORE
	(_content.get_child(-1) as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	primary_button = _make_button(_content, "К выбору карт (Enter)", "ContinueButton", 300)
	primary_button.pressed.connect(func(): continue_requested.emit())


func _build_handoff(ms: ChaosMatch) -> void:
	var c := ms.chooser
	var is_player := c == ChaosMatch.Participant.PLAYER
	var next_color := ChaosMatch.color_name(ms.color_for(c, true))
	_make_label(_content, 18, DIM_TEXT).text = "Перед раундом %d · %s" % [ms.round_number + 1, ms.score_text()]
	var who := _make_label(_content, 38, GOLD if is_player else Color(0.82, 0.7, 1.0))
	who.name = "HandoffTitle"
	who.text = "Передайте устройство: %s" % ("игроку" if is_player else "перчаткам")
	var hint := _make_label(_content, 19, TEXT)
	hint.text = "Ваш цвет в следующем раунде — %s. Другой участник, отвернитесь." % next_color
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(580, 0)
	primary_button = _make_button(_content, "Показать мою руку (Enter)", "ReadyButton", 580)
	primary_button.pressed.connect(func(): ready_confirmed.emit())


func _build_choice(ms: ChaosMatch) -> void:
	var c := ms.chooser
	var cards := ms.visible_hand(c)
	var is_player := c == ChaosMatch.Participant.PLAYER
	_make_label(_content, 34, GOLD if is_player else Color(0.82, 0.7, 1.0)).text = \
		"%s (%s) · раунд %d" % ["Игрок" if is_player else "Перчатки", ChaosMatch.color_name(ms.color_for(c, true)), ms.round_number + 1]
	var info := _make_label(_content, 17, DIM_TEXT)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size = Vector2(600, 0)
	if ms.vs_gloves():
		var note := _make_label(_content, 16, Color(0.82, 0.7, 1.0))
		note.name = "GloveChoiceNote"
		note.text = "Перчатки выберут свои карты сами. Их выбор и новые карты скрыты."
	if cards.is_empty():
		info.text = "Рука пуста: сыгранные и сожжённые карты не переносятся."
		_make_label(_content, 22, TEXT).text = "Вы получите 3 случайные карты."
		primary_button = _make_button(_content, "Добрать 3 карты (Enter)", "RedrawButton", 340)
		redraw_button = primary_button
		primary_button.pressed.connect(func(): redraw_chosen.emit())
		return
	info.text = "Осталось карт: %d. Оставьте одну и доберите две, или сбросьте все и возьмите три. Сыгранные и сожжённые карты не переносятся." % cards.size()
	var row := HBoxContainer.new()
	row.name = "LeftoverCards"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	_content.add_child(row)
	for i in cards.size():
		var card: Dictionary = cards[i]
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 8)
		row.add_child(col)
		var face := CardFace.make(card.id, card.kind, true, false, "")
		face.custom_minimum_size = Vector2(230, 132)
		face.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col.add_child(face)
		var b := _make_button(col, "Оставить (%d) + 2 новые" % (i + 1), "Keep%d" % card.id, 230)
		b.add_theme_font_size_override("font_size", 17)
		var id: int = card.id
		b.pressed.connect(func(): keep_chosen.emit(id))
		keep_buttons[card.id] = b
	redraw_button = _make_button(_content, "Сбросить все и взять 3 новые (0)", "RedrawButton", 380)
	redraw_button.pressed.connect(func(): redraw_chosen.emit())
	primary_button = keep_buttons[cards[0].id]


func _build_match_over(ms: ChaosMatch, reason: String) -> void:
	var w := ms.match_winner
	_make_label(_content, 22, DIM_TEXT).text = "Матч окончен после раунда %d" % ms.last_result.get("round", ms.round_number)
	var t := _make_label(_content, 46, GOLD)
	t.name = "MatchWinner"
	t.text = "Победа игрока!" if w == ChaosMatch.Participant.PLAYER else "Победа перчаток!"
	if reason != "":
		var r := _make_label(_content, 18, TEXT)
		r.text = reason
		r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		r.custom_minimum_size = Vector2(580, 0)
	_make_label(_content, 20, DIM_TEXT).text = "Итоговый счёт"
	_score_row(ms, 40)
	var arrow := _make_label(_content, 20, Color(0.7, 1.0, 0.8))
	arrow.text = "▼  Сыграть ещё раз  ▼"
	_mode_toggle_row(_content)
	primary_button = _make_button(_content, "Новый матч (Enter)", "NewMatchButton", 320)
	primary_button.add_theme_font_size_override("font_size", 28)
	primary_button.custom_minimum_size.y = 62
	primary_button.pressed.connect(func(): new_match_requested.emit())
	# Мягкая пульсация ведёт взгляд к кнопке.
	primary_button.pivot_offset = primary_button.custom_minimum_size / 2.0
	_pulse = primary_button.create_tween().set_loops()
	_pulse.tween_property(primary_button, "modulate", Color(1.25, 1.1, 0.8), 0.55).set_trans(Tween.TRANS_SINE)
	_pulse.tween_property(primary_button, "modulate", Color.WHITE, 0.55).set_trans(Tween.TRANS_SINE)


func _score_row(ms: ChaosMatch, size: int) -> void:
	var l := _make_label(_content, size, Color(1, 0.95, 0.85))
	l.name = "ScoreLine"
	l.text = ms.score_text()


# --- Помощники -------------------------------------------------------------------------

func _stop_pulse() -> void:
	if _pulse != null and _pulse.is_valid():
		_pulse.kill()
	_pulse = null


func _clear_content() -> void:
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()


## Все видимые тексты экрана (для проверок скрытия рук).
func visible_texts() -> String:
	var out := ""
	for l in _root.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and not l.is_queued_for_deletion():
			out += l.text + "\n"
	for b in _root.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.is_queued_for_deletion():
			out += b.text + "\n"
	return out


## Лицевые карты, видимые на экране.
func visible_card_faces() -> Array[CardFace]:
	var out: Array[CardFace] = []
	for c in _root.find_children("*", "CardFace", true, false):
		var f := c as CardFace
		if f != null and f.face_up and f.is_visible_in_tree() and not f.is_queued_for_deletion():
			out.append(f)
	return out


func _make_label(parent: Control, size: int, color: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _make_button(parent: Control, text: String, node_name: String, width: float) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.add_theme_font_size_override("font_size", 22)
	b.custom_minimum_size = Vector2(width, 50)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	parent.add_child(b)
	return b


func _box(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(2)
	s.set_corner_radius_all(14)
	s.content_margin_left = 28
	s.content_margin_right = 28
	s.content_margin_top = 18
	s.content_margin_bottom = 20
	return s


func _focus_later(button_id: int) -> void:
	var b := instance_from_id(button_id) as Button
	if b != null and not b.is_queued_for_deletion() and b.is_visible_in_tree():
		b.grab_focus()
