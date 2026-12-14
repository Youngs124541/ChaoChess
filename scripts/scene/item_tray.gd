class_name ItemTray
extends Node3D
## Запас предметов одного участника на краю стола: поднос с отдельным
## гнездом для каждой копии (в раунде их 4: 2 «Молотка» и 2 «Пепельницы»;
## гнёзд больше, если запас больше). Игрок — слева, перчатки — справа; места
## закреплены за участниками, а не за цветом фигур. Раскладка гнёзд
## задаётся в начале раунда; израсходованная копия оставляет пустое гнездо.
## У стороны, чья очередь, поднос светится.

## 0 — игрок (левый край), 1 — перчатки (правый край).
var seat := 0
## Где лежит поднос (мировые координаты центра).
const POS := [Vector3(-6.9, -0.06, 0.045), Vector3(6.9, -0.06, 0.045)]
## Длина подноса вдоль Z и наименьшее число гнёзд.
const TRAY_LEN := 3.9
const MIN_SLOTS := 4

var _content: Node3D
var _plate: MeshInstance3D
var _plate_mat: StandardMaterial3D
var _key := ""
## Сколько объёмных копий показано по видам (проверки).
var shown := {}
## Раскладка раунда: вид предмета в каждом гнезде.
var slots: Array = []
var _nests: Node3D


func _ready() -> void:
	position = POS[seat]
	# Поднос: морёное дерево с латунным бортиком.
	_plate_mat = ArchiveRoom.wood(Color(0.2, 0.12, 0.08), 90 + seat)
	_plate_mat.emission_enabled = true
	_plate_mat.emission = Color(1.0, 0.7, 0.3)
	_plate_mat.emission_energy_multiplier = 0.0
	_plate = MeshInstance3D.new()
	_plate.name = "Plate"
	_plate.mesh = ArchiveRoom.box(Vector3(1.4, 0.06, 3.9))
	_plate.material_override = _plate_mat
	add_child(_plate)
	var rim := ArchiveRoom.brass(true)
	for z in [-1.97, 1.97]:
		var r := MeshInstance3D.new()
		r.mesh = ArchiveRoom.box(Vector3(1.44, 0.1, 0.05))
		r.material_override = rim
		r.position = Vector3(0, 0.03, z)
		add_child(r)
	for x in [-0.71, 0.71]:
		var r := MeshInstance3D.new()
		r.mesh = ArchiveRoom.box(Vector3(0.05, 0.1, 3.98))
		r.material_override = rim
		r.position = Vector3(x, 0.03, 0)
		add_child(r)
	_nests = Node3D.new()
	_nests.name = "Nests"
	add_child(_nests)
	_content = Node3D.new()
	_content.name = "Items"
	add_child(_content)
	# Тёплый отсвет лампы на подносе: без него тёмное железо, камень и
	# дерево предметов сливаются со столом в холодной тени края.
	var glow := OmniLight3D.new()
	glow.name = "TrayLight"
	glow.light_color = Color(1.0, 0.8, 0.55)
	glow.light_energy = 0.9
	glow.omni_range = 3.0
	glow.omni_attenuation = 1.4
	glow.position = Vector3(0, 1.5, 0.3)
	add_child(glow)


## kinds — выданные в раунде виды, counts — оставшиеся копии по видам,
## active — ход этой стороны. Перестраивается только при изменении.
func set_stock(kinds: Array, counts: Array, active: bool) -> void:
	_plate_mat.emission_energy_multiplier = 0.12 if active else 0.0
	var key := "%s|%s" % [str(kinds), str(counts)]
	if key == _key:
		return
	_key = key
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	shown.clear()
	# Новая раскладка, когда копий стало больше (начало раунда) или
	# сменился набор видов; иначе копии просто исчезают из своих гнёзд.
	var need := []
	for i in kinds.size():
		for k in int(counts[i]):
			need.append(kinds[i])
	var relayout := slots.is_empty()
	for i in kinds.size():
		if int(counts[i]) > slots.count(kinds[i]):
			relayout = true
	for k in slots:
		if not kinds.has(k):
			relayout = true
	if relayout:
		slots = need
		_build_nests(maxi(MIN_SLOTS, slots.size()))
	var pitch := _pitch()
	var left := {}
	for i in kinds.size():
		left[kinds[i]] = int(counts[i])
		shown[kinds[i]] = int(counts[i])
	for j in slots.size():
		var kind: int = slots[j]
		if left.get(kind, 0) <= 0:
			continue
		left[kind] -= 1
		var e := ItemCatalog.entry(kind)
		var p := ItemProp.make(kind)
		p.name = "Slot%d" % j
		_content.add_child(p)
		p.rest_on_plane(e["tray"])
		p.scale = Vector3.ONE * float(e["tray_scale"])
		p.position = Vector3(0, 0.035, _slot_z(j, pitch))


func _pitch() -> float:
	return (TRAY_LEN - 0.1) / maxi(MIN_SLOTS, slots.size())


func _slot_z(j: int, pitch: float) -> float:
	var n := maxi(MIN_SLOTS, slots.size())
	return (j - (n - 1) / 2.0) * pitch


## Гнёзда: углублённые суконные ложа с латунными перемычками между ними.
func _build_nests(n: int) -> void:
	for c in _nests.get_children():
		_nests.remove_child(c)
		c.queue_free()
	var pitch := (TRAY_LEN - 0.1) / n
	var felt := ArchiveRoom.mat(Color(0.09, 0.07, 0.07), 0.95)
	var rim := ArchiveRoom.brass(true)
	for j in n:
		var bed := MeshInstance3D.new()
		bed.name = "Nest%d" % j
		bed.mesh = ArchiveRoom.box(Vector3(1.22, 0.012, pitch - 0.1))
		bed.material_override = felt
		bed.position = Vector3(0, 0.032, _slot_z(j, pitch))
		_nests.add_child(bed)
		if j > 0:
			var bar := MeshInstance3D.new()
			bar.mesh = ArchiveRoom.box(Vector3(1.36, 0.05, 0.035))
			bar.material_override = rim
			bar.position = Vector3(0, 0.03, _slot_z(j, pitch) - pitch / 2.0)
			_nests.add_child(bar)


## Точка, куда «защёлкиваются» наручники на этом подносе.
func lock_point() -> Vector3:
	return global_position + Vector3(0, 0.35, 0)
