shader_type spatial;
uniform sampler2D surface : source_color, hint_default_white, repeat_enable;
uniform vec3 crest_color;
uniform vec3 tint : source_color;
varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xz;
}
void fragment() {
	vec2 p = world * vec2(3.5, 16.0);
	float ripple = sin(p.y + 1.6*sin(p.x + TIME) + TIME*1.3);
	float crest = smoothstep(0.86,1.0,ripple) * smoothstep(0.4,1.0,sin(p.x*1.7-p.y*0.13-TIME));
	ALBEDO = texture(surface, world*0.4 + vec2(TIME*0.026,0.0)).rgb*tint*COLOR.rgb
		+ crest_color*crest;
	ROUGHNESS = 0.34;
}
