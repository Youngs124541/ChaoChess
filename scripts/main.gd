extends Node3D
## Раунд ChaoChess: связывает ChessGame (правила), BoardView (доска и
## фигуры), две перчатки и HUD. Состояние партии меняется сразу при
## подтверждении хода; анимация лишь догоняет его, а в конце фигуры
## пересобираются по состоянию, поэтому расстановка всегда ему соответствует.
##
## Карты хаоса (этап 2): режимы NORMAL / RESIZE_PREVIEW / ROOK_STEP. В режиме
## просмотра доска строится по копии партии ChaosGame.preview_resize(), игрок
## выбирает ход и подтверждает его — только тогда карта и ход применяются к
## партии одной записью. Отмена просто отбрасывает копию.
##
## Предметы (этап 3): режим ITEM. «Молоток» — сначала цель из зафиксированного
## набора, затем обычный ход; «Пепельница» — только обычный ход. Предмет,
## эффект и ход применяются одной операцией ChaosGame.apply_item().
##
## Матч (этап 4): ChaosMatch хранит счёт, номер раунда, руки следующей
## раздачи и выбор между раундами; партия раунда — по-прежнему `game`.
## Итог раунда фиксируется после анимации последнего хода (_sync_match),
## дальше MatchOverlay ведёт по экранам: итог → передача → выбор карт → …
## Режим тестовых позиций (F2, --position=N) играет отдельной партией:
## партия матча откладывается и возвращается по F1 без изменения счёта.
##
## Игра против перчаток (этап 5): режим выбирается при создании матча.
## В одиночном режиме за соперника ходит GloveBot: поиск идёт по шагам в
## _process (окно отзывчиво), перчатки «думают», ввод закрыт. Решение
## привязано к партии, ходу, раунду и номеру матча (_bot_ctx) и применяется
## один раз через правила партии, затем — обычная анимация перчатки.

## Этап 6А: SIDE_STEP («Боковой шаг» — как «Косой шаг»), BARRIER (сначала
## клетка преграды, затем ход на копии с преградой), RIFT (ход на копии с
## расколом). «Наручники» — третий предмет режима ITEM без цели.
## Временные эффекты видны на столе: преграда, разведённые половины доски
## с водой, цепь на перчатках или отметка у предметов игрока.

enum Mode { NORMAL, RESIZE_PREVIEW, ROOK_STEP, ITEM, SIDE_STEP, BARRIER, RIFT }

signal move_animation_finished

## Тайминги анимации перчатки, секунды.
@export var glove_fly_time := 0.27
@export var glove_grab_time := 0.08
@export var carry_time := 0.40
@export var glove_return_time := 0.30
@export var player_move_time := 0.4
## Сколько перчатка держит показанную карту соперника.
@export var card_show_time := 0.55
## Сколько показывается предмет и длится удар «Молотка».
@export var item_show_time := 0.45
@export var hammer_strike_time := 0.16
## Раскрытие и закрытие раскола, подъём преграды, секунды.
@export var rift_open_time := 0.7
@export var rift_close_time := 0.4
@export var barrier_rise_time := 0.35
@export var camera_position := Vector3(0, 10.0, 8.4)
@export var camera_target := Vector3(0, 0, -1.0)

@onready var camera: Camera3D = $Camera3D
@onready var board: BoardView = $Board
@onready var glove_left: Glove = $GloveLeft
@onready var glove_right: Glove = $GloveRight
@onready var hud: Hud = $Hud
@onready var archive: ArchiveRoom = $Archive

var game := ChaosGame.new()
var mode := Mode.NORMAL
## Карта, выбранная для текущего действия (-1 — нет).
var card_id := -1
## Копия партии с изменённой шириной в режиме RESIZE_PREVIEW.
var preview: ChaosGame = null
## Выбранный, но ещё не подтверждённый ход в режиме карты.
var pending: ChessMove = null
## Открыта ли лицом рука стороны, чья очередь.
var hand_open := false
var _hover_hand := false
var _in_hand_edge := false
var _board_pitch := 0.0
var _looking_down := false
var _look_tween: Tween
## Карта, которую сейчас показывает перчатка.
var card_prop: CardProp = null
## Явные руки из командной строки (--hands=ESR/RRE), иначе пусто.
var forced_hands: Array = []
## Предмет текущего действия (ChaosGame.Item) в режиме ITEM, иначе -1.
var item_kind := -1
## Набор целей «Молотка» на этот ход и выбранная цель.
var hammer_offer: Array[Vector2i] = []
var hammer_target := ChessMove.NO_SQUARE
## «Барьер»: выбранная клетка преграды до подтверждения.
var barrier_pick := ChessMove.NO_SQUARE
## Цепь «Наручников» на перчатках (пока предметы перчаток закрыты).
var glove_chain: Node3D = null
## «Наручники» у предметов игрока (пока его предметы закрыты).
var player_cuffs: Node3D = null
## Замок на подносе перчаток, пока их предметы скованы.
var glove_tray_cuffs: Node3D = null
## Тестовая раздача предметов в матче (--stock=test): плюс «Наручники».
var test_stock := false
## Предмет в руке перчатки / над доской во время анимации.
var item_prop: ItemProp = null
## Молоток, зависший над выбранной целью до подтверждения.
var aim_prop: ItemProp = null
## Эффекты предметов (искры удара, горящая карта) — убираются при перезапуске.
var _fx_nodes: Array[Node3D] = []
## Явный seed предметов (--item-seed=N или тестовая позиция), -1 — случайно.
var item_seed := -1
## Явный набор «Молотка» на первый ход (--hammer=b6,g7,h7), иначе пусто.
var forced_hammer: Array = []
var selected := ChessMove.NO_SQUARE
var targets := {}  # Vector2i -> Array[ChessMove]
var busy := false
var pending_promotion: Array[ChessMove] = []
var position_index := 0
## Перчатка, которая делала последний ход соперника (для тестов и отладки).
var active_glove: Glove

## Матч до трёх матов и его экраны между раундами.
var match_state := ChaosMatch.new()
var overlay: MatchOverlay
## Режим тестовых позиций: результаты не меняют счёт матча.
var sandbox := false
## Партия матча, отложенная на время тестовых позиций.
var _match_game: ChaosGame = null
var _cli_position := false
## Начальный счёт из командной строки (--score=2:2), применяется к первому матчу.
var _forced_score: Array = []

## Режим, с которым стартует первый матч (ChaosMatch.Mode), -1 — спросить
## на экране выбора режима. Тесты и --mode= задают его заранее.
var initial_mode := -1
## Бот перчаток и состояние его хода.
var bot := GloveBot.new()
## Явный seed выбора бота (--bot-seed=N, тесты), -1 — случайно.
var bot_seed := -1
var bot_thinking := false
## Сколько минимум «думают» перчатки, мс (чтобы ход было видно).
@export var bot_min_think_ms := 550
## Бюджет поиска на кадр, мкс.
@export var bot_budget_usec := 6000
## Сколько решений бота применено и последнее из них (проверки, отладка).
var bot_actions_applied := 0
var bot_last_action := {}
## Контекст текущего поиска: токен, партия, раунд, номер матча.
var _bot_ctx := {}
var _bot_token := 0
var _bot_started_ms := 0
## Поиск идёт в отдельном потоке (окно не подтормаживает). false — по шагам
## в _process с бюджетом bot_budget_usec на кадр.
var bot_use_thread := true
var _bot_thread: Thread = null
## Растёт с каждым новым матчем: решение старого матча не применяется.
var match_serial := 0

## Сценарии: позиция первого раунда (--start-fen=...) и кадр во время хода
## перчаток (--shot-bot=think:N / move:N — через N мс после начала раздумий
## или анимации первого хода перчаток после окончания --play).
var _start_fen := ""
var _shot_bot_phase := ""
var _shot_bot_ms := -1
var _shot_deadline := -1
## Кадр в момент применения предмета (--shot-item=событие:мс): show — предмет
## появился, raise — молоток занесён, hit — удар, burn — карта падает в чашу,
## lock — наручники защёлкнулись.
var _shot_item_event := ""

var _tween: Tween
var _shot_path := ""
var _shot_ms := -1
var _shot_after_play := false
var _play_queue: PackedStringArray = []
var _deal_rng := RandomNumberGenerator.new()
var _base_fov := 46.0


func _ready() -> void:
	camera.look_at_from_position(camera_position, camera_target)
	_base_fov = camera.fov
	_board_pitch = camera.rotation.x
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	board.build(game.width, game.height)
	glove_left.set_rest(Vector3(-4.05, 1.1, -4.9), Vector3(0.45, 0.45, 0.15))
	glove_right.set_rest(Vector3(4.05, 1.1, -4.9), Vector3(0.45, -0.45, -0.15))
	hud.new_round_requested.connect(new_round)
	hud.promotion_chosen.connect(_on_promotion_chosen)
	hud.card_chosen.connect(choose_card)
	hud.action_confirmed.connect(confirm_card_action)
	hud.action_cancelled.connect(cancel_card_mode)
	hud.item_chosen.connect(choose_item)
	overlay = MatchOverlay.new()
	overlay.name = "MatchOverlay"
	add_child(overlay)
	overlay.continue_requested.connect(continue_after_result)
	overlay.ready_confirmed.connect(confirm_handoff)
	overlay.keep_chosen.connect(choose_keep_card)
	overlay.redraw_chosen.connect(choose_redraw)
	overlay.new_match_requested.connect(_on_match_over_new_match)
	overlay.new_match_confirmed.connect(confirm_new_match)
	overlay.new_match_cancelled.connect(cancel_new_match)
	overlay.mode_chosen.connect(_on_mode_chosen)
	_deal_rng.randomize()
	_parse_args()
	if bot_seed >= 0:
		bot.seed_bot(bot_seed)
	# Старые сценарии (--play без --mode) — локальная игра вдвоём, как раньше.
	if initial_mode < 0 and not _play_queue.is_empty():
		initial_mode = ChaosMatch.Mode.TWO_PLAYERS
	if _cli_position:
		load_test_position(position_index)
	elif initial_mode >= 0:
		start_new_match(initial_mode)
	else:
		# Первый запуск: стол с начальной расстановкой, поверх — выбор режима.
		_show_game()
		_update_info()
		hud.visible = false
		overlay.open_mode_select(ChaosMatch.Mode.VS_GLOVES)
	if not _play_queue.is_empty():
		move_animation_finished.connect(_play_next_scripted)
		_play_next_scripted.call_deferred()
	if not _card_sheet.is_empty():
		hud.show_card_sheet.call_deferred(_card_sheet)


## Камера фиксирована, но на окнах уже 16:9 вертикальный угол растёт так,
## чтобы горизонтальный обзор не сужался и доска 10×8 оставалась видна целиком.
func _fit_camera() -> void:
	var vp := get_viewport().get_visible_rect().size
	if vp.y <= 0:
		return
	var aspect := vp.x / vp.y
	var ref := 16.0 / 9.0
	if aspect >= ref:
		camera.fov = _base_fov
	else:
		camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(_base_fov) / 2.0) * ref / aspect))


# --- Раунд ------------------------------------------------------------------------

