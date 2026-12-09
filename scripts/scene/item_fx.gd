class_name ItemFx
extends Node3D
## Короткие эффекты применения предметов, которые читаются с игровой камеры:
##  * card_burn — рубашка карты падает в чашу «Пепельницы», вспыхивает,
##    тлеет по краям и рассыпается пеплом;
##  * impact — искры и вспышка в точке удара «Молотка».
## Узел удаляет себя сам, когда эффект закончился.

const CARD_SIZE := Vector2(0.3, 0.42)
const BURN_TIME := 0.95
const DROP_TIME := 0.22

var _time := 0.0
var _life := 1.0
var _card: MeshInstance3D
var _card_mat: ShaderMaterial
var _light: OmniLight3D
var _flame: MeshInstance3D
var _flash_ring: MeshInstance3D
var _drop_from := Vector3.ZERO
var _kind := ""

static var _burn_shader: Shader
static var _soft_tex: GradientTexture2D


## Сжигание карты: узел ставится в центр дна чаши (оси чаши: +Y — вверх).
## Карта падает в чашу за DROP_TIME, затем горит BURN_TIME.
static func card_burn() -> ItemFx:
	var fx := ItemFx.new()
	fx.name = "CardBurn"
	fx._kind = "burn"
	fx._life = DROP_TIME + BURN_TIME + 0.7
	fx._build_burn()
	return fx


## Удар «Молотка»: искры и вспышка, нормаль удара — +Y узла.
static func impact() -> ItemFx:
	var fx := ItemFx.new()
	fx.name = "HammerImpact"
	fx._kind = "impact"
	fx._life = 0.75
	fx._build_impact()
	return fx


func is_burning() -> bool:
	return _kind == "burn" and _time < _life


## Доля сгоревшей карты 0..1 (проверки и отладка).
func burn_amount() -> float:
	return clampf((_time - DROP_TIME) / BURN_TIME, 0.0, 1.0)


func _process(delta: float) -> void:
	_time += delta
	if _kind == "burn":
		_update_burn()
	else:
		_update_impact()
	if _time >= _life:
		queue_free()


# --------------------------------------------------------------- сжигание

static func _soft() -> GradientTexture2D:
	if _soft_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_soft_tex = GradientTexture2D.new()
		_soft_tex.gradient = g
		_soft_tex.fill = GradientTexture2D.FILL_RADIAL
		_soft_tex.fill_from = Vector2(0.5, 0.5)
		_soft_tex.fill_to = Vector2(0.5, 0.0)
		_soft_tex.width = 64
		_soft_tex.height = 64
	return _soft_tex


static func _additive(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = _soft()
	m.albedo_color = c
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.no_depth_test = false
	return m


static func _shader() -> Shader:
	if _burn_shader == null:
		_burn_shader = Shader.new()
		_burn_shader.code = """
shader_type spatial;
render_mode cull_disabled;
uniform float burn = 0.0;
uniform float curl = 0.0;
uniform vec4 leather : source_color = vec4(0.2, 0.12, 0.09, 1.0);
uniform vec4 brass : source_color = vec4(0.7, 0.53, 0.25, 1.0);
uniform sampler2D noise_tex;

float front(vec2 uv) {
	// Огонь идёт от нижнего угла карты к верхнему, кромка рваная.
	float n = texture(noise_tex, uv * 1.3).r;
	return (uv.x * 0.35 + (1.0 - uv.y) * 0.65) * 0.78 + n * 0.32;
}

void vertex() {
	// Края карты загибаются вверх по мере горения.
	vec2 c = UV - 0.5;
	VERTEX.y += curl * dot(c, c) * 0.9;
}

void fragment() {
	float edge = burn * 1.6 - front(UV);
	if (edge > 0.07) {
		discard;
	}
	vec2 uv = UV;
	float inside = step(0.07, uv.x) * step(uv.x, 0.93) * step(0.05, uv.y) * step(uv.y, 0.95);
	vec3 col = mix(brass.rgb, leather.rgb, inside);
	vec2 e = (uv - 0.5) * vec2(1.0, 1.4);
	float ring = abs(length(e) - 0.2);
	col = mix(brass.rgb, col, smoothstep(0.012, 0.028, ring));
	float pupil = length(e);
	col = mix(brass.rgb, col, smoothstep(0.05, 0.065, pupil));
	// Обугленная полоса перед огнём и тлеющая кромка.
	float charred = smoothstep(-0.16, -0.01, edge);
	col = mix(col, vec3(0.015, 0.01, 0.008), charred);
	float glow = smoothstep(-0.05, 0.0, edge) * (1.0 - smoothstep(0.03, 0.07, edge));
	ALBEDO = col;
	ROUGHNESS = 0.85;
	EMISSION = vec3(1.0, 0.42, 0.08) * glow * 5.0 ;
}
"""
	return _burn_shader


func _build_burn() -> void:
	_card = MeshInstance3D.new()
	_card.name = "BurningCard"
	var pm := PlaneMesh.new()
	pm.size = CARD_SIZE
	pm.subdivide_width = 8
	pm.subdivide_depth = 10
	_card.mesh = pm
	_card_mat = ShaderMaterial.new()
	_card_mat.shader = _shader()
	var nt := NoiseTexture2D.new()
	var noise := FastNoiseLite.new()
	noise.frequency = 0.035
	noise.seed = 11
	nt.noise = noise
	nt.width = 128
	nt.height = 128
	nt.seamless = true
	_card_mat.set_shader_parameter("noise_tex", nt)
	_card_mat.set_shader_parameter("leather", CardFace.BACK_LEATHER)
	_card_mat.set_shader_parameter("brass", CardFace.BACK_BRASS)
	_card.material_override = _card_mat
	_drop_from = Vector3(0.04, 0.75, -0.06)
	_card.position = _drop_from
	_card.rotation = Vector3(0.5, 0.8, 0.3)
	add_child(_card)

	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.55, 0.2)
	_light.light_energy = 0.0
	_light.omni_range = 2.2
	_light.position = Vector3(0, 0.25, 0)
	add_child(_light)

	# Всполох: мягкое пламя, вспыхивает при касании дна и опадает.
	_flame = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.45, 0.6)
	_flame.mesh = q
	var fm := _additive(Color(1.0, 0.55, 0.18, 0.0))
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	fm.vertex_color_use_as_albedo = false
	_flame.material_override = fm
	_flame.position = Vector3(0, 0.34, 0)
	_flame.scale = Vector3.ONE * 0.2
	add_child(_flame)

	var sparks := _particles("Embers", 26, Color(1.0, 0.55, 0.15), 0.028, Vector3(0, 0.9, 0), 0.9)
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.14
	sparks.position = Vector3(0, 0.05, 0)
	sparks.one_shot = false
	sparks.explosiveness = 0.0
	sparks.emitting = false
	add_child(sparks)
	var smoke := _particles("Smoke", 14, Color(0.42, 0.4, 0.42, 0.35), 0.22, Vector3(0, 0.45, 0), 1.0)
	var sm := smoke.material_override as StandardMaterial3D
	sm.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	smoke.scale_amount_max = 1.8
	smoke.emitting = false
	smoke.one_shot = false
	smoke.explosiveness = 0.0
	smoke.position = Vector3(0, 0.12, 0)
	add_child(smoke)


