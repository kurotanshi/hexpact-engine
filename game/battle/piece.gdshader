shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always;

#include "pose.gdshaderinc"
uniform vec4 outline : source_color;
uniform vec4 tint : source_color;
uniform float opacity = 1.0;

void vertex() {
	extend_pose(VERTEX, UV);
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
	return vec4(body.rgb * tint.rgb * body.a + outline.rgb * (coverage - body.a), coverage);
}

void fragment() {
	vec2 p = sharp_coord(UV);
	vec4 bounds = pose_bounds();
	vec4 body = pose_pixel(p, bounds);
	if (body.a >= 1.0) {
		ALBEDO = body.rgb * tint.rgb;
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
