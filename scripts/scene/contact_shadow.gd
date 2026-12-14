extends RefCounted
## Мягкие контактные тени без границы карты теней прожектора в Compatibility.
const SHADER := preload("res://scripts/scene/contact_shadow.gdshader")
static var _feet := {}

static func _instance(mesh: PlaneMesh) -> MeshInstance3D:
	var shade := MeshInstance3D.new()
	shade.name = "Contact"
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.mesh = mesh
	return shade


static func make(size: Vector2, radius: float, softness: float) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = size + Vector2.ONE * softness * 2
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("half_size", size / 2)
	material.set_shader_parameter("radius", radius)
	material.set_shader_parameter("softness", softness)
	plane.material = material
	return _instance(plane)


static func foot(pawn: bool, height: float) -> MeshInstance3D:
	var key := Vector2(height, float(pawn))
	if not _feet.has(key):
		var r := 0.316 if pawn else 0.361
		var shadow := make(Vector2.ONE * r * 2, r, 0.185)
		var material: ShaderMaterial = shadow.mesh.material
		material.set_shader_parameter("piece", true)
		material.set_shader_parameter("surface_y", height)
		_feet[key] = shadow.mesh
		return shadow
	return _instance(_feet[key])
