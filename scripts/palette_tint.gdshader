shader_type canvas_item;
// Tints a sprite, then snaps it back onto the palette: a palette swap.

#include "res://scripts/palette.gdshaderinc"

uniform vec4 tint = vec4(1.0);

void fragment() {
	COLOR.rgb = to_palette(COLOR.rgb * tint.rgb);
}
