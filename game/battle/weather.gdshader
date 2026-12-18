shader_type canvas_item;
// The layers below build up premultiplied colour.
render_mode blend_premul_alpha;

// Weather over the field (#71): rain streaks, snow flakes and drifting fog,
// each with its own weight so one can fade into another. A theme picture,
// when given, scrolls in place of the drawn layer.
uniform float rain = 0.0;
uniform float snow = 0.0;
uniform float fog = 0.0;
uniform float clock = 0.0;
uniform vec2 pixels = vec2(1280.0, 720.0);
uniform sampler2D rain_picture : source_color, repeat_enable, filter_linear;
uniform sampler2D snow_picture : source_color, repeat_enable, filter_linear;
uniform sampler2D fog_picture : source_color, repeat_enable, filter_linear;
uniform bool rain_custom = false;
uniform bool snow_custom = false;
uniform bool fog_custom = false;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float streaks(vec2 px, float width, float speed, float seed) {
	vec2 p = px / width;
	p.x += p.y * 0.12;
	float column = floor(p.x);
	float r = hash(vec2(column, seed));
	float y = p.y / 9.0 - clock * speed * (0.8 + 0.4 * r) + r * 13.0;
	float f = fract(y);
	float drop = smoothstep(0.0, 0.03, f) * (1.0 - smoothstep(0.03, 0.28, f));
	float thin = 1.0 - smoothstep(0.03, 0.09, abs(fract(p.x) - 0.5));
	return drop * thin * step(0.35, hash(vec2(column, seed + 7.0)));
}

float flakes(vec2 px, float size, float speed, float seed) {
	vec2 p = px / size;
	p.y -= clock * speed;
	vec2 cell = floor(p);
	vec2 h = vec2(hash(cell + seed), hash(cell + seed + 3.1));
	vec2 centre = 0.2 + 0.6 * h + vec2(sin(clock * 1.3 + h.y * 6.28) * 0.15, 0.0);
	float radius = 0.06 + 0.06 * h.x;
	return (1.0 - smoothstep(radius * 0.4, radius, length(fract(p) - centre))) * step(0.3, h.y);
}

float mist(vec2 uv) {
	vec2 p = uv * vec2(3.0, 2.0) + vec2(clock * 0.03, 0.0);
	float n = noise(p) * 0.5 + noise(p * 2.1 + 4.0) * 0.3 + noise(p * 4.3 - 2.0) * 0.2;
	return n * (0.55 + 0.45 * uv.y);
}

vec4 picture(sampler2D image, vec2 uv, vec2 drift) {
	vec2 size = vec2(textureSize(image, 0));
	return texture(image, uv * pixels / max(size, vec2(1.0)) + drift * clock);
}

void fragment() {
	vec2 px = UV * pixels;
	vec3 color = vec3(0.0);
	float alpha = 0.0;
	if (fog > 0.0) {
		vec4 layer = fog_custom ? picture(fog_picture, UV, vec2(0.02, 0.0)) : vec4(vec3(0.86, 0.88, 0.9), 0.62 * mist(UV));
		float a = layer.a * fog;
		color = mix(color, layer.rgb, a);
		alpha = a;
	}
	if (rain > 0.0) {
		float dim = 0.14 * rain;
		color = mix(color, vec3(0.08, 0.1, 0.14), dim * (1.0 - alpha));
		alpha = alpha + dim * (1.0 - alpha);
		vec4 layer = rain_custom ? picture(rain_picture, UV, vec2(0.15, -1.6)) :
			vec4(vec3(0.78, 0.84, 0.92), 0.5 * max(streaks(px, 9.0, 1.6, 1.0), 0.7 * streaks(px + 37.0, 6.0, 1.2, 2.0)));
		float a = layer.a * rain;
		color = mix(color, layer.rgb, a);
		alpha = alpha + a * (1.0 - alpha);
	}
	if (snow > 0.0) {
		vec4 layer = snow_custom ? picture(snow_picture, UV, vec2(0.02, -0.12)) :
			vec4(vec3(0.97), 0.9 * max(flakes(px, 46.0, 0.9, 1.0), 0.75 * flakes(px + 19.0, 28.0, 0.6, 5.0)));
		float a = layer.a * snow;
		color = mix(color, layer.rgb, a);
		alpha = alpha + a * (1.0 - alpha);
	}
	COLOR = vec4(color, alpha);
}
