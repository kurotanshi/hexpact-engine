shader_type spatial;
render_mode specular_disabled, cull_disabled, depth_draw_always;

#include "pose.gdshaderinc"
uniform sampler2D pose_normal : hint_normal, filter_linear, repeat_disable;
uniform vec4 outline : source_color;
uniform vec4 tint : source_color;
uniform vec3 flash;
uniform float opacity = 1.0;
uniform int status = 0;
uniform vec4 material_color : source_color;
uniform vec4 glint : source_color;
uniform vec4 moss : source_color;
// World height of the water a figure wades in. Nothing below it is drawn.
uniform float water_line = -1.0e6;
// Glow from lit props nearby at night (#77), already scaled by the night.
uniform vec3 lamp = vec3(0.0);
varying float world_y;

void vertex() {
	extend_pose(VERTEX, UV);
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

// Work in frame-local texels. Only the painted surface changes, never its
// alpha, selection outline or the mask shared by picking and occlusion.
vec3 surface_color(vec3 rgb, vec2 p, float edge) {
	if (status == 0) {
		return rgb;
	}
	float value = dot(rgb, vec3(0.21, 0.72, 0.07));
	vec3 base = material_color.rgb * (0.025 + 1.28 * value);
	if (status == 1) {
		// Let reflections follow the original highlights without washing out shadows.
		float band = fract((p.y + p.x * 0.46) / 18.0 + value * 0.23);
		float shine = smoothstep(0.27, 0.46, band) - step(0.51, band);
		shine += 0.68 * (step(0.74, band) - step(0.79, band));
		return mix(base, glint.rgb, shine * (0.33 + value * 0.32));
	}
	float grain = fract(52.982 * fract(dot(p, vec2(0.06711, 0.00584))));
	if (status == 2) {
		// Broken veins and small moss patches on a rough stone surface.
		float vein = p.x + 4.0*sin(p.y*0.36 + p.x*0.14) + grain*1.8;
		float patch = sin(p.x*0.51) + cos(p.y*0.68 + p.x*0.34);
		float crack = (1.0-step(1.25, mod(vein, 13.0))) * step(-0.8, patch);
		vec3 rock = base * (0.88 + grain*0.32 - crack*0.57);
		return mix(rock, moss.rgb * (0.18 + value), step(2.08, patch + grain) * 0.68);
	}
	// Tint the original paint and collect frost along the silhouette.
	float crystal = step(0.84, grain) * step(0.55, sin(dot(p, vec2(0.45, 0.33))));
	return mix(mix(base + material_color.rgb * 0.13, rgb, 0.30), glint.rgb, edge*(0.32 + grain*0.38 + crystal*0.28));
}

// Outline before interpolating. Taking the maximum after filtering would
// leave a translucent seam where the body meets its one-texel outline.
// Premultiply here so transparent texels contribute no RGB to the blend.
vec4 outlined_texel(ivec2 cell, vec4 bounds) {
	vec4 body = pose_texel(cell, bounds);
	ivec2 dx = ivec2(1, 0);
	ivec2 dy = ivec2(0, 1);
	vec2 horizontal = vec2(pose_texel(cell - dx, bounds).a, pose_texel(cell + dx, bounds).a);
	vec2 vertical = vec2(pose_texel(cell - dy, bounds).a, pose_texel(cell + dy, bounds).a);
	vec2 outer = max(horizontal, vertical);
	vec2 inner = min(horizontal, vertical);
	float coverage = max(body.a, max(outer.x, outer.y));
	vec3 color = surface_color(body.rgb, vec2(cell) - bounds.xy, 1.0 - min(inner.x, inner.y));
	return vec4(color * body.a, coverage);
}

void fragment() {
	vec2 p = sharp_coord(UV);
	if (world_y < water_line) {
		discard;
	}
	vec4 bounds = pose_bounds();
	vec4 body = pose_pixel(p, bounds);
	float paint = 1.0;
	// Textured effects must use the same texel interpolation across the entire sprite.
	if (status == 0 && body.a >= 1.0) {
		ALBEDO = body.rgb;
		ALPHA = tint.a * opacity;
	} else {
		vec2 f = fract(p - 0.5);
		ivec2 cell = ivec2(floor(p - 0.5));
		vec4 color = outlined_texel(cell, bounds);
		if (f.x > 0.0) {
			color = mix(color, outlined_texel(cell + ivec2(1, 0), bounds), f.x);
		}
		if (f.y > 0.0) {
			vec4 row = outlined_texel(cell + ivec2(0, 1), bounds);
			if (f.x > 0.0) {
				row = mix(row, outlined_texel(cell + ivec2(1, 1), bounds), f.x);
			}
			color = mix(color, row, f.y);
		}
		if (color.a <= 0.0) {
			discard;
		}
		paint = clamp(body.a / color.a, 0.0, 1.0);
		ALBEDO = color.rgb / color.a;
		ALPHA = color.a * tint.a * opacity;
	}
	// hint_normal supplies a flat normal when the theme has no matching map.
	vec2 q = clamp(p, bounds.xy + 0.5, bounds.zw - 0.5);
	vec3 n = texture(pose_normal, q / vec2(textureSize(pose, 0))).rgb;
	if (mirrored) {
		n.x = 1.0 - n.x;
	}
	NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), n, body.a);
	// Keep ink and action feedback independent of the scene's light level.
	ALBEDO *= min(tint.rgb, vec3(1.0));
	vec3 fill = 0.14 * (ALBEDO + sqrt(ALBEDO * paint));
	EMISSION = outline.rgb * (1.0 - paint) + fill + flash * (paint * 0.42 + ALBEDO);
	EMISSION += lamp * ALBEDO * paint;
	ALBEDO *= 0.82;
}

void light() {
	// A billboard turns with the camera. Its two sides share the same sunlight.
	float facing = dot(NORMAL, LIGHT);
	if (LIGHT_IS_DIRECTIONAL) {
		facing = abs(facing);
	}
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (1.0 + facing) * (0.25 / PI);
}
