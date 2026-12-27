shader_type canvas_item;

// Paints whatever is drawn in one flat colour, keeping only its shape.
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	COLOR = vec4(tint.rgb, tint.a * texture(TEXTURE, UV).a);
}
