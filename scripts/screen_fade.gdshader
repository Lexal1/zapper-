shader_type canvas_item;
// The SNES's two built-in screen effects: mosaic (big pixels) and master brightness.
// Every step is snapped to the palette.

#include "res://scripts/palette.gdshaderinc"

uniform sampler2D screen : hint_screen_texture, filter_nearest, repeat_disable;
uniform float mosaic = 1.0; // screen pixels per block
uniform float brightness = 1.0; // 0 = black
uniform float white = 0.0; // 1 = all white

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 uv = (floor(FRAGCOORD.xy / mosaic) + 0.5) * mosaic / res;
	uv = min(uv, 1.0 - 0.5 / res);
	vec3 c = texture(screen, uv).rgb;
	if (brightness < 1.0 || white > 0.0) { // leave the finished picture alone
		c = to_palette(mix(c * brightness, vec3(1.0), white));
	}
	COLOR = vec4(c, 1.0);
}
