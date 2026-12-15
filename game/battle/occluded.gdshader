shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_inverted;

#include "pose.gdshaderinc"
uniform vec4 outline : source_color;
uniform float opacity = 1.0;

void vertex() {
	extend_pose(VERTEX, UV);
	// Bias toward the camera so equal-depth fragments never tint themselves.
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.z += 0.000002 * POSITION.w;
}

void fragment() {
	float coverage = pose_pixel(sharp_coord(UV), pose_bounds()).a;
	if (coverage <= 0.0) {
		discard;
	}
	ALBEDO = outline.rgb;
	ALPHA = 0.48 * opacity * coverage;
}
