shader_type spatial;
render_mode cull_disabled;
uniform vec4 tint : source_color;
uniform float metal;
uniform float polish;
uniform float edge;
varying vec3 local;
float hash(vec3 p) {
	p = fract(p * vec3(0.1031,0.11369,0.13787));
	p += dot(p,p.yzx+19.19);
	return fract((p.x+p.y)*p.z);
}
float noise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f*f*(3.0-2.0*f);
	vec3 x = vec3(1,0,0), y = x.zxy, z = x.yzx;
	return mix(mix(mix(hash(i),hash(i+x),f.x),mix(hash(i+y),hash(i+x+y),f.x),f.y),
		mix(mix(hash(i+z),hash(i+x+z),f.x),mix(hash(i+y+z),hash(i+x+y+z),f.x),f.y),f.z);
}
void vertex() { local = VERTEX; }
void fragment() {
	float stain = noise(local*8.0);
	float grain = noise(local*vec3(90.,37.,90.));
	float wear = noise(local*33.+stain);
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	vec3 pigment = tint.rgb*(0.78+0.29*stain+0.15*grain);
	float vein = abs(sin(local.y*29.+local.x*10.+stain*7.+wear*0.45));
	pigment *= 1.-0.085*smoothstep(0.96,1.,vein);
	ALBEDO = mix(pigment,vec3(.034,.18,.146),metal*smoothstep(.57,.84,wear*.65+stain*.35));
	METALLIC = metal;
	ROUGHNESS = polish + .17*grain;
	float fresnel = pow(1.-clamp(dot(NORMAL,VIEW),0.,1.),2.2);
	EMISSION = pigment*.17 + vec3(.32,.54,.73)*edge*(.043+fresnel);
}
