shader_type spatial;
render_mode unshaded;
#include "surface_noise.gdshaderinc"

// The tide moves only inside the lower half of the glass.
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) { discard; }
	vec2 q = p + 0.024 * (grain(p * 12.0) - 0.5);
	float cloud = grain(q * vec2(2.6, 8.0)) * 0.6 + grain(q * vec2(3.0, 19.0)) * 0.4;
	float moon = length(q - vec2(-0.25, -0.39));
	vec3 sky = mix(vec3(0.018, 0.076, 0.15), vec3(0.21, 0.59, 0.66), 1.0 - smoothstep(0.0, 1.05, moon));
	sky += (1.0 - smoothstep(0.166, 0.19, moon)) * vec3(0.53, 0.64, 0.52);
	sky *= 0.51 + 0.82 * cloud;
	float cliffs = 0.13 - 0.27 * abs(q.x) + 0.14 * grain(vec2(q.x * 8.0, 3.0));
	sky = mix(sky, vec3(0.018, 0.088, 0.123), smoothstep(cliffs, cliffs + 0.035, q.y));
	if (p.y > 0.12) {
		float tide = TIME * 0.47;
		vec2 wave = vec2(q.x * 7.0 + tide, p.y * 31.0 + sin(q.x * 5.0 + tide) * 0.63);
		float foam = grain(wave) * 0.68 + grain(1.7 * wave - vec2(2.1 * tide, 0.0)) * 0.32;
		float path = 1.0 - smoothstep(0.0, 0.6, abs(q.x + 0.24));
		sky = vec3(0.006, 0.062, 0.103) + vec3(0.3, 0.67, 0.71) * smoothstep(0.39, 0.81, foam) * (0.35 + path);
	}
	float crust = smoothstep(0.71, 1.02, r + 0.21 * grain(q * 29.0));
	ALBEDO = sky * (1.0 - 0.64 * smoothstep(0.72, 1.0, r)) + vec3(0.077, 0.15, 0.16) * crust;
}
