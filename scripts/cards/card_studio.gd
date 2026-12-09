class_name CardStudio
extends RefCounted

## Shared portrait lens and lighting for the hand and its live inspection.
static func make(parent: Node) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(504, 706)
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	parent.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1.48
	camera.position.z = 3
	viewport.add_child(camera)
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.43
	camera.environment = env
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = Vector3(-28, -28, 0)
	lamp.light_energy = 0.78
	viewport.add_child(lamp)
	return viewport
