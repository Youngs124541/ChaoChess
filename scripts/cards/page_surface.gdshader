shader_type spatial;
render_mode cull_disabled;
uniform vec4 stock : source_color;
float grain(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f*f*(3.0-2.0*f);
	vec2 k = vec2(127.1, 311.7);
	vec4 h = fract(sin(vec4(dot(i,k), dot(i+vec2(1.,0.),k),
		dot(i+vec2(0.,1.),k), dot(i+vec2(1.),k)))*4375.5);
	return mix(mix(h.x,h.y,f.x), mix(h.z,h.w,f.x), f.y);
}
varying vec2 page;
void vertex(){ page = VERTEX.xy; }
void fragment(){
	float fiber = grain(page*vec2(180.,370.));
	float cloud = grain(page*8.)*.55 + grain(page*23.)*.45;
	float margin = min(.49-abs(page.x), .69-abs(page.y));
	float foxing = (1.-smoothstep(-.012,.08,margin+.023*cloud));
	ALBEDO = stock.rgb*(.86+.25*cloud+.13*fiber)*(1.-.52*foxing);
	ROUGHNESS = .91;
}
