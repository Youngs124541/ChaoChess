class_name Hud
extends CanvasLayer
## Рука игрока выдвигается от нижней кромки, когда курсор опускается к рубашкам.
## Чужие карты остаются закрытыми. Счётчики и предметы закреплены за участниками.

signal new_round_requested
signal promotion_chosen(piece_type: int)
signal card_chosen(card_id: int)
signal action_confirmed
signal action_cancelled
signal item_chosen(kind: int)

const PIECE_NAMES := {1: "пешка", 2: "конь", 3: "слон", 4: "ладья", 5: "ферзь", 6: "король"}
## Палитра архива: тёмная тушь панелей и латунь рамок.
const PANEL_BG := Color(0.035, 0.05, 0.055, 0.84)
const BRASS := Color(0.78, 0.6, 0.3, 0.85)
const BRASS_DIM := Color(0.5, 0.4, 0.24, 0.55)
const BRASS_ACTIVE := Color(0.98, 0.78, 0.38, 0.95)

var _score_panel: PanelContainer
var _round_label: Label
var _score_label: Label
var _turn_label: Label
var _check_label: Label
var _last_label: Label
var _frozen_label: Label
var _info_label: Label
var _result_panel: PanelContainer
var _result_title: Label
var _result_reason: Label
var _promo_panel: PanelContainer
var _promo_buttons: Array[Button] = []

## Панели по участникам: [игрок, соперник].
var player_color := ChessGame.WHITE
var _hand_panels: Array[PanelContainer] = []
var _hand_titles: Array[Label] = []
var _hand_info: Array[Label] = []
var _hand_alert: Array[Label] = []
var _hand_scrolls: Array[ScrollContainer] = []
var _hand_cards: Array[BoxContainer] = []
## Увеличенная карта рядом с рукой (наведение или выбор).
var _zoom: CardFace = null
var _zoom_seat := 0
## Вид карты, выбранной для действия (-1 — нет): её увеличенная карта
## остаётся видна, пока действие не подтверждено или отменено.
var selected_card_kind := -1
var _selected_seat := 0
## Плашки «Наручников» над счётчиками: [игрок, соперник].
var _cuff_badges: Array[PanelContainer] = []
var _hand_slides: Array[Tween] = [null, null]
var _hand_y := [INF, INF]
var _near_seat := 0
var _deal_backs: Array[Control] = []
var _action_panel: PanelContainer
var _action_label: Label
var _confirm_button: Button
var _cancel_button: Button
## Цвет, чья рука сейчас открыта лицом, или -1.
var open_hand := -1
## Панели запаса предметов: [белые, чёрные] (внизу по сторонам стола).
var _item_panels: Array[PanelContainer] = []
var _item_titles: Array[Label] = []
var _item_rows: Array[VBoxContainer] = []
## false — итог раунда показывает экран матча (MatchOverlay), а не эта панель.
var result_enabled := true
## Временные узлы эффекта пепла.
var _burn_nodes: Array[Control] = []
var _root: Control


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_root = root

	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", _box(PANEL_BG, BRASS_DIM))
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.position = Vector2(-240, 16)
	top.custom_minimum_size = Vector2(480, 0)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 1)
	top.add_child(col)
	_turn_label = _make_label(col, 30, Color(1, 0.92, 0.75))
	_check_label = _make_label(col, 26, Color(1, 0.3, 0.25))
	_last_label = _make_label(col, 17, Color(0.85, 0.8, 0.95))
	_frozen_label = _make_label(col, 17, Color(0.62, 0.88, 1.0))
	_frozen_label.name = "Frozen"
	# Длинные описания карт и предметов остаются между манжетами.
	for line in [_turn_label, _last_label, _frozen_label]:
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# Счёт матча и номер раунда — левый верхний угол, над рукой белых.
	_score_panel = PanelContainer.new()
	_score_panel.name = "MatchScorePanel"
	var ssb := _box(PANEL_BG, BRASS)
	ssb.content_margin_top = 6
	ssb.content_margin_bottom = 8
	_score_panel.add_theme_stylebox_override("panel", ssb)
	_score_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_score_panel.position = Vector2(10, 16)
	_score_panel.custom_minimum_size = Vector2(272, 0)
	_score_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_score_panel)
	var scol := VBoxContainer.new()
	scol.add_theme_constant_override("separation", 0)
	_score_panel.add_child(scol)
	_round_label = _make_label(scol, 16, Color(0.85, 0.8, 0.95))
	_round_label.name = "MatchRound"
	_score_label = _make_label(scol, 24, Color(1, 0.88, 0.55))
	_score_label.name = "MatchScore"
	_score_panel.visible = false

	_info_label = Label.new()
	_info_label.add_theme_font_size_override("font_size", 15)
	_info_label.add_theme_color_override("font_color", Color(0.7, 0.68, 0.8))
	_info_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_info_label.position = Vector2(18, 230)
	_info_label.size.x = 278
	_info_label.add_theme_constant_override("outline_size", 4)
	_info_label.add_theme_color_override("font_outline_color", Color("100f18"))
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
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

	for color in [ChessGame.WHITE, ChessGame.BLACK]:
		_build_hand_panel(root, color)
		_build_item_panel(root, color)
	# Подсказка остаётся ниже панели руки, в том числе при шахе.
	_hand_panels[0].resized.connect(func():
		_info_label.position.y = maxf(230, _hand_panels[0].get_rect().end.y + 8))
	_build_action_panel(root)
	# Подтверждение и выбор превращения — поверх панелей.
	_action_panel.move_to_front()
	_promo_panel.move_to_front()
	_result_panel.move_to_front()


