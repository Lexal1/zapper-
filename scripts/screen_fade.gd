class_name ScreenFade
extends CanvasLayer
## Full-screen transitions done the SNES way: the picture breaks up into big mosaic blocks while
## the brightness drops, both in visible steps. Also the white flash for big explosions.
## Hidden (and free) whenever nothing is happening.

const LEVELS := 15.0 ## Brightness steps, same as the SNES.
const MAX_MOSAIC := 16.0 ## Biggest block, in sprite pixels (2x2 on screen).
const FLASH_STEPS := 5.0

## Keyed by the animations, which also show and hide this node.
var brightness := 1.0:
	set(value):
		brightness = value
		var level := roundf(value * LEVELS) / LEVELS
		screen.set_shader_parameter("brightness", level)
		screen.set_shader_parameter("mosaic", 2.0 * roundf(lerpf(MAX_MOSAIC, 1.0, level)))
var white := 0.0:
	set(value):
		white = value
		screen.set_shader_parameter("white", ceilf(value * FLASH_STEPS) / FLASH_STEPS)

@onready var screen: ShaderMaterial = ($Black as ColorRect).material
@onready var animation_player: AnimationPlayer = $AnimationPlayer


func _ready() -> void:
	screen.set_shader_parameter("palette", Palette.TEXTURE)


## Can be awaited. Leaves the screen black until fade_in.
func fade_out() -> void:
	play("fade_out")
	await animation_player.animation_finished


## Straight to black, until fade_in.
func black() -> void:
	brightness = 0.0
	show()


func fade_in() -> void:
	play("fade_in")


## One white flash that steps back down. Never strobes.
func flash() -> void:
	play("flash")


func play(animation: String) -> void:
	animation_player.stop()
	animation_player.play(animation)
	animation_player.advance(0.0) # right away, so no frame slips through