## Новый раунд тестовой позиции (R, кнопка «Новый раунд»). В матче
## перезапуск раунда невозможен: R открывает подтверждение нового матча.
func new_round() -> void:
	if not sandbox:
		request_new_match()
		return
	_reset_view()
	var entry: Dictionary = TestPositions.LIST[position_index]
	var hands := _round_hands(entry)
	game.setup(entry.fen, hands[0], hands[1], entry.get("stock", ChaosGame.full_stock()))
	var seed: int = item_seed if item_seed >= 0 else int(entry.get("item_seed", -1))
	game.seed_items(seed)
	var offer: Array = forced_hammer if not forced_hammer.is_empty() else entry.get("hammer", [])
	if not offer.is_empty():
		game.set_hammer_candidates(offer)
	_show_game()
	_refresh_match_ui()


## Сбрасывает всё временное на сцене: анимацию, показанные карты и
## предметы, режим карты, выбор, превращение.
func _reset_view() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	Sfx.stop_all(self)
	cancel_bot()
	busy = false
	pending_promotion.clear()
	hud.show_promotion(false)
	_remove_card_prop()
	_remove_item_props()
	_remove_cuffs_visuals()
	hud.clear_effects()
	mode = Mode.NORMAL
	card_id = -1
	preview = null
	pending = null
	barrier_pick = ChessMove.NO_SQUARE
	_reset_item_choice()
	hand_open = false
	hud.hide_action()


## Строит доску, фигуры и перчатки по текущей партии.
func _show_game() -> void:
	hud.result_enabled = sandbox
	hud.player_color = ChessGame.WHITE if sandbox else match_state.color_for(ChaosMatch.Participant.PLAYER)
	board.view_from_black = hud.player_color == ChessGame.BLACK
	board.build_for(game)
	for g in [glove_left, glove_right]:
		g.idle = true
		g.reaction = 0.0
		g.set_pose(Glove.Pose.OPEN)
		g.set_glow(false)
		g.position = g.rest_position
		g.rotation = g.rest_rotation
	active_glove = null
	board.sync_from(game)
	_sync_effects(game)
	_clear_selection()
	_refresh()


func _update_info() -> void:
	if not sandbox and match_state.vs_gloves():
		hud.set_info("Против перчаток\nКарты — курсор вниз или H\nEnter — подтвердить · Esc — отмена\nR — новый матч · F2 — тесты")
		return
	if not sandbox:
		hud.set_info("Карты — курсор вниз или H\nEnter — подтвердить · Esc — отмена\nR — новый матч · F2 — тесты")
		return
	var entry: Dictionary = TestPositions.LIST[position_index]
	if position_index == 0:
		hud.set_info("Тестовый раунд с начальной расстановкой (вне матча)   R — заново   F2 — следующая позиция   F1 — вернуться к матчу")
	else:
		hud.set_info("Тестовая позиция %d/%d: %s. %s   (F2 — следующая, F1 — к матчу, R — заново)" % [
			position_index, TestPositions.LIST.size() - 1, entry.name, entry.hint])


## Руки раунда: из командной строки, из тестовой позиции или случайная раздача
## (только для обычной партии; старые тестовые позиции — с пустыми руками).
func _round_hands(entry: Dictionary) -> Array:
	if not forced_hands.is_empty():
		return forced_hands
	if entry.has("hands"):
		return entry.hands
	if position_index == 0:
		return [ChaosGame.random_kinds(_deal_rng), ChaosGame.random_kinds(_deal_rng)]
	return [[], []]


## Тестовая позиция (F2, --position=N): отдельная партия вне матча.
## Партия матча откладывается целиком и возвращается по F1.
func load_test_position(index: int) -> void:
	overlay.close_confirm()
	if not sandbox:
		match_state.conceal()
		_match_game = game
		game = ChaosGame.new()
		sandbox = true
	position_index = posmod(index, TestPositions.LIST.size())
	new_round()


# --- Матч ---------------------------------------------------------------------------

## Новый матч: счёт 0:0, раунд 1, новая раздача, классическая позиция.
func start_new_match(mode := -1) -> void:
	overlay.close_confirm()
	overlay.close_mode_select()
	if mode >= 0:
		match_state.mode = mode
	match_serial += 1
	sandbox = false
	_match_game = null
	position_index = 0
	match_state.new_match(forced_hands)
	if _forced_score.size() == 2:
		match_state.set_score(_forced_score[0], _forced_score[1])
		_forced_score = []
	_start_match_round()


## Раунд матча: классическая 8×8, руки из матча, 2 активации, 2+2 предмета.
## Партия создаётся заново, поэтому история, права, отметки «Молотка»
## и прочие временные эффекты прошлого раунда не переносятся.
func _start_match_round() -> void:
	_reset_view()
	game = ChaosGame.new()
	match_state.setup_round(game)
	if test_stock:
		game.setup(game.to_fen(), game.hand_kinds(ChessGame.WHITE), game.hand_kinds(ChessGame.BLACK), ChaosGame.test_stock())
	if _start_fen != "" and match_state.round_number == 1:
		game.setup(_start_fen, game.hand_kinds(ChessGame.WHITE), game.hand_kinds(ChessGame.BLACK),
			ChaosGame.test_stock() if test_stock else ChaosGame.full_stock())
		_start_fen = ""
	game.seed_items(item_seed)
	if not forced_hammer.is_empty() and match_state.round_number == 1:
		game.set_hammer_candidates(forced_hammer)
	_show_game()
	_refresh_match_ui()
	_show_deal(game, match_state.drawn_counts.duplicate())


func _show_deal(round_game: ChaosGame, counts: Array) -> void:
	await get_tree().process_frame
	if round_game == game and hud.visible and not overlay.is_open():
		hud.deal_from(camera.unproject_position(archive.deck.top_center()), counts)


## F1: вернуться из тестовых позиций к отложенному матчу в том же состоянии.
func return_to_match() -> void:
	if not sandbox:
		return
	sandbox = false
	position_index = 0
	if _match_game == null:
		start_new_match()
		return
	_reset_view()
	game = _match_game
	_match_game = null
	_show_game()
	_sync_match()
	_refresh_match_ui()


## Фиксирует итог раунда в матче (ровно один раз; в тестовых позициях — никогда).
func _sync_match() -> void:
	if sandbox or busy:
		return
	if match_state.record_result(game):
		_refresh_match_ui()
		_refresh()


## Ввод в доску закрыт: открыт экран матча или подтверждение.
func is_board_locked() -> bool:
	return overlay.is_open() or (not sandbox and not match_state.is_playing()) or is_bot_turn()


func _refresh_match_ui() -> void:
	hud.result_enabled = sandbox
	_update_info()
	if sandbox:
		overlay.show_for(null)
		hud.visible = true
		hud.set_match_line("Тестовая позиция — вне матча", "Счёт матча не меняется (F1)")
		return
	var ph := match_state.phase
	hud.set_match_line("Матч до %d матов · раунд %d" % [ChaosMatch.TARGET_SCORE, match_state.round_number], match_state.score_text())
	# Передача и выбор: стол и руки закрыты шторкой, HUD скрыт целиком.
	hud.visible = ph != ChaosMatch.Phase.HANDOFF and ph != ChaosMatch.Phase.CHOOSING
	var reason := Hud.result_reason(game) if ph == ChaosMatch.Phase.ROUND_RESULT or ph == ChaosMatch.Phase.MATCH_OVER else ""
	overlay.show_for(match_state, reason)
	_refresh_hands()


## «К выбору карт»: от итога раунда к закрытой передаче управления игроку.
func continue_after_result() -> bool:
	if sandbox or overlay.is_confirm_open() or not match_state.begin_handoff():
		return false
	_refresh_match_ui()
	return true


## Игрок, которому передали устройство, подтвердил готовность.
func confirm_handoff() -> bool:
	if sandbox or overlay.is_confirm_open() or not match_state.confirm_ready():
		return false
	_refresh_match_ui()
	return true


func choose_keep_card(card_id: int) -> bool:
	if sandbox or overlay.is_confirm_open() or not match_state.choose_keep(card_id):
		return false
	_after_match_choice()
	return true


func choose_redraw() -> bool:
	if sandbox or overlay.is_confirm_open() or not match_state.choose_redraw():
		return false
	_after_match_choice()
	return true


## После выбора экран сразу перестраивается: названия карт и выбор исчезают.
## Когда выбрали оба, матч уже добрал карты — начинается следующий раунд.
func _after_match_choice() -> void:
	if match_state.is_playing():
		_start_match_round()
	else:
		_refresh_match_ui()


## R в матче: подтверждение нового матча. Отмена возвращает всё как было.
func request_new_match() -> void:
	if sandbox:
		return
	overlay.open_confirm(match_state)


func confirm_new_match() -> void:
	if sandbox or not overlay.is_confirm_open():
		return
	start_new_match(overlay.selected_mode)


func cancel_new_match() -> void:
	overlay.close_confirm()


func _on_match_over_new_match() -> void:
	if not sandbox and match_state.phase == ChaosMatch.Phase.MATCH_OVER and not overlay.is_confirm_open():
		start_new_match(overlay.selected_mode)


## Экран выбора режима (первый запуск): новый матч в выбранном режиме.
func _on_mode_chosen(mode: int) -> void:
	if not overlay.is_mode_select_open():
		return
	start_new_match(mode)


## Клавиши экранов матча. true — событие обработано.
func _match_key(keycode: int) -> bool:
	if overlay.is_mode_select_open():
		match keycode:
			KEY_1, KEY_KP_1: _on_mode_chosen(ChaosMatch.Mode.VS_GLOVES)
			KEY_2, KEY_KP_2: _on_mode_chosen(ChaosMatch.Mode.TWO_PLAYERS)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: _on_mode_chosen(overlay.selected_mode)
		return true
	if overlay.is_confirm_open():
		match keycode:
			KEY_ESCAPE: cancel_new_match()
			KEY_G: overlay.select_mode(ChaosMatch.Mode.VS_GLOVES)
			KEY_T: overlay.select_mode(ChaosMatch.Mode.TWO_PLAYERS)
		return true
	if sandbox or match_state.is_playing():
		return false
	match keycode:
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			match match_state.phase:
				ChaosMatch.Phase.ROUND_RESULT: continue_after_result()
				ChaosMatch.Phase.HANDOFF: confirm_handoff()
				ChaosMatch.Phase.MATCH_OVER: _on_match_over_new_match()
				ChaosMatch.Phase.CHOOSING:
					if match_state.visible_hand(match_state.chooser).is_empty():
						choose_redraw()
		KEY_1, KEY_2, KEY_3:
			var cards := match_state.visible_hand(match_state.chooser)
			var i: int = keycode - KEY_1
			if i < cards.size():
				choose_keep_card(cards[i].id)
		KEY_0:
			if match_state.phase == ChaosMatch.Phase.CHOOSING:
				choose_redraw()
		KEY_G:
			if match_state.phase == ChaosMatch.Phase.MATCH_OVER:
				overlay.select_mode(ChaosMatch.Mode.VS_GLOVES)
		KEY_T:
			if match_state.phase == ChaosMatch.Phase.MATCH_OVER:
				overlay.select_mode(ChaosMatch.Mode.TWO_PLAYERS)
		KEY_R: request_new_match()
		KEY_F2: load_test_position(1)
	return true