func _build_hand_panel(root: Control, color: int) -> void:
	var p := PanelContainer.new()
	p.name = "HandWhite" if color == ChessGame.WHITE else "HandBlack"
	p.add_theme_stylebox_override("panel", _box(PANEL_BG, BRASS_DIM))
	p.custom_minimum_size = Vector2(272, 0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if color == ChessGame.WHITE:
		p.set_anchors_preset(Control.PRESET_TOP_LEFT)
		p.position = Vector2(10, 128)
	else:
		p.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		p.offset_left = -282
		p.offset_right = -10
		p.offset_top = 128
		p.offset_bottom = 128
	root.add_child(p)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	p.add_child(col)
	var title := _make_label(col, 20, Color(1, 0.92, 0.75) if color == ChessGame.WHITE else Color(0.82, 0.7, 1.0))
	title.text = "Белые" if color == ChessGame.WHITE else "Чёрные — перчатки"
	var info := _make_label(col, 15, Color(0.85, 0.82, 0.95))
	info.name = "Info"
	var alert := _make_label(col, 14, Color(1, 0.45, 0.35))
	alert.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	alert.custom_minimum_size = Vector2(236, 0)
	var scroll := ScrollContainer.new()
	scroll.name = "HandScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(scroll)
	var cards := HBoxContainer.new()
	cards.name = "Cards"
	cards.alignment = BoxContainer.ALIGNMENT_CENTER
	cards.add_theme_constant_override("separation", 6)
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(cards)
	cards.sort_children.connect(_fan_hand.bind(cards), CONNECT_DEFERRED)
	_hand_panels.append(p)
	_hand_titles.append(title)
	_hand_info.append(info)
	_hand_alert.append(alert)
	_hand_scrolls.append(scroll)
	_hand_cards.append(cards)


## Keep the hand slots fixed while turning their artwork and captions together.
func _fan_hand(cards: HBoxContainer) -> void:
	var count := cards.get_child_count()
	for i in count:
		var card := cards.get_child(i) as CardFace
		if card == null:
			continue
		var spread := 3.0 if card.face_up else 9.0
		var tilt := 0.0 if count < 2 else lerpf(-spread, spread, float(i) / (count - 1))
		for visual in card.get_children():
			if visual is Control:
				visual.pivot_offset = card.size * 0.5 - visual.position
				visual.rotation_degrees = tilt


## Запас предметов: нижний угол своей стороны стола, ниже руки карт и
## левее/правее ближнего края доски, чтобы не перекрывать клетки 10×8.
func _build_item_panel(root: Control, color: int) -> void:
	var p := PanelContainer.new()
	p.name = "ItemsWhite" if color == ChessGame.WHITE else "ItemsBlack"
	var sb := _box(PANEL_BG, BRASS_DIM)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.custom_minimum_size = Vector2(212, 0)
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	if color == ChessGame.WHITE:
		p.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		p.grow_horizontal = Control.GROW_DIRECTION_END
		p.position = Vector2(10, -36)
	else:
		p.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		p.position = Vector2(-222, -36)
	root.add_child(p)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(col)
	var title := _make_label(col, 16, Color(1, 0.92, 0.75) if color == ChessGame.WHITE else Color(0.82, 0.7, 1.0))
	title.text = "Предметы белых" if color == ChessGame.WHITE else "Предметы перчаток"
	# Плашка «Наручников»: цепь и пояснение, видна, пока предметы скованы.
	var badge := PanelContainer.new()
	badge.name = "CuffsBadge"
	var bsb := _box(Color(0.12, 0.08, 0.05, 0.95), Color(0.85, 0.7, 0.45, 0.95))
	bsb.content_margin_left = 6
	bsb.content_margin_right = 6
	bsb.content_margin_top = 3
	bsb.content_margin_bottom = 3
	bsb.set_corner_radius_all(8)
	badge.add_theme_stylebox_override("panel", bsb)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var brow := HBoxContainer.new()
	brow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(brow)
	var chain := ItemSymbol.new()
	chain.kind = ChaosGame.Item.CUFFS
	chain.color = Color(0.9, 0.78, 0.5)
	chain.custom_minimum_size = Vector2(28, 28)
	chain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brow.add_child(chain)
	var bl := _make_label(brow, 13, Color(1, 0.88, 0.62))
	bl.name = "Text"
	bl.text = "Скованы: предметы закрыты на ход"
	badge.visible = false
	col.add_child(badge)
	_cuff_badges.append(badge)
	var rows := VBoxContainer.new()
	rows.name = "Rows"
	rows.add_theme_constant_override("separation", 4)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(rows)
	_item_panels.append(p)
	_item_titles.append(title)
	_item_rows.append(rows)


## Перерисовывает публичные запасы обеих сторон. input_ok — можно ли сейчас
## выбирать предметы; lock — причина, по которой выбор закрыт (режим карты);
## selected_kind — предмет, выбранный для текущего действия (-1 — нет).
func update_items(game: ChaosGame, input_ok: bool, lock := "", selected_kind := -1) -> void:
	for color in [ChessGame.WHITE, ChessGame.BLACK]:
		var seat := _seat(color)
		var active: bool = game.side_to_move == color and not game.is_over()
		_item_titles[seat].text = "Предметы перчаток" if color != player_color else (
			"Предметы белых" if color == ChessGame.WHITE else "Предметы чёрных")
		var box := _item_rows[seat]
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
		for kind in game.dealt_items:
			var n := game.item_count(color, kind)
			var ok := false
			var reason := ""
			var sel: bool = active and selected_kind == kind
			if active:
				var st := game.item_status(kind)
				ok = st.ok and input_ok and lock == ""
				if sel:
					reason = "Выбран: сделайте ход или отмените (Esc)"
				elif not st.ok and st.code != ChaosGame.ItemBlock.CUFFED:
					# «Наручники» объясняет одна плашка над рядами, не каждая строка.
					reason = ChaosGame.item_block_text(st)
				elif lock != "":
					reason = lock
			var row := ItemFace.make(kind, n, ok, reason, sel)
			row.pressed.connect(func(k: int): item_chosen.emit(k))
			box.add_child(row)
		var sb: StyleBoxFlat = _item_panels[seat].get_theme_stylebox("panel")
		sb.border_color = BRASS_ACTIVE if active else BRASS_DIM
		var cuffed: bool = game.cuffed[color] > 0
		_cuff_badges[seat].visible = cuffed
		if cuffed:
			var who := "Ваши предметы" if color == player_color else "Предметы перчаток"
			(_cuff_badges[seat].find_child("Text", true, false) as Label).text = "%s скованы на ход" % who


## Видна ли плашка «Наручников» у участника (0 — игрок, 1 — соперник).
func cuffs_badge_visible(seat: int) -> bool:
	return _cuff_badges[seat].visible


func item_faces(color: int) -> Array[ItemFace]:
	var out: Array[ItemFace] = []
	for c in _item_rows[_seat(color)].get_children():
		if c is ItemFace and not c.is_queued_for_deletion():
			out.append(c)
	return out


## Эффект «Пепельницы»: рубашка карты в руке жертвы тлеет и рассыпается пеплом.
## Вид карты не показывается — только рубашка.
func play_burn(color: int) -> void:
	var box := _hand_cards[_seat(color)]
	var at := box.global_position + Vector2(box.size.x / 2.0 - CardFace.MINI_SIZE.x / 2.0, 0)
	at.y = clampf(at.y, 8.0, _root.size.y - CardFace.MINI_SIZE.y - 8.0)
	var back := CardFace.make(-1, -1, false, false, "", true)
	back.name = "BurningCard"
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(back)
	back.global_position = at
	back.pivot_offset = CardFace.MINI_SIZE / 2.0
	_burn_nodes.append(back)
	var t := back.create_tween()
	t.tween_property(back, "modulate", Color(1.0, 0.55, 0.25, 1.0), 0.18)
	t.tween_property(back, "modulate", Color(0.35, 0.33, 0.36, 0.0), 0.75)
	t.parallel().tween_property(back, "scale", Vector2(0.92, 0.15), 0.75).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_callback(_drop_burn_node.bind(back))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 + color
	for i in 16:
		var flake := ColorRect.new()
		flake.name = "Ash"
		flake.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flake.size = Vector2(4, 4) * rng.randf_range(0.7, 1.6)
		flake.color = Color(0.55, 0.53, 0.56, 0.9) if i % 3 else Color(1.0, 0.5, 0.2, 0.9)
		_root.add_child(flake)
		flake.global_position = at + Vector2(rng.randf_range(6, 66), rng.randf_range(10, 94))
		_burn_nodes.append(flake)
		var ft := flake.create_tween().set_parallel()
		var delay := rng.randf_range(0.1, 0.4)
		ft.tween_property(flake, "position", flake.position + Vector2(rng.randf_range(-25, 25), -rng.randf_range(50, 110)), 1.0).set_delay(delay)
		ft.tween_property(flake, "modulate:a", 0.0, 1.0).set_delay(delay)
		ft.chain().tween_callback(_drop_burn_node.bind(flake))


func _drop_burn_node(n: Control) -> void:
	_burn_nodes.erase(n)
	if is_instance_valid(n):
		n.queue_free()


func burn_effect_active() -> bool:
	for n in _burn_nodes:
		if is_instance_valid(n) and n.name == "BurningCard":
			return true
	return false


## Перезапуск: убрать временные эффекты.
func clear_effects() -> void:
	for back in _deal_backs:
		back.queue_free()
	_deal_backs.clear()
	for n in _burn_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_burn_nodes.clear()


## Все видимые элементы интерфейса, которые перехватывают клики мыши.
func blocking_controls() -> Array[Control]:
	var out: Array[Control] = []
	for c in _root.find_children("*", "Control", true, false):
		var ctl := c as Control
		if ctl.is_visible_in_tree() and ctl.mouse_filter == Control.MOUSE_FILTER_STOP and not ctl.is_queued_for_deletion():
			out.append(ctl)
	return out


func _build_action_panel(root: Control) -> void:
	_action_panel = PanelContainer.new()
	_action_panel.name = "CardAction"
	_action_panel.add_theme_stylebox_override("panel", _box(Color(0.05, 0.04, 0.1, 0.9), Color(0.45, 0.95, 0.9, 0.85)))
	_action_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_action_panel.position = Vector2(-330, 132)
	_action_panel.custom_minimum_size = Vector2(660, 0)
	_action_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_action_panel)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	_action_panel.add_child(col)
	_action_label = _make_label(col, 18, Color(0.85, 1, 0.97))
	_action_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)
	_confirm_button = Button.new()
	_confirm_button.name = "Confirm"
	_confirm_button.text = "Подтвердить (Enter)"
	_confirm_button.add_theme_font_size_override("font_size", 18)
	_confirm_button.custom_minimum_size = Vector2(220, 40)
	_confirm_button.pressed.connect(func(): action_confirmed.emit())
	row.add_child(_confirm_button)
	_cancel_button = Button.new()
	_cancel_button.name = "Cancel"
	_cancel_button.text = "Отмена (Esc)"
	_cancel_button.add_theme_font_size_override("font_size", 18)
	_cancel_button.custom_minimum_size = Vector2(180, 40)
	_cancel_button.pressed.connect(func(): action_cancelled.emit())
	row.add_child(_cancel_button)
	_action_panel.visible = false


