shader_type canvas_item;

// The plane transform, split like a Transform2D (x axis, y axis, origin).
// Separate vec2s instead of a mat4: AnimationPlayer can't interpolate Projection (mat4) values.
uniform vec2 TRANSFORM_X = vec2(1.0, 0.0);
uniform vec2 TRANSFORM_Y = vec2(0.0, 1.0);
uniform vec2 TRANSFORM_ORIGIN = vec2(0.0, 0.0);
uniform vec2 DEPTH;
uniform bool REPEAT_X;
uniform bool REPEAT_Y;
uniform bool FLIP;
// Straight track between two striped rails. mode7.gd sets these so the rails line up
// with the ship's limits and scroll with the floor.
uniform float TRACK_EDGE = 0.4; // plane distance from the middle to each rail
uniform float TRACK_ALPHA = 0.0; // 0 = no track (top-down)
uniform float SCROLL = 0.0; // floor scroll, in texture heights
uniform float RAIL_WIDTH = 0.025;
uniform vec4 RAIL_A : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 RAIL_B : source_color = vec4(0.82, 0.06, 0.3, 1.0);
uniform vec4 OFF_TRACK : source_color = vec4(0.0, 0.1, 0.3, 0.55); // tint outside the rails
// Horizon haze: the floor fades out as it nears the horizon (where it would shimmer).
// Measured in w: 0 = off; larger = haze reaches nearer. Only applies when w < FOG.
uniform float FOG = 0.0;

void fragment() {
	// Create the matrix. A workaround is used to modify the matrix's W column
	// because Godot's transforms are 3x4, not 4x4.
	mat4 mat = mat4(1.0);
	mat[0].w = DEPTH.x;
	mat[1].w = DEPTH.y;
	// Transform UV into [-1, 1] range
	vec2 uv = UV * 2.0 - vec2(1, 1);
	// Turn position into 4d vector
	vec4 pos = vec4(uv, 1.0, 1.0);
	pos = mat * pos;
	pos.xy = pos.xy / pos.w;
	// Apply transformation to position
	float w = pos.w;
	pos.z = 0.0;
	pos.w = 1.0;
	// Apply depth to position
	pos.xy = TRANSFORM_X * pos.x + TRANSFORM_Y * pos.y + TRANSFORM_ORIGIN;
	// divide position by w coordinate; this applies perspective
	// Set UV to position; transform its range to [0, 1]
	uv = (pos.xy + vec2(1, 1)) * 0.5;
	// Determine if uv is in range or repeating pattern
	if (((uv.x > 0.0 && uv.x < 1.0) || REPEAT_X) && ((uv.y > 0.0 && uv.y < 1.0) || REPEAT_Y) && (w > 0.0 || FLIP)) {
		// Apply texture
		uv = mod(uv, 1.0);
		COLOR = texture(TEXTURE, uv);
		float edge = abs(pos.x) - TRACK_EDGE;
		if (edge > RAIL_WIDTH) {
			COLOR.rgb = mix(COLOR.rgb, OFF_TRACK.rgb, OFF_TRACK.a * TRACK_ALPHA);
		} else if (edge > 0.0) {
			// 4 stripe pairs per texture height = one per 128 px, matching the scroll wrap.
			vec3 rail = fract((uv.y - SCROLL) * 4.0) < 0.5 ? RAIL_A.rgb : RAIL_B.rgb;
			COLOR.rgb = mix(COLOR.rgb, rail, TRACK_ALPHA);
		}
		if (FOG > 0.0) {
			COLOR.a *= smoothstep(0.0, FOG, w);
		}
	} else {
		COLOR = vec4(0, 0, 0, 0);
	}
}
