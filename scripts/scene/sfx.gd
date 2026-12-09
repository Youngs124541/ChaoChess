class_name Sfx
extends RefCounted
## Короткие звуковые акценты ChaoChess, синтезированные при запуске
## (без внешних файлов): бумага карт, металл предметов, цепь «Наручников»,
## всполох «Пепельницы»,
## каменный стук преграды, гул расходящейся доски и стук фигуры.
## Эффекты читаются и без звука — звук лишь подчёркивает материал.

const RATE := 22050
const PLAYER_GROUP := &"chaos_sfx_players"
static var _cache := {}
## Общая громкость акцентов, дБ.
static var volume_db := -9.0
## Отключение звука (тесты, сценарии без звука).
static var muted := false


static func stream(kind: String) -> AudioStreamWAV:
	if _cache.has(kind):
		return _cache[kind]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	var data: PackedFloat32Array
	match kind:
		"paper": data = _paper(rng)
		"metal": data = _metal(rng, 0.55, [523.0, 1187.0, 1763.0, 2489.0])
		"chain": data = _chain(rng)
		"stone": data = _stone(rng)
		"board": data = _board(rng)
		"burn": data = _burn(rng)
		_: data = _tap(rng)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 30000.0))
	wav.data = bytes
	_cache[kind] = wav
	return wav


## Проигрывает акцент на узле owner (плеер удаляется по окончании).
static func play(owner: Node, kind: String) -> void:
	if muted or DisplayServer.get_name() == "headless" or owner == null or not owner.is_inside_tree():
		return
	var p := AudioStreamPlayer.new()
	p.stream = stream(kind)
	p.volume_db = volume_db
	p.name = "Sfx_" + kind
	p.add_to_group(PLAYER_GROUP)
	owner.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


static func stop_all(owner: Node) -> void:
	for child in owner.get_children():
		if child is AudioStreamPlayer and child.is_in_group(PLAYER_GROUP):
			child.stop()
			child.stream = null
			child.queue_free()


static func _env(i: int, n: int, attack := 0.01, power := 2.0) -> float:
	var t := float(i) / n
	var a := clampf(t / attack, 0.0, 1.0)
	return a * pow(1.0 - t, power)


## Шорох бумаги: фильтрованный шум с хрустящими щелчками.
static func _paper(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * 0.22)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var x := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, x, 0.35)
		var crackle := rng.randf_range(-1.0, 1.0) if rng.randf() < 0.02 else 0.0
		out[i] = ((x - lp) * 0.5 + crackle * 0.6) * _env(i, n, 0.05, 1.6) * 0.8
	return out


## Всполох в чаше: глухой «пых» низкого шума и потрескивание тления.
static func _burn(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * 0.9)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var x := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, x, 0.06)
		var whoosh := lp * 2.2 * minf(1.0, t / 0.03) * exp(-t * 5.0)
		var crackle := rng.randf_range(-1.0, 1.0) * 0.7 if rng.randf() < 0.004 * (1.0 + t * 2.0) else 0.0
		out[i] = (whoosh + crackle * exp(-t * 1.5)) * 0.7
	return out


## Металл: несколько негармонических призвуков с затуханием.
static func _metal(rng: RandomNumberGenerator, dur: float, freqs: Array) -> PackedFloat32Array:
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for k in freqs.size():
			v += sin(TAU * freqs[k] * t) * exp(-t * (6.0 + k * 3.0)) / (k + 1.0)
		v += rng.randf_range(-1.0, 1.0) * exp(-t * 60.0) * 0.4
		out[i] = v * 0.5
	return out


## Цепь: три коротких звонких удара звеньев.
static func _chain(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * 0.5)
	var out := PackedFloat32Array()
	out.resize(n)
	for hit in 3:
		var start := int(RATE * (0.0 + hit * 0.09))
		var f := 1500.0 + hit * 230.0
		for i in range(start, n):
			var t := float(i - start) / RATE
			out[i] += (sin(TAU * f * t) + 0.5 * sin(TAU * f * 2.7 * t)) * exp(-t * 28.0) * 0.35 \
				+ rng.randf_range(-1.0, 1.0) * exp(-t * 200.0) * 0.2
	return out


## Каменный стук: низкий глухой удар.
static func _stone(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * 0.3)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.08)
		out[i] = (sin(TAU * 90.0 * t) * 0.7 + lp * 1.4) * exp(-t * 14.0)
	return out


## Движение доски: скрежет дерева и гул тёмной воды.
static func _board(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * 0.7)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.05)
		var grind := rng.randf_range(-1.0, 1.0) * (0.5 + 0.5 * sin(TAU * 31.0 * t)) * 0.25
		var hum := sin(TAU * 55.0 * t + sin(TAU * 0.8 * t) * 2.0) * 0.35
		out[i] = (lp * 1.6 + grind + hum) * _env(i, n, 0.15, 1.2)
	return out


## Стук фигуры о сукно.
static func _tap(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(RATE * 0.12)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = (sin(TAU * 220.0 * t) * 0.6 + rng.randf_range(-1.0, 1.0) * 0.3) * exp(-t * 45.0)
	return out
