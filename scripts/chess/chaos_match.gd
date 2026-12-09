class_name ChaosMatch
extends RefCounted
## Матч до трёх матов (этап 4). Только данные и переходы, без узлов сцены.
## Партия текущего раунда (ChaosGame) живёт отдельно: матч хранит счёт,
## номер раунда, руки для следующей раздачи и выбор игроков между раундами.
##
## Переходы:
##   PLAYING ──record_result()──▶ ROUND_RESULT ──begin_handoff()──▶ HANDOFF(игрок)
##   HANDOFF ──confirm_ready()──▶ CHOOSING ──choose_*()──▶ HANDOFF(соперник) ──▶ CHOOSING
##   CHOOSING(соперник) ──choose_*()──▶ добор обоим ──▶ PLAYING (следующий раунд)
##   PLAYING ──record_result() с третьим очком──▶ MATCH_OVER ──new_match()──▶ PLAYING
## Каждый метод проверяет фазу, поэтому повторный вызов ничего не меняет.

enum Phase { PLAYING, ROUND_RESULT, HANDOFF, CHOOSING, MATCH_OVER }
## Что игрок делает с остатком руки.
enum Choice { NONE, KEEP_ONE, REDRAW_ALL }
enum Participant { PLAYER, OPPONENT }
## Режим матча (этап 5): против перчаток (соперник — бот) или два игрока.
enum Mode { VS_GLOVES, TWO_PLAYERS }

const MODE_NAMES := {
	Mode.VS_GLOVES: "Против перчаток",
	Mode.TWO_PLAYERS: "Два игрока",
}

const TARGET_SCORE := 3
## Сколько карт добирает игрок, оставивший одну карту.
const DRAW_AFTER_KEEP := 2

const PHASE_NAMES := {
	Phase.PLAYING: "игра",
	Phase.ROUND_RESULT: "итог раунда",
	Phase.HANDOFF: "передача управления",
	Phase.CHOOSING: "выбор карт",
	Phase.MATCH_OVER: "итог матча",
}

var phase: int = Phase.PLAYING
## Очки [игрок, соперник] независимо от цветов.
var score := [0, 0]
## Номер текущего раунда, с 1.
var round_number := 1
## Победитель матча (Participant) или -1.
var match_winner := -1
## Итог последнего завершённого раунда: {"result", "winner", "round"} или пусто.
var last_result := {}
## Виды карт, с которыми начинается текущий раунд: [игрок, соперник].
var round_hands := [[], []]
## Число новых карт в раздаче каждому участнику (оставленная карта уже в руке).
var drawn_counts := [0, 0]
## Остаток руки после раунда: [игрок, соперник], элементы {"id", "kind"} —
## копия руки из партии, поэтому сыгранных и сожжённых карт в нём нет.
var leftover := [[], []]
## Выбор между раундами по участникам, каждый {"choice", "keep_id", "keep_kind"}.
var choices := [{}, {}]
## Кто сейчас выбирает (или кому передают управление).
var chooser := Participant.PLAYER
## Сколько очков начислено за весь матч — для проверки «ровно одно за раунд».
var points_awarded := 0
## Режим матча. Меняется только вместе с новым матчем (main.start_new_match).
var mode: int = Mode.TWO_PLAYERS
## Сколько раз перчатки выбирали карты сами (проверки одиночного режима).
var bot_choices_made := 0
## Последний выбор перчаток (виден только тестам, не экрану).
var last_bot_choice := {}

var rng := RandomNumberGenerator.new()
var _scored_round := 0
## Партия текущего раунда (id экземпляра): итог чужой или прошлой партии
## не засчитывается. 0 — партия не привязана (тесты правил).
var _round_game_id := 0


func _init() -> void:
	rng.randomize()


## Воспроизводимая раздача (тесты, сценарии). seed < 0 — случайная.
func seed_deal(seed := -1) -> void:
	if seed < 0:
		rng.randomize()
	else:
		rng.seed = seed


