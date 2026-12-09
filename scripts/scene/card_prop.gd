class_name CardProp
extends Node3D
## Объёмная карта хаоса, которую перчатка показывает перед ходом чёрных.
## Лицо — тот же CardFace, отрисованный во вьюпорт и наложенный на плоскость.

var kind := -1
var _viewport: SubViewport


static func make(p_kind: int) -> CardProp:
	var c := CardProp.new()
	c.kind = p_kind
	c.name = "ShownCard"
	c._build()
	return c


func _build() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(256, 128)
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	var face := CardFace.make(0, kind, true, true, "")
	face.position = Vector2(10, 8)
	_viewport.add_child(face)

	var back := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.5, 0.78, 0.03)
	back.mesh = bm
	var back_mat := StandardMaterial3D.new()
	back_mat.albedo_color = Color(0.16, 0.08, 0.26)
	back_mat.emission_enabled = true
	back_mat.emission = Color(0.5, 0.35, 0.9)
	back_mat.emission_energy_multiplier = 0.4
	back.material_override = back_mat
	add_child(back)

	var front := MeshInstance3D.new()
	front.name = "Face"
	var qm := QuadMesh.new()
	qm.size = Vector2(1.42, 0.71)
	front.mesh = qm
	front.position = Vector3(0, 0, 0.02)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = _viewport.get_texture()
	front.material_override = mat
	add_child(front)
