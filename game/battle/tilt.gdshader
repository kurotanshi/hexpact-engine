shader_type canvas_item;
uniform bool blur;
uniform bool edge = false;
uniform float focus = 0.5;
// Half the height of the sharp band around focus, for a cutscene cast.
uniform float spread = 0.0;
uniform vec4 board = vec4(0.0, 0.0, 1.0, 1.0);

void fragment() {
	vec2 p = UV - 0.5;
	vec3 color = texture(TEXTURE, UV).rgb;
	float amount = 0.0;
	float cover = 1.0;
	if (blur) {
		amount = 2.2 * smoothstep(0.13, 0.54, max(0.0, abs(UV.y - focus) - spread));
	} else if (edge) {
		vec2 past = max(board.xy - UV, UV - board.zw);
		cover = smoothstep(0.0, 0.045, max(past.x, past.y));
		amount = 5.0 * cover;
	}
	if (amount > 0.001) {
		vec2 r = TEXTURE_PIXEL_SIZE * amount;
		vec3 soft = color * 4.0;
		soft += texture(TEXTURE, UV + r).rgb + texture(TEXTURE, UV - r).rgb;
		r.x *= -1.0;
		soft += texture(TEXTURE, UV + r).rgb + texture(TEXTURE, UV - r).rgb;
		color = mix(color, soft * 0.125, cover);
	}
	COLOR = vec4(color * (1.0 - 0.32 * dot(p, p)), 1.0);
}
