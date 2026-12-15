shader_type spatial;
render_mode depth_prepass_alpha;

uniform vec3 base_color : source_color;
uniform vec3 side_color : source_color;
uniform vec3 tip_color : source_color;
uniform vec3 old_base_color : source_color;
uniform vec3 old_side_color : source_color;
uniform vec3 old_tip_color : source_color;
uniform bool owned;
uniform bool animate;
uniform float capture = 1.0;
uniform float glint_rate = 1.15;
uniform float ring_width = 0.065;
// 0 shines as usual, 1 has no glow left (a withered crystal in a scene).
uniform float fade = 0.0;

varying float seed;
varying vec3 local_pos;
varying float is_top;

float hash(float n) {
	return fract(sin(n) * 4375.5453);
}

void vertex() {
	seed = hash(dot(MODEL_MATRIX[3].xz, vec2(7.13, 17.57)));
	local_pos = VERTEX;
	is_top = NORMAL.y;
}

float star(vec2 p) {
	vec2 d = abs(p);
	float shape = max(d.x,d.y) + 5.0 * min(d.x,d.y);
	return 1.0 - smoothstep(0.12, 1.0, shape);
}

void fragment() {
	// Sweep up the walls and across the crown, including its centre.
	float height = 1.0 + local_pos.y;
	float front = capture * 1.4 - 0.2 - (0.5 + 0.5 * local_pos.z) * height;
	float sweep = smoothstep(-0.19, 0.19, front);
	float flash = 1.0 - smoothstep(0.0, 0.19, abs(front));
	vec3 base = mix(old_base_color, base_color, sweep);
	vec3 tint = mix(old_side_color, side_color, sweep);
	vec3 tip = mix(old_tip_color, tip_color, sweep);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float pulse = animate ? 0.105 * sin(TIME * 1.65 + seed * TAU) : 0.0;

	// Fold the hex into six wedges, each facing one wall.
	vec2 p = local_pos.xz;
	float sector = floor(atan(p.y, p.x + 0.00001) * 3.0 / PI + 0.5);
	float angle = sector * PI / 3.0;
	vec2 axis = vec2(cos(angle), sin(angle));
	float radius = dot(p, axis) / 0.8660254;
	float across = dot(p, vec2(-axis.y, axis.x));
	float facet = hash(sector + 13.0);
	float light = 0.0;
	float gradient = height;
	if (is_top > 0.5) {
		// A central table surrounded by paired triangular cuts and a narrow girdle.
		float cut = radius + abs(across) * 1.65;
		facet = hash(sector + 13.0 + 7.0 * step(0.0, across) + 19.0 * step(0.87, cut));
		gradient = 0.44 + 0.56 * (1.0 - radius) + 0.19 * (facet - 0.5);
		light = 0.24 * (1.0 - smoothstep(0.0, 0.045, abs(cut - 0.87)));
		float ring = 1.0 - smoothstep(0.0, ring_width, abs(radius - 0.93));
		light += ring * (owned ? 0.72 : 0.28);
		if (animate) {
			float clock_time = TIME * glint_rate + seed + hash(sector + 5.0);
			float chance = hash(floor(clock_time) + sector * 79.0 + seed);
			float blink = 1.0 - smoothstep(0.0, 0.21, abs(fract(clock_time) - 0.5));
			vec2 glint = vec2(across, radius - 0.52 - 0.27 * chance);
			light += 4.2 * blink * star(glint * 4.6) * step(0.42, chance);
		}
		ALPHA = 1.0;
	} else {
		float crack = across + 0.32 * abs(height - 0.6) - 0.17;
		float veins = min(abs(crack), abs(crack + 0.75 * (height - 0.61)));
		light = 0.72 * (1.0 - smoothstep(0.0, 0.036, veins));
		light += 0.36 * smoothstep(0.43, 0.5, abs(across));
		gradient = 0.82 * height;
		ALPHA = 0.78 + 0.2 * min(light + flash, 1.0);
	}
	vec3 body = mix(base, tint, smoothstep(0.0, 0.72, gradient));
	body = mix(body, tip, smoothstep(0.76, 1.04, gradient));
	ALBEDO = body * (0.36 + 0.55 * facet);
	ROUGHNESS = 0.21;
	EMISSION = body * (0.36 + 0.32 * facet + pulse)
		+ tip * (0.43 * rim + light + 1.6 * flash);
	EMISSION *= 1.0 - fade;
}