## Новый матч: 0:0, раунд 1, новая раздача по правилам этапа 2.
## first_hands — явные руки первого раунда (сценарии), иначе случайные.
func new_match(first_hands: Array = []) -> void:
	phase = Phase.PLAYING
	score = [0, 0]
	round_number = 1
	match_winner = -1
	last_result = {}
	points_awarded = 0
	bot_choices_made = 0
	last_bot_choice = {}
	_scored_round = 0
	_round_game_id = 0
	_clear_choices()
	if first_hands.size() == 2:
		round_hands = [first_hands[0].duplicate(), first_hands[1].duplicate()]
	else:
		round_hands = [ChaosGame.random_kinds(rng), ChaosGame.random_kinds(rng)]
	for seat in 2:
		drawn_counts[seat] = round_hands[seat].size()


## Отладка и сценарии: начать с заданного счёта (например, 2:2).
func set_score(player: int, opponent: int) -> void:
	score = [clampi(player, 0, TARGET_SCORE - 1), clampi(opponent, 0, TARGET_SCORE - 1)]
	round_number = score[0] + score[1] + 1


func vs_gloves() -> bool:
	return mode == Mode.VS_GLOVES


## Ходит ли за этот цвет бот (только в режиме «Против перчаток»).
func is_bot_color(color: int) -> bool:
	return vs_gloves() and participant_for(color) == Participant.OPPONENT


func color_for(participant: int, next_round := false) -> int:
	var round_index := round_number if next_round else round_number - 1
	return (round_index + participant) % 2


func participant_for(color: int) -> int:
	return Participant.PLAYER if color == color_for(Participant.PLAYER) else Participant.OPPONENT


## Готовит партию раунда: классическая позиция 8×8, руки раунда,
## две активации и полный запас предметов (2 «Молотка» и 2 «Пепельницы»).
## История, права, отметки и счётчики — только этого раунда.
func setup_round(game: ChaosGame) -> bool:
	_round_game_id = game.get_instance_id()
	return game.setup(ChessGame.START_FEN, round_hands[participant_for(ChessGame.WHITE)],
		round_hands[participant_for(ChessGame.BLACK)], ChaosGame.full_stock())


func is_playing() -> bool:
	return phase == Phase.PLAYING


## Нужен ли экран между раундами (ввод в доску закрыт).
func is_between_rounds() -> bool:
	return phase != Phase.PLAYING


## Фиксирует итог раунда ровно один раз. Мат — +1 победителю, любая
## ничья — без очков. Возвращает true только при первом вызове за раунд.
func record_result(game: ChaosGame) -> bool:
	if phase != Phase.PLAYING or game == null or not game.is_over() or game.is_preview:
		return false
	if _scored_round == round_number:
		return false
	if _round_game_id != 0 and game.get_instance_id() != _round_game_id:
		return false
	_scored_round = round_number
	var winner := -1
	if game.result == ChessGame.Result.CHECKMATE:
		winner = participant_for(game.winner)
		score[winner] += 1
		points_awarded += 1
	last_result = {"result": game.result, "winner": winner, "round": round_number}
	for participant in [Participant.PLAYER, Participant.OPPONENT]:
		leftover[participant] = []
		for card in game.hand(color_for(participant)):
			leftover[participant].append({"id": card.id, "kind": card.kind})
	if winner >= 0 and score[winner] >= TARGET_SCORE:
		match_winner = winner
		phase = Phase.MATCH_OVER
	else:
		phase = Phase.ROUND_RESULT
	return true


## С экрана итога раунда — к передаче управления игроку. Против перчаток
## передавать устройство некому: игрок сразу видит только свой выбор.
func begin_handoff() -> bool:
	if phase != Phase.ROUND_RESULT:
		return false
	choices = [{}, {}]
	chooser = Participant.PLAYER
	phase = Phase.CHOOSING if vs_gloves() else Phase.HANDOFF
	return true


## Игрок, которому передали устройство, подтвердил готовность: его рука раскрыта.
func confirm_ready() -> bool:
	if phase != Phase.HANDOFF:
		return false
	phase = Phase.CHOOSING
	return true


