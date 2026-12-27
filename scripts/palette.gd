class_name Palette
## The game's colours, read from palette.png, so repainting a swatch there changes the effects too.

## Swatches in the order they appear in palette.png: left to right, top to bottom.
enum {
	BLACK, DARK_GREEN, DARK_RED, DARK_PURPLE, NAVY, PLUM, GRAY, BRICK,
	SCARLET, RUST, ORANGE, WINE, CRIMSON, BROWN, PINK, GREEN,
	SEA_GREEN, OLIVE, LIME, PEACH, YELLOW, INDIGO, BLUE, VIOLET,
	MAGENTA, LILAC, TEAL, MINT, CYAN, MAUVE, SILVER, WHITE,
}

const TEXTURE := preload("res://assets/palette.png")

static var _image: Image


static func color(swatch: int) -> Color:
	if _image == null:
		_image = TEXTURE.get_image()
	var width := _image.get_width()
	@warning_ignore("integer_division")
	return _image.get_pixel(swatch % width, swatch / width)
