shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha, shadows_disabled;

// Upright props drawn in one batch per picture. They turn to face the camera
// around the vertical axis. INSTANCE_CUSTOM.a fades a prop that hides the
// figure in focus.
uniform sampler2D picture : source_color, filter_nearest;
uniform bool lit = false;
uniform vec4 glow : source_color = vec4(1.0, 0.85, 0.55, 1.0);
uniform float night = 0.0;
// #79: with a mask, only its bright parts glow; white glows fully, black not.
uniform bool masked = false;
// Plain data, not a colour: mid grey glows at half strength.
uniform sampler2D glow_mask : hint_default_white, filter_nearest;
varying float fade;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)), 0.0),
		vec4(0.0, 1.0, 0.0, 0.0),
		vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0),
		MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	fade = INSTANCE_CUSTOM.a;
}

void fragment() {
	vec4 tex = texture(picture, UV);
	ALBEDO = tex.rgb;
	ALPHA = tex.a * fade;
	if (lit) {
		float amount = tex.a;
		if (masked) {
			vec4 mask = texture(glow_mask, UV);
			amount *= dot(mask.rgb, vec3(0.299, 0.587, 0.114)) * mask.a;
		}
		EMISSION = glow.rgb * night * amount;
	}
}