## Перерисовывает обе руки. open_color — чья рука открыта лицом (-1 — ничья).
## input_ok — можно ли сейчас выбирать карты (не идёт анимация, раунд не окончен).
func update_hands(game: ChaosGame, open_color: int, input_ok: bool, local_turn := false) -> void:
	open_hand = open_color
	_near_seat = _seat(game.side_to_move) if local_turn else 0
	for color in [ChessGame.WHITE, ChessGame.BLACK]:
		var seat := _seat(color)
		var label := ChaosMatch.color_name(color).capitalize()
		_hand_titles[seat].text = label if color == player_color else label + " — перчатки"
		var active: bool = game.side_to_move == color and not game.is_over()
		var n: int = game.hand(color).size()
		_hand_info[seat].text = "Карт: %d · активаций: %d из %d" % [n, game.activations_left(color), ChaosGame.MAX_ACTIVATIONS]
		var sb: StyleBoxFlat = _hand_panels[seat].get_theme_stylebox("panel")
		sb.border_color = BRASS_ACTIVE if active else BRASS_DIM
		var alert := ""
		if active and n > 0:
			if game.is_in_check(color):
				alert = "Шах! Карты недоступны: отвечайте обычным ходом"
			elif game.activations_left(color) <= 0:
				alert = "Обе активации израсходованы"
		_hand_alert[seat].text = alert
		_hand_alert[seat].visible = alert != ""
		var box := _hand_cards[seat]
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
		var near := seat == _near_seat
		var show_faces: bool = open_color == color and active and near
		box.add_theme_constant_override("separation", 5 if show_faces else (-58 if near else -15))
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for c in game.hand(color):
			var card: CardFace
			if show_faces:
				var st := game.card_status(c.id)
				card = CardFace.make(c.id, c.kind, true, st.ok and input_ok, "Можно сыграть" if st.ok else ChaosGame.block_text(st))
				card.mouse_filter = Control.MOUSE_FILTER_STOP
				card.pressed.connect(func(id: int): card_chosen.emit(id))
				card.hovered.connect(_on_card_hovered)
			else:
				card = CardFace.make(-1, -1, false, false, "", not near)
			box.add_child(card)
		_layout_hand(seat, near, show_faces, n)
	# Увеличенная карта: выбранная для действия — постоянно, иначе по наведению.
	if selected_card_kind >= 0:
		_show_zoom(selected_card_kind, _selected_seat, "Выбрана: сделайте ход или Esc", true)
	else:
		_hide_zoom()