# --- Ввод --------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	var motion := event is InputEventMouseMotion
	var click: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if not (motion or click) or not is_node_ready():
		return
	var edge := hud.in_hand_region(event.position, false)
	var entering := edge and not _in_hand_edge
	_in_hand_edge = edge
	if not can_accept_input() or mode != Mode.NORMAL:
		return
	if _hover_hand and hand_open and motion and not hud.in_hand_region(event.position, true):
		toggle_hand()
	elif not hand_open and edge and (entering or click) and not game.hand(game.side_to_move).is_empty():
		toggle_hand()
		_hover_hand = hand_open
		if click:
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if _match_key(event.keycode):
			return
		match event.keycode:
			KEY_R: new_round()  # в матче — подтверждение нового матча
			KEY_ESCAPE: _deselect()
			KEY_F1: return_to_match()
			KEY_F2: load_test_position(position_index + 1 if sandbox else 1)
			KEY_H, KEY_TAB: toggle_hand()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: confirm_card_action()
			KEY_M: choose_item(ChaosGame.Item.HAMMER)
			KEY_P: choose_item(ChaosGame.Item.ASHTRAY)
			KEY_C: choose_item(ChaosGame.Item.CUFFS)
			KEY_1, KEY_2, KEY_3:
				var i: int = event.keycode - KEY_1
				var h := game.hand(game.side_to_move)
				if hand_open and i < h.size():
					choose_card(h[i].id)
	elif event is InputEventMouseButton and event.pressed:
		if is_board_locked():
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			click_screen(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_deselect()


func screen_to_square(screen_pos: Vector2) -> Vector2i:
	return board.pick_square(camera.project_ray_origin(screen_pos), camera.project_ray_normal(screen_pos))


func click_screen(screen_pos: Vector2) -> void:
	click_square(screen_to_square(screen_pos))


func can_accept_input() -> bool:
	return not busy and not game.is_over() and not hud.is_promotion_open() and not is_board_locked()


## Партия, по которой строится доска: копия просмотра или сама партия.
func view_game() -> ChaosGame:
	if preview != null and mode in [Mode.RESIZE_PREVIEW, Mode.BARRIER, Mode.RIFT]:
		return preview
	return game


func click_square(s: Vector2i) -> void:
	if not can_accept_input():
		return
	if mode != Mode.NORMAL:
		_click_in_card_mode(s)
		return
	if s == ChessMove.NO_SQUARE:
		_deselect()
		return
	if targets.has(s):
		_commit(targets[s])
		return
	var p := game.piece_at(s)
	if p != ChessGame.EMPTY and ChessGame.color_of(p) == game.side_to_move and s != selected:
		_select(s)
	else:
		_deselect()


## Клик в режиме карты: выбор фигуры и клетки, повторный клик по выбранной
## клетке подтверждает действие. Промах сбрасывает выбор, но не карту.
func _click_in_card_mode(s: Vector2i) -> void:
	if pending != null and s == pending.to:
		confirm_card_action()
		return
	if mode == Mode.BARRIER and s != ChessMove.NO_SQUARE and not targets.has(s) and game.piece_at(s) == ChessGame.EMPTY:
		# Пустая клетка вне подсвеченных ходов — новое место преграды.
		set_barrier_square(s)
		return
	if mode == Mode.BARRIER and preview == null:
		_update_action()
		return
	if mode == Mode.ITEM and item_kind == ChaosGame.Item.HAMMER:
		# Сначала цель из набора; другая цель из набора меняет выбор,
		# если по этой клетке нельзя сходить выбранной фигурой.
		if s in hammer_offer and not targets.has(s):
			hammer_target = s
			pending = null
			_clear_selection()
			_place_aim_prop()
			_refresh_marks()
			_update_action()
			return
		if hammer_target == ChessMove.NO_SQUARE:
			_refresh_marks()
			_update_action()
			return
	if s != ChessMove.NO_SQUARE and targets.has(s):
		var moves: Array = targets[s]
		if moves.size() > 1:
			pending_promotion.assign(moves)
			hud.show_promotion(true)
			return
		pending = moves[0]
		_refresh_marks()
		_update_action()
		return
	pending = null
	var g := view_game()
	var p := g.piece_at(s) if s != ChessMove.NO_SQUARE else ChessGame.EMPTY
	var selectable := p != ChessGame.EMPTY and ChessGame.color_of(p) == g.side_to_move and s != selected
	if mode == Mode.ROOK_STEP and selectable:
		selectable = not game.rook_step_targets(s).is_empty()
	if mode == Mode.SIDE_STEP and selectable:
		selectable = not game.sidestep_targets(s).is_empty()
	if selectable:
		_select(s)
	else:
		_clear_selection()
		_refresh_marks()
	_update_action()


func _select(s: Vector2i) -> void:
	selected = s
	targets.clear()
	pending = null
	var moves: Array[ChessMove] = []
	match mode:
		Mode.ROOK_STEP: moves = game.rook_step_targets(s)
		Mode.SIDE_STEP: moves = game.sidestep_targets(s)
		_: moves = view_game().legal_moves_from(s)
	for m in moves:
		if not targets.has(m.to):
			targets[m.to] = []
		targets[m.to].append(m)
	_refresh_marks()


## Esc / ПКМ: закрыть выбор превращения, иначе выйти из режима карты,
## иначе снять выбор фигуры.
func _deselect() -> void:
	if busy or is_board_locked():
		return
	if hud.is_promotion_open():
		hud.show_promotion(false)
		pending_promotion.clear()
		_clear_selection()
		pending = null
		_refresh_marks()
		_update_action()
		return
	if mode != Mode.NORMAL:
		cancel_card_mode()
		return
	_clear_selection()
	_refresh_marks()
	if hand_open:
		hand_open = false
		_refresh_hands()


func _clear_selection() -> void:
	selected = ChessMove.NO_SQUARE
	targets.clear()


func _commit(moves: Array) -> void:
	if moves.size() > 1:
		pending_promotion.assign(moves)
		hud.show_promotion(true)
		return
	execute_move(moves[0])


func _on_promotion_chosen(piece_type: int) -> void:
	for m in pending_promotion:
		if m.promotion == piece_type:
			hud.show_promotion(false)
			pending_promotion.clear()
			if mode == Mode.NORMAL:
				execute_move(m)
			else:
				pending = m
				_refresh_marks()
				_update_action()
			return


# --- Карты хаоса ------------------------------------------------------------------------

func toggle_hand() -> void:
	if not can_accept_input() or mode != Mode.NORMAL:
		return
	_hover_hand = false
	hand_open = not hand_open
	_refresh_hands()


## Выбор карты из открытой руки: вход в просмотр размера или в «Косой шаг».
func choose_card(id: int) -> bool:
	if not can_accept_input() or mode != Mode.NORMAL or not hand_open:
		return false
	if not game.card_status(id).ok:
		return false
	var kind := game.card_kind(game.side_to_move, id)
	_clear_selection()
	pending = null
	barrier_pick = ChessMove.NO_SQUARE
	if kind == ChaosGame.Card.ROOK_STEP:
		mode = Mode.ROOK_STEP
	elif kind == ChaosGame.Card.SIDE_STEP:
		mode = Mode.SIDE_STEP
	elif kind == ChaosGame.Card.BARRIER:
		mode = Mode.BARRIER
		preview = null
	elif kind == ChaosGame.Card.RIFT:
		preview = game.preview_rift(id)
		if preview == null:
			return false
		mode = Mode.RIFT
		# Просмотр: половины доски приоткрываются, клики — по видимым клеткам.
		board.set_rift_gap(BoardView.RIFT_GAP)
		Sfx.play(self, "board")
	else:
		preview = game.preview_resize(id)
		if preview == null:
			return false
		mode = Mode.RESIZE_PREVIEW
		board.build_for(preview)
		board.sync_from(preview)
		if kind == ChaosGame.Card.SHRINK:
			board.show_ghost_columns([-1, preview.width])
	card_id = id
	hand_open = false
	Sfx.play(self, "paper")
	_refresh()
	return true


## «Барьер»: клетка преграды до подтверждения. Ход выбирается на копии
## партии с преградой, подсветка ходов пересчитывается.
func set_barrier_square(s: Vector2i) -> bool:
	if mode != Mode.BARRIER or busy or not game.barrier_square_ok(s):
		return false
	var pv := game.preview_barrier(card_id, s)
	if pv == null:
		return false
	preview = pv
	barrier_pick = s
	var keep := selected
	pending = null
	_clear_selection()
	board.set_barrier(s, true)
	Sfx.play(self, "stone")
	if keep != ChessMove.NO_SQUARE and not preview.legal_moves_from(keep).is_empty():
		_select(keep)
	_refresh_marks()
	_update_action()
	return true


## Отмена до подтверждения: доска, рука и очередь возвращаются как были.
func cancel_card_mode() -> void:
	if busy or mode == Mode.NORMAL:
		return
	var rebuild := mode == Mode.RESIZE_PREVIEW
	mode = Mode.NORMAL
	card_id = -1
	preview = null
	pending = null
	barrier_pick = ChessMove.NO_SQUARE
	_reset_item_choice()
	pending_promotion.clear()
	hud.show_promotion(false)
	_clear_selection()
	if rebuild:
		board.build_for(game)
		board.sync_from(game)
	_sync_effects(game)
	_refresh()


## Подтверждение: карта (или предмет) и ход применяются вместе.
## Повторный вызов ничего не делает.
func confirm_card_action() -> bool:
	if busy or mode == Mode.NORMAL or pending == null or game.is_over() or hud.is_promotion_open() or is_board_locked():
		return false
	if mode == Mode.ITEM:
		return _confirm_item()
	var ok := false
	match mode:
		Mode.RESIZE_PREVIEW:
			ok = game.apply_resize_card(card_id, pending.from, pending.to, pending.promotion)
		Mode.ROOK_STEP:
			ok = game.apply_rook_step(card_id, pending.from, pending.to)
		Mode.SIDE_STEP:
			ok = game.apply_sidestep(card_id, pending.from, pending.to)
		Mode.BARRIER:
			ok = game.apply_barrier_card(card_id, barrier_pick, pending.from, pending.to, pending.promotion)
		Mode.RIFT:
			ok = game.apply_rift_card(card_id, pending.from, pending.to, pending.promotion)
	if not ok:
		return false
	mode = Mode.NORMAL
	card_id = -1
	preview = null
	pending = null
	barrier_pick = ChessMove.NO_SQUARE
	board.clear_ghost_columns()
	if board.files != game.width:
		board.build_for(game)
		board.sync_from(game)
	_start_move_animation(game.history[-1])
	return true


# --- Предметы-помощники -------------------------------------------------------------

## Выбор предмета: открывает предварительный выбор цели и хода. Партия
## не меняется до подтверждения.
func choose_item(kind: int) -> bool:
	if not can_accept_input() or mode != Mode.NORMAL:
		return false
	if kind not in ChaosGame.ITEM_KINDS or not game.item_status(kind).ok:
		return false
	_clear_selection()
	pending = null
	hand_open = false
	mode = Mode.ITEM
	item_kind = kind
	hammer_target = ChessMove.NO_SQUARE
	hammer_offer = game.hammer_candidates() if kind == ChaosGame.Item.HAMMER else ([] as Array[Vector2i])
	_refresh()
	return true


func _reset_item_choice() -> void:
	item_kind = -1
	hammer_offer = []
	hammer_target = ChessMove.NO_SQUARE
	_remove_aim_prop()


func _confirm_item() -> bool:
	if item_kind == ChaosGame.Item.HAMMER and hammer_target == ChessMove.NO_SQUARE:
		return false
	if not game.apply_item(item_kind, hammer_target, pending.from, pending.to, pending.promotion):
		return false
	mode = Mode.NORMAL
	pending = null
	_reset_item_choice()
	_start_move_animation(game.history[-1])
	return true


func _place_aim_prop() -> void:
	_remove_aim_prop()
	if hammer_target == ChessMove.NO_SQUARE:
		return
	# Молоток занесён над выбранной целью: та же поза, с которой начинается удар.
	aim_prop = ItemProp.make_held(ChaosGame.Item.HAMMER)
	aim_prop.name = "AimHammer"
	add_child(aim_prop)
	var s := AIM_HAMMER_SCALE
	aim_prop.transform = Transform3D(_free_hold_basis(HAMMER_RAISED_ROLL).scaled(Vector3.ONE * s), _free_strike_origin(hammer_target, s))


func _remove_aim_prop() -> void:
	if aim_prop != null and is_instance_valid(aim_prop):
		aim_prop.queue_free()
	aim_prop = null


func _remove_item_props() -> void:
	if item_prop != null and is_instance_valid(item_prop):
		item_prop.queue_free()
	item_prop = null
	_remove_aim_prop()
	for fx in _fx_nodes:
		if is_instance_valid(fx):
			fx.queue_free()
	_fx_nodes.clear()


## Применяет легальный ход и запускает анимацию. Ввод заблокирован до конца.
func execute_move(m: ChessMove) -> bool:
	if busy or game.is_over() or is_board_locked():
		return false
	if mode != Mode.NORMAL:
		return false
	if not game.apply_move(m):
		return false
	_start_move_animation(game.history[-1])
	return true


func _start_move_animation(m: ChessMove) -> void:
	busy = true
	hand_open = false
	_clear_selection()
	_update_action()
	board.clear_marks()
	board.set_mark(m.from, BoardView.Mark.LAST_BLACK if m.piece < 0 else BoardView.Mark.LAST_WHITE)
	hud.update_status(game, busy)
	_refresh_hands()
	board.set_frozen_squares([])
	if ChessGame.color_of(m.piece) != hud.player_color:
		_animate_glove_move(m)
	else:
		_animate_player_move(m)


## Карта эффекта игрока: короткий показ карты над его краем стола.
func _add_player_card_flash(t: Tween, kind: int) -> void:
	t.tween_callback(_spawn_card_prop.bind(kind, Vector3(-2.2, 3.0, 2.4)))
	t.tween_interval(card_show_time * 0.6)
	t.tween_callback(_remove_card_prop)


## Видимая последовательность эффекта карты: карта → цель → результат.
## glove == null — ход игрока. Для «Барьера» перчатка указывает клетку и
## прижимает преграду; для «Раскола» обе перчатки разводят половины доски.
func _add_card_effect(t: Tween, glove: Glove, m: ChessMove) -> void:
	match m.card_kind:
		ChaosGame.Card.BARRIER:
			var sq := game.remap_square(m.effect_square, m.board_width)
			var at := board.square_to_world(sq)
			if glove != null:
				t.tween_callback(glove.set_pose.bind(Glove.Pose.POINT))
				t.tween_property(glove, "position", at + Vector3(-0.23 if glove.is_left else 0.23, 1.35, -0.3), glove_fly_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				t.parallel().tween_property(glove, "quaternion", Quaternion(Vector3.RIGHT, 1.0), glove_fly_time)
				t.tween_method(func(k: float):
					var tip := glove.index_tip()
					var target := at + Vector3.UP * lerpf(1.25, 0.65, k)
					glove.position += target - tip, 0.0, 1.0, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			t.tween_callback(board.set_barrier.bind(sq, false))
			t.tween_callback(Sfx.play.bind(self, "stone"))
			t.tween_method(board.set_barrier_rise, 0.0, 1.0, barrier_rise_time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			if glove != null:
				t.tween_callback(glove.set_pose.bind(Glove.Pose.OPEN))
		ChaosGame.Card.RIFT:
			if glove != null:
				_add_rift_gloves(t)
			else:
				t.tween_callback(Sfx.play.bind(self, "board"))
				t.tween_method(board.set_rift_gap, 0.0, BoardView.RIFT_GAP, rift_open_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Обе перчатки берутся за края доски у линии раскола и разводят половины.
func _add_rift_gloves(t: Tween) -> void:
	var half_w := board.files * BoardView.SQUARE / 2.0 + 0.45
	var far_side := board.rift_side_z(true)
	var near_side := board.rift_side_z(false)
	var lp := Vector3(-half_w, 0.55, far_side * 0.5 - 0.12)
	var rp := Vector3(half_w, 0.55, near_side * 0.5 + 0.12)
	for g in [glove_left, glove_right]:
		g.idle = false
		g.set_glow(true)
	t.tween_property(glove_left, "position", lp, glove_fly_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(glove_right, "position", rp, glove_fly_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(glove_left, "rotation", Vector3(0.6, -1.2, 0), glove_fly_time)
	t.parallel().tween_property(glove_right, "rotation", Vector3(0.6, 1.2, 0), glove_fly_time)
	t.tween_method(glove_left.set_grip, 0.0, 1.0, glove_grab_time)
	t.parallel().tween_method(glove_right.set_grip, 0.0, 1.0, glove_grab_time)
	t.tween_callback(Sfx.play.bind(self, "board"))
	var gap := BoardView.RIFT_GAP
	t.tween_method(func(k: float):
		board.set_rift_gap(k * gap)
		glove_left.position.z = lp.z + k * gap / 2.0 * signf(far_side)
		glove_right.position.z = rp.z + k * gap / 2.0 * signf(near_side), 0.0, 1.0, rift_open_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_method(glove_left.set_grip, 1.0, 0.0, glove_grab_time)
	t.parallel().tween_method(glove_right.set_grip, 1.0, 0.0, glove_grab_time)
	t.tween_property(glove_left, "position", glove_left.rest_position, glove_return_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	t.parallel().tween_property(glove_left, "rotation", glove_left.rest_rotation, glove_return_time)
	t.parallel().tween_property(glove_right, "position", glove_right.rest_position, glove_return_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	t.parallel().tween_property(glove_right, "rotation", glove_right.rest_rotation, glove_return_time)


## Конец хода: истёкшие эффекты уходят со стола (раскол смыкается,
## преграда опускается) — до пересборки фигур, чтобы конец был виден.
func _add_effect_expiry(t: Tween) -> void:
	if board.rift_gap > 0.001 and not game.has_rift():
		t.tween_callback(Sfx.play.bind(self, "board"))
		t.tween_method(board.set_rift_gap, board.rift_gap, 0.0, rift_close_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	if board.has_barrier_visual() and not game.has_barrier():
		t.tween_method(board.set_barrier_rise, 1.0, 0.0, barrier_rise_time * 0.7).set_ease(Tween.EASE_IN)


# --- Анимация -----------------------------------------------------------------------

func _new_tween() -> Tween:
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	return _tween


static func _arc(a: Vector3, b: Vector3, k: float, lift: float) -> Vector3:
	return a.lerp(b, k) + Vector3(0, sin(k * PI) * lift, 0)


func _animate_player_move(m: ChessMove) -> void:
	var t := _new_tween()
	if m.has_card() and m.card_kind in [ChaosGame.Card.SIDE_STEP, ChaosGame.Card.BARRIER, ChaosGame.Card.RIFT]:
		_add_player_card_flash(t, m.card_kind)
		_add_card_effect(t, null, m)
	if m.has_item():
		_add_item_effect(t, null, m)
	_add_slide(t, m.from, m.to, player_move_time, 0.5)
	if m.is_castle():
		_add_slide(t, m.rook_from, m.rook_to, player_move_time, 0.3, true)
	_add_capture(t, m, player_move_time * 0.7)
	if m.is_promotion():
		t.tween_callback(_promote_visual.bind(m))
		t.tween_interval(0.25)
	_add_effect_expiry(t)
	t.tween_callback(_finish_move)


func _add_slide(t: Tween, from: Vector2i, to: Vector2i, time: float, lift: float, parallel := false) -> void:
	var node := board.piece_node(from)
	if node == null:
		return
	var a := board.square_to_world(from)
	var b := board.square_to_world(to)
	var tw := t.parallel() if parallel else t
	tw.tween_method(func(k: float): node.position = _arc(a, b, k, lift), 0.0, 1.0, time) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Взятая фигура подпрыгивает и исчезает, когда атакующая почти на месте.
func _add_capture(t: Tween, m: ChessMove, delay: float, carried := false) -> void:
	if not m.is_capture():
		return
	var victim := board.piece_node(m.capture_square)
	if victim == null:
		return
	t.parallel().tween_callback(_knock_out.bind(victim, carried)).set_delay(delay)


func _knock_out(victim: Node3D, carried: bool) -> void:
	if not is_instance_valid(victim):
		return
	var vt := victim.create_tween().set_parallel()
	if carried:
		# Освободить клетку до начала посадки.
		vt.set_speed_scale(1.8)
	vt.tween_property(victim, "position", victim.position + Vector3(0, 0.2 if carried else 0.6, 0), 0.25).set_ease(Tween.EASE_OUT)
	vt.tween_property(victim, "rotation", Vector3(0.6, 3.0, 0.4), 0.3)
	vt.tween_property(victim, "scale", Vector3.ONE * 0.01, 0.3).set_trans(Tween.TRANS_SINE if carried else Tween.TRANS_BACK).set_ease(Tween.EASE_IN_OUT if carried else Tween.EASE_IN)
	vt.chain().tween_callback(victim.hide)


func _promote_visual(m: ChessMove) -> void:
	var node := board.piece_node(m.from)
	if node == null:
		return
	var at := node.position
	node.hide()
	var piece := m.promotion if m.piece > 0 else -m.promotion
	var fresh := board.spawn_loose(piece, at)
	fresh.scale = Vector3.ONE * 0.2
	fresh.create_tween().tween_property(fresh, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _pick_glove(from: Vector2i) -> Glove:
	return glove_left if board.square_to_world(from).x < 0.0 else glove_right


## Перчатка подлетает к фигуре, переносит её и возвращается на место.
func _animate_glove_move(m: ChessMove) -> void:
	# При рокировке берёт перчатка со стороны ладьи.
	var glove := _pick_glove(m.rook_from if m.is_castle() else m.from)
	active_glove = glove
	glove.idle = false
	glove.set_glow(true)
	var t := _new_tween()
	var other := glove_right if glove == glove_left else glove_left
	t.tween_property(other, "reaction", 1.0, 0.06)
	if m.has_card():
		_add_card_show(t, glove, m.card_kind)
		_add_card_effect(t, glove, m)
	if m.has_item():
		_add_item_effect(t, glove, m)
	_add_glove_carry(t, glove, m.from, m.to, m)
	if m.is_castle():
		_add_glove_carry(t, glove, m.rook_from, m.rook_to, null)
	# Возврат на место.
	t.tween_property(other, "reaction", 0.0, glove_return_time)
	t.parallel().tween_method(glove.reach, 1.0, 0.0, glove_return_time)
	t.parallel().tween_property(glove, "position", glove.rest_position, glove_return_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	# Кватернион: после хвата сбоку поворот возвращается кратчайшим путём.
	t.parallel().tween_property(glove, "quaternion", Quaternion.from_euler(glove.rest_rotation), glove_return_time)
	t.tween_callback(func():
		for g in [glove_left, glove_right]:
			g.idle = true
			g.set_glow(false)
			g.set_pose(Glove.Pose.OPEN))
	_add_effect_expiry(t)
	t.tween_callback(_finish_move)


const CARD_SCALE := 1.85


## Сначала видна рубашка. Раскрытые пальцы заходят сверху на угол,
## зажимают его, затем кисть выносит карту к центру стола.
func _add_card_show(t: Tween, glove: Glove, kind: int) -> void:
	var side := -1.0 if glove.is_left else 1.0
	var back := _card_frame(0.0, side)
	var wrist := back * glove.card_grip
	var approach := camera.global_basis * Vector3(-side * 0.34, 0.45, 0.0)
	var release := _card_frame(1.0, side) * glove.card_grip
	t.tween_callback(_deal_glove_card.bind(kind, side))
	t.tween_method(_deal_motion.bind(side), 0.0, 1.0, glove_fly_time * 0.86).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.parallel().tween_property(glove, "global_position", wrist.origin + approach, glove_fly_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(glove, "quaternion", wrist.basis.get_rotation_quaternion(), glove_fly_time).set_trans(Tween.TRANS_SINE)
	t.parallel().tween_method(glove.prepare_card, 0.0, 1.0, glove_fly_time)
	t.tween_property(glove, "global_position", wrist.origin, 0.13).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_method(glove.close_card, 0.0, 1.0, 0.12).set_trans(Tween.TRANS_SINE)
	t.tween_interval(0.06)
	t.tween_method(_turn_card.bind(glove, side), 0.0, 1.0, 0.48)
	t.tween_interval(card_show_time)
	t.tween_method(glove.close_card, 1.0, 0.0, glove_grab_time)
	t.tween_method(_discard_card.bind(side), 0.0, 1.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.parallel().tween_property(glove, "global_position", release.origin + camera.global_basis.y * 0.32, 0.13).set_trans(Tween.TRANS_SINE)
	t.parallel().tween_method(glove.prepare_card, 1.0, 0.0, 0.20)
	t.tween_callback(_remove_card_prop)
	t.tween_callback(glove.set_pose.bind(Glove.Pose.OPEN))


func _deal_glove_card(kind: int, side: float) -> void:
	_remove_card_prop()
	card_prop = CardProp.make(kind)
	add_child(card_prop)
	for child: Node3D in card_prop.get_children():
		child.position += Vector3(-side * 0.36, -0.59, 0)
	_deal_motion(0.0, side)


func _deal_motion(k: float, side: float) -> void:
	var back := _card_frame(0.0, side)
	var start := camera.to_global(Vector3(side * 2.45, 5.85, -11.0))
	var tilt := Basis(Vector3.BACK, -side * 0.32 * (1.0 - k))
	var size := lerpf(0.55, CARD_SCALE, k)
	card_prop.global_transform = Transform3D((back.basis * tilt).scaled(Vector3.ONE * size), start.lerp(back.origin, k))


## Точка зажима идёт по короткой дуге, поворот чуть отстаёт от подъёма.
func _card_frame(k: float, side: float) -> Transform3D:
	var travel := smoothstep(0.0, 1.0, k)
	var turn := smoothstep(0.08, 0.95, k)
	var arc := sin(PI * travel)
	var pivot := Vector3(side * lerpf(1.5, 0.72, travel), 0.74 + 0.35 * travel + 0.46 * arc, -10.6 + 1.1 * travel)
	var roll := side * (0.14 * (1.0 - travel) - 0.15 * arc)
	var settle := 0.08 * sin(PI * smoothstep(0.74, 1.0, k))
	var yaw := side * (2.82 * (1.0 - turn) - settle)
	var leaf := Basis(Vector3.BACK, roll) * Basis(Vector3.UP, yaw)
	return camera.global_transform * Transform3D(leaf, pivot)


func _turn_card(k: float, glove: Glove, side: float) -> void:
	var frame := _card_frame(k, side)
	glove.global_transform = frame * glove.card_grip
	card_prop.global_transform = frame.scaled_local(Vector3.ONE * CARD_SCALE)


func _discard_card(k: float, side: float) -> void:
	var frame := _card_frame(1.0, side)
	frame.origin += camera.global_basis * Vector3(-side * 0.8, -1.6, -0.6) * k
	frame.basis *= Basis(Vector3.BACK, -side * 0.42 * k)
	card_prop.global_transform = frame.scaled_local(Vector3.ONE * CARD_SCALE * (1.0 - 0.99 * k))


## Предмет в действии. glove == null — ход игрока: предмет появляется над
## доской сам. Иначе перчатка поднимает его, показывает и применяет.
## «Молоток» бьёт по цели (на ней появляются ледяные кольца),
## «Пепельница» — рубашка карты в руке соперника рассыпается пеплом.
func _add_item_effect(t: Tween, glove: Glove, m: ChessMove) -> void:
	if m.item_kind == ChaosGame.Item.CUFFS:
		_add_cuffs_effect(t, glove, m)
		return
	var hammer := m.item_kind == ChaosGame.Item.HAMMER
	var victim := 1 - ChessGame.color_of(m.piece)
	var target := game.remap_square(m.item_target, m.board_width) if hammer else ChessMove.NO_SQUARE
	if glove != null:
		var side := -1.0 if glove == glove_left else 1.0
		# Чашу перчатка выносит ближе к центру стола и наклоняет к камере:
		# сжигание должно читаться с игровой камеры.
		var show_pos := Vector3(side * 2.4, 2.5, -1.2) if hammer else Vector3(side * 1.6, 3.0, 1.4)
		t.tween_property(glove, "position", show_pos, glove_fly_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.parallel().tween_property(glove, "rotation", Vector3(0.45 if hammer else 0.6, 0, 0), glove_fly_time)
		t.tween_callback(_spawn_item_prop.bind(m.item_kind, glove))
		t.tween_interval(item_show_time)
	else:
		var at := Vector3(0, 2.6, 2.2) if not hammer else Vector3.ZERO
		t.tween_callback(_spawn_item_prop.bind(m.item_kind, null, at))
		t.tween_interval(item_show_time * 0.6)
	if hammer:
		_add_hammer_strike(t, glove, target)
	else:
		# Чаша — место действия: рубашка карты падает в неё, вспыхивает и тлеет.
		t.tween_callback(_start_card_burn)
		t.tween_interval(ItemFx.DROP_TIME)
		t.tween_callback(hud.play_burn.bind(victim))
		t.tween_callback(Sfx.play.bind(self, "burn"))
		t.tween_interval(ItemFx.BURN_TIME + 0.15)
	t.tween_callback(_drop_item_prop)


## Удар «Молотка». Перчатка (или сам молоток при ходе игрока) встаёт так,
## чтобы в нижней точке замаха ударная грань легла на верх фигуры-цели:
## замах — поворот вокруг оси пальцев, боёк идёт сбоку по дуге, хорошо
## видной с камеры; в момент удара — искры и сплющенная фигура.
func _add_hammer_strike(t: Tween, glove: Glove, target: Vector2i) -> void:
	var contact := _hammer_contact(target)
	if glove != null:
		var side := 1.0 if glove.is_left else -1.0
		var hs := float(ItemCatalog.entry(ChaosGame.Item.HAMMER)["hold_scale"])
		var strike_local := glove.hold_transform() * (ItemProp.held_marker(ChaosGame.Item.HAMMER, "Strike", not glove.is_left) * hs)
		var impact_rot := Vector3(0, 0, 0)
		var at := contact - Basis.from_euler(impact_rot) * strike_local
		var raised := Vector3(0, 0, side * HAMMER_RAISED_ROLL)
		t.tween_property(glove, "position", at + Vector3(0, 0.15, 0), glove_fly_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.parallel().tween_property(glove, "rotation", raised, glove_fly_time)
		t.tween_callback(glove.set_pose.bind(Glove.Pose.FIST))
		# Перчатка показывает цель: прицел под занесённым бойком.
		t.tween_callback(board.set_mark.bind(target, BoardView.Mark.HAMMER_TARGET))
		t.tween_interval(0.18)
		t.tween_callback(_arm_item_shot.bind("raise"))
		t.tween_method(_swing_glove.bind(glove, at + Vector3(0, 0.15, 0), at, side), 0.0, 1.0, hammer_strike_time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		t.tween_callback(_on_hammer_hit.bind(target))
		t.tween_callback(_spawn_impact.bind(contact))
		t.tween_callback(Sfx.play.bind(self, "metal"))
		t.tween_method(_swing_glove.bind(glove, at + Vector3(0, 0.15, 0), at, side), 1.0, 0.72, hammer_strike_time)
		t.tween_interval(0.14)
	else:
		var s := FREE_HAMMER_SCALE
		var origin := _free_strike_origin(target, s)
		t.tween_callback(func():
			if item_prop:
				item_prop.transform = Transform3D(_free_hold_basis(HAMMER_RAISED_ROLL).scaled(Vector3.ONE * s), origin))
		t.tween_callback(_arm_item_shot.bind("raise"))
		t.tween_method(_swing_free.bind(origin, s), 0.0, 1.0, hammer_strike_time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		t.tween_callback(_on_hammer_hit.bind(target))
		t.tween_callback(_spawn_impact.bind(contact))
		t.tween_callback(Sfx.play.bind(self, "metal"))
		t.tween_method(_swing_free.bind(origin, s), 1.0, 0.72, hammer_strike_time)
		t.tween_interval(0.14)


## Замах занесённого молотка (поворот вокруг оси пальцев).
const HAMMER_RAISED_ROLL := 1.45
## Масштаб молотка без перчатки: при ходе игрока и над выбранной целью.
const FREE_HAMMER_SCALE := 1.3
const AIM_HAMMER_SCALE := 1.15


## Точка контакта: верх фигуры-цели (или клетки, если фигуры нет).
func _hammer_contact(target: Vector2i) -> Vector3:
	var node := board.piece_node(target)
	var h := PieceFactory.height_of(absi(node.get_meta("piece"))) if node else 0.0
	return board.square_to_world(target) + Vector3(0, h + 0.02, 0)


## Молоток без перчатки держит «невидимая левая рука»: те же оси хвата.
func _free_hold_basis(roll: float) -> Basis:
	return Basis(Vector3(0, 0, 1), roll) * Basis(Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1))


## Где хват молотка без перчатки, чтобы в нижней точке грань легла на цель.
func _free_strike_origin(target: Vector2i, s: float) -> Vector3:
	var strike := ItemProp.held_marker(ChaosGame.Item.HAMMER, "Strike") * s
	return _hammer_contact(target) - _free_hold_basis(0.0) * strike


## k = 0 — молоток занесён, 1 — грань на цели.
func _swing_glove(k: float, glove: Glove, from: Vector3, to: Vector3, side: float) -> void:
	glove.rotation = Vector3(0, 0, side * HAMMER_RAISED_ROLL * (1.0 - k))
	glove.position = from.lerp(to, clampf(k, 0.0, 1.0))


func _swing_free(k: float, origin: Vector3, s: float) -> void:
	if item_prop != null and is_instance_valid(item_prop):
		item_prop.transform = Transform3D(_free_hold_basis(HAMMER_RAISED_ROLL * (1.0 - k)).scaled(Vector3.ONE * s), origin)


func _spawn_impact(at: Vector3) -> void:
	_arm_item_shot("hit")
	var fx := ItemFx.impact()
	fx.position = at
	add_child(fx)
	_fx_nodes.append(fx)


## Сжигание в чаше пепельницы (в руке перчатки или над доской).
func _start_card_burn() -> void:
	if item_prop == null or not is_instance_valid(item_prop):
		return
	_arm_item_shot("burn")
	var fx := ItemFx.card_burn()
	item_prop.add_child(fx)
	fx.transform = Transform3D(item_prop.model.transform.basis, item_prop.local_marker("BowlCenter"))
	_fx_nodes.append(fx)


## «Наручники»: предмет показывается, затем защёлкивается — цепь на
## перчатках или наручники у запаса предметов игрока.
func _add_cuffs_effect(t: Tween, glove: Glove, m: ChessMove) -> void:
	var victim := 1 - ChessGame.color_of(m.piece)
	var on_gloves := victim != hud.player_color
	if glove != null:
		var side := -1.0 if glove == glove_left else 1.0
		var show_pos := Vector3(side * 2.4, 2.5, -1.2)
		t.tween_property(glove, "position", show_pos, glove_fly_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.parallel().tween_property(glove, "rotation", Vector3(0.45, 0, 0), glove_fly_time)
		t.tween_callback(_spawn_item_prop.bind(ChaosGame.Item.CUFFS, glove))
		t.tween_interval(item_show_time)
		if not on_gloves:
			# Перчатка несёт наручники к предметам игрока и защёлкивает их.
			var tray := item_tray_position(true)
			t.tween_property(glove, "position", tray + Vector3(0, 1.1, -0.2), glove_fly_time * 1.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
			t.parallel().tween_property(glove, "rotation", Vector3(0.9, 0, 0), glove_fly_time)
			t.tween_callback(_drop_item_prop)
			t.tween_callback(_lock_player_cuffs.bind(true, true))
			t.tween_callback(Sfx.play.bind(self, "chain"))
			t.tween_interval(0.3)
		else:
			t.tween_callback(_drop_item_prop)
			t.tween_callback(_lock_glove_chain.bind(true, true))
			t.tween_callback(Sfx.play.bind(self, "chain"))
			t.tween_interval(0.35)
		return
	# Ход игрока: наручники появляются над столом и летят к цели.
	t.tween_callback(_spawn_item_prop.bind(ChaosGame.Item.CUFFS, null, Vector3(0, 2.6, 2.2)))
	t.tween_interval(item_show_time * 0.6)
	var dest := (glove_left.position + glove_right.position) / 2.0 if on_gloves else item_tray_position(true) + Vector3(0, 0.6, 0)
	t.tween_method(func(k: float):
		if item_prop != null and is_instance_valid(item_prop):
			item_prop.position = _arc(Vector3(0, 2.6, 2.2), dest, k, 0.8), 0.0, 1.0, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_callback(_drop_item_prop)
	if on_gloves:
		t.tween_callback(_lock_glove_chain.bind(true, true))
	else:
		t.tween_callback(_lock_player_cuffs.bind(true, true))
	t.tween_callback(Sfx.play.bind(self, "chain"))
	t.tween_interval(0.35)


## Где лежат запасы предметов на столе: игрок — слева у ближнего края,
## перчатки — справа у дальнего.
func item_tray_position(player: bool) -> Vector3:
	return archive.trays[0 if player else 1].lock_point()


## Цепь между запястьями перчаток: появляется при «Наручниках» на перчатках.
## snap — дужки защёлкиваются на запястьях с анимацией (цепь видна сразу).
func _lock_glove_chain(on: bool, snap := false) -> void:
	if on and snap:
		_arm_item_shot("lock")
	if on and glove_chain == null:
		for g in [glove_left, glove_right]:
			g.set_cuffed(true, snap)
		glove_chain = ItemProp.make_chain()
		add_child(glove_chain)
		_update_glove_chain()
		# Замок и на подносе перчаток: их запас закрыт.
		glove_tray_cuffs = _tray_cuffs_prop(false, snap)
	elif not on and glove_chain != null:
		glove_chain.queue_free()
		glove_chain = null
		for g in [glove_left, glove_right]:
			g.set_cuffed(false)
		if glove_tray_cuffs != null:
			glove_tray_cuffs.queue_free()
			glove_tray_cuffs = null


func _update_glove_chain() -> void:
	if glove_chain == null or not is_instance_valid(glove_chain):
		return
	ItemProp.stretch_chain(glove_chain, glove_left.wrist_position(), glove_right.wrist_position())


## Наручники у предметов игрока (его предметы закрыты на ход).
func _lock_player_cuffs(on: bool, snap := false) -> void:
	if on and snap:
		_arm_item_shot("lock")
	if on and player_cuffs == null:
		player_cuffs = _tray_cuffs_prop(true, snap)
	elif not on and player_cuffs != null:
		player_cuffs.queue_free()
		player_cuffs = null


## Большие наручники над подносом предметов участника: кольца обращены к
## камере, как замок на запасе. snap — дужки защёлкиваются.
func _tray_cuffs_prop(player: bool, snap := false) -> Node3D:
	var p := ItemProp.make(ChaosGame.Item.CUFFS)
	p.name = "PlayerCuffs" if player else "GloveTrayCuffs"
	add_child(p)
	p.position = item_tray_position(player) + Vector3(0, 0.28, 0.15)
	p.rotation = Vector3(1.05, 0.25 if player else -0.25, 0)
	p.scale = Vector3.ONE * 1.1
	if snap:
		p.snap_shut(0.2)
	return p


func _remove_cuffs_visuals() -> void:
	_lock_glove_chain(false)
	_lock_player_cuffs(false)


## Постоянные визуальные эффекты по состоянию партии g: преграда, раскол,
## наручники. Вызывается при показе партии, после хода и при отмене просмотра.
func _sync_effects(g: ChaosGame) -> void:
	board.set_barrier(g.barrier if g.has_barrier() else ChessMove.NO_SQUARE, true)
	board.set_rift_gap(BoardView.RIFT_GAP if g.has_rift() else 0.0)
	var opp := 1 - hud.player_color
	_lock_glove_chain(g.cuffed[opp] > 0)
	_lock_player_cuffs(g.cuffed[hud.player_color] > 0)


func _spawn_item_prop(kind: int, glove: Glove, at := Vector3.ZERO) -> void:
	_drop_item_prop()
	_arm_item_shot("show")
	var hold_scale := float(ItemCatalog.entry(kind)["hold_scale"])
	if glove != null:
		# Предмет в хвате перчатки: точка Grip модели — в точке хвата кулака.
		item_prop = ItemProp.make_held(kind, not glove.is_left)
		glove.add_child(item_prop)
		item_prop.transform = glove.hold_transform() * Transform3D(Basis.from_scale(Vector3.ONE * hold_scale), Vector3.ZERO)
		glove.set_pose(Glove.Pose.FIST if kind == ChaosGame.Item.HAMMER else Glove.Pose.SHOW)
	elif kind == ChaosGame.Item.HAMMER:
		item_prop = ItemProp.make_held(kind)
		add_child(item_prop)
		item_prop.position = at
	else:
		# Чаша и наручники появляются над столом, наклонённые к камере.
		item_prop = ItemProp.make(kind)
		add_child(item_prop)
		item_prop.position = at
		item_prop.rotation = Vector3(0.55, 0.0, 0.0)
		item_prop.scale = Vector3.ONE * 0.3
		item_prop.create_tween().tween_property(item_prop, "scale", Vector3.ONE * hold_scale * 1.15, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _on_hammer_hit(target: Vector2i) -> void:
	var node := board.piece_node(target)
	if node == null or not node.visible:
		return
	board.set_frozen_squares([target])
	var t := node.create_tween()
	t.tween_property(node, "scale", Vector3(1.15, 0.8, 1.15), 0.06)
	t.tween_property(node, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _drop_item_prop() -> void:
	if item_prop != null and is_instance_valid(item_prop):
		item_prop.queue_free()
	item_prop = null


func _spawn_card_prop(kind: int, at: Vector3) -> void:
	_remove_card_prop()
	card_prop = CardProp.make(kind)
	add_child(card_prop)
	card_prop.position = at + Vector3(-signf(at.x) * 0.9, -0.55, 0.7)
	card_prop.look_at(camera.global_position, Vector3.UP, true)
	card_prop.scale = Vector3.ONE * 0.3
	card_prop.create_tween().tween_property(card_prop, "scale", Vector3.ONE * 1.25, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _remove_card_prop() -> void:
	if card_prop != null and is_instance_valid(card_prop):
		card_prop.queue_free()
	card_prop = null


func _add_glove_carry(t: Tween, glove: Glove, from: Vector2i, to: Vector2i, m: ChessMove) -> void:
	var node := board.piece_node(from)
	if node == null:
		return
	var kind := absi(node.get_meta("piece"))
	var gap := BoardView.RIFT_GAP if m != null and m.card_kind == ChaosGame.Card.RIFT else board.rift_gap
	var a := board.square_to_world(from, gap)
	var b := board.square_to_world(to, gap)
	# Опускаем раскрытые пальцы по обе стороны навершия.
	var grip_tf := glove.grip_transform(kind)
	var grip := grip_tf.origin
	var grip_q := grip_tf.basis.get_rotation_quaternion()
	var approach := grip + Vector3(0, 0.42, -0.10)
	t.tween_property(glove, "position", a + approach, glove_fly_time).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(glove, "quaternion", grip_q, glove_fly_time)
	t.parallel().tween_method(glove.reach, 1.0 if m == null else 0.0, 1.0, glove_fly_time)
	t.tween_property(glove, "position", a + grip, glove_grab_time * 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_method(glove.wrap_piece.bind(kind), 0.0, 1.0, glove_grab_time * 2.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_callback(_arm_item_shot.bind("grab"))
	t.tween_interval(0.075)
	# Общая траектория: вертикальные взлёт и посадка, без скольжения в хвате.
	var duration := carry_time + minf(0.12, maxf(0, a.distance_to(b) - 2.0) * 0.035)
	t.tween_method(func(k: float):
		var lift := sin(smoothstep(0.0, 1.0, k) * PI) * 0.95
		if m == null:
			# Второй перенос рокировки: ладья проходит над крестом короля.
			lift = 1.3 * smoothstep(0.0, 0.38, minf(k, 1.0 - k))
		var p := a.lerp(b, smoothstep(0.12, 0.88, k)) + Vector3.UP * lift
		node.position = p
		glove.position = p + grip, 0.0, 1.0, duration)
	if m != null:
		_add_capture(t, m, duration * 0.28, true)
	t.tween_interval(0.04)
	t.tween_method(glove.wrap_piece.bind(kind), 1.0, 0.0, glove_grab_time * 1.25).set_trans(Tween.TRANS_SINE)
	t.tween_property(glove, "position", b + approach, glove_grab_time * 1.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if m != null and m.is_promotion():
		t.tween_callback(_promote_visual.bind(m))
		t.tween_interval(0.3)


func _finish_move() -> void:
	busy = false
	if board.files != game.width:
		board.build_for(game)
	board.sync_from(game)
	_sync_effects(game)
	_refresh()
	_sync_match()
	move_animation_finished.emit()


# --- Отображение ---------------------------------------------------------------------

func _refresh() -> void:
	_refresh_marks()
	hud.update_status(game, busy)
	_refresh_hands()
	_update_action()


func _refresh_hands() -> void:
	archive.deck.fit_beside_board(board.files)
	if hand_open != _looking_down:
		_looking_down = hand_open
		if _look_tween and _look_tween.is_valid():
			_look_tween.kill()
		_look_tween = camera.create_tween()
		var pitch := _board_pitch - deg_to_rad(3.0) if hand_open else _board_pitch
		_look_tween.tween_property(camera, "rotation:x", pitch, 0.20).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	hud.update_hands(game, game.side_to_move if hand_open else -1, can_accept_input() and mode == Mode.NORMAL,
		sandbox or not match_state.vs_gloves())
	_refresh_items()


func _refresh_items() -> void:
	var lock := ""
	if mode == Mode.RESIZE_PREVIEW or mode == Mode.ROOK_STEP:
		lock = "Выбрана карта: предмет с ней не совмещается"
	elif mode == Mode.ITEM:
		lock = "Уже выбран другой предмет"
	hud.update_items(game, can_accept_input(), lock, item_kind if mode == Mode.ITEM else -1)
	# Объёмные запасы на краях стола: игрок слева, перчатки справа.
	for seat in archive.trays.size():
		var color := hud.player_color if seat == 0 else 1 - hud.player_color
		var counts := []
		for k in game.dealt_items:
			counts.append(game.item_count(color, k))
		archive.trays[seat].set_stock(game.dealt_items, counts, game.side_to_move == color and not game.is_over())


func _update_action() -> void:
	var card_mode := mode != Mode.NORMAL and mode != Mode.ITEM and card_id >= 0 and not busy
	hud.set_selected_card(game.card_kind(game.side_to_move, card_id) if card_mode else -1, game.side_to_move)
	if mode == Mode.NORMAL or busy:
		hud.hide_action()
		return
	if mode == Mode.ITEM:
		hud.show_action(_item_action_text(), pending != null and (item_kind != ChaosGame.Item.HAMMER or hammer_target != ChessMove.NO_SQUARE))
		return
	var kind := game.card_kind(game.side_to_move, card_id)
	var title := "«%s»" % ChaosGame.CARD_NAMES.get(kind, "?")
	var g := view_game()
	var text := ""
	if mode == Mode.SIDE_STEP:
		text = "%s: выберите свою пешку (подсвечены), затем пустую клетку слева или справа." % title
	elif mode == Mode.BARRIER:
		if barrier_pick == ChessMove.NO_SQUARE:
			text = "%s: щёлкните пустую клетку — там встанет преграда до конца ответа соперника." % title
		else:
			text = "%s на %s: ходы пересчитаны. Сделайте обычный ход (другая пустая клетка — перенести преграду)." % [title, game.square_name(barrier_pick)]
	elif mode == Mode.RIFT:
		text = "%s: щель между 4-й и 5-й горизонталями до конца вашего следующего хода. Выберите ход." % title
	elif mode == Mode.RESIZE_PREVIEW:
		var change := "новые вертикали %s и %s подсвечены" % [g.file_letter(0), g.file_letter(g.width - 1)] if g.width > game.width \
			else "вертикали %s и %s исчезнут" % [game.file_letter(0), game.file_letter(game.width - 1)]
		text = "%s: доска %d×8 → %d×8, %s. Выберите ход фигурой." % [title, game.width, g.width, change]
	else:
		text = "%s: выберите свою ладью (подсвечены), затем соседнюю клетку по диагонали." % title
	if pending != null:
		text = "%s: %s → %s. Подтвердите или отмените." % [title, g.square_name(pending.from), g.square_name(pending.to)]
		if mode == Mode.BARRIER:
			text = "«Барьер» на %s, затем %s → %s. Подтвердите или отмените." % [game.square_name(barrier_pick), g.square_name(pending.from), g.square_name(pending.to)]
	hud.show_action(text, pending != null)


func _item_action_text() -> String:
	var title := "«%s»" % ChaosGame.ITEM_NAMES[item_kind]
	var move := ""
	if pending != null:
		move = "затем %s %s → %s. Подтвердите (Enter) или отмените (Esc)." % [Hud.PIECE_NAMES[absi(pending.piece)],
			game.square_name(pending.from), game.square_name(pending.to)]
	if item_kind == ChaosGame.Item.CUFFS:
		if pending == null:
			return "%s: в свой следующий ход соперник не сможет применять предметы. Выберите обычный ход." % title
		return "%s: предметы соперника закрыты на его ход, %s" % [title, move]
	if item_kind == ChaosGame.Item.ASHTRAY:
		var n: int = game.hand(1 - game.side_to_move).size()
		if pending == null:
			return "%s: сгорит одна случайная карта соперника (в руке %d). Выберите обычный ход." % [title, n]
		return "%s: сгорит случайная карта соперника, %s" % [title, move]
	if hammer_target == ChessMove.NO_SQUARE:
		return "%s: выберите одну из %d оранжевых вражеских фигур. Она не сможет ходить в следующий ход соперника." % [title, hammer_offer.size()]
	var who: String = Hud.PIECE_NAMES[absi(game.piece_at(hammer_target))]
	if pending == null:
		return "%s → %s %s. Теперь сделайте обычный ход своей фигурой." % [title, who, game.square_name(hammer_target)]
	return "%s → %s %s, %s" % [title, who, game.square_name(hammer_target), move]


func _refresh_marks() -> void:
	board.clear_marks()
	var g := view_game()
	if mode == Mode.RESIZE_PREVIEW and g.width > game.width:
		for y in g.height:
			for x in [0, g.width - 1]:
				board.set_mark(Vector2i(x, y), BoardView.Mark.PREVIEW_ADD)
	if not game.history.is_empty():
		var last: ChessMove = game.history[-1]
		var kind := BoardView.Mark.LAST_BLACK if last.piece < 0 else BoardView.Mark.LAST_WHITE
		board.set_mark(g.remap_square(last.from, last.board_width), kind)
		board.set_mark(g.remap_square(last.to, last.board_width), kind)
	if game.is_in_check() and (not game.is_over() or game.result == ChessGame.Result.CHECKMATE):
		board.set_mark(g.king_square(game.side_to_move), BoardView.Mark.CHECK)
	if mode == Mode.ROOK_STEP:
		for m in game.rook_step_moves():
			board.set_mark(m.from, BoardView.Mark.CANDIDATE)
	if mode == Mode.SIDE_STEP and selected == ChessMove.NO_SQUARE:
		for m in game.sidestep_moves():
			board.set_mark(m.from, BoardView.Mark.CANDIDATE)
	if mode == Mode.BARRIER and barrier_pick != ChessMove.NO_SQUARE:
		board.set_mark(barrier_pick, BoardView.Mark.BARRIER)
	# Действующее ограничение «Молотка» (на доске просмотра — по той же фигуре).
	var frozen_now: Array = []
	for f in g.frozen:
		if f != ChessMove.NO_SQUARE:
			frozen_now.append(f)
			board.set_mark(f, BoardView.Mark.FROZEN)
	board.set_frozen_squares(frozen_now)
	if mode == Mode.ITEM and item_kind == ChaosGame.Item.HAMMER:
		for s in hammer_offer:
			board.set_mark(s, BoardView.Mark.HAMMER_TARGET if s == hammer_target else BoardView.Mark.HAMMER_OFFER)
	if selected != ChessMove.NO_SQUARE:
		board.set_mark(selected, BoardView.Mark.SELECTED)
		for s in targets:
			board.set_mark(s, BoardView.Mark.CAPTURE if targets[s][0].is_capture() else BoardView.Mark.MOVE)
	if pending != null:
		board.set_mark(pending.to, BoardView.Mark.PENDING)


# --- Перчатки-соперник (этап 5) ---------------------------------------------------------

## Сейчас ход перчаток в одиночном матче (ввод игрока в доску закрыт).
func is_bot_turn() -> bool:
	return not sandbox and match_state.vs_gloves() and match_state.is_playing() \
		and not game.is_over() and match_state.is_bot_color(game.side_to_move)


## Каждый кадр: начать поиск, продолжить его или применить готовое решение.
## Пока открыт экран или подтверждение, перчатки ждут.
func _bot_tick() -> void:
	if not bot_thinking:
		if is_bot_turn() and not busy and not overlay.is_open() and not hud.is_promotion_open():
			_start_bot()
		return
	if not is_bot_turn() or not _bot_ctx_valid():
		cancel_bot()
		return
	if _bot_thread != null:
		if _bot_thread.is_alive():
			return
		_bot_thread.wait_to_finish()
		_bot_thread = null
	if overlay.is_open() or busy:
		return
	if not bot.is_done():
		bot.step(bot_budget_usec)
		return
	if Time.get_ticks_msec() - _bot_started_ms < bot_min_think_ms:
		return
	execute_bot_decision(bot.decision, _bot_ctx.token)


func _start_bot() -> void:
	_bot_token += 1
	_bot_ctx = {"token": _bot_token, "game_id": game.get_instance_id(), "ply": game.history.size(),
		"round": match_state.round_number, "match": match_serial}
	bot_thinking = true
	_bot_started_ms = Time.get_ticks_msec()
	bot.begin(game)
	_arm_bot_shot("think")
	if bot_use_thread and not bot.is_done():
		_bot_thread = Thread.new()
		_bot_thread.start(_bot_worker)
	_set_gloves_thinking(true)
	_refresh()


func _bot_ctx_valid() -> bool:
	return not _bot_ctx.is_empty() and _bot_ctx.token == _bot_token and _bot_ctx.game_id == game.get_instance_id() \
		and _bot_ctx.ply == game.history.size() and _bot_ctx.round == match_state.round_number \
		and _bot_ctx.match == match_serial and not sandbox


## Поток поиска: только копии партии внутри бота, сцену не трогает.
func _bot_worker() -> void:
	while not bot.step(50000) and not bot.abort:
		pass


func _stop_bot_thread() -> void:
	if _bot_thread == null:
		return
	bot.abort = true
	_bot_thread.wait_to_finish()
	_bot_thread = null


func _exit_tree() -> void:
	_stop_bot_thread()
	Sfx.stop_all(self)


## Прерывает поиск и ожидающее решение (новый матч, тесты, новый раунд).
func cancel_bot() -> void:
	_stop_bot_thread()
	_bot_token += 1
	_bot_ctx = {}
	if bot_thinking:
		bot_thinking = false
		_set_gloves_thinking(false)


func _set_gloves_thinking(on: bool) -> void:
	hud.thinking = on
	for g in [glove_left, glove_right]:
		g.set_thinking(on)
		g.set_glow(on)


## Применяет решение бота: только своё (тот же токен), только к той же партии,
## тому же ходу, раунду и матчу. Действие подтверждается правилами один раз,
## затем — анимация перчатки. false — ничего не изменилось.
func execute_bot_decision(action: Dictionary, token: int) -> bool:
	if token != _bot_token or not bot_thinking or not _bot_ctx_valid():
		return false
	bot_thinking = false
	_set_gloves_thinking(false)
	_bot_ctx = {}
	if action.is_empty() or not is_bot_turn() or busy or not GloveBot.is_current(action, game):
		return false
	if not GloveBot.apply_action(action, game):
		push_error("Glove decision rejected by the rules: " + GloveBot.describe(action))
		return false
	bot_actions_applied += 1
	bot_last_action = action
	_arm_bot_shot("move")
	print("Перчатки (%s): %s за %d мс, вариантов %d" % [ChaosMatch.color_name(action.color), GloveBot.describe(action), bot.elapsed_ms, bot.candidates_total])
	if board.files != game.width:
		board.build_for(game)
		board.sync_from(game)
	_start_move_animation(game.history[-1])
	return true


# --- Аргументы командной строки (проверка и скриншоты) ---------------------------------
# godot --path . -- --position=3 --moves="e2e4 e7e5" --play="g1f3 b8c6" --screenshot=shot.png

func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--position="):
			position_index = posmod(arg.get_slice("=", 1).to_int(), TestPositions.LIST.size())
			_cli_position = true
		elif arg.begins_with("--play="):
			_play_queue = arg.get_slice("=", 1).split(" ", false)
		elif arg.begins_with("--screenshot="):
			_shot_path = arg.get_slice("=", 1)
		elif arg.begins_with("--shot-ms="):
			_shot_ms = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("--seed="):
			_deal_rng.seed = arg.get_slice("=", 1).to_int()
			match_state.seed_deal(arg.get_slice("=", 1).to_int())
		elif arg.begins_with("--score="):
			var sc := arg.get_slice("=", 1).split(":")
			if sc.size() == 2:
				_forced_score = [sc[0].to_int(), sc[1].to_int()]
		elif arg.begins_with("--hands="):
			forced_hands = parse_hands(arg.get_slice("=", 1))
		elif arg.begins_with("--item-seed="):
			item_seed = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("--hammer="):
			forced_hammer = Array(arg.get_slice("=", 1).split(",", false))
		elif arg.begins_with("--mode="):
			var m := arg.get_slice("=", 1).to_lower()
			initial_mode = ChaosMatch.Mode.TWO_PLAYERS if m in ["duo", "two", "2", "hotseat"] else ChaosMatch.Mode.VS_GLOVES
		elif arg.begins_with("--start-fen="):
			_start_fen = arg.substr("--start-fen=".length())
		elif arg.begins_with("--shot-bot="):
			var v := arg.get_slice("=", 1)
			_shot_bot_phase = v.get_slice(":", 0)
			_shot_bot_ms = v.get_slice(":", 1).to_int()
		elif arg.begins_with("--shot-item="):
			var v := arg.get_slice("=", 1)
			_shot_item_event = v.get_slice(":", 0)
			_shot_bot_ms = v.get_slice(":", 1).to_int()
		elif arg.begins_with("--bot-seed="):
			bot_seed = arg.get_slice("=", 1).to_int()
		elif arg.begins_with("--card-sheet="):
			_card_sheet = parse_hands(arg.get_slice("=", 1))[0]
		elif arg == "--stock=test":
			test_stock = true
		elif arg.begins_with("--bot-think-ms="):
			bot_min_think_ms = arg.get_slice("=", 1).to_int()
	if _shot_path != "" and _shot_bot_ms >= 0:
		_shot_ms = 1 << 30
	elif _shot_path != "" and _shot_ms < 0:
		_shot_after_play = true
		_shot_ms = 1500


## --card-sheet=PBF: показать открытые карты рядом (кадр сравнения редкостей).
var _card_sheet: Array = []


## Буквы карт в сценариях и --hands: E — «Расширение», S — «Сжатие»,
## R — «Косой шаг», P — «Боковой шаг», B — «Барьер», F — «Раскол поля».
const CARD_LETTERS := "ESRPBF"


## "ESR/RRE" -> [[EXPAND, SHRINK, ROOK_STEP], [ROOK_STEP, ROOK_STEP, EXPAND]].
static func parse_hands(text: String) -> Array:
	var out := [[], []]
	var parts := text.split("/")
	for i in mini(parts.size(), 2):
		for ch in parts[i]:
			var k := CARD_LETTERS.find(ch.to_upper())
			if k >= 0:
				out[i].append(k)
	return out


## Сценарий: "e2e4" — обычный ход; "E:a1z1", "S:e2e4", "R:d1e2" — карта и ход
## с подтверждением; "hand" — открыть руку; "preview:E" или "preview:E:b1z2" —
## войти в просмотр карты (и выбрать ход) без подтверждения.
func _play_next_scripted() -> void:
	if _play_queue.is_empty():
		return
	# Ход перчаток в одиночном матче: сценарий продолжится после их анимации.
	if is_bot_turn() or busy:
		return
	var u := _play_queue[0]
	_play_queue.remove_at(0)
	if u == "hand":
		toggle_hand()
		_play_next_scripted.call_deferred()
		return
	if _play_match_step(u):
		_play_next_scripted.call_deferred()
		return
	# "sel:e2" — выбрать фигуру без хода (кадр подсветки ходов).
	if u.begins_with("sel:"):
		click_square(view_game().square_from_name(u.get_slice(":", 1)))
		_play_next_scripted.call_deferred()
		return
	# "hover:2" — навести мышь на вторую мини-карту открытой руки (кадры).
	if u.begins_with("hover:"):
		var faces := hud.visible_card_faces()
		var i := u.get_slice(":", 1).to_int() - 1
		if i >= 0 and i < faces.size():
			faces[i].hovered.emit(faces[i], true)
		_play_next_scripted.call_deferred()
		return
	var parts := u.split(":")
	var item_letter := parts[1] if parts.size() >= 2 and parts[0] == "preview" else parts[0]
	if parts.size() >= 2 and item_letter in ["M", "A", "C"]:
		_play_scripted_item(parts)
		return
	if parts.size() >= 2:
		var only_preview := parts[0] == "preview"
		var letter := parts[1] if only_preview else parts[0]
		var mv := parts[2] if only_preview and parts.size() > 2 else ("" if only_preview else parts[1])
		var id := _hand_card_of_kind(CARD_LETTERS.find(letter.to_upper()))
		hand_open = true
		if id < 0 or not choose_card(id):
			push_error("Scripted card is unavailable: " + u)
			return
		# «Барьер»: "B:h7:a1a8" — сначала клетка преграды.
		if letter.to_upper() == "B" and mv.length() == 2:
			set_barrier_square(game.square_from_name(mv))
			var rest_i := 3 if only_preview else 2
			mv = parts[rest_i] if parts.size() > rest_i else ""
		if mv != "":
			var g := view_game()
			click_square(g.square_from_name(mv.substr(0, 2)))
			click_square(g.square_from_name(mv.substr(2, 2)))
			if mv.length() == 5:
				var promotion := "pnbrqk".find(mv[4].to_lower()) + 1
				if not hud.is_promotion_open() or promotion not in ChessGame.PROMOTION_CHOICES:
					cancel_card_mode()
					push_error("Scripted card promotion is illegal: " + u)
					return
				_on_promotion_chosen(promotion)
		if only_preview:
			_play_next_scripted.call_deferred()
		elif not confirm_card_action():
			push_error("Scripted card move is illegal: " + u)
		return
	var from := game.square_from_name(u.substr(0, 2))
	var to := game.square_from_name(u.substr(2, 2))
	var promo := "pnbrqk".find(u[4]) + 1 if u.length() > 4 else 0
	var m := game.find_move(from, to, promo)
	if m == null:
		push_error("Scripted move is illegal: " + u)
		return
	execute_move(m)


## Шаги экранов матча: "next" — к выбору карт, "ready" — подтвердить передачу,
## "keep:2" — оставить вторую карту (или "keep:R" — первую карту вида),
## "redraw" — сбросить всё и взять три (и добор при пустой руке),
## "newmatch" — кнопка «Новый матч», "R" — открыть подтверждение, "cancel" — отмена.
func _play_match_step(u: String) -> bool:
	var ok := true
	if u == "next":
		ok = continue_after_result()
	elif u == "ready":
		ok = confirm_handoff()
	elif u == "redraw":
		ok = choose_redraw()
	elif u == "newmatch":
		ok = match_state.phase == ChaosMatch.Phase.MATCH_OVER
		_on_match_over_new_match()
	elif u == "R":
		request_new_match()
	elif u == "cancel":
		cancel_new_match()
	elif u.begins_with("keep:"):
		var arg := u.get_slice(":", 1)
		var cards := match_state.visible_hand(match_state.chooser)
		var id := -1
		if arg.is_valid_int():
			var i := arg.to_int() - 1
			id = cards[i].id if i >= 0 and i < cards.size() else -1
		else:
			for c in cards:
				if id < 0 and c.kind == CARD_LETTERS.find(arg.to_upper()):
					id = c.id
		ok = choose_keep_card(id)
	else:
		return false
	if not ok:
		push_error("Scripted match step is unavailable: " + u)
	return true


## "M:b6:a1a8" — «Молоток» на b6, затем ход; "A:g6f7" — «Пепельница» и ход.
## С префиксом preview: действие выбирается, но не подтверждается
## ("preview:M", "preview:M:b6", "preview:M:b6:a1a8", "preview:A:g6f7").
## Цель "*" — первая фигура из набора «Молотка».
func _play_scripted_item(parts: PackedStringArray) -> void:
	var only_preview := parts[0] == "preview"
	var rest := parts.slice(2 if only_preview else 1)
	var letter := parts[1] if only_preview else parts[0]
	var kind := ChaosGame.Item.HAMMER if letter == "M" else (ChaosGame.Item.CUFFS if letter == "C" else ChaosGame.Item.ASHTRAY)
	if not choose_item(kind):
		push_error("Scripted item is unavailable: " + ":".join(parts))
		return
	var mv := ""
	if kind == ChaosGame.Item.HAMMER and rest.size() >= 1:
		# "*" — первая цель зафиксированного набора.
		click_square(hammer_offer[0] if rest[0] == "*" and not hammer_offer.is_empty() else game.square_from_name(rest[0]))
		mv = rest[1] if rest.size() >= 2 else ""
	elif kind != ChaosGame.Item.HAMMER and rest.size() >= 1:
		mv = rest[0]
	if mv != "":
		click_square(game.square_from_name(mv.substr(0, 2)))
		click_square(game.square_from_name(mv.substr(2, 2)))
		if mv.length() == 5:
			_on_promotion_chosen("pnbrqk".find(mv[4].to_lower()) + 1)
	if only_preview:
		_play_next_scripted.call_deferred()
	elif not confirm_card_action():
		push_error("Scripted item move is illegal: " + ":".join(parts))


func _hand_card_of_kind(kind: int) -> int:
	for c in game.hand(game.side_to_move):
		if c.kind == kind:
			return c.id
	return -1


var _elapsed_ms := 0.0


func _arm_item_shot(event: String) -> void:
	if _shot_path != "" and _shot_item_event == event and _shot_deadline < 0:
		_shot_deadline = Time.get_ticks_msec() + _shot_bot_ms


func _arm_bot_shot(phase: String) -> void:
	if _shot_path != "" and _shot_bot_phase == phase and _play_queue.is_empty() and _shot_deadline < 0:
		_shot_deadline = Time.get_ticks_msec() + _shot_bot_ms


func _process(delta: float) -> void:
	_bot_tick()
	_update_glove_chain()
	if _shot_path == "":
		return
	if _shot_deadline >= 0 and Time.get_ticks_msec() >= _shot_deadline:
		_shot_ms = 0
		_shot_after_play = false
	if _shot_after_play and (busy or bot_thinking or not _play_queue.is_empty() or is_bot_turn()):
		return
	_elapsed_ms += delta * 1000.0
	if _elapsed_ms >= _shot_ms:
		var img := get_viewport().get_texture().get_image()
		img.save_png(_shot_path)
		print("Screenshot saved: ", _shot_path)
		_shot_path = ""
		get_tree().quit()
