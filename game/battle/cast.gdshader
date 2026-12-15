shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// The figure's current frame laid on the ground along the light. The node's
// transform maps texel x across the figure and texel y along the light, so
// the shadow follows turns, hops and breathing. Depth testing stays on, so
// higher ground in front hides it.
#include "pose.gdshaderinc"
uniform float strength = 0.0;
// Blur radius in texels for low sun, moonlight and flying figures.
uniform float soften = 0.0;
uniform vec4 shade : source_color = vec4(0.0, 0.0, 0.0, 1.0);

void vertex() {
	if (framed) {
		// Leave room for the blur beyond the frame's one-texel margin.
		vec2 size = vec2(textureSize(pose, 0));
		vec2 side = sign(UV * size - (frame_bounds.xy + frame_bounds.zw) * 0.5);
		float pad = 1.5 + soften;
		VERTEX.xy += side * vec2(mirrored ? -pad : pad, -pad) * pixel_size;
		UV += side * pad / size;
	} else {
		extend_pose(VERTEX, UV);
	}
}

void fragment() {
	vec2 p = pose_uv(UV) * vec2(textureSize(pose, 0));
	vec4 bounds = pose_bounds();
	float alpha = pose_pixel(p, bounds).a;
	if (soften > 0.0) {
		float sum = alpha;
		for (int i = 0; i < 8; i++) {
			float angle = float(i) * 0.7853982;
			sum += pose_pixel(p + vec2(cos(angle), sin(angle)) * soften, bounds).a;
		}
		alpha = sum / 9.0;
	}
	if (alpha <= 0.002) {
		discard;
	}
	ALBEDO = shade.rgb;
	ALPHA = alpha * strength;
}