## The full text travels with the drawer. Hovering turns that same leaf in place.
func _on_card_hovered(card: CardFace, inside: bool) -> void:
	if inside and not card.has_meta("inspected"):
		card.set_meta("inspected", true)
		card.inspect()


func _layout_hand(seat: int, near: bool, opened: bool, count: int) -> void:
	var shelf := _hand_scrolls[seat]
	shelf.visible = count > 0
	var card_size := CardFace.FULL_SIZE if near else CardFace.MINI_SIZE
	var gap := _hand_cards[seat].get_theme_constant("separation")
	var width := minf(920, count * card_size.x + maxi(count - 1, 0) * gap + 16)
	var height := maxf(card_size.y, _hand_cards[seat].get_combined_minimum_size().y) + 10
	var anchor := 1.0 if near else 0.0
	var swapped := shelf.anchor_top != anchor
	shelf.anchor_top = anchor
	shelf.anchor_bottom = anchor
	shelf.anchor_left = 0.5 if near else 0.76
	shelf.anchor_right = shelf.anchor_left
	shelf.offset_left = -width / 2
	shelf.offset_right = width / 2
	var target := -height - 8 if opened else (-44.0 if near else -height + 45.0)
	if _hand_y[seat] == target and not swapped:
		return
	if _hand_slides[seat] and _hand_slides[seat].is_valid():
		_hand_slides[seat].kill()
	var start := shelf.offset_top
	if swapped or is_inf(_hand_y[seat]):
		start = target
	_hand_y[seat] = target
	var place := func(y: float):
		shelf.offset_top = y
		shelf.offset_bottom = y + height
	place.call(start)
	_hand_slides[seat] = shelf.create_tween()
	_hand_slides[seat].tween_method(place, start, target, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func in_hand_region(screen_point: Vector2, opened: bool) -> bool:
	var shelf := _hand_scrolls[_near_seat]
	if not visible or not shelf.visible:
		return false
	var point := _root.get_global_transform_with_canvas().affine_inverse() * screen_point
	var rect := shelf.get_rect()
	# Include the path the pointer takes while the hand is still rising.
	rect.position.y = _root.size.y - (rect.size.y + 24 if opened else 44.0)
	rect.size.y = _root.size.y - rect.position.y
	return rect.has_point(point)


func deal_from(screen_point: Vector2, counts: Array) -> void:
	var start := _root.get_global_transform_with_canvas().affine_inverse() * screen_point
	for seat in 2:
		var box := _hand_cards[seat]
		var count := mini(int(counts[seat]), box.get_child_count())
		for i in count:
			var dest := box.get_child(box.get_child_count() - count + i) as CardFace
			var back := TextureRect.new()
			back.texture = preload("res://assets/card_portraits/back.png")
			back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			back.size = Vector2(72, 100)
			back.pivot_offset = back.size / 2
			back.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_root.add_child(back)
			_deal_backs.append(back)
			back.position = start - back.pivot_offset
			back.rotation = -0.15
			back.hide()
			var receiver := weakref(dest) as WeakRef
			dest.modulate.a = 0.0
			var end := dest.get_global_rect().get_center() - back.pivot_offset
			var fly := back.create_tween()
			fly.tween_interval(0.10 * (2 * i + seat))
			fly.tween_callback(back.show)
			fly.tween_property(back, "position", end, 0.46).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			fly.parallel().tween_property(back, "rotation", 0.09 if seat == 0 else -0.12, 0.46)
			fly.tween_callback(func():
				var card := receiver.get_ref() as CardFace
				if card:
					card.modulate.a = 1.0
				_deal_backs.erase(back)
				back.queue_free())

## Карта, выбранная для действия (kind -1 — снять). seat_color — чья карта.
func set_selected_card(kind: int, seat_color: int) -> void:
	selected_card_kind = kind
	_selected_seat = _seat(seat_color)
	if kind >= 0:
		_show_zoom(kind, _selected_seat, "Выбрана: сделайте ход или Esc", true)
	else:
		_hide_zoom()


func _show_zoom(kind: int, seat: int, reason: String, playable: bool) -> void:
	if _zoom != null and is_instance_valid(_zoom) and not _zoom.is_queued_for_deletion() \
			and _zoom.kind == kind and _zoom_seat == seat and _zoom.reason == reason:
		return
	_hide_zoom()
	_zoom = CardFace.make(-2, kind, true, playable, reason)
	_info_label.hide()
	_zoom.name = "ZoomCard"
	_zoom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zoom.mouse_default_cursor_shape = Control.CURSOR_ARROW
	_zoom.tooltip_text = ""
	_zoom_seat = seat
	_root.add_child(_zoom)
	_zoom.inspect()
	_place_zoom.call_deferred()


## Под панелью руки своей стороны, по центру панели.
func _place_zoom() -> void:
	if _zoom == null or not is_instance_valid(_zoom):
		return
	var panel := _hand_panels[_zoom_seat].get_global_rect()
	_zoom.size = CardFace.FULL_SIZE
	_zoom.global_position = Vector2(panel.position.x + (panel.size.x - CardFace.FULL_SIZE.x) / 2.0, panel.end.y + 10.0)


## Кадр сравнения редкостей (--card-sheet): открытые карты рядом поверх
## затемнения. Для скриншотов и ревью оформления, в игре не используется.
func show_card_sheet(kinds: Array) -> void:
	var shade := ColorRect.new()
	shade.name = "CardSheet"
	shade.color = Color(0.02, 0.03, 0.05, 0.72)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(shade)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 48)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.set_anchors_preset(Control.PRESET_CENTER)
	shade.add_child(row)
	for k in kinds:
		var f := CardFace.make(-3, k, true, true, "")
		f.custom_minimum_size = CardFace.FULL_SIZE
		row.add_child(f)
	row.reset_size()
	row.position = (_root.size - row.size) / 2.0


