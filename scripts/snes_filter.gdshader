shader_type canvas_item;
// Full-screen "SNES game running on a PSX" look. Sits on a CanvasLayer above the game:
// - snaps everything to a 320x240-style pixel grid (PSX's standard mode; SNES-sized pixels),
//   so rotated/scaled sprites and the mode 7 floor never show finer detail
// - reduces colour to 15-bit (5 bits per channel), which both consoles share
// - applies the PSX GPU's 4x4 ordered dither before that reduction, giving smooth
//   gradients/fades the faint crosshatch the PSX is known for

uniform sampler2D screen : hint_screen_texture, filter_nearest;
uniform float pixel_size = 2.0; ///< Screen pixels per console pixel (sprites are drawn at 2x).
uniform float color_levels = 32.0; ///< 32 = 15-bit colour (5 bits per channel).
uniform bool psx_dither = true; ///< PSX ordered dithering. Off = plain SNES-style colour.
uniform float dither_strength : hint_range(0.0, 2.0) = 1.0;
uniform float scanlines : hint_range(0.0, 1.0) = 0.0; ///< Optional CRT darkening of every other row.

// The PSX GPU's dither matrix, in 8-bit colour units (added before truncating to 5 bits).
const float DITHER[16] = float[](
	-4.0,  0.0, -3.0,  1.0,
	 2.0, -2.0,  3.0, -1.0,
	-3.0,  1.0, -4.0,  0.0,
	 3.0, -1.0,  2.0, -2.0
);

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 cell = floor(FRAGCOORD.xy / pixel_size);
	vec2 uv = (cell * pixel_size + pixel_size * 0.5) / res; // sample cell centre
	vec3 c = texture(screen, uv).rgb * 255.0;
	if (psx_dither) {
		int i = int(mod(cell.y, 4.0)) * 4 + int(mod(cell.x, 4.0));
		c += DITHER[i] * dither_strength;
	}
	// Truncate to 15-bit like the hardware, then expand back to 0-1.
	float step_size = 256.0 / color_levels;
	c = floor(clamp(c, 0.0, 255.0) / step_size) / (color_levels - 1.0);
	if (scanlines > 0.0 && mod(floor(FRAGCOORD.y), pixel_size) >= pixel_size * 0.5) {
		c *= 1.0 - scanlines;
	}
	COLOR = vec4(min(c, vec3(1.0)), 1.0);
}
