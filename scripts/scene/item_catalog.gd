class_name ItemCatalog
extends RefCounted
## Каталог объёмных предметов: сцена модели для каждого вида предмета,
## как он лежит на подносе и насколько крупно его держит перчатка.
##
## Новый предмет (всего задумано 16) добавляется одной записью в ENTRIES —
## см. docs/ITEMS.md. Пока у вида нет своей сцены, игра показывает
## нейтральную заглушку (окованный ящичек), поэтому правила и анимации
## можно отлаживать до готовой модели.

## scene — сцена с ItemModel в корне; tray — поворот модели на подносе
## (углы Эйлера, рад), tray_scale и hold_scale — масштаб на подносе и в руке.
const ENTRIES := {
	ChaosGame.Item.HAMMER: {
		"name": "Hammer",
		"scene": "res://scenes/items/hammer.tscn",
		# Лежит на боку знаком вверх, рукоять поперёк подноса.
		"tray": Vector3(-PI / 2.0, PI / 2.0, 0.0),
		"tray_scale": 1.12,
		"hold_scale": 1.3,
	},
	ChaosGame.Item.ASHTRAY: {
		"name": "Ashtray",
		"scene": "res://scenes/items/ashtray.tscn",
		"tray": Vector3(0.0, 0.6, 0.0),
		"tray_scale": 0.86,
		"hold_scale": 1.05,
	},
	ChaosGame.Item.CUFFS: {
		"name": "Cuffs",
		"scene": "res://scenes/items/cuffs.tscn",
		# Цепью поперёк подноса, каждая дужка у своего борта.
		"tray": Vector3(0.0, 0.0, 0.0),
		"tray_scale": 0.76,
		"hold_scale": 1.25,
	},
}

const PLACEHOLDER := {
	"name": "Item",
	"scene": "",
	"tray": Vector3.ZERO,
	"tray_scale": 0.7,
	"hold_scale": 1.0,
}

static var _scenes := {}


static func entry(kind: int) -> Dictionary:
	return ENTRIES.get(kind, PLACEHOLDER)


static func has_model(kind: int) -> bool:
	return ENTRIES.has(kind) and ResourceLoader.exists(ENTRIES[kind]["scene"])


## Новый экземпляр модели вида kind (или заглушка).
static func instantiate(kind: int) -> ItemModel:
	var path: String = entry(kind)["scene"]
	var model: ItemModel = null
	if path != "" and ResourceLoader.exists(path):
		if not _scenes.has(path):
			_scenes[path] = load(path)
		model = (_scenes[path] as PackedScene).instantiate() as ItemModel
	if model == null:
		model = _placeholder()
	model.kind = kind
	return model


## Заглушка для вида без модели: окованный ящичек с хватом сверху.
static func _placeholder() -> ItemModel:
	var m := ItemModel.new()
	m.name = "PlaceholderItem"
	var body := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.5, 0.36, 0.36)
	body.mesh = bm
	body.position = Vector3(0, 0.18, 0)
	body.material_override = _mat(Color(0.2, 0.12, 0.07), 0.7, 0.0)
	m.add_child(body)
	var band := MeshInstance3D.new()
	var b2 := BoxMesh.new()
	b2.size = Vector3(0.52, 0.06, 0.38)
	band.mesh = b2
	band.position = Vector3(0, 0.3, 0)
	band.material_override = _mat(Color(0.5, 0.36, 0.17), 0.38, 0.85)
	m.add_child(band)
	var grip := Marker3D.new()
	grip.name = "Grip"
	grip.transform = Transform3D(Basis(Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)), Vector3(0, 0.36, 0))
	m.add_child(grip)
	return m


static func _mat(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	m.rim_enabled = true
	m.rim = 0.3
	return m
