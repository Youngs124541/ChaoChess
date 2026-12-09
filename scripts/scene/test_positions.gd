class_name TestPositions
extends RefCounted
## Позиции для ручной проверки редких правил (F2 в игре или --position=N).
## Первая — обычная начальная расстановка со случайной раздачей карт.
## Позиции этапа 1 играются с пустыми руками (результаты те же, что раньше);
## позиции карт задают руки явно: "hands": [[белые], [чёрные]].
## Во всех позициях у игроков полный запас предметов (2 «Молотка» и
## 2 «Пепельницы»), если не задано "stock". Позиции этапа 6А (16–19)
## используют тестовую раздачу ChaosGame.test_stock() — плюс «Наручники». Позиции предметов (14, 15)
## воспроизводимы: "item_seed" фиксирует случайность, "hammer" — набор целей.

const LIST := [
	{"name": "Начальная расстановка", "fen": ChessGame.START_FEN, "hint": ""},
	{"name": "Мат перчаткой в 1 ход", "fen": "rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2",
		"hint": "Чёрные: ферзь d8 → h4, мат"},
	{"name": "Мат белыми в 1 ход", "fen": "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 4 4",
		"hint": "Белые: ферзь f3 → f7, мат"},
	{"name": "Пат в 1 ход", "fen": "7k/8/6Q1/8/8/8/8/K7 w - - 0 1", "hint": "Белые: ферзь g6 → f7, пат"},
	{"name": "Рокировка через атакованное поле", "fen": "4kr2/8/8/8/8/8/8/R3K2R w KQ - 0 1",
		"hint": "Король e1: g1 не подсвечен (f1 под ударом), c1 подсвечен"},
	{"name": "Рокировки перчаткой", "fen": "r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R w KQkq - 0 1",
		"hint": "Сделайте ход белыми, затем рокировку чёрными"},
	{"name": "Взятие на проходе", "fen": "4k3/3p4/8/4P3/2p5/8/1P6/4K3 w - - 0 1",
		"hint": "b2 → b4, перчатка c4 → b3 на проходе; затем d7 → d5 и e5 → d6"},
	{"name": "Превращение", "fen": "1n6/P6k/8/8/8/8/p6K/1N6 w - - 0 1",
		"hint": "a7 → b8 или a8 с выбором фигуры; затем a2 → b1 перчаткой"},
	{"name": "Правило 50 ходов", "fen": "4k3/8/8/8/8/8/8/R3K3 w - - 99 80", "hint": "Любой ход ладьёй или королём — ничья"},
	{"name": "Мёртвая позиция", "fen": "4k3/8/8/8/8/8/3r4/4K3 w - - 0 1", "hint": "Король e1 бьёт d2 — ничья"},
	{"name": "Троекратное повторение", "fen": "r3k3/8/8/8/8/8/8/4K1N1 w - - 0 1",
		"hint": "Конь g1–f3, король e8–d8, конь f3–g1, король d8–e8, повторить дважды"},
	{"name": "Карта «Расширение»", "fen": ChessGame.START_FEN,
		"hands": [[ChaosGame.Card.EXPAND, ChaosGame.Card.SHRINK, ChaosGame.Card.ROOK_STEP], [ChaosGame.Card.EXPAND, ChaosGame.Card.EXPAND, ChaosGame.Card.SHRINK]],
		"hint": "H → «Расширение» → ладья a1 → z1 → Enter. Доска станет 10×8"},
	{"name": "Карта «Сжатие»", "fen": "1nbqkbn1/1pppppp1/8/8/8/8/1PPPPPP1/1NBQKBN1 w - - 0 1",
		"hands": [[ChaosGame.Card.SHRINK, ChaosGame.Card.EXPAND, ChaosGame.Card.ROOK_STEP], [ChaosGame.Card.SHRINK, ChaosGame.Card.EXPAND, ChaosGame.Card.ROOK_STEP]],
		"hint": "Края пусты. H → «Сжатие» → e2 → e4 → Enter. Доска станет 6×8"},
	{"name": "«Косой шаг» перчатки с шахом", "fen": "4kr2/pp3ppp/8/8/8/8/PP3PPP/3RK3 b - - 0 1",
		"hands": [[ChaosGame.Card.ROOK_STEP, ChaosGame.Card.EXPAND, ChaosGame.Card.SHRINK], [ChaosGame.Card.ROOK_STEP, ChaosGame.Card.ROOK_STEP, ChaosGame.Card.EXPAND]],
		"hint": "Ход чёрных: H → «Косой шаг» → ладья f8 → e7 → Enter. Шах e1, карты белых закрыты до ответа"},
	{"name": "«Молоток» снимает единственную защиту", "fen": "7k/6pp/1n6/8/8/8/8/R5K1 w - - 0 1",
		"hands": [[ChaosGame.Card.EXPAND, ChaosGame.Card.SHRINK, ChaosGame.Card.ROOK_STEP], [ChaosGame.Card.EXPAND, ChaosGame.Card.ROOK_STEP, ChaosGame.Card.ROOK_STEP]],
		"item_seed": 14, "hammer": ["b6", "g7", "h7"],
		"hint": "M (или «Молоток») → конь b6 → ладья a1 → a8 → Enter. Конь скован — мат"},
	{"name": "«Пепельница» сжигает спасительную карту", "fen": "7k/8/6Q1/8/8/8/8/K7 w - - 0 1",
		"hands": [[ChaosGame.Card.ROOK_STEP, ChaosGame.Card.SHRINK, ChaosGame.Card.SHRINK], [ChaosGame.Card.EXPAND]],
		"item_seed": 15,
		"hint": "P (или «Пепельница») → ферзь g6 → f7 → Enter. У чёрных сгорает единственная карта — пат"},
	# Этап 6А: три карты разной редкости в руке белых и «Наручники» в запасе.
	{"name": "«Боковой шаг» открывает мат", "fen": "k7/1p6/2N5/8/P7/8/8/R6K w - - 0 1",
		"hands": [[ChaosGame.Card.SIDE_STEP, ChaosGame.Card.BARRIER, ChaosGame.Card.RIFT], [ChaosGame.Card.EXPAND, ChaosGame.Card.ROOK_STEP, ChaosGame.Card.SHRINK]],
		"item_seed": 16, "stock": ChaosGame.TEST_STOCK,
		"hint": "H → «Боковой шаг» → пешка a4 → b4 → Enter. Ладья a1 даёт мат"},
	{"name": "«Барьер» отнимает последнее поле", "fen": "7k/6p1/8/8/8/8/8/R5K1 w - - 0 1",
		"hands": [[ChaosGame.Card.BARRIER, ChaosGame.Card.SIDE_STEP, ChaosGame.Card.RIFT], [ChaosGame.Card.EXPAND, ChaosGame.Card.ROOK_STEP, ChaosGame.Card.SHRINK]],
		"item_seed": 17, "stock": ChaosGame.TEST_STOCK,
		"hint": "H → «Барьер» → клетка h7 → ладья a1 → a8 → Enter. Мат"},
	{"name": "«Раскол поля» против вилки", "fen": "4k3/8/2p5/3n4/8/2R1Q3/8/4K3 w - - 0 1",
		"hands": [[ChaosGame.Card.RIFT, ChaosGame.Card.SIDE_STEP, ChaosGame.Card.BARRIER], [ChaosGame.Card.EXPAND, ChaosGame.Card.ROOK_STEP, ChaosGame.Card.ROOK_STEP]],
		"item_seed": 18, "stock": ChaosGame.TEST_STOCK,
		"hint": "H → «Раскол поля» → король e1 → d1 → Enter. Конь d5 не достанет ладью и ферзя через щель"},
	{"name": "«Наручники» на перчатках", "fen": "r3k2r/ppp2ppp/2n5/3pp3/3PP3/2N5/PPP2PPP/R3K2R w KQkq - 0 6",
		"hands": [[ChaosGame.Card.SIDE_STEP, ChaosGame.Card.BARRIER, ChaosGame.Card.RIFT], [ChaosGame.Card.EXPAND, ChaosGame.Card.ROOK_STEP, ChaosGame.Card.SHRINK]],
		"item_seed": 19, "stock": ChaosGame.TEST_STOCK,
		"hint": "C (или «Наручники») → пешка a2 → a3 → Enter. Предметы чёрных закрыты на их ход"},
]
