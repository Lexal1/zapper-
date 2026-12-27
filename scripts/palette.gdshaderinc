// Snaps colours to the nearest swatch in palette.png.

uniform sampler2D palette : filter_nearest, repeat_disable;

vec3 to_palette(vec3 c) {
	ivec2 size = textureSize(palette, 0);
	vec3 best = c;
	float best_distance = 1000.0;
	for (int y = 0; y < size.y; y++) {
		for (int x = 0; x < size.x; x++) {
			vec3 swatch = texelFetch(palette, ivec2(x, y), 0).rgb;
			vec3 gap = swatch - c;
			float d = dot(gap, gap);
			if (d < best_distance) {
				best_distance = d;
				best = swatch;
			}
		}
	}
	return best;
}
