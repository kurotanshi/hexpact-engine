// Angles in texture space so flipping the sprite also mirrors its motion.
// x = torso, y = stride, z = wings, w = leading arm.
uniform vec4 joints = vec4(0.0);
uniform sampler2D pose : source_color, filter_linear, repeat_disable;
uniform float pixel_size;
uniform bool framed = false;
uniform vec4 frame_bounds;
uniform bool mirrored = false;

void extend_pose(inout vec3 vertex, inout vec2 uv) {
	vec2 size = vec2(textureSize(pose, 0));
	if (framed) {
		// The cropped frame's one-texel margin holds the outline. Give its
		// outer transition room even when the crop reaches the cell edge.
		vec2 side = sign(uv * size - (frame_bounds.xy + frame_bounds.zw) * 0.5);
		vertex.xy += side * vec2(mirrored ? -1.5 : 1.5, -1.5) * pixel_size;
		uv += side * 1.5 / size;
		return;
	}
	// Leave room for the outline, its transition and the swinging limbs.
	float reach = dot(abs(joints), vec4(0.7, 0.2, 0.4, 0.35));
	vec2 pad = vec2(1.5 + max(size.x, size.y) * min(reach, 0.3));
	vertex.xy += vec2(sign(vertex.x), 1.0 - 2.0 * uv.y) * pad * pixel_size;
	uv += (2.0 * uv - 1.0) * pad / size;
}

vec2 hinge(vec2 uv, vec2 pivot, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	vec2 size = vec2(textureSize(pose, 0));
	return pivot + mat2(vec2(c, -s), vec2(s, c)) * ((uv - pivot) * size) / size;
}

vec2 pose_uv(vec2 uv) {
	// Inverse skinning, from the hip to the extremities. Blend at seams so
	// the same rig also fits short creatures, long robes and cropped poses.
	if (joints.x != 0.0) {
		float torso = 1.0 - smoothstep(0.56, 0.81, uv.y);
		uv = hinge(uv, vec2(0.5, 0.69), joints.x * torso);
	}
	float side = sign(uv.x - 0.5);
	float leg = smoothstep(0.66, 0.93, uv.y);
	if (joints.y != 0.0) {
		uv = hinge(uv, vec2(0.5 + side * 0.12, 0.70), joints.y * side * leg);
		uv.y += max(0.0, side * joints.y) * leg * 0.16;
	}
	if (joints.z != 0.0) {
		float wing = smoothstep(0.06, 0.27, abs(uv.x - 0.5)) * (1.0 - smoothstep(0.56, 0.81, uv.y));
		uv = hinge(uv, vec2(0.5 + side * 0.12, 0.46), joints.z * side * wing);
	}
	if (joints.w != 0.0) {
		float arm = smoothstep(0.52, 0.85, uv.x) * smoothstep(0.32, 0.52, uv.y) * (1.0 - leg);
		uv = hinge(uv, vec2(0.62, 0.48), joints.w * arm);
	}
	return uv;
}

// In texel space, only the half-screen-pixel on either side of a border
// interpolates. Compute derivatives before any coverage-dependent branches.
vec2 sharp_coord(vec2 uv) {
	vec2 p = pose_uv(uv) * vec2(textureSize(pose, 0));
	vec2 width = clamp(fwidth(p), vec2(0.0001), vec2(1.0));
	vec2 border = floor(p + 0.5);
	return border + clamp((p - border) / width, vec2(-0.5), vec2(0.5));
}

vec4 pose_bounds() {
	return framed ? frame_bounds : vec4(0.0, 0.0, vec2(textureSize(pose, 0)));
}

// Clamp the entire linear footprint to this frame and treat the outside
// as transparent, including the half-texel transition at a clipped edge.
vec4 pose_pixel(vec2 p, vec4 bounds) {
	vec2 q = clamp(p, bounds.xy + 0.5, bounds.zw - 0.5);
	vec2 weight = max(vec2(0.0), 1.0 - abs(p - q));
	return texture(pose, q / vec2(textureSize(pose, 0))) * vec4(vec3(1.0), weight.x * weight.y);
}

vec4 pose_texel(ivec2 cell, vec4 bounds) {
	if (any(lessThan(cell, ivec2(bounds.xy))) || any(greaterThanEqual(cell, ivec2(bounds.zw)))) {
		return vec4(0.0);
	}
	return texelFetch(pose, cell, 0);
}
