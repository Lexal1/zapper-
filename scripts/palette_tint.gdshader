shader_type canvas_item;
// Tints a sprite, then snaps it back onto the palette: a palette swap.

#include "res://scripts/palette.gdshaderinc"

uniform vec4 tint = vec4(1.0);
uniform vec4 outline = vec4(0.0); // Replaces the sprite's gray outline. Transparent = tint it like the rest.

const vec3 OUTLINE_GRAY = vec3(112.0 / 255.0); // The gray that white sprites are outlined with on the sheet.

void fragment() {
	if (outline.a > 0.0 && distance(COLOR.rgb, OUTLINE_GRAY) < 0.01) {
		COLOR.rgb = outline.rgb;
	} else {
		COLOR.rgb = to_palette(COLOR.rgb * tint.rgb);
	}
}
