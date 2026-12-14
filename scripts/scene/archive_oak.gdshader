shader_type spatial;
#include "surface_noise.gdshaderinc"

uniform vec4 tint : source_color;
uniform bool floorboards = false;
uniform bool wall = false;
uniform bool metal = false;
uniform bool salt = false;
varying vec3 local;

void vertex() {
	local = VERTEX;
}

float ring(vec2 p, float radius) {
	float r = length(p) - radius;
	return (1.0 - smoothstep(0.008, 0.06, abs(r))) * (0.25 + 0.75 * grain(p * 9.0))
		+ 0.2 * (1.0 - smoothstep(-0.02, 0.04, r));
}

void fragment() {
	vec2 p = wall ? local.yx : local.xz;
	float fleck = grain(p * 65.0);
	float stain = grain(p * 3.1) * 0.5 + grain(p * 12.0) * 0.33 + fleck * 0.17;
	if (metal) {
		float oxide = smoothstep(0.47, 0.69, stain);
		ALBEDO = mix(tint.rgb, vec3(0.035, 0.19, 0.143), oxide) * (0.7 + 0.6 * fleck);
		METALLIC = 0.64 - 0.48 * oxide;
		ROUGHNESS = 0.28 + 0.48 * stain;
	} else {
		// Irregular plank boundaries, worn edges and thin cut fibres.
		float pitch = wall ? 0.88 : 1.16;
		float board = (p.y + 0.01 * stain + 0.004 * fleck) / pitch;
		float edge = min(fract(board), 1.0 - fract(board));
		float seed = hash(vec2(floor(board), 13.0));
		float warp = grain(p * vec2(0.42, 2.3)) + grain(p * vec2(0.9, 5.0)) * 0.31;
		vec2 fibre = vec2(p.x, p.y + 0.11 * warp + 0.011 * stain);
		float cut = grain(fibre * vec2(1.6, 70.0));
		float stripe = grain(fibre * vec2(0.52, 16.0));
		float value = (0.5 + seed * 0.42) * (0.54 + 0.69 * stripe + 0.36 * cut + 0.29 * fleck);
		value *= 0.3 + 0.7 * smoothstep(0.001, 0.014, edge);
		value += (1.0 - smoothstep(0.001, 0.009, abs(edge - 0.017))) * stain;
		vec3 wood = tint.rgb * value;
		float wet = smoothstep(0.42, 0.78, stain);
		if (wall) {
			float drip = grain(p * vec2(1.3, 22.0));
			wood *= 0.49 + 0.47 * drip + 0.3 * warp;
			if (salt) {
				float crust = abs(length(p) - 1.52 + 0.23 * (stain - 0.5));
				wood += vec3(0.33, 0.41, 0.36) * (1.0 - smoothstep(0.01, 0.28, crust)) * smoothstep(0.44, 0.66, stain);
			}
		} else if (!floorboards) {
			wood *= 1.0 - 0.38 * smoothstep(6.7, 8.52, abs(p.x));
			vec2 q = p + vec2(0.009 * fleck, 0.022 * stain);
			wet += ring(q - vec2(-6.64, -1.78), 0.43) + ring(q - vec2(6.32, 3.59), 0.53)
				+ ring(q - vec2(6.56, 3.76), 0.49) + ring(q - vec2(-7.3, 3.9), 0.38);
			float lip = min(8.54 - abs(p.x), 5.86 - abs(p.y));
			wood += vec3(0.15, 0.066, 0.014) * (1.0 - smoothstep(0.01, 0.19, lip)) * stain;
		}
		ALBEDO = wood * max(0.32, 1.0 - 0.48 * wet);
		ROUGHNESS = clamp(0.74 - 0.29 * wet + 0.09 * cut, 0.27, 0.9);
		if (floorboards) { ROUGHNESS = 0.98; ALBEDO *= 0.43; }
		NORMAL_MAP = vec3(0.5 + 0.03 * (fleck - 0.5), 0.5 + 0.075 * (cut - 0.5), 1.0);
	}
}
