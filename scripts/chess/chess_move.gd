class_name ChessMove
extends RefCounted
## Один шахматный ход. Создаётся только генератором ходов ChessGame,
## поэтому все поля уже согласованы с позицией, в которой ход легален.

## ROOK_STEP — диагональный шаг ладьи по карте «Косой шаг».
## SIDE_STEP — шаг пешки вбок по карте «Боковой шаг».
enum Flag { NORMAL, DOUBLE_PUSH, EN_PASSANT, CASTLE_KING, CASTLE_QUEEN, ROOK_STEP, SIDE_STEP }

const NO_SQUARE := Vector2i(-1, -1)

var from: Vector2i
var to: Vector2i
## Фигура со знаком: белые > 0, чёрные < 0 (см. ChessGame.PAWN и т.д.).
var piece: int = 0
## Взятая фигура со знаком, 0 — без взятия.
var captured: int = 0
## Клетка, на которой стояла взятая фигура (для взятия на проходе != to).
var capture_square: Vector2i = NO_SQUARE
## Тип фигуры превращения без знака (ChessGame.QUEEN...), 0 — нет.
var promotion: int = 0
var flag: int = Flag.NORMAL
## Для рокировки — откуда и куда идёт ладья.
var rook_from: Vector2i = NO_SQUARE
var rook_to: Vector2i = NO_SQUARE

## Заполняется при записи в историю. from/to — внутренние координаты доски
## той ширины, на которой ход сделан (board_width); имена — устойчивые.
var board_width := 8
var from_name := ""
var to_name := ""
## Карта хаоса, сыгранная в этом действии (ChaosGame.Card), -1 — без карты.
var card_kind := -1
var card_id := -1
var width_before := 8
var width_after := 8
## Предмет-помощник этого действия (ChaosGame.Item), -1 — без предмета.
var item_kind := -1
## «Молоток»: отмеченная фигура (координаты доски хода) и её устойчивое имя.
var item_target: Vector2i = NO_SQUARE
var item_target_name := ""
## Фигура-цель со знаком (для описания хода).
var item_target_piece := 0
## «Пепельница»: размер руки соперника после сжигания. Вид карты не хранится.
var hand_after := -1
## «Барьер»: клетка преграды (координаты доски хода) и её устойчивое имя.
var effect_square: Vector2i = NO_SQUARE
var effect_square_name := ""


func has_item() -> bool:
	return item_kind >= 0


func has_card() -> bool:
	return card_kind >= 0


func is_capture() -> bool:
	return captured != 0


func is_castle() -> bool:
	return flag == Flag.CASTLE_KING or flag == Flag.CASTLE_QUEEN


func is_promotion() -> bool:
	return promotion != 0


## Имя клетки на доске 8×8. Для других ширин — ChessGame.square_name().
static func square_name(sq: Vector2i) -> String:
	return "%s%d" % [char(97 + sq.x), sq.y + 1]


func uci() -> String:
	var s := square_name(from) + square_name(to)
	if promotion != 0:
		s += ["", "p", "n", "b", "r", "q", "k"][promotion]
	return s
