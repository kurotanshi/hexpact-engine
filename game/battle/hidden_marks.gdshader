shader_type spatial;
// #93: tile outlines hidden behind a figure or a hill, drawn after the
// figures and only where something stands in front of them.
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_inverted;

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * 0.55;
}