func _hide_zoom() -> void:
	_info_label.show()
	if _zoom != null and is_instance_valid(_zoom):
		_zoom.queue_free()
	_zoom = null


## Увеличенная карта на экране (проверки): вид или -1.
func zoom_kind() -> int:
	return _zoom.kind if _zoom != null and is_instance_valid(_zoom) and not _zoom.is_queued_for_deletion() else -1


func _seat(color: int) -> int:
	return ChaosMatch.Participant.PLAYER if color == player_color else ChaosMatch.Participant.OPPONENT


func show_action(text: String, can_confirm: bool) -> void:
	_action_panel.visible = true
	_action_label.text = text
	_confirm_button.disabled = not can_confirm


func hide_action() -> void:
	_action_panel.visible = false
	_action_label.text = ""


func is_action_open() -> bool:
	return _action_panel.visible


## Все видимые лицевые карты (для проверок скрытия руки).
func visible_card_faces() -> Array[CardFace]:
	var out: Array[CardFace] = []
	for box in _hand_cards:
		for c in box.get_children():
			if c is CardFace and c.face_up and c.is_visible_in_tree():
				out.append(c)
	return out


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


## Этап 5: перчатки выбирают ход (строка хода и отметка в панели).
var thinking := false


func update_status(game: ChessGame, busy: bool) -> void:
	var color := 1 - game.side_to_move if busy else game.side_to_move
	var turn := "Ход белых" if color == ChessGame.WHITE else "Ход чёрных"
	if busy:
		_turn_label.text = "Перчатка делает ход…" if color != player_color else turn + "…"
	elif thinking and not game.is_over():
		_turn_label.text = turn + " — перчатки выбирают ход…"
	elif game.is_over():
		_turn_label.text = "Раунд окончен"
	else:
		_turn_label.text = turn if color == player_color else turn + " — перчатки"
	var check := not busy and game.result != ChessGame.Result.CHECKMATE and not game.is_over() and game.is_in_check()
	_check_label.text = "Шах!" if check else ""
	_check_label.visible = check
	_last_label.text = describe_last_move(game)
	_last_label.visible = _last_label.text != ""
	_frozen_label.text = describe_frozen(game) if not busy and not game.is_over() else ""
	_frozen_label.visible = _frozen_label.text != ""
	_result_panel.visible = result_enabled and game.is_over() and not busy
	if _result_panel.visible:
		_result_title.text = result_title(game)
		_result_reason.text = result_reason(game)


