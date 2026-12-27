shader_type canvas_item;
// The SNES's two built-in screen effects: mosaic (big pixels) and master brightness.

uniform sampler2D screen : hint_screen_texture, filter_nearest, repeat_disable;
uniform float mosaic = 1.0; // screen pixels per block
uniform float brightness = 1.0; // 0 = black
uniform float white = 0.0; // 1 = all white

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 uv = (floor(FRAGCOORD.xy / mosaic) + 0.5) * mosaic / res;
	uv = min(uv, 1.0 - 0.5 / res);
	COLOR = vec4(mix(texture(screen, uv).rgb * brightness, vec3(1.0), white), 1.0);
}
