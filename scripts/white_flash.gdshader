shader_type canvas_item;
// Swaps a sprite's whole palette for one colour (white), keeping its shape.

uniform vec4 flash_color = vec4(1.0);

void fragment() {
	COLOR.rgb = flash_color.rgb;
}
