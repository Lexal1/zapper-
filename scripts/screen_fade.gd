class_name ScreenFade
extends CanvasLayer
## Full-screen transitions done the SNES way: the picture breaks up into big mosaic blocks while
## the brightness drops, both in visible steps. Also the white flash for big explosions.
## Hidden (and free) whenever nothing is happening.

const LEVELS := 15.0 ## Brightness steps, same as the SNES.
const MAX_MOSAIC := 16.0 ## Biggest block, in sprite pixels (2x2 on screen).
const FLASH_STEPS := 5.0

@export var fade_time := 0.6

var tween: Tween

@onready var screen: ShaderMaterial = ($Black as ColorRect).material


func _ready() -> void:
	screen.set_shader_parameter("palette", Palette.TEXTURE)


## Can be awaited. Leaves the screen black until fade_in.
func fade_out() -> void:
	await run(set_fade, 1.0, 0.0, fade_time)


func fade_in() -> void:
	await run(set_fade, 0.0, 1.0, fade_time)
	hide()


## One white flash that steps back down. Never strobes.
func flash(seconds := 0.4) -> void:
	set_fade(1.0)
	await run(set_white, 0.8, 0.0, seconds)
	hide()


func run(setter: Callable, from: float, to: float, seconds: float) -> void:
	if tween:
		tween.kill()
	set_white(0.0)
	setter.call(from)
	show()
	tween = create_tween()
	tween.tween_method(setter, from, to, seconds)
	await tween.finished


func set_fade(amount: float) -> void:
	var level := roundf(amount * LEVELS) / LEVELS
	screen.set_shader_parameter("brightness", level)
	screen.set_shader_parameter("mosaic", 2.0 * roundf(lerpf(MAX_MOSAIC, 1.0, level)))


func set_white(amount: float) -> void:
	screen.set_shader_parameter("white", ceilf(amount * FLASH_STEPS) / FLASH_STEPS)