func _particles(n: String, amount: int, c: Color, size: float, vel: Vector3, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = n
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = 0.85
	p.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	p.mesh = q
	p.material_override = _additive(c)
	p.direction = vel.normalized() if vel.length() > 0 else Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = vel.length() * 0.5
	p.initial_velocity_max = vel.length()
	p.gravity = Vector3(0, 0.25, 0)
	p.damping_min = 0.5
	p.damping_max = 1.5
	var ramp := Gradient.new()
	ramp.set_color(0, c)
	ramp.set_color(1, Color(c.r * 0.6, c.g * 0.3, c.b * 0.2, 0.0))
	p.color_ramp = ramp
	return p


func _update_burn() -> void:
	var t := _time
	if t < DROP_TIME:
		# Карта падает в чашу, крутясь, и ложится на дно.
		var k := t / DROP_TIME
		_card.position = _drop_from.lerp(Vector3(0.0, 0.03, 0.0), k * k)
		_card.rotation = Vector3(0.5, 0.8, 0.3).lerp(Vector3(0.05, 0.35, -0.04), k)
		return
	var b := burn_amount()
	_card.position = Vector3(0.0, 0.03, 0.0)
	_card_mat.set_shader_parameter("burn", b)
	_card_mat.set_shader_parameter("curl", b * 0.6)
	var since := t - DROP_TIME
	var embers := get_node("Embers") as CPUParticles3D
	var smoke := get_node("Smoke") as CPUParticles3D
	embers.emitting = b < 0.92
	smoke.emitting = b > 0.35 and since < BURN_TIME + 0.2
	# Короткий всполох при касании, потом ровное тление.
	var flash := exp(-since * 7.0)
	var smoulder := 0.35 * sin(b * PI)
	_light.light_energy = 2.2 * flash + 0.5 * smoulder
	var fm := _flame.material_override as StandardMaterial3D
	fm.albedo_color.a = clampf(flash * 0.9 + smoulder * 0.25, 0.0, 1.0)
	_flame.scale = Vector3.ONE * (0.35 + 0.9 * (1.0 - exp(-since * 14.0))) * (0.55 + 0.45 * flash)
	if b >= 1.0:
		_card.visible = false


# --------------------------------------------------------------- удар

func _build_impact() -> void:
	var sparks := _particles("Sparks", 22, Color(1.0, 0.78, 0.35), 0.045, Vector3(0, 3.2, 0), 0.4)
	sparks.spread = 70.0
	sparks.gravity = Vector3(0, -6.0, 0)
	sparks.emitting = true
	add_child(sparks)
	_flash_ring = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	q.orientation = PlaneMesh.FACE_Y
	_flash_ring.mesh = q
	var m := _additive(Color(1.0, 0.75, 0.4, 1.0))
	m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	m.vertex_color_use_as_albedo = false
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flash_ring.material_override = m
	_flash_ring.scale = Vector3.ONE * 0.2
	add_child(_flash_ring)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.7, 0.4)
	_light.light_energy = 3.0
	_light.omni_range = 1.8
	_light.position = Vector3(0, 0.2, 0)
	add_child(_light)


func _update_impact() -> void:
	var k := clampf(_time / 0.28, 0.0, 1.0)
	_flash_ring.scale = Vector3.ONE * lerpf(0.25, 1.1, k)
	(_flash_ring.material_override as StandardMaterial3D).albedo_color.a = 1.0 - k
	_light.light_energy = 3.0 * (1.0 - k)
