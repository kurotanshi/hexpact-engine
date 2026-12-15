shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

// A wide picture behind the board. Night darkens it, lights the theme's
// windows and lamps, and shows stars where the picture is open sky.
uniform sampler2D picture : source_color, filter_linear, repeat_enable;
uniform bool has_picture = false;
uniform float repeats = 1.0;
uniform float shift = 0.0;
uniform float aspect = 2.0;
uniform float night = 0.0;
uniform int light_count = 0;
uniform vec4 lights[32];
uniform vec4 light_colors[32] : source_color;
uniform int star_count = 0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 at = vec2(fract((UV.x - 0.5) * repeats + 0.5 + shift), UV.y);
	vec4 base = has_picture ? texture(picture, at) : vec4(0.0);
	vec3 color = base.rgb * mix(1.0, 0.4, night);
	float alpha = base.a;
	if (star_count > 0 && night > 0.0) {
		vec2 grid = max(vec2(1.0), vec2(sqrt(float(star_count) * aspect), sqrt(float(star_count) / aspect)));
		vec2 cell = floor(at * grid);
		vec2 spot = vec2(hash(cell), hash(cell + 17.0));
		vec2 local = (fract(at * grid) - spot) * grid / grid.y;
		float star = smoothstep(0.012, 0.0, length(local)) * step(at.y, 0.75) * night * (1.0 - base.a);
		color = mix(color, vec3(1.0), star);
		alpha = max(alpha, star);
	}
	for (int i = 0; i < light_count; i++) {
		vec2 delta = (at - lights[i].xy) * vec2(aspect, 1.0);
		float glow = smoothstep(lights[i].z, 0.0, length(delta)) * night;
		color += light_colors[i].rgb * glow;
		alpha = max(alpha, glow);
	}
	ALBEDO = color;
	ALPHA = clamp(alpha, 0.0, 1.0);
}
