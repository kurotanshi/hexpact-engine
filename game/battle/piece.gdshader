shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always;

#include "pose.gdshaderinc"
uniform vec4 outline : source_color;
uniform vec4 tint : source_color;
uniform float opacity = 1.0;
uniform int status = 0;
uniform vec4 material_color : source_color;
uniform vec4 glint : source_color;
uniform vec4 crevice : source_color;

void vertex() {
	extend_pose(VERTEX, UV);
}

// Work in frame-local texels. Only the painted surface changes, never its
// alpha, selection outline or the mask shared by picking and occlusion.
vec3 surface_color(vec3 rgb, vec2 p) {
	if (status == 0) {
		return rgb;
	}
	float value = sqrt(dot(rgb, vec3(0.21, 0.72, 0.07)));
	vec3 base = material_color.rgb;
	if (status == 1) {
		// Chrome bands bend with the sprite's original light and shadow.
		float band = fract((p.y + p.x * 0.46) / 18.0 + value * 0.23);
		float shine = smoothstep(0.27, 0.46, band) - step(0.51, band);
		shine += 0.68 * (step(0.74, band) - step(0.79, band));
		return mix(base * (0.08 + value * 0.82), glint.rgb, shine);
	}
	if (status == 2) {
		// Staggered chipped blocks with a dark fissure and a lit lip.
		float grain = fract(dot(p, vec2(0.75488, 0.56984)));
		float row = p.y + floor(mod(p.x, 7.0) / 3.0);
		float col = p.x + 5.0 * floor(row / 10.0) + floor(mod(p.y, 8.0) / 3.0);
		float edge = min(mod(row, 10.0), mod(col, 13.0));
		float shade = 0.16 + floor(value * 5.0) * 0.18 + grain * 0.16;
		return edge < 1.0 ? crevice.rgb : base * (shade + 0.35 * (1.0 - step(2.0, edge)));
	}
	// Long triangular ice facets meet along sharp, reflective ridges.
	vec2 facet = fract(vec2(p.x + p.y * 0.32, p.x - p.y * 0.47) / 12.0);
	float ridge = 1.0 - step(0.085, min(facet.x, facet.y));
	float brightness = 0.22 + value * 0.65 + step(facet.x, facet.y) * 0.32;
	return mix(base * brightness, glint.rgb, ridge * 0.9);
}

// Outline before interpolating. Taking the maximum after filtering would
// leave a translucent seam where the body meets its one-texel outline.
// Premultiply here so transparent texels contribute no RGB to the blend.
vec4 outlined_texel(ivec2 cell, vec4 bounds) {
	vec4 body = pose_texel(cell, bounds);
	ivec2 dx = ivec2(1, 0);
	ivec2 dy = ivec2(0, 1);
	float horizontal = max(pose_texel(cell - dx, bounds).a, pose_texel(cell + dx, bounds).a);
	float vertical = max(pose_texel(cell - dy, bounds).a, pose_texel(cell + dy, bounds).a);
	float coverage = max(body.a, max(horizontal, vertical));
	vec3 color = surface_color(body.rgb, vec2(cell) - bounds.xy);
	return vec4(color * tint.rgb * body.a + outline.rgb * (coverage - body.a), coverage);
}

void fragment() {
	vec2 p = sharp_coord(UV);
	vec4 bounds = pose_bounds();
	vec4 body = pose_pixel(p, bounds);
	if (body.a >= 1.0) {
		ALBEDO = surface_color(body.rgb, floor(p) - bounds.xy) * tint.rgb;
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
		ALBEDO = color.rgb / color.a;
		ALPHA = color.a * tint.a * opacity;
	}
}
