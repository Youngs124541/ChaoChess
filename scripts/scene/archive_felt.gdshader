shader_type spatial;
#include "surface_noise.gdshaderinc"

varying vec2 p;
varying float ridge;

void vertex() {
	p = VERTEX.xz;
	vec2 d = vec2(5.96, 4.97) - abs(p);
	float side = 1.0 - smoothstep(0.0, 0.52, d.x);
	float end = 1.0 - smoothstep(0.0, 0.26, d.y);
	ridge = side * sin(7.0 * p.y + 3.0 * sin(2.4 * p.y) + 4.0 * d.x)
		+ end * sin(6.0 * p.x + 2.0 * cos(3.0 * p.x) + 8.0 * d.y);
	VERTEX.y += 0.032 * max(0.0, ridge);
	VERTEX.x += 0.027 * side * sin(3.0 * p.y);
}

void fragment() {
	vec2 d = vec2(5.96, 4.97) - abs(p);
	float edge = min(d.x, d.y);
	float nap = grain(48.0 * p);
	float fade = grain(1.8 * p) * 0.48 + grain(4.0 * p) * 0.31 + nap * 0.21;
	float thread = sin(212.0 * p.x) * sin(201.0 * p.y);
	vec3 dye = mix(vec3(0.007, 0.037, 0.042), vec3(0.054, 0.22, 0.181), fade);
	float binding = 1.0 - smoothstep(0.075, 0.09, edge);
	dye *= 1.0 - 0.53 * binding;
	float seam = min(abs(edge - 0.11), abs(edge - 0.205));
	float along = d.x < d.y ? p.y : p.x;
	float stitch = (1.0 - smoothstep(0.003, 0.017, seam)) * (0.77 + 0.23 * sin(88.0 * along));
	float braid = abs(edge - 0.157 + 0.036 * sin(along * 19.0));
	stitch += (1.0 - smoothstep(0.0, 0.015, braid)) * 0.62;
	dye = mix(dye, vec3(0.65, 0.392, 0.131), stitch * fade);
	ALBEDO = dye * (0.82 + nap * 0.32 + thread * 0.045 + 0.42 * ridge);
	ROUGHNESS = 0.96;
	NORMAL_MAP = vec3(0.5 + 0.09 * thread, 0.5 + 0.092 * (nap - 0.5) + 0.11 * ridge, 1.0);
}
