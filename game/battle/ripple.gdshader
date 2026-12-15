shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Rings around a wading figure. Speed 0 holds one still ring for reduced motion.
uniform vec4 color : source_color = vec4(1.0);
uniform float opacity = 0.55;
uniform float speed = 1.0;

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float alpha = 0.0;
	if (speed > 0.0) {
		for (int i = 0; i < 2; i++) {
			float age = fract(TIME * speed * 0.55 + float(i) * 0.5);
			float radius = 0.38 + 0.55 * age;
			alpha += (1.0 - smoothstep(0.0, 0.07, abs(r - radius))) * (1.0 - age);
		}
	} else {
		alpha = 1.0 - smoothstep(0.0, 0.07, abs(r - 0.6));
	}
	alpha *= 1.0 - smoothstep(0.9, 1.0, r);
	if (alpha <= 0.002) {
		discard;
	}
	ALBEDO = color.rgb;
	ALPHA = alpha * opacity;
}
