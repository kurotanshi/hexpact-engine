shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Light that a lit prop casts on the tile tops around it at night (#77).
// One hexagon per lit cell and lamp, all in one batch. COLOR is the lamp's
// glow, INSTANCE_CUSTOM holds the lamp's x and z, its reach in world units
// and its energy. Pools of nearby lamps add up.
uniform float night = 0.0;
varying vec2 world_xz;
varying vec4 lamp;
varying vec3 glow;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	lamp = INSTANCE_CUSTOM;
	glow = COLOR.rgb;
}

void fragment() {
	float reach = max(lamp.z, 0.001);
	float near = clamp(1.0 - distance(world_xz, lamp.xy) / reach, 0.0, 1.0);
	ALBEDO = glow * lamp.w * near * near * night * 0.35;
}
