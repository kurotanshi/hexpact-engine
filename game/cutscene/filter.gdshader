shader_type canvas_item;

// A whole-screen tone over the cutscene field, for flashbacks: gray and
// sepia mix in by their weights, and the vignette darkens the edges.
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform float gray = 0.0;
uniform float sepia = 0.0;
uniform float vignette = 0.0;

void fragment() {
	vec3 color = texture(screen, SCREEN_UV).rgb;
	float luma = dot(color, vec3(0.299, 0.587, 0.114));
	vec3 aged = vec3(dot(color, vec3(0.393, 0.769, 0.189)),
		dot(color, vec3(0.349, 0.686, 0.168)),
		dot(color, vec3(0.272, 0.534, 0.131)));
	color = mix(color, vec3(luma), gray);
	color = mix(color, min(aged, vec3(1.0)), sepia);
	vec2 p = (UV - 0.5) * vec2(1.0, 0.8);
	color *= 1.0 - vignette * smoothstep(0.25, 0.7, length(p));
	COLOR = vec4(color, 1.0);
}