## Рука, которую сейчас можно показать лицом (только выбирающему после
## подтверждения готовности), иначе пусто.
func visible_hand(participant: int) -> Array:
	if phase == Phase.CHOOSING and chooser == participant:
		return leftover[participant]
	return []


func has_chosen(participant: int) -> bool:
	return not choices[participant].is_empty()


## Оставить одну карту из остатка (по id) и добрать две.
func choose_keep(card_id: int) -> bool:
	if phase != Phase.CHOOSING or has_chosen(chooser):
		return false
	for c in leftover[chooser]:
		if c.id == card_id:
			choices[chooser] = {"choice": Choice.KEEP_ONE, "keep_id": c.id, "keep_kind": c.kind}
			_after_choice()
			return true
	return false


## Сбросить остаток (или подтвердить добор при пустой руке) и взять три.
func choose_redraw() -> bool:
	if phase != Phase.CHOOSING or has_chosen(chooser):
		return false
	choices[chooser] = {"choice": Choice.REDRAW_ALL, "keep_id": -1, "keep_kind": -1}
	_after_choice()
	return true


func _after_choice() -> void:
	if chooser == Participant.PLAYER:
		chooser = Participant.OPPONENT
		if vs_gloves():
			_bot_choose()
			return
		phase = Phase.HANDOFF
		return
	_deal_next_round()


## Выбор перчаток в одиночном матче: по своему остатку руки (GloveBot).
## Пустая рука — добор трёх. Вид оставленной карты нигде не показывается.
func _bot_choose() -> void:
	var keep := GloveBot.choose_keep(leftover[Participant.OPPONENT])
	var ok := false
	if keep >= 0:
		for c in leftover[Participant.OPPONENT]:
			if c.id == keep:
				choices[Participant.OPPONENT] = {"choice": Choice.KEEP_ONE, "keep_id": c.id, "keep_kind": c.kind}
				ok = true
	if not ok:
		choices[Participant.OPPONENT] = {"choice": Choice.REDRAW_ALL, "keep_id": -1, "keep_kind": -1}
	bot_choices_made += 1
	last_bot_choice = choices[Participant.OPPONENT].duplicate()
	_deal_next_round()


## Добор после обоих подтверждений: оставленная карта + 2 новые или 3 новые.
## Пул и правила — как в раздаче этапа 2: виды равновероятны, повторы возможны.
func _deal_next_round() -> void:
	var next := [[], []]
	for c in [Participant.PLAYER, Participant.OPPONENT]:
		var ch: Dictionary = choices[c]
		if ch.choice == Choice.KEEP_ONE:
			next[c].append(ch.keep_kind)
			next[c].append_array(ChaosGame.draw_kinds(rng, DRAW_AFTER_KEEP))
		else:
			next[c].append_array(ChaosGame.draw_kinds(rng, ChaosGame.HAND_SIZE))
		drawn_counts[c] = next[c].size() - (1 if ch.choice == Choice.KEEP_ONE else 0)
	round_hands = next
	round_number += 1
	# Партия нового раунда ещё не создана: до setup_round ничего не засчитывается.
	_round_game_id = -1
	_clear_choices()
	phase = Phase.PLAYING


func _clear_choices() -> void:
	choices = [{}, {}]
	leftover = [[], []]
	chooser = Participant.PLAYER


## Перед уходом со сцены выбора (тестовые позиции): раскрытая рука снова
## закрывается, выбор ещё не сделан — вернувшись, игрок увидит экран передачи.
func conceal() -> void:
	# Против перчаток на экране только собственный выбор игрока — прятать не от кого.
	if phase == Phase.CHOOSING and not vs_gloves():
		phase = Phase.HANDOFF


static func color_name(color: int) -> String:
	return "белые" if color == ChessGame.WHITE else "чёрные"


func score_text() -> String:
	return "Игрок %d : %d Перчатки" % [score[0], score[1]]
