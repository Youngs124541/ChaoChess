class_name EffectProps
extends RefCounted
## Объёмные знаки временных эффектов поля (этап 6А).
## «Барьер» — тушевая печать из книги запретных правил: низкий столбик
## тёмных чернил на латунном кольце с латунной крышкой и светящимися
## знаками. Низкий силуэт не закрывает фигуры за ним.


static func _mat(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func make_barrier() -> Node3D:
	var root := Node3D.new()
	var brass := _mat(Color(0.72, 0.52, 0.24), 0.35, 0.8)
	var ink := _mat(Color(0.06, 0.04, 0.1, 0.92), 0.15, 0.1)
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ink.rim_enabled = true
	ink.rim = 0.8
	ink.rim_tint = 0.6
	ink.emission_enabled = true
	ink.emission = Color(0.32, 0.12, 0.55)
	ink.emission_energy_multiplier = 0.6
	var glow := _mat(Color(0.6, 0.95, 0.9), 0.5)
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Латунное кольцо-основание по контуру клетки.
	var ring := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = 0.36
	rm.outer_radius = 0.44
	rm.rings = 24
	ring.mesh = rm
	ring.material_override = brass
	ring.position.y = 0.03
	root.add_child(ring)
	# Чернильный столбик, чуть сужается кверху.
	var col := MeshInstance3D.new()
	col.name = "Ink"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.27
	cm.bottom_radius = 0.34
	cm.height = 0.46
	cm.radial_segments = 8
	col.mesh = cm
	col.material_override = ink
	col.position.y = 0.25
	root.add_child(col)
	# Латунная крышка-печать и знак «запрета»: глаз в круге.
	var cap := MeshInstance3D.new()
	var capm := CylinderMesh.new()
	capm.top_radius = 0.3
	capm.bottom_radius = 0.3
	capm.height = 0.05
	capm.radial_segments = 8
	cap.mesh = capm
	cap.material_override = brass
	cap.position.y = 0.5
	root.add_child(cap)
	var eye := MeshInstance3D.new()
	var em := TorusMesh.new()
	em.inner_radius = 0.1
	em.outer_radius = 0.15
	eye.mesh = em
	eye.material_override = glow
	eye.position.y = 0.535
	eye.scale = Vector3(1.4, 1, 0.7)
	root.add_child(eye)
	var pupil := MeshInstance3D.new()
	var pm := SphereMesh.new()
	pm.radius = 0.045
	pm.height = 0.09
	pupil.mesh = pm
	pupil.material_override = glow
	pupil.position.y = 0.54
	root.add_child(pupil)
	# Светящиеся засечки по граням столбика — «строки запрета».
	var bar := BoxMesh.new()
	bar.size = Vector3(0.05, 0.22, 0.02)
	for i in 8:
		var a := i * TAU / 8.0 + TAU / 16.0
		var mark := MeshInstance3D.new()
		mark.mesh = bar
		mark.material_override = glow
		mark.position = Vector3(cos(a) * 0.305, 0.27, sin(a) * 0.305)
		mark.rotation.y = -a + PI / 2.0
		root.add_child(mark)
	var light := OmniLight3D.new()
	light.light_color = Color(0.55, 0.35, 1.0)
	light.light_energy = 0.7
	light.omni_range = 1.4
	light.position.y = 0.7
	root.add_child(light)
	return root
