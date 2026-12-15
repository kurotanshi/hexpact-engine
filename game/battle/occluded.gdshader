shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_inverted;

#include "pose.gdshaderinc"
uniform vec4 outline : source_color;
uniform float opacity = 1.0;
// Matches piece.gdshader, so a wading figure's outline also stops at the water.
uniform float water_line = -1.0e6;
varying float world_y;

void vertex() {
	extend_pose(VERTEX, UV);
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	// Bias toward the camera so equal-depth fragments never tint themselves.
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.z += 0.000002 * POSITION.w;
}

void fragment() {
	float coverage = pose_pixel(sharp_coord(UV), pose_bounds()).a;
	if (coverage <= 0.0 || world_y < water_line) {
		discard;
	}
	ALBEDO = outline.rgb;
	ALPHA = 0.48 * opacity * coverage;
}
