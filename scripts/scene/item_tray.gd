class_name ItemTray
extends Node3D
## Запас предметов одного участника на краю стола (этап 6А): латунный
## поднос и по объёмному предмету на каждую оставшуюся копию, рядом —
## гравированный счётчик «×N». Игрок — слева, перчатки — справа; места
## закреплены за участниками, а не за цветом фигур.
## Израсходованные копии исчезают, у стороны, чья очередь, поднос светится.

## 0 — игрок (левый край), 1 — перчатки (правый край).
var seat := 0
## Где лежит поднос (мировые координаты центра).
const POS := [Vector3(-6.9, -0.06, 0.2), Vector3(6.9, -0.06, 0.2)]
const SLOT_Z := 1.25

var _content: Node3D
var _plate: MeshInstance3D
var _plate_mat: StandardMaterial3D
var _key := ""
## Сколько объёмных копий показано по видам (проверки).
var shown := {}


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
		c.queue_free()
	shown.clear()
	var side := -1.0 if seat == 0 else 1.0
	for i in kinds.size():
		var kind: int = kinds[i]
		var n: int = counts[i]
		shown[kind] = n
		var z := (i - (kinds.size() - 1) / 2.0) * SLOT_Z
		var e := ItemCatalog.entry(kind)
		for k in n:
			# Копии лежат веером: модель положена на поднос по каталогу.
			var p := ItemProp.make(kind)
			_content.add_child(p)
			p.rest_on_plane(e["tray"])
			p.scale = Vector3.ONE * float(e["tray_scale"])
			p.rotation.y = (0.18 * k - 0.1) * side
			p.position = Vector3(side * (0.16 - k * 0.26), 0.03, z - 0.1 + k * 0.2)
		var label := Label3D.new()
		label.name = "Count%d" % kind
		label.text = "×%d" % n
		label.font_size = 64
		label.pixel_size = 0.006
		label.outline_size = 10
		label.modulate = Color(1.0, 0.86, 0.55) if n > 0 else Color(0.55, 0.5, 0.45)
		label.rotation.x = -PI / 2.0
		label.position = Vector3(-side * 0.46, 0.08, z + 0.5)
		_content.add_child(label)


## Точка, куда «защёлкиваются» наручники на этом подносе.
func lock_point() -> Vector3:
	return global_position + Vector3(0, 0.35, 0)