## Плашка матча: номер раунда (или режим) и счёт. Пустой round_text — скрыть.
func set_match_line(round_text: String, score_text: String) -> void:
	_round_label.text = round_text
	_score_label.text = score_text
	_score_label.visible = score_text != ""
	_score_panel.visible = round_text != ""


func match_line() -> String:
	if not _score_panel.visible:
		return ""
	return (_round_label.text + " " + _score_label.text).strip_edges()


func set_info(text: String) -> void:
	_info_label.text = text


func show_promotion(show: bool) -> void:
	_promo_panel.visible = show


func is_promotion_open() -> bool:
	return _promo_panel.visible


func describe_move(m: ChessMove) -> String:
	var color := ChessGame.color_of(m.piece)
	var is_player := color == player_color
	var who := ChaosMatch.color_name(color).capitalize() if is_player else "Перчатка"
	var name: String = PIECE_NAMES[absi(m.piece)]
	var from_n := m.from_name if m.from_name != "" else ChessMove.square_name(m.from)
	var to_n := m.to_name if m.to_name != "" else ChessMove.square_name(m.to)
	var s := "%s %s → %s" % [name, from_n, to_n]
	match m.flag:
		ChessMove.Flag.CASTLE_KING: s = "короткая рокировка"
		ChessMove.Flag.CASTLE_QUEEN: s = "длинная рокировка"
		ChessMove.Flag.EN_PASSANT: s += ", взятие на проходе"
		ChessMove.Flag.ROOK_STEP: s += " по диагонали"
		ChessMove.Flag.SIDE_STEP: s += " вбок"
	if m.is_capture() and m.flag != ChessMove.Flag.EN_PASSANT:
		s += ", бьёт: %s" % PIECE_NAMES[absi(m.captured)]
	if m.is_promotion():
		s += ", превращение в: %s" % PIECE_NAMES[m.promotion]
	if m.has_item():
		var verb_i := "использовали" if is_player else "использовала"
		if m.item_kind == ChaosGame.Item.CUFFS:
			var whose := "чёрных" if m.piece > 0 else "белых"
			return "%s %s «Наручники»: предметы %s закрыты на их ход. Затем %s" % [who, verb_i, whose, s]
		if m.item_kind == ChaosGame.Item.HAMMER:
			var whom: String = PIECE_NAMES.get(absi(m.item_target_piece), "фигура")
			return "%s %s «Молоток» (скована фигура: %s %s), затем %s" % [who, verb_i, whom, m.item_target_name, s]
		var victim := "чёрных" if m.piece > 0 else "белых"
		return "%s %s «Пепельницу»: сгорела карта %s, в руке %d. Затем %s" % [who, verb_i, victim, m.hand_after, s]
	if not m.has_card():
		return "%s: %s" % [who, s]
	var card := "«%s»" % ChaosGame.CARD_NAMES[m.card_kind]
	var verb := "сыграли" if is_player else "сыграла"
	if m.card_kind == ChaosGame.Card.ROOK_STEP or m.card_kind == ChaosGame.Card.SIDE_STEP:
		return "%s %s %s: %s" % [who, verb, card, s]
	if m.card_kind == ChaosGame.Card.BARRIER:
		return "%s %s %s на %s, затем %s" % [who, verb, card, m.effect_square_name, s]
	if m.card_kind == ChaosGame.Card.RIFT:
		return "%s %s %s: доска расколота до конца следующего хода, затем %s" % [who, verb, card, s]
	return "%s %s %s: доска %d×8 → %d×8, затем %s" % [who, verb, card, m.width_before, m.width_after, s]


