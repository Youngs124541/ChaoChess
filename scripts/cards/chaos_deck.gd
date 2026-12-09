class_name ChaosDeck
extends Node3D
## A stack of leaves bound in dark leather. Only the exposed back needs a full mesh.
const LEAVES := 14
const PITCH := 0.021

func _ready() -> void:
	var leaf := BoxMesh.new()
	leaf.size = Vector3(0.94, PITCH * 0.82, 1.33)
	var edges := [Color("98846a"), Color("c2ab86"), Color("796555")]
	var layers: Array[StandardMaterial3D] = []
	for color in edges:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		layers.append(mat)
	for i in LEAVES:
		var layer := MeshInstance3D.new()
		layer.mesh = leaf
		layer.material_override = layers[i % layers.size()]
		layer.position = Vector3(sin(i * 2.3) * 0.012, PITCH * i, cos(i) * 0.011)
		layer.rotation.y = sin(i * 1.7) * 0.023
		add_child(layer)
	var cover := CardProp.model_for(ChaosGame.Card.BARRIER)
	cover.rotation.x = PI / 2
	cover.position.y = PITCH * LEAVES + 0.02
	add_child(cover)

func top_center() -> Vector3:
	return to_global(Vector3.UP * (PITCH * LEAVES + 0.05))

func fit_beside_board(files: int) -> void:
	# Leave clearance between the ten-file frame and the inside rim of the tray.
	position.x = -5.77 if files >= 10 else -5.22
	scale = Vector3.ONE * (0.70 if files >= 10 else 0.93)
