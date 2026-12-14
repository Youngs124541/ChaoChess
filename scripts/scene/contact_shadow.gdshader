shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, world_vertex_coords;

uniform vec2 half_size;
uniform float softness = 0.22;
uniform float radius = 0.0;
uniform float strength = 0.72;
uniform bool piece = false;
uniform float surface_y;
varying float opacity;

void vertex() {
	opacity = strength;
	if (piece) {
		// Project onto the tile even while the glove lifts or tips the carving.
		float lift = max(0.0, MODEL_MATRIX[3].y - surface_y);
		opacity *= 0.73 * (1.0 - smoothstep(0.0, 0.34, lift));
		VERTEX.y = surface_y + 0.004;
		VERTEX.xz += vec2(0.052, 0.036);
	}
}

void fragment() {
	vec2 p = (UV - 0.5) * (half_size + softness) * 2.0;
	vec2 d = abs(p) - half_size + radius;
	float edge = length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - radius;
	ALBEDO = vec3(0.004, 0.003, 0.008);
	ALPHA = opacity * (1.0 - smoothstep(-0.57 * softness, softness, edge));
}