## Действующие ограничения стороны, чья очередь: «Молоток», преграда,
## раскол, «Наручники». Одна строка под строкой хода.
static func describe_frozen(game: ChessGame) -> String:
	if not game is ChaosGame:
		return ""
	var g := game as ChaosGame
	var parts: PackedStringArray = []
	var f: Vector2i = g.frozen[game.side_to_move]
	if f != ChessMove.NO_SQUARE:
		parts.append("Под «Молотком»: %s %s не ходит в этот ход" % [PIECE_NAMES[absi(game.piece_at(f))], game.square_name(f)])
	if g.has_barrier():
		parts.append("Барьер %s" % g.square_name(g.barrier))
	if g.has_rift():
		parts.append("Раскол: %s" % ("закроется после этого хода" if g.rift_left == 1 else "ещё %d хода" % g.rift_left))
	if g.cuffed[game.side_to_move] > 0:
		parts.append("Наручники: предметы закрыты")
	return " · ".join(parts)


func describe_last_move(game: ChessGame) -> String:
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
			return "Мёртвая позиция. Ни одна сторона не может поставить мат."
		ChessGame.Result.THREEFOLD_REPETITION:
			return "Троекратное повторение позиции."
		ChessGame.Result.FIFTY_MOVE_RULE:
			return "Правило 50 ходов: 50 ходов каждой стороны без взятий и ходов пешкой."
	return ""
